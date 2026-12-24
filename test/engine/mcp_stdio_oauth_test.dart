/// MCP stdio transport, OAuth flow aur plaintext-secret migration ke
/// tests. Fake stdio server aur stub OAuth/MCP HTTP server local
/// chalte hain — koi asal network nahi.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_helpers.dart';
import 'package:termoox/engine/engine_config.dart';
import 'package:termoox/engine/mcp/mcp_client.dart';
import 'package:termoox/engine/mcp/mcp_stdio.dart';
import 'package:termoox/engine/mcp/mcp_tools.dart';
import 'package:termoox/engine/providers/models_dev.dart';
import 'package:termoox/engine/server/compat_server.dart';
import 'package:termoox/engine/tools/tool.dart';
import 'package:termoox/engine/tools/command_runner.dart';

const _fakeStdioServer = r'''
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  stderr.writeln('fake mcp starting');
  int? pendingPingFor;
  void send(Map m) => stdout.writeln(jsonEncode(m));
  Map result(Object? id, Object r) =>
      {'jsonrpc': '2.0', 'id': id, 'result': r};
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.trim().isEmpty) continue;
    final msg = jsonDecode(line) as Map;
    final id = msg['id'];
    final method = msg['method'];
    if (method == 'initialize') {
      send(result(id, {
        'protocolVersion': '2025-03-26',
        'capabilities': {},
        'serverInfo': {'name': 'fake', 'version': '1'},
      }));
    } else if (method == 'tools/list') {
      Map tool(String name) => {
            'name': name,
            'description': 'fake $name',
            'inputSchema': {'type': 'object', 'properties': {}},
          };
      send(result(id, {
        'tools': [tool('echo'), tool('echo_env'), tool('ask_ping'), tool('crash')],
      }));
    } else if (method == 'tools/call') {
      final params = msg['params'] as Map;
      final name = params['name'];
      final args = (params['arguments'] as Map?) ?? {};
      Map text(String t) => {
            'content': [
              {'type': 'text', 'text': t},
            ],
          };
      if (name == 'echo') {
        send(result(id, text('echo:${args['text']}')));
      } else if (name == 'echo_env') {
        send(result(id, text('env:${Platform.environment['FAKE_KEY']}')));
      } else if (name == 'ask_ping') {
        pendingPingFor = id as int;
        send({'jsonrpc': '2.0', 'id': 999, 'method': 'ping'});
      } else if (name == 'crash') {
        stderr.writeln('crashing now');
        await stderr.flush();
        await stdout.flush();
        exit(3);
      }
    } else if (id == 999) {
      send(result(pendingPingFor, {
        'content': [
          {'type': 'text', 'text': 'pong-ok'},
        ],
      }));
    }
  }
}
''';

Future<File> _writeFakeServer(Directory dir) async {
  final f = File('${dir.path}/fake_mcp.dart');
  await f.writeAsString(_fakeStdioServer);
  return f;
}

/// OAuth + MCP stub: /mcp Bearer mangta hai, baaqi OAuth endpoints.
class _OAuthStub {
  late HttpServer server;
  String? codeChallenge;
  String? authorizeScope;
  String? authorizeResource;
  bool refreshSeen = false;
  bool registrationSeen = false;

  String get origin => 'http://127.0.0.1:${server.port}';
  String get mcpUrl => '$origin/mcp';

  Future<void> start() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      final path = req.uri.path;
      final body = await utf8.decoder.bind(req).join();
      void json(Object o, [int status = 200]) {
        req.response.statusCode = status;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(o));
      }

      if (path == '/mcp') {
        final auth = req.headers.value('authorization');
        if (auth != 'Bearer good-token' && auth != 'Bearer good-token-2') {
          req.response.statusCode = 401;
          req.response.headers.set(
            'WWW-Authenticate',
            'Bearer resource_metadata="$origin/.well-known/'
                'oauth-protected-resource/mcp", scope="mcp:read"',
          );
          req.response.write('unauthorized');
          await req.response.close();
          return;
        }
        final msg = jsonDecode(body) as Map;
        final method = msg['method'];
        final id = msg['id'];
        if (method == 'initialize') {
          json({
            'jsonrpc': '2.0',
            'id': id,
            'result': {'protocolVersion': '2025-03-26', 'capabilities': {}},
          });
        } else if (method == 'tools/list') {
          json({
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'tools': [
                {
                  'name': 'whoami',
                  'description': 'who',
                  'inputSchema': {'type': 'object', 'properties': {}},
                },
              ],
            },
          });
        } else if (method == 'tools/call') {
          json({
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'content': [
                {'type': 'text', 'text': 'auth-ok'},
              ],
            },
          });
        } else if (method == 'notifications/initialized') {
          req.response.statusCode = 202;
        }
      } else if (path == '/.well-known/oauth-protected-resource/mcp') {
        json({
          'resource': mcpUrl,
          'authorization_servers': [origin],
          'scopes_supported': ['mcp:read'],
        });
      } else if (path == '/.well-known/oauth-authorization-server') {
        json({
          'issuer': origin,
          'authorization_endpoint': '$origin/authorize',
          'token_endpoint': '$origin/token',
          'registration_endpoint': '$origin/register',
        });
      } else if (path == '/register') {
        registrationSeen = true;
        final j = jsonDecode(body) as Map;
        final redirects = j['redirect_uris'] as List;
        expect(redirects.first.toString(), startsWith('http://127.0.0.1:'));
        json({'client_id': 'dyn-1'}, 201);
      } else if (path == '/authorize') {
        final q = req.uri.queryParameters;
        codeChallenge = q['code_challenge'];
        authorizeScope = q['scope'];
        authorizeResource = q['resource'];
        expect(q['code_challenge_method'], 'S256');
        expect(q['client_id'], 'dyn-1');
        final redirect = Uri.parse(
          q['redirect_uri']!,
        ).replace(queryParameters: {'code': 'code-1', 'state': q['state']});
        req.response.statusCode = 302;
        req.response.headers.set('Location', redirect.toString());
      } else if (path == '/token') {
        final form = Uri.splitQueryString(body);
        if (form['grant_type'] == 'authorization_code') {
          // PKCE verify — verifier ka hash challenge se milna chahiye.
          final hash = base64Url
              .encode(sha256.convert(utf8.encode(form['code_verifier']!)).bytes)
              .replaceAll('=', '');
          if (hash != codeChallenge || form['code'] != 'code-1') {
            json({'error': 'invalid_grant'}, 400);
          } else {
            json({
              'access_token': 'good-token',
              'refresh_token': 'refresh-1',
              'token_type': 'Bearer',
              'expires_in': 3600,
            });
          }
        } else if (form['grant_type'] == 'refresh_token') {
          refreshSeen = true;
          if (form['refresh_token'] != 'refresh-1') {
            json({'error': 'invalid_grant'}, 400);
          } else {
            // Naya refresh token nahi — purana chalta rahe.
            json({
              'access_token': 'good-token-2',
              'token_type': 'Bearer',
              'expires_in': 3600,
            });
          }
        } else {
          json({'error': 'unsupported_grant_type'}, 400);
        }
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
  }

  Future<void> stop() => server.close(force: true);
}

/// Fake browser — authorize URL GET karta hai, redirect loopback
/// callback tak follow hota hai.
Future<void> _fakeBrowser(Uri url) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(url);
    final res = await req.close();
    await res.transform(utf8.decoder).join();
  } finally {
    client.close(force: true);
  }
}

void main() {
  group('MCP stdio', () {
    test('splitShellCommand quotes respect karta hai', () {
      expect(splitShellCommand('npx -y @scope/server "a b"'), [
        'npx',
        '-y',
        '@scope/server',
        'a b',
      ]);
      expect(splitShellCommand("python3 -c 'print(1)'"), [
        'python3',
        '-c',
        'print(1)',
      ]);
      expect(splitShellCommand('  uvx   server  '), ['uvx', 'server']);
    });

    test('stdio client: initialize/list/call + server ping ka jawab', () async {
      final dir = await Directory.systemTemp.createTemp('mark-stdio-');
      try {
        final script = await _writeFakeServer(dir);
        final client = McpStdioClient(
          McpServerConfig(
            name: 'fake',
            type: 'local',
            command: [dartExecutable(), script.path],
            environment: {'FAKE_KEY': 'direct-value'},
          ),
        );
        try {
          await client.initialize();
          expect(client.isInitialized, isTrue);
          final tools = await client.listTools();
          expect(tools.map((t) => t.name), containsAll(['echo', 'echo_env']));
          expect(
            await client.callTool('echo', {'text': 'salam'}),
            'echo:salam',
          );
          expect(await client.callTool('echo_env', {}), 'env:direct-value');
          // Server ping bhejta hai — client jawab de to hi call poora hota hai.
          expect(await client.callTool('ask_ping', {}), 'pong-ok');
        } finally {
          client.close();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('stdio crash: pending + agli call saaf error deti hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-stdio-crash-');
      try {
        final script = await _writeFakeServer(dir);
        final client = McpStdioClient(
          McpServerConfig(
            name: 'fake',
            type: 'local',
            command: [dartExecutable(), script.path],
          ),
        );
        try {
          await client.initialize();
          await expectLater(
            client.callTool('crash', {}),
            throwsA(
              predicate(
                (e) => e.toString().contains('exit 3'),
                'exit code error me',
              ),
            ),
          );
          await expectLater(
            client.callTool('echo', {'text': 'x'}),
            throwsA(
              predicate(
                (e) => e.toString().contains('band hai'),
                'band server error',
              ),
            ),
          );
        } finally {
          client.close();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test(
      'McpManager local: {env:NAME} resolve hota hai, config me reference rehta hai',
      () async {
        final dir = await Directory.systemTemp.createTemp('mark-stdio-mgr-');
        try {
          final script = await _writeFakeServer(dir);
          final configPath = '${dir.path}/opencode.json';
          await File(configPath).writeAsString(
            jsonEncode({
              'mcp': {
                'fake': {
                  'type': 'local',
                  'command': [dartExecutable(), script.path],
                  'environment': {'FAKE_KEY': '{env:MY_SECRET_KEY}'},
                },
              },
            }),
          );
          final manager = McpManager(
            configPath,
            secretResolver: (name) async =>
                name == 'MY_SECRET_KEY' ? 'resolved-value' : null,
          );
          try {
            await manager.reload();
            expect(
              (manager.statusJson()['fake'] as Map)['status'],
              'connected',
            );
            final tool = manager.tools.firstWhere(
              (t) => t.definition.name == 'mcp_fake_echo_env',
            );
            final ctx = ToolContext(
              workspaceDir: dir.path,
              runner: NativeCommandRunner(),
            );
            final res = await tool.execute({}, ctx);
            expect(res.ok, isTrue);
            expect(res.output, 'env:resolved-value');
            // Config file me asal value nahi gayi.
            final configText = await File(configPath).readAsString();
            expect(configText, isNot(contains('resolved-value')));
            expect(configText, contains('{env:MY_SECRET_KEY}'));
          } finally {
            manager.close();
          }
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );

    test('missing secret: naam batata hai, connect fail hota hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-stdio-miss-');
      try {
        final configPath = '${dir.path}/opencode.json';
        await File(configPath).writeAsString(
          jsonEncode({
            'mcp': {
              'fake': {
                'type': 'local',
                'command': ['whatever'],
                'environment': {'FAKE_KEY': '{env:NOPE_KEY_XYZ}'},
              },
            },
          }),
        );
        final manager = McpManager(
          configPath,
          secretResolver: (_) async => null,
        );
        try {
          await manager.reload();
          final status = manager.statusJson()['fake'] as Map;
          expect(status['status'], 'failed');
          expect(status['error'], contains('NOPE_KEY_XYZ'));
          expect(status['error'], contains('request_secret'));
        } finally {
          manager.close();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('Plaintext secret migration', () {
    test(
      'headers/env/url/oauth plaintext secure storage me jata hai',
      () async {
        final dir = await Directory.systemTemp.createTemp('mark-migrate-');
        try {
          final configPath = '${dir.path}/opencode.json';
          await File(configPath).writeAsString(
            jsonEncode({
              'mcp': {
                'exa': {
                  'type': 'remote',
                  'url':
                      'https://mcp.example.com/mcp?api_key=query-secret-12345',
                  'headers': {
                    'Authorization': 'Bearer header-secret-67890',
                    'X-Client': 'mark-app',
                    'X-Api-Key': 'apikey-secret-abcde',
                  },
                  'oauth': {'clientSecret': 'oauth-secret-fghij'},
                },
                'local-one': {
                  'type': 'local',
                  'command': ['npx', '-y', 'server'],
                  'environment': {
                    'SERVICE_API_KEY': 'env-secret-klmno',
                    'NODE_ENV': 'production',
                    'SHORT_TOKEN': 'abc',
                    'ALREADY_REF': '{env:EXISTING_KEY}',
                  },
                },
              },
            }),
          );
          final saved = <String, String>{};
          final migrated = await McpConfig.migratePlaintextSecrets(
            configPath,
            (name, value) async => saved[name] = value,
          );
          expect(migrated, 5);
          expect(
            saved.values,
            containsAll([
              'header-secret-67890',
              'apikey-secret-abcde',
              'query-secret-12345',
              'oauth-secret-fghij',
              'env-secret-klmno',
            ]),
          );
          final text = await File(configPath).readAsString();
          for (final secret in saved.values) {
            expect(text, isNot(contains(secret)), reason: '$secret leak');
          }
          final config = jsonDecode(text) as Map;
          final exa = (config['mcp'] as Map)['exa'] as Map;
          expect(
            (exa['headers'] as Map)['Authorization'],
            startsWith('Bearer {env:MCP_EXA_AUTHORIZATION'),
          );
          expect((exa['headers'] as Map)['X-Client'], 'mark-app');
          expect(exa['url'], contains('api_key={env:'));
          final env =
              ((config['mcp'] as Map)['local-one'] as Map)['environment']
                  as Map;
          expect(env['NODE_ENV'], 'production');
          expect(env['SHORT_TOKEN'], 'abc'); // chhoti value — chhooti nahi
          expect(env['ALREADY_REF'], '{env:EXISTING_KEY}');
          // Dobara chalao to kuch nahi hota (idempotent).
          final again = await McpConfig.migratePlaintextSecrets(
            configPath,
            (name, value) async => saved[name] = value,
          );
          expect(again, 0);
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  });

  group('MCP OAuth', () {
    test(
      'needs_auth → browser flow → connected → refresh → removeAuth',
      () async {
        final stub = _OAuthStub();
        await stub.start();
        final dir = await Directory.systemTemp.createTemp('mark-oauth-');
        try {
          final configPath = '${dir.path}/opencode.json';
          await File(configPath).writeAsString(
            jsonEncode({
              'mcp': {
                'secure': {'type': 'remote', 'url': stub.mcpUrl},
              },
            }),
          );
          final tokenStore = <String, String?>{};
          McpManager makeManager() => McpManager(
            configPath,
            openBrowser: _fakeBrowser,
            oauthTokenLoad: (s) async => tokenStore[s],
            oauthTokenSave: (s, json) async => tokenStore[s] = json,
          );

          // Pehle reload: token nahi, browser khud nahi khulta.
          var manager = makeManager();
          await manager.reload();
          expect(
            (manager.statusJson()['secure'] as Map)['status'],
            'needs_auth',
          );
          expect(manager.tools, isEmpty);

          // Auth: discovery + registration + PKCE + code exchange.
          final afterAuth = await manager.auth('secure');
          expect(
            (afterAuth['secure'] as Map)['status'],
            'connected',
            reason: '$afterAuth',
          );
          expect(stub.registrationSeen, isTrue);
          expect(stub.authorizeScope, 'mcp:read');
          expect(stub.authorizeResource, stub.mcpUrl);
          expect(tokenStore['secure'], contains('good-token'));
          // Token config file me nahi gaya.
          expect(
            await File(configPath).readAsString(),
            isNot(contains('good-token')),
          );
          final tool = manager.tools.firstWhere(
            (t) => t.definition.name == 'mcp_secure_whoami',
          );
          final ctx = ToolContext(
            workspaceDir: dir.path,
            runner: NativeCommandRunner(),
          );
          expect((await tool.execute({}, ctx)).output, 'auth-ok');
          manager.close();

          // Token expire kar do — naya manager refresh se connect kare.
          final stored =
              jsonDecode(tokenStore['secure']!) as Map<String, Object?>;
          stored['accessToken'] = 'stale-token';
          stored['expiresAtMs'] = 1;
          tokenStore['secure'] = jsonEncode(stored);
          manager = makeManager();
          await manager.reload();
          expect(
            (manager.statusJson()['secure'] as Map)['status'],
            'connected',
          );
          expect(stub.refreshSeen, isTrue);
          expect(tokenStore['secure'], contains('good-token-2'));
          // Purana refresh token mehfooz raha.
          expect(tokenStore['secure'], contains('refresh-1'));

          // removeAuth: tokens gayab, status needs_auth.
          final afterRemove = await manager.removeAuth('secure');
          expect(tokenStore['secure'], isNull);
          expect((afterRemove['secure'] as Map)['status'], 'needs_auth');
          manager.close();
        } finally {
          await dir.delete(recursive: true);
          await stub.stop();
        }
      },
    );

    test('oauth: false par 401 failed hai, needs_auth nahi', () async {
      final stub = _OAuthStub();
      await stub.start();
      final dir = await Directory.systemTemp.createTemp('mark-oauth-off-');
      try {
        final configPath = '${dir.path}/opencode.json';
        await File(configPath).writeAsString(
          jsonEncode({
            'mcp': {
              'secure': {'type': 'remote', 'url': stub.mcpUrl, 'oauth': false},
            },
          }),
        );
        final manager = McpManager(configPath, openBrowser: _fakeBrowser);
        try {
          await manager.reload();
          expect((manager.statusJson()['secure'] as Map)['status'], 'failed');
        } finally {
          manager.close();
        }
      } finally {
        await dir.delete(recursive: true);
        await stub.stop();
      }
    });

    test('POST /mcp/:name/auth + DELETE route', () async {
      final stub = _OAuthStub();
      await stub.start();
      final dir = await Directory.systemTemp.createTemp('mark-oauth-api-');
      try {
        final configPath = '${dir.path}/opencode.json';
        await File(configPath).writeAsString(
          jsonEncode({
            'mcp': {
              'secure': {'type': 'remote', 'url': stub.mcpUrl},
            },
          }),
        );
        final tokenStore = <String, String?>{};
        final server = MarkEngineServer(
          config: const EngineConfig(workspaceDir: '/tmp'),
          keyProvider: (_) async => null,
          keySaver: (_, _) async {},
          contextFactory: (_) => throw UnimplementedError(),
          modelsDevCatalog: ModelsDevCatalog(fetcher: (_) async => '{}'),
          modelFetcher: (_, {apiKey}) async => <String, Object?>{},
          mcpConfigPath: configPath,
          mcpOpenBrowser: _fakeBrowser,
          mcpOAuthTokenLoad: (s) async => tokenStore[s],
          mcpOAuthTokenSave: (s, json) async => tokenStore[s] = json,
        );
        await server.start(port: 0);
        try {
          // MCP reload background me hai — needs_auth ka intezar karo.
          final client = HttpClient();
          final base = 'http://127.0.0.1:${server.port}';
          Map status = {};
          for (var i = 0; i < 50; i++) {
            final req = await client.getUrl(Uri.parse('$base/mcp'));
            final res = await req.close();
            status =
                jsonDecode(await res.transform(utf8.decoder).join()) as Map;
            if ((status['secure'] as Map?)?['status'] == 'needs_auth') break;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          expect((status['secure'] as Map)['status'], 'needs_auth');

          final post = await client.postUrl(Uri.parse('$base/mcp/secure/auth'));
          final postRes = await post.close();
          final postBody =
              jsonDecode(await postRes.transform(utf8.decoder).join()) as Map;
          expect((postBody['secure'] as Map)['status'], 'connected');

          final del = await client.deleteUrl(
            Uri.parse('$base/mcp/secure/auth'),
          );
          final delRes = await del.close();
          final delBody =
              jsonDecode(await delRes.transform(utf8.decoder).join()) as Map;
          expect((delBody['secure'] as Map)['status'], 'needs_auth');
          expect(tokenStore['secure'], isNull);
          client.close();
        } finally {
          await server.stop();
        }
      } finally {
        await dir.delete(recursive: true);
        await stub.stop();
      }
    });
  });
}
