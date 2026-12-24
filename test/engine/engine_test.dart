import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/design/design_tokens.dart';
import 'package:termoox/engine/engine_config.dart';
import 'package:termoox/engine/loop/agent_loop.dart';
import 'package:termoox/engine/loop/state_machine.dart' as sm;
import 'package:termoox/engine/loop/tool_call_validator.dart';
import 'package:termoox/engine/mcp/mcp_client.dart';
import 'package:termoox/engine/mcp/mcp_tools.dart';
import 'package:termoox/engine/modes/agent_loader.dart';
import 'package:termoox/engine/modes/mode_config.dart';
import 'package:termoox/engine/skills/skill_loader.dart';
import 'package:termoox/engine/providers/custom_providers.dart';
import 'package:termoox/engine/providers/models_dev.dart';
import 'package:termoox/engine/providers/openai_compatible.dart';
import 'package:termoox/engine/providers/provider.dart';
import 'package:termoox/engine/providers/registry.dart';
import 'package:termoox/engine/server/compat_server.dart';
import 'package:termoox/engine/server/preview_server.dart';
import 'package:termoox/engine/tools/builtin_tools.dart';
import 'package:termoox/engine/tools/command_runner.dart';
import 'package:termoox/engine/tools/tool.dart';

/// Khaali models.dev catalog — tests me asal 10 MB fetch nahi hota.
ModelsDevCatalog emptyCatalog() => ModelsDevCatalog(fetcher: (_) async => '{}');

void main() {
  group('ToolCallValidator', () {
    final tools = {
      'read_file': const ToolDefinition(
        name: 'read_file',
        description: 'Read a file.',
        parameters: {
          'type': 'object',
          'properties': {
            'path': {'type': 'string'},
          },
          'required': ['path'],
        },
      ),
    };

    test('valid call pass hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(
          id: '1',
          name: 'read_file',
          argumentsJson: '{"path": "lib/main.dart"}',
        ),
        tools,
      );
      expect(r.valid, isTrue);
      expect(r.args!['path'], 'lib/main.dart');
    });

    test('unknown tool reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(id: '1', name: 'nope', argumentsJson: '{}'),
        tools,
      );
      expect(r.valid, isFalse);
      expect(r.repairHint, contains('Unknown tool'));
    });

    test('ghalat JSON reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(id: '1', name: 'read_file', argumentsJson: '{oops'),
        tools,
      );
      expect(r.valid, isFalse);
    });

    test('missing required param reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(id: '1', name: 'read_file', argumentsJson: '{}'),
        tools,
      );
      expect(r.valid, isFalse);
      expect(r.errors.first, contains('path'));
    });

    test('ghalat type reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(
          id: '1',
          name: 'read_file',
          argumentsJson: '{"path": 42}',
        ),
        tools,
      );
      expect(r.valid, isFalse);
    });
  });

  group('Path safety', () {
    test('workspace ke andar theek hai', () {
      expect(
        ToolCallValidator.isPathInsideWorkspace(
          '/data/projects/demo',
          'lib/main.dart',
        ),
        isTrue,
      );
    });

    test('.. traversal block hota hai', () {
      expect(
        ToolCallValidator.isPathInsideWorkspace(
          '/data/projects/demo',
          '../../etc/passwd',
        ),
        isFalse,
      );
    });
  });

  group('Guest paths (proot)', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('mark-guest-');
    });

    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    ToolContext guestCtx() => ToolContext(
      workspaceDir: tmp.path,
      guestWorkspaceDir: '/root/projects',
      runner: NativeCommandRunner(),
    );

    test('guest-absolute path host par likhta hai', () async {
      final res = await WriteFileTool().execute({
        'path': '/root/projects/sub/a.txt',
        'content': 'hello',
      }, guestCtx());
      expect(res.ok, isTrue);
      expect(await File('${tmp.path}/sub/a.txt').readAsString(), 'hello');
    });

    test('guest workspace root list hota hai', () async {
      await File('${tmp.path}/x.txt').writeAsString('x');
      final res = await ListFilesTool().execute({
        'path': '/root/projects',
      }, guestCtx());
      expect(res.ok, isTrue);
      expect(res.output, contains('x.txt'));
    });

    test('guest workspace ke bahar ka absolute path reject hota hai', () async {
      final res = await WriteFileTool().execute({
        'path': '/etc/passwd',
        'content': 'nope',
      }, guestCtx());
      expect(res.ok, isFalse);
    });

    test('guest path me .. traversal reject hota hai', () async {
      final res = await ReadFileTool().execute({
        'path': '/root/projects/../../etc/passwd',
      }, guestCtx());
      expect(res.ok, isFalse);
    });
  });

  group('PhaseController', () {
    test('sahi tartib chalti hai', () {
      final c = sm.PhaseController();
      expect(c.phase, sm.EnginePhase.idle);
      c.transitionTo(sm.EnginePhase.plan);
      c.transitionTo(sm.EnginePhase.execute);
      c.transitionTo(sm.EnginePhase.verify);
      c.transitionTo(sm.EnginePhase.done);
      expect(c.phase, sm.EnginePhase.done);
      c.dispose();
    });

    test('verify fail ho to wapas execute ja sakta hai', () {
      final c = sm.PhaseController();
      c.transitionTo(sm.EnginePhase.plan);
      c.transitionTo(sm.EnginePhase.execute);
      c.transitionTo(sm.EnginePhase.verify);
      c.transitionTo(sm.EnginePhase.execute);
      expect(c.phase, sm.EnginePhase.execute);
      c.dispose();
    });

    test('ghalat transition throw karta hai', () {
      final c = sm.PhaseController();
      expect(() => c.transitionTo(sm.EnginePhase.execute), throwsStateError);
      c.dispose();
    });
  });

  group('SSE parsing', () {
    test('data line parse hoti hai', () {
      final m = parseSseDataLine(
        'data: {"choices":[{"delta":{"content":"hi"}}]}',
      );
      expect(m, isNotNull);
      expect((m!['choices'] as List).length, 1);
    });

    test('[DONE] null deta hai', () {
      expect(parseSseDataLine('data: [DONE]'), isNull);
    });

    test('non-data line null deti hai', () {
      expect(parseSseDataLine(': heartbeat'), isNull);
    });
  });

  group('Design tokens', () {
    test('8 themes hain', () {
      expect(MarkDesignTokens.themeNames.length, 8);
      for (final name in MarkDesignTokens.themeNames) {
        final t = MarkDesignTokens.forTheme(name);
        expect(t.themeName, name);
      }
    });

    test('prompt block me theme aur tokens hain', () {
      final t = MarkDesignTokens.forTheme('butter');
      expect(t.promptBlock, contains('butter'));
      expect(t.promptBlock, contains('primary'));
      expect(t.promptBlock, contains('Spacing'));
    });
  });

  group('MarkEngineServer auth', () {
    test(
      'PUT /auth key save karta hai, GET /provider connected dikhata hai',
      () async {
        final keys = <String, String>{};
        final server = MarkEngineServer(
          config: const EngineConfig(workspaceDir: '/tmp'),
          keyProvider: (id) async => keys[id],
          keySaver: (id, key) async {
            keys[id] = key;
          },
          contextFactory: (_) => throw UnimplementedError(),
          modelsDevCatalog: emptyCatalog(),
          // Network par nahi jana — is test me models se matlab nahi.
          modelFetcher: (_, {apiKey}) async => <String, Object?>{},
          openRouterKeyValidator: (_) async => null,
        );
        await server.start(port: 0);
        try {
          final base = 'http://127.0.0.1:${server.port}';
          final client = HttpClient();
          // Pehle connected khaali hona chahiye.
          final pre = await client.getUrl(Uri.parse('$base/provider'));
          final preRes = await pre.close();
          expect(preRes.statusCode, 200);
          final preBody =
              jsonDecode(await preRes.transform(utf8.decoder).join())
                  as Map<String, dynamic>;
          expect(
            (preBody['connected'] as List).contains('openrouter'),
            isFalse,
          );
          // PUT key (Providers screen ka flow).
          final putReq = await client.putUrl(
            Uri.parse('$base/auth/openrouter'),
          );
          putReq.headers.contentType = ContentType.json;
          putReq.write(jsonEncode({'type': 'api', 'key': 'sk-test-123'}));
          final putRes = await putReq.close();
          expect(putRes.statusCode, 200);
          await putRes.drain<void>();
          // Ab connected me openrouter hona chahiye.
          final getReq = await client.getUrl(Uri.parse('$base/provider'));
          final getRes = await getReq.close();
          final body =
              jsonDecode(await getRes.transform(utf8.decoder).join())
                  as Map<String, dynamic>;
          expect((body['connected'] as List).contains('openrouter'), isTrue);
          // GET /auth me bhi dikhna chahiye.
          final authReq = await client.getUrl(Uri.parse('$base/auth'));
          final authRes = await authReq.close();
          expect(authRes.statusCode, 200);
          final authBody =
              jsonDecode(await authRes.transform(utf8.decoder).join()) as List;
          expect(authBody.any((e) => e['providerID'] == 'openrouter'), isTrue);
          client.close();
        } finally {
          await server.stop();
        }
      },
    );

    test('PUT /auth khaali key par 400 deta hai', () async {
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: emptyCatalog(),
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
      );
      await server.start(port: 0);
      try {
        final client = HttpClient();
        final req = await client.putUrl(
          Uri.parse('http://127.0.0.1:${server.port}/auth/groq'),
        );
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({'type': 'api', 'key': ''}));
        final res = await req.close();
        expect(res.statusCode, 400);
        await res.drain<void>();
        client.close();
      } finally {
        await server.stop();
      }
    });
  });

  group('MarkEngineServer models', () {
    Future<Map<String, dynamic>> getProvider(
      HttpClient client,
      String base,
    ) async {
      final req = await client.getUrl(Uri.parse('$base/provider'));
      final res = await req.close();
      expect(res.statusCode, 200);
      return jsonDecode(await res.transform(utf8.decoder).join())
          as Map<String, dynamic>;
    }

    Map<String, dynamic> providerFrom(Map<String, dynamic> body, String id) {
      final all = body['all'] as List;
      return all.firstWhere((p) => p['id'] == id) as Map<String, dynamic>;
    }

    test('GET /provider sirf connected ko live models deta hai', () async {
      final asked = <String>[];
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        // Sirf openrouter connected hai.
        keyProvider: (id) async => id == 'openrouter' ? 'k' : null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: emptyCatalog(),
        modelFetcher: (info, {apiKey}) async {
          asked.add(info.id);
          return {
            'openai/gpt-4o:free': {'id': 'openai/gpt-4o:free', 'name': 'GPT-4o'},
            'openrouter/free': {
              'id': 'openrouter/free',
              'name': 'OpenRouter Free (auto)',
            },
          };
        },
      );
      await server.start(port: 0);
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final body = await getProvider(client, base);
        final or = providerFrom(body, 'openrouter');
        final models = or['models'] as Map<String, dynamic>;
        expect(models.keys, containsAll(['openai/gpt-4o:free', 'openrouter/free']));
        expect(models.keys, isNot(contains('openai/gpt-4o')));
        expect(models['openai/gpt-4o:free']['name'], 'GPT-4o');
        // Live sirf connected provider se poocha gaya; unconnected
        // (groq, ollama, vllm) se bilkul nahi — gate un ko rokta hai.
        expect(asked, ['openrouter']);
        final groq = providerFrom(body, 'groq');
        expect(groq['models'] as Map, isEmpty);
        client.close();
      } finally {
        await server.stop();
      }
    });

    test('fetcher fail ho to fallback models aate hain', () async {
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        // OpenRouter connected hai, is liye fetcher fail hone par bhi
        // us ko curated fallback milta hai.
        keyProvider: (id) async => id == 'openrouter' ? 'k' : null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: emptyCatalog(),
        modelFetcher: (_, {apiKey}) async =>
            throw const SocketException('offline'),
      );
      await server.start(port: 0);
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final body = await getProvider(client, base);
        final or = providerFrom(body, 'openrouter');
        final models = or['models'] as Map<String, dynamic>;
        expect(models.keys, contains('openrouter/free'));
        expect(models.keys, contains('google/gemma-4-26b-a4b-it:free'));
        client.close();
      } finally {
        await server.stop();
      }
    });

    test('models cache hote hain, PUT /auth cache clear karta hai', () async {
      var calls = 0;
      final keys = <String, String>{};
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (id) async => keys[id],
        keySaver: (id, key) async {
          keys[id] = key;
        },
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: emptyCatalog(),
        openRouterKeyValidator: (_) async => null,
        modelFetcher: (info, {apiKey}) async {
          calls++;
          return {
            'm1': {'id': 'm1', 'name': 'M1'},
          };
        },
      );
      await server.start(port: 0);
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        await getProvider(client, base);
        // Koi provider connected nahi — gate ki wajah se koi fetch hi nahi.
        expect(calls, 0);
        await getProvider(client, base);
        expect(calls, 0);
        // Key save karo → openrouter connected → agla GET sirf us ko fetch kare.
        final putReq = await client.putUrl(Uri.parse('$base/auth/openrouter'));
        putReq.headers.contentType = ContentType.json;
        putReq.write(jsonEncode({'type': 'api', 'key': 'sk-test-123'}));
        final putRes = await putReq.close();
        expect(putRes.statusCode, 200);
        await putRes.drain<void>();
        await getProvider(client, base);
        expect(calls, 1);
        await getProvider(client, base);
        expect(calls, 1); // cached — dobara fetch nahi hua
        client.close();
      } finally {
        await server.stop();
      }
    });
  });

  group('MarkEngineServer chat', () {
    /// SSE stream kholta hai aur aane wale events collect karta hai.
    ///
    /// NOTE: is VM me localhost TCP incremental delivery nahi karta —
    /// flush() ke baad bhi chunks tab hi milte hain jab response band ho
    /// (minimal Dart repro se verify kiya). Is liye test events bhej kar
    /// server band karte hain, phir [done] par mile hue events check karte
    /// hain. Phone par flush() se events foran milte hain.
    Future<
      ({
        List<Map<String, dynamic>> events,
        Future<void> done,
        Future<void> Function() close,
      })
    >
    openSse(HttpClient client, String base) async {
      final req = await client.getUrl(Uri.parse('$base/event'));
      final res = await req.close();
      final events = <Map<String, dynamic>>[];
      final sub = res
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (line.startsWith('data: ')) {
                events.add(
                  jsonDecode(line.substring(6)) as Map<String, dynamic>,
                );
              }
            },
            // Error `done` future se aayega (await wali jagah fail hoga);
            // yahan handle na karo to unhandled error test ko foran maar deta hai.
            onError: (_) {},
          );
      return (
        events: events,
        done: sub.asFuture<void>(),
        close: () async {
          await sub.cancel();
        },
      );
    }

    Future<Map<String, dynamic>> postJson(
      HttpClient client,
      String url,
      Map<String, Object?> body,
    ) async {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      expect(res.statusCode, 201);
      return jsonDecode(await res.transform(utf8.decoder).join())
          as Map<String, dynamic>;
    }

    Future<MarkEngineServer> startServer() async {
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        // Koi key nahi — prompt ka no-key raasta test hota hai, network
        // par kuch nahi jata.
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: emptyCatalog(),
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
      );
      await server.start(port: 0);
      return server;
    }

    test(
      'session.created {type, properties.info} shakal me aata hai',
      () async {
        final server = await startServer();
        try {
          final base = 'http://127.0.0.1:${server.port}';
          final client = HttpClient();
          final sse = await openSse(client, base);
          final created = await postJson(client, '$base/session', {
            'title': 'Test chat',
          });
          expect(created['id'], isNotEmpty);
          await Future.delayed(const Duration(milliseconds: 300));
          await server.stop();
          await sse.done.timeout(const Duration(seconds: 5));
          final ev = sse.events.firstWhere(
            (e) => e['type'] == 'session.created',
          );
          // Client sirf properties parhta hai — flat fields drop ho jate hain.
          expect(ev.containsKey('properties'), isTrue);
          final info =
              (ev['properties'] as Map<String, dynamic>)['info'] as Map;
          expect(info['id'], created['id']);
          expect(info['title'], 'Test chat');
          await sse.close();
          client.close();
        } finally {
          await server.stop();
        }
      },
    );

    test('SSE connect par server.connected aata hai', () async {
      // Client is par sessions + busy messages dobara parhta hai
      // (reconnect ke beech khoye hue events ki kami poori hoti hai).
      final server = await startServer();
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final sse = await openSse(client, base);
        await Future.delayed(const Duration(milliseconds: 300));
        await server.stop();
        await sse.done.timeout(const Duration(seconds: 5));
        expect(sse.events.any((e) => e['type'] == 'server.connected'), isTrue);
        await sse.close();
        client.close();
      } finally {
        await server.stop();
      }
    });

    test(
      'prompt_async model Map par crash nahi karta, idle zaroor aata hai',
      () async {
        final server = await startServer();
        try {
          final base = 'http://127.0.0.1:${server.port}';
          final client = HttpClient();
          final sse = await openSse(client, base);
          final created = await postJson(client, '$base/session', {
            'title': 'Prompt test',
          });
          final sid = created['id'] as String;
          // Client model ko Map bhejta hai — pehle String cast TypeError
          // phainkta tha aur run khaamoshi se mar jata tha.
          await postJson(client, '$base/session/$sid/prompt_async', {
            'parts': [
              {'type': 'text', 'text': 'hello mark'},
            ],
            'model': {'providerID': 'openrouter', 'modelID': 'openrouter/free'},
          });
          // No-key raasta foran khatam hota hai; run poora hone do.
          await Future.delayed(const Duration(milliseconds: 500));
          // Status ab idle honi chahiye (run khatam ho gaya).
          final stReq = await client.getUrl(Uri.parse('$base/session/status'));
          final stRes = await stReq.close();
          final stBody =
              jsonDecode(await stRes.transform(utf8.decoder).join())
                  as Map<String, dynamic>;
          expect((stBody[sid] as Map)['type'], 'idle');
          await server.stop();
          await sse.done.timeout(const Duration(seconds: 5));
          final types = sse.events.map((e) => e['type']).toList();
          // User message + part, busy status, assistant message, error
          // (key nahi hai), phir idle — sab aane chahiye.
          expect(types, contains('message.updated'));
          expect(types, contains('message.part.updated'));
          expect(types, contains('session.status'));
          expect(types, contains('session.error'));
          expect(types, contains('session.idle'));
          final userMsg = sse.events.firstWhere(
            (e) =>
                e['type'] == 'message.updated' &&
                (e['properties'] as Map)['info']['role'] == 'user',
          );
          expect((userMsg['properties'] as Map)['info']['sessionID'], sid);
          final err = sse.events.firstWhere(
            (e) => e['type'] == 'session.error',
          );
          final errProps = err['properties'] as Map<String, dynamic>;
          expect(errProps['sessionID'], sid);
          expect((errProps['error'] as Map)['name'], 'MissingApiKey');
          await sse.close();
          client.close();
        } finally {
          await server.stop();
        }
      },
    );

    test(
      'GET /session/:id/message top-level [{info, parts}] list deta hai',
      () async {
        final server = await startServer();
        try {
          final base = 'http://127.0.0.1:${server.port}';
          final client = HttpClient();
          final created = await postJson(client, '$base/session', {
            'title': 'History test',
          });
          final sid = created['id'] as String;
          await postJson(client, '$base/session/$sid/prompt_async', {
            'parts': [
              {'type': 'text', 'text': 'doosra message'},
            ],
          });
          // Run khatam hone do (no-key raasta foran khatam hota hai).
          await Future.delayed(const Duration(milliseconds: 300));
          final req = await client.getUrl(
            Uri.parse('$base/session/$sid/message'),
          );
          final res = await req.close();
          expect(res.statusCode, 200);
          final body =
              jsonDecode(await res.transform(utf8.decoder).join()) as List;
          expect(body.length, 2);
          final userEntry = body[0] as Map<String, dynamic>;
          expect((userEntry['info'] as Map)['role'], 'user');
          expect((userEntry['info'] as Map)['id'], isNotEmpty);
          expect(
            ((userEntry['info'] as Map)['time'] as Map)['created'] as int,
            greaterThan(0),
          );
          final parts = userEntry['parts'] as List;
          expect(parts.length, 1);
          expect((parts[0] as Map)['type'], 'text');
          expect((parts[0] as Map)['text'], 'doosra message');
          expect(
            (parts[0] as Map)['messageID'],
            (userEntry['info'] as Map)['id'],
          );
          final asstEntry = body[1] as Map<String, dynamic>;
          expect((asstEntry['info'] as Map)['role'], 'assistant');
          // ?limit=1 sirf aakhri message de.
          final limReq = await client.getUrl(
            Uri.parse('$base/session/$sid/message?limit=1'),
          );
          final limRes = await limReq.close();
          final limBody =
              jsonDecode(await limRes.transform(utf8.decoder).join()) as List;
          expect(limBody.length, 1);
          expect(
            (limBody[0] as Map<String, dynamic>)['info']['role'],
            'assistant',
          );
          client.close();
        } finally {
          await server.stop();
        }
      },
    );

    test('PATCH rename + DELETE session.deleted {info} bhejte hain', () async {
      final server = await startServer();
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final sse = await openSse(client, base);
        final created = await postJson(client, '$base/session', {
          'title': 'Purana naam',
        });
        final sid = created['id'] as String;
        final patchReq = await client.patchUrl(Uri.parse('$base/session/$sid'));
        patchReq.headers.contentType = ContentType.json;
        patchReq.write(jsonEncode({'title': 'Naya naam'}));
        final patchRes = await patchReq.close();
        expect(patchRes.statusCode, 200);
        final patched =
            jsonDecode(await patchRes.transform(utf8.decoder).join()) as Map;
        expect(patched['title'], 'Naya naam');
        final delReq = await client.deleteUrl(Uri.parse('$base/session/$sid'));
        final delRes = await delReq.close();
        expect(delRes.statusCode, 200);
        await delRes.drain<void>();
        await Future.delayed(const Duration(milliseconds: 300));
        await server.stop();
        await sse.done.timeout(const Duration(seconds: 5));
        final updated = sse.events.firstWhere(
          (e) => e['type'] == 'session.updated',
        );
        expect(
          ((updated['properties'] as Map)['info'] as Map)['title'],
          'Naya naam',
        );
        final del = sse.events.firstWhere(
          (e) => e['type'] == 'session.deleted',
        );
        expect(((del['properties'] as Map)['info'] as Map)['id'], sid);
        await sse.close();
        client.close();
      } finally {
        await server.stop();
      }
    });
  });

  group('ProviderCatalog parity', () {
    test('239 providers hain, ids unique hain', () {
      expect(ProviderCatalog.all.length, 239);
      final ids = ProviderCatalog.all.map((p) => p.id).toSet();
      expect(ids.length, 239);
    });

    test('OpenCode wali ids + baseUrls hain', () {
      final deepseek = ProviderCatalog.byId('deepseek')!;
      // DeepSeek ka chat endpoint /v1 ke baghair hai (purana /v1 404 deta tha).
      expect(deepseek.baseUrl, 'https://api.deepseek.com');
      expect(deepseek.envVars, contains('DEEPSEEK_API_KEY'));
      // Purane ghalat ids badal gaye (OpenCode wale naam).
      expect(ProviderCatalog.byId('together'), isNull);
      expect(ProviderCatalog.byId('togetherai'), isNotNull);
      expect(ProviderCatalog.byId('fireworks'), isNull);
      expect(ProviderCatalog.byId('fireworks-ai'), isNotNull);
      expect(ProviderCatalog.byId('moonshot'), isNull);
      expect(ProviderCatalog.byId('moonshotai'), isNotNull);
      expect(
        ProviderCatalog.byId('openrouter')!.baseUrl,
        'https://openrouter.ai/api/v1',
      );
      expect(
        ProviderCatalog.byId('zai')!.baseUrl,
        'https://api.z.ai/api/paas/v4',
      );
    });

    test('215 providers chat ke liye available hain', () {
      final available = ProviderCatalog.all.where((p) => p.availableNow).length;
      expect(available, 215);
    });

    test('build() openai-compatible provider banata hai', () {
      final p = ProviderRegistry.build(providerId: '302ai', apiKey: 'test-key');
      expect(p.id, '302ai');
    });

    test('build() native/template/oauth providers par saaf error deta hai', () {
      expect(
        () =>
            ProviderRegistry.build(providerId: 'anthropic', apiKey: 'test-key'),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.message,
            'message',
            contains('Phase 2'),
          ),
        ),
      );
      expect(
        () => ProviderRegistry.build(
          providerId: 'databricks',
          apiKey: 'test-key',
        ),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.message,
            'message',
            contains('extra setup'),
          ),
        ),
      );
      expect(
        () => ProviderRegistry.build(providerId: 'chatgpt', apiKey: 'test-key'),
        throwsA(isA<ProviderException>()),
      );
      expect(
        () =>
            ProviderRegistry.build(providerId: 'koi-nahi', apiKey: 'test-key'),
        throwsA(
          isA<ProviderException>().having(
            (e) => e.message,
            'message',
            contains('Unknown provider'),
          ),
        ),
      );
    });
  });

  group('ModelsDevCatalog', () {
    const sample = '''
{
  "groq": {
    "id": "groq", "name": "Groq", "env": ["GROQ_API_KEY"],
    "models": {
      "llama-3.3-70b-versatile": {
        "id": "llama-3.3-70b-versatile", "type": "chat", "name": "Llama 3.3 70B",
        "limit": {"context": 131072, "output": 32768},
        "capabilities": {"tools": {"supported": true}, "reasoning": {"supported": false}}
      },
      "~groq/latest": {"id": "~groq/latest", "type": "chat", "name": "Latest"},
      "image-model": {"id": "image-model", "type": "image", "name": "Img"}
    }
  },
  "openrouter": {
    "id": "openrouter", "name": "OpenRouter", "env": ["OPENROUTER_API_KEY"],
    "models": {
      "openai/gpt-4o:free": {
        "id": "openai/gpt-4o:free", "type": "chat", "name": "GPT-4o",
        "limit": {"context": 128000, "output": 16384},
        "capabilities": {"tools": {"supported": true}, "reasoning": {"supported": false}}
      }
    }
  }
}
''';

    test('parse sirf chat models rakhta hai, ~ alias chhanta hai', () {
      final parsed = parseModelsDevCatalog(sample);
      expect(parsed.keys, containsAll(['groq', 'openrouter']));
      final groq = parsed['groq']!;
      expect(groq.keys, ['llama-3.3-70b-versatile']);
      final m = groq['llama-3.3-70b-versatile']! as Map<String, Object?>;
      expect(m['name'], 'Llama 3.3 70B');
      expect((m['limit'] as Map)['context'], 131072);
      expect((m['limit'] as Map)['output'], 32768);
      expect((m['capabilities'] as Map)['toolcall'], isTrue);
      expect((m['capabilities'] as Map)['reasoning'], isFalse);
    });

    test('parse ghalat JSON par khaali map deta hai', () {
      expect(parseModelsDevCatalog('{}'), isEmpty);
      expect(parseModelsDevCatalog('[]'), isEmpty);
      expect(parseModelsDevCatalog('not json'), isEmpty);
    });

    test(
      'fetch fail ho to catalog khaali rehta hai, throw nahi hota',
      () async {
        final catalog = ModelsDevCatalog(
          fetcher: (_) async => throw const SocketException('offline'),
        );
        await catalog.loadForTest();
        expect(catalog.isLoaded, isFalse);
        expect(catalog.current, isEmpty);
      },
    );

    test('GET /provider catalog + live models merge karta hai', () async {
      final catalog = ModelsDevCatalog(fetcher: (_) async => sample);
      await catalog.loadForTest();
      expect(catalog.isLoaded, isTrue);
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        // Sirf groq + openrouter connected — baaqi ko models nahi milne chahiye.
        keyProvider: (id) async =>
            (id == 'groq' || id == 'openrouter') ? 'k' : null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: catalog,
        // Live fetcher OpenRouter ke liye catalog wala model (zinda hai) +
        // ek nayi id deta hai.
        modelFetcher: (info, {apiKey}) async {
          if (info.id != 'openrouter') return <String, Object?>{};
          return {
            'openai/gpt-4o:free': {
              'id': 'openai/gpt-4o:free',
              'name': 'GPT-4o',
              'limit': {'context': 128000, 'output': 16384},
            },
            'live-only:free': {
              'id': 'live-only:free',
              'name': 'Live Only',
              'limit': {'context': 0, 'output': 0},
            },
          };
        },
      );
      await server.start(port: 0);
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final req = await client.getUrl(Uri.parse('$base/provider'));
        final res = await req.close();
        expect(res.statusCode, 200);
        final body =
            jsonDecode(await res.transform(utf8.decoder).join())
                as Map<String, dynamic>;
        final all = body['all'] as List;
        expect(all.length, 239);
        Map<String, dynamic> providerFrom(String id) =>
            all.firstWhere((p) => p['id'] == id) as Map<String, dynamic>;
        // Groq connected hai — catalog se models dikhte hain.
        final groq = providerFrom('groq');
        final groqModels = groq['models'] as Map<String, dynamic>;
        expect(groqModels.keys, contains('llama-3.3-70b-versatile'));
        expect(groqModels.keys, isNot(contains('~groq/latest')));
        expect(groqModels.keys, isNot(contains('image-model')));
        expect(groq['env'], contains('GROQ_API_KEY'));
        // Deepseek unconnected hai — catalog me na hone ke bawajood bhi
        // fallback models nahi milne chahiye (gate unconnected ko rokta hai).
        final deepseek = providerFrom('deepseek');
        expect(deepseek['models'] as Map, isEmpty);
        expect(
          (body['connected'] as List),
          containsAll(['groq', 'openrouter']),
        );
        // OpenRouter: catalog model + live-only model dono.
        final orModels =
            providerFrom('openrouter')['models'] as Map<String, dynamic>;
        expect(orModels.keys, contains('openai/gpt-4o:free'));
        expect(orModels.keys, contains('live-only:free'));
        client.close();
      } finally {
        await server.stop();
      }
    });

    test('live me na ho to catalog model prune ho jata hai', () async {
      // Groq ka catalog model live list me nahi hai (mar chuka hai) —
      // gate use hata de. OpenRouter ka live khaali hai, is liye us ka
      // catalog model rehta hai (transient khaali jawab prune na kare).
      final catalog = ModelsDevCatalog(fetcher: (_) async => sample);
      await catalog.loadForTest();
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (id) async =>
            (id == 'groq' || id == 'openrouter') ? 'k' : null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: catalog,
        modelFetcher: (info, {apiKey}) async {
          if (info.id == 'groq') {
            return {
              'other-model': {'id': 'other-model', 'name': 'Other'},
            };
          }
          return <String, Object?>{};
        },
      );
      await server.start(port: 0);
      try {
        final client = HttpClient();
        final req = await client.getUrl(
          Uri.parse('http://127.0.0.1:${server.port}/provider'),
        );
        final res = await req.close();
        expect(res.statusCode, 200);
        final body =
            jsonDecode(await res.transform(utf8.decoder).join())
                as Map<String, dynamic>;
        final all = body['all'] as List;
        Map<String, dynamic> providerFrom(String id) =>
            all.firstWhere((p) => p['id'] == id) as Map<String, dynamic>;
        final groqModels =
            providerFrom('groq')['models'] as Map<String, dynamic>;
        expect(groqModels.keys, isNot(contains('llama-3.3-70b-versatile')));
        expect(groqModels.keys, contains('other-model'));
        final orModels =
            providerFrom('openrouter')['models'] as Map<String, dynamic>;
        expect(orModels.keys, contains('openai/gpt-4o:free'));
        client.close();
      } finally {
        await server.stop();
      }
    });

    test('GET /provider sirf connected providers ko models deta hai', () async {
      // Groq ke paas sample catalog me models hain, lekin key sirf
      // OpenRouter ki hai — gate ko groq ke models rokne chahiye.
      final catalog = ModelsDevCatalog(fetcher: (_) async => sample);
      await catalog.loadForTest();
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (id) async => id == 'openrouter' ? 'k' : null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: catalog,
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
      );
      await server.start(port: 0);
      try {
        final client = HttpClient();
        final req = await client.getUrl(
          Uri.parse('http://127.0.0.1:${server.port}/provider'),
        );
        final res = await req.close();
        expect(res.statusCode, 200);
        final body =
            jsonDecode(await res.transform(utf8.decoder).join())
                as Map<String, dynamic>;
        expect((body['connected'] as List), ['openrouter']);
        final all = body['all'] as List;
        Map<String, dynamic> providerFrom(String id) =>
            all.firstWhere((p) => p['id'] == id) as Map<String, dynamic>;
        final orModels =
            providerFrom('openrouter')['models'] as Map<String, dynamic>;
        expect(orModels.keys, contains('openai/gpt-4o:free'));
        expect(providerFrom('groq')['models'] as Map, isEmpty);
        client.close();
      } finally {
        await server.stop();
      }
    });
  });

  group('Session persistence', () {
    Future<Map<String, dynamic>> postJson(
      HttpClient client,
      String url,
      Map<String, Object?> body,
    ) async {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      expect(res.statusCode, 201);
      return jsonDecode(await res.transform(utf8.decoder).join())
          as Map<String, dynamic>;
    }

    Future<dynamic> getJson(HttpClient client, String url) async {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      expect(res.statusCode, 200);
      return jsonDecode(await res.transform(utf8.decoder).join());
    }

    Future<MarkEngineServer> startServer({String? sessionsFile}) async {
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: emptyCatalog(),
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
        sessionsFile: sessionsFile,
      );
      await server.start(port: 0);
      return server;
    }

    test(
      'sessions.json me save hoti hain, restart par wapas aati hain',
      () async {
        final dir = await Directory.systemTemp.createTemp('mark-sessions-');
        try {
          final file = '${dir.path}/mark-engine/sessions.json';
          final server = await startServer(sessionsFile: file);
          late final String sid;
          try {
            final base = 'http://127.0.0.1:${server.port}';
            final client = HttpClient();
            final created = await postJson(client, '$base/session', {});
            sid = created['id'] as String;
            expect(created['title'], 'New session');
            await postJson(client, '$base/session/$sid/prompt_async', {
              'parts': [
                {'type': 'text', 'text': 'Hello world this is a test'},
              ],
            });
            // Run khatam hone do (no-key raasta foran khatam hota hai).
            await Future.delayed(const Duration(milliseconds: 500));
            final msgs =
                await getJson(client, '$base/session/$sid/message') as List;
            expect(msgs.length, 2);
            // File me dono messages aa jayein (persist fire-and-forget hai).
            for (var i = 0; i < 30; i++) {
              try {
                final saved =
                    jsonDecode(await File(file).readAsString())
                        as Map<String, dynamic>;
                final sessions = saved['sessions'] as List;
                if (sessions.isNotEmpty &&
                    (sessions[0]['messages'] as List).length == 2) {
                  break;
                }
              } catch (_) {}
              await Future.delayed(const Duration(milliseconds: 100));
            }
            client.close();
          } finally {
            await server.stop();
          }
          // Restart — nayi server wahi file parhti hai.
          final server2 = await startServer(sessionsFile: file);
          try {
            final base = 'http://127.0.0.1:${server2.port}';
            final client = HttpClient();
            final list = await getJson(client, '$base/session') as List;
            expect(list.length, 1);
            expect(list[0]['id'], sid);
            // Pehle message se title bana.
            expect(list[0]['title'], 'Hello world this is a test');
            final msgs =
                await getJson(client, '$base/session/$sid/message') as List;
            expect(msgs.length, 2);
            expect(msgs[0]['info']['role'], 'user');
            expect(msgs[0]['parts'][0]['text'], 'Hello world this is a test');
            expect(msgs[1]['info']['role'], 'assistant');
            client.close();
          } finally {
            await server2.stop();
          }
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );

    test('kharab sessions.json server ko nahi rokta', () async {
      final dir = await Directory.systemTemp.createTemp('mark-sessions-');
      try {
        final file = '${dir.path}/sessions.json';
        await File(file).writeAsString('{yeh json nahi hai');
        final server = await startServer(sessionsFile: file);
        try {
          final base = 'http://127.0.0.1:${server.port}';
          final client = HttpClient();
          final list = await getJson(client, '$base/session') as List;
          expect(list, isEmpty);
          client.close();
        } finally {
          await server.stop();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('OpenAICompatibleProvider timeouts', () {
    /// Atakne wala fake LLM server — headers bhej kar chup ho jata hai
    /// (free models ka stall jaisa).
    Future<HttpServer> startStallingServer() async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((req) async {
        req.response.headers.contentType = ContentType('text', 'event-stream');
        await req.response.flush();
        // Kabhi jawab nahi — connection khula rehta hai.
        await Future.delayed(const Duration(minutes: 5));
      });
      return server;
    }

    test('stall hone par wajah wala ProviderException aata hai', () async {
      final llm = await startStallingServer();
      try {
        final provider = OpenAICompatibleProvider(
          id: 'stall',
          label: 'Stall',
          baseUrl: 'http://127.0.0.1:${llm.port}/v1',
          apiKey: 'x',
          firstByteTimeout: const Duration(seconds: 2),
          stallTimeout: const Duration(milliseconds: 300),
        );
        await expectLater(
          provider.chatStream(model: 'm', messages: const []).toList(),
          throwsA(
            isA<ProviderException>().having(
              (e) => e.message,
              'message',
              contains('jawab nahi aaya'),
            ),
          ),
        );
      } finally {
        await llm.close(force: true);
      }
    });

    test('cancelActive atakaa hua stream band karta hai', () async {
      final llm = await startStallingServer();
      try {
        final provider = OpenAICompatibleProvider(
          id: 'stall',
          label: 'Stall',
          baseUrl: 'http://127.0.0.1:${llm.port}/v1',
          apiKey: 'x',
          firstByteTimeout: const Duration(seconds: 10),
          stallTimeout: const Duration(seconds: 60),
        );
        final done = Completer<void>();
        final sub = provider
            .chatStream(model: 'm', messages: const [])
            .listen(
              (_) {},
              onError: (_) {
                if (!done.isCompleted) done.complete();
              },
              onDone: () {
                if (!done.isCompleted) done.complete();
              },
            );
        await Future.delayed(const Duration(milliseconds: 200));
        provider.cancelActive();
        await done.future.timeout(const Duration(seconds: 5));
        await sub.cancel();
      } finally {
        await llm.close(force: true);
      }
    });

    test('reasoning_content delta alag se aata hai', () async {
      final llm = await HttpServer.bind('127.0.0.1', 0);
      llm.listen((req) async {
        req.response.headers.contentType = ContentType('text', 'event-stream');
        req.response.write(
          'data: {"choices":[{"delta":{"reasoning_content":"soch raha hun"}}]}\n\n',
        );
        req.response.write(
          'data: {"choices":[{"delta":{"content":"jawab"},"finish_reason":"stop"}]}\n\n',
        );
        req.response.write('data: [DONE]\n\n');
        await req.response.close();
      });
      try {
        final provider = OpenAICompatibleProvider(
          id: 't',
          label: 'T',
          baseUrl: 'http://127.0.0.1:${llm.port}/v1',
          apiKey: 'x',
        );
        final deltas = await provider
            .chatStream(model: 'm', messages: const [])
            .toList();
        expect(
          deltas.where((d) => d.reasoning != null).map((d) => d.reasoning),
          ['soch raha hun'],
        );
        expect(deltas.where((d) => d.text != null).map((d) => d.text), [
          'jawab',
        ]);
      } finally {
        await llm.close(force: true);
      }
    });
  });

  group('Abort aur run timeout', () {
    Future<Map<String, dynamic>> postJson(
      HttpClient client,
      String url,
      Map<String, Object?> body, {
      int expectStatus = 201,
    }) async {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      expect(res.statusCode, expectStatus);
      return jsonDecode(await res.transform(utf8.decoder).join())
          as Map<String, dynamic>;
    }

    Future<dynamic> getJson(HttpClient client, String url) async {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      expect(res.statusCode, 200);
      return jsonDecode(await res.transform(utf8.decoder).join());
    }

    Future<MarkEngineServer> startServer({
      Future<ToolContext> Function(String)? contextFactory,
      Duration? runTimeout,
    }) async {
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        // Key maujood hai — run contextFactory tak pohanchta hai.
        keyProvider: (_) async => 'fake-key',
        contextFactory:
            contextFactory ??
            (_) async => ToolContext(
              workspaceDir: '/tmp',
              runner: NativeCommandRunner(),
            ),
        modelsDevCatalog: emptyCatalog(),
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
        runTimeout: runTimeout ?? const Duration(minutes: 15),
      );
      await server.start(port: 0);
      return server;
    }

    test(
      'abort foran idle karta hai, run khatam hone ka intezar nahi',
      () async {
        // contextFactory kabhi wapas nahi aata — run bootstrap me atka hai.
        final server = await startServer(
          contextFactory: (_) => Completer<ToolContext>().future,
        );
        try {
          final base = 'http://127.0.0.1:${server.port}';
          final client = HttpClient();
          final created = await postJson(client, '$base/session', {});
          final sid = created['id'] as String;
          await postJson(client, '$base/session/$sid/prompt_async', {
            'parts': [
              {'type': 'text', 'text': 'hello'},
            ],
          });
          await Future.delayed(const Duration(milliseconds: 300));
          // Run busy hai (bootstrap me atka).
          var st = await getJson(client, '$base/session/status') as Map;
          expect((st[sid] as Map)['type'], 'busy');
          // Abort — foran idle.
          await postJson(
            client,
            '$base/session/$sid/abort',
            {},
            expectStatus: 200,
          );
          st = await getJson(client, '$base/session/status') as Map;
          expect((st[sid] as Map)['type'], 'idle');
          client.close();
        } finally {
          await server.stop();
        }
      },
    );

    test(
      'runTimeout ke baad bootstrap-atka run error + idle deta hai',
      () async {
        final server = await startServer(
          contextFactory: (_) => Completer<ToolContext>().future,
          runTimeout: const Duration(seconds: 1),
        );
        try {
          final base = 'http://127.0.0.1:${server.port}';
          final client = HttpClient();
          final created = await postJson(client, '$base/session', {});
          final sid = created['id'] as String;
          await postJson(client, '$base/session/$sid/prompt_async', {
            'parts': [
              {'type': 'text', 'text': 'hello'},
            ],
          });
          // 1s timeout + thora waqt — run khatam ho jana chahiye.
          await Future.delayed(const Duration(seconds: 2));
          final st = await getJson(client, '$base/session/status') as Map;
          expect((st[sid] as Map)['type'], 'idle');
          final msgs =
              await getJson(client, '$base/session/$sid/message') as List;
          expect(msgs.length, 2);
          expect(
            msgs[1]['parts'][0]['text'],
            contains('Workspace tayyar nahi hua'),
          );
          client.close();
        } finally {
          await server.stop();
        }
      },
    );
  });

  group('AgentLoop cancel aur reasoning', () {
    ToolContext testCtx() =>
        ToolContext(workspaceDir: '/tmp', runner: NativeCommandRunner());

    test('isCancelled agle step par loop rokta hai', () async {
      var cancelled = false;
      var calls = 0;
      final provider = _ScriptedProvider((call) async* {
        calls = call;
        if (call == 1) {
          // Pehli call ke baad cancel — loop agle step par rukna chahiye.
          cancelled = true;
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 'c1',
              name: 'ghost_tool',
              argumentsJson: '{}',
            ),
          );
        } else {
          yield const ChatDelta(text: 'kabhi nahi aana chahiye');
        }
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
        isCancelled: () => cancelled,
      );
      final result = await loop.run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'cancelled');
      expect(calls, 1);
    });

    test('reasoning delta AgentReasoningEvent banta hai', () async {
      final provider = _ScriptedProvider((_) async* {
        yield const ChatDelta(reasoning: 'pehle socho');
        yield const ChatDelta(text: 'jawab');
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
      );
      final events = <AgentEvent>[];
      final result = await loop.run(
        systemPrompt: 'sys',
        history: const [],
        onEvent: events.add,
      );
      expect(result.text, 'jawab');
      expect(events.whereType<AgentReasoningEvent>().map((e) => e.text), [
        'pehle socho',
      ]);
    });

    test('tool chalte hue cancel ho to loop foran rukta hai', () async {
      var cancelled = false;
      final provider = _ScriptedProvider((_) async* {
        yield const ChatDelta(
          toolCall: ToolCall(id: 'c1', name: 'slow_tool', argumentsJson: '{}'),
        );
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: [_SlowTool()],
        toolContext: testCtx(),
        isCancelled: () => cancelled,
      );
      // 100ms baad cancel — tool 5s leta hai, loop ko us ka intezar
      // nahi karna chahiye.
      Timer(const Duration(milliseconds: 100), () => cancelled = true);
      final sw = Stopwatch()..start();
      final result = await loop.run(systemPrompt: 'sys', history: const []);
      sw.stop();
      expect(result.finishReason, 'cancelled');
      expect(sw.elapsed.inSeconds, lessThan(5));
    });
  });

  group('AgentLoop stall recovery', () {
    ToolContext testCtx() =>
        ToolContext(workspaceDir: '/tmp', runner: NativeCommandRunner());

    test('stall ke baad loop continue karta hai (dobara request)', () async {
      var calls = 0;
      final provider = _ScriptedProvider((call) async* {
        calls = call;
        if (call == 1) {
          yield const ChatDelta(text: 'aadha ');
          throw TimeoutException('stall');
        }
        yield const ChatDelta(text: 'poora jawab');
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
      );
      final result = await loop.run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'done');
      expect(result.text, 'poora jawab');
      expect(calls, 2);
    });

    test('lagatar stall par 5 recoveries ke baad error aata hai', () async {
      var calls = 0;
      final provider = _ScriptedProvider((call) async* {
        calls = call;
        throw TimeoutException('stall');
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
        retryDelayFor: (_, _) => Duration.zero,
      );
      final result = await loop.run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'error');
      // 1 pehli koshish + 5 recoveries.
      expect(calls, 6);
    });

    test(
      'stall recovery rollback bhejta hai, aadha text history me nahi jata',
      () async {
        final seen = <int, List<ChatMessage>>{};
        final provider = _ScriptedProvider((call) async* {
          if (call == 1) {
            yield const ChatDelta(reasoning: 'soch');
            yield const ChatDelta(text: 'aadha ');
            throw TimeoutException('stall');
          }
          yield const ChatDelta(text: 'poora jawab');
        }, onCall: (call, messages, _) => seen[call] = List.of(messages));
        final loop = AgentLoop(
          provider: provider,
          model: 'm',
          tools: const [],
          toolContext: testCtx(),
        );
        final events = <AgentEvent>[];
        final result = await loop.run(
          systemPrompt: 'sys',
          history: const [],
          onEvent: events.add,
        );
        expect(result.finishReason, 'done');
        expect(result.text, 'poora jawab');
        final rollbacks = events.whereType<AgentTextRollbackEvent>().toList();
        expect(rollbacks, hasLength(1));
        expect(rollbacks.first.chars, 'aadha '.length);
        expect(rollbacks.first.reasoningChars, 'soch'.length);
        // Doosri call ki history me aadha text nahi hona chahiye.
        final second = seen[2]!;
        expect(
          second.where((m) => (m.content ?? '').contains('aadha')),
          isEmpty,
        );
        expect(second.last.content, contains('DOBARA'));
      },
    );

    test('5xx error par retry, 404 par foran error', () async {
      var calls5xx = 0;
      final provider5xx = _ScriptedProvider((call) async* {
        calls5xx = call;
        if (call == 1) {
          throw const ProviderException('server down', 503);
        }
        yield const ChatDelta(text: 'wapas aa gaya');
      });
      final loop5xx = AgentLoop(
        provider: provider5xx,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
      );
      final r5xx = await loop5xx.run(systemPrompt: 'sys', history: const []);
      expect(r5xx.finishReason, 'done');
      expect(calls5xx, 2);

      var calls404 = 0;
      final provider404 = _ScriptedProvider((call) async* {
        calls404 = call;
        throw const ProviderException('model gone', 404);
      });
      final loop404 = AgentLoop(
        provider: provider404,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
      );
      final r404 = await loop404.run(systemPrompt: 'sys', history: const []);
      expect(r404.finishReason, 'error');
      expect(calls404, 1);
    });

    test('401 key reject: ek hi call, error text khaali nahi', () async {
      var calls = 0;
      final provider = _ScriptedProvider((call) async* {
        calls = call;
        throw const ProviderAuthException(
          'Key reject hui (openrouter, 401). User not found.',
        );
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
      );
      final r = await loop.run(systemPrompt: 'sys', history: const []);
      expect(r.finishReason, 'error');
      expect(calls, 1);
      expect(r.text, contains('Key reject hui'));
    });
  });

  group('AgentLoop length + maxTokens', () {
    ToolContext testCtx() =>
        ToolContext(workspaceDir: '/tmp', runner: NativeCommandRunner());

    test(
      'finish:length par loop continue karta hai (dohrae baghair)',
      () async {
        final seen = <int, List<ChatMessage>>{};
        final provider = _ScriptedProvider((call) async* {
          if (call == 1) {
            yield const ChatDelta(text: 'pehla hissa ');
            yield const ChatDelta(finishReason: 'length');
          } else {
            yield const ChatDelta(text: 'doosra hissa');
            yield const ChatDelta(finishReason: 'stop');
          }
        }, onCall: (call, messages, _) => seen[call] = List.of(messages));
        final loop = AgentLoop(
          provider: provider,
          model: 'm',
          tools: const [],
          toolContext: testCtx(),
        );
        final events = <AgentEvent>[];
        final result = await loop.run(
          systemPrompt: 'sys',
          history: const [],
          onEvent: events.add,
        );
        expect(result.finishReason, 'done');
        // Dono hisse UI events me aane chahiye.
        final text = events
            .whereType<AgentTextEvent>()
            .map((e) => e.text)
            .join();
        expect(text, 'pehla hissa doosra hissa');
        // Doosri call me continue note hona chahiye.
        expect(seen[2]!.last.content, contains('output token limit'));
      },
    );

    test('maxTokens model limit se fit hota hai', () async {
      int? seenMax;
      final provider = _ScriptedProvider((call) async* {
        yield const ChatDelta(text: 'ok');
      }, onCall: (call, messages, maxTokens) => seenMax = maxTokens);
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
        maxOutputTokens: 4096,
      );
      await loop.run(systemPrompt: 'sys', history: const []);
      expect(seenMax, 4096);
    });

    test('maxTokens bachi hui window se fit hota hai', () async {
      int? seenMax;
      final provider = _ScriptedProvider((call) async* {
        yield const ChatDelta(text: 'ok');
      }, onCall: (call, messages, maxTokens) => seenMax = maxTokens);
      // ~16k tokens ki history, 20k budget — room ~4k, fitted ~3.4k.
      final big = 'x' * 64000;
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
        contextBudgetTokens: 20000,
        maxOutputTokens: 4096,
      );
      await loop.run(systemPrompt: 'sys', history: [ChatMessage.user(big)]);
      expect(seenMax, lessThan(4096));
      expect(seenMax, greaterThanOrEqualTo(1024));
    });

    test('defaultRetryDelay exponential hai, 30s cap', () {
      expect(AgentLoop.defaultRetryDelay(0, null), const Duration(seconds: 2));
      expect(AgentLoop.defaultRetryDelay(1, null), const Duration(seconds: 4));
      expect(AgentLoop.defaultRetryDelay(2, null), const Duration(seconds: 8));
      expect(AgentLoop.defaultRetryDelay(3, null), const Duration(seconds: 16));
      expect(AgentLoop.defaultRetryDelay(4, null), const Duration(seconds: 30));
      expect(AgentLoop.defaultRetryDelay(9, null), const Duration(seconds: 30));
      expect(
        AgentLoop.defaultRetryDelay(0, const Duration(seconds: 60)),
        const Duration(seconds: 30),
      );
    });
  });

  group('AgentLoop compaction', () {
    ToolContext testCtx() =>
        ToolContext(workspaceDir: '/tmp', runner: NativeCommandRunner());

    test('budget bharne par summary + verbatim tail rehta hai', () async {
      final seen = <int, List<ChatMessage>>{};
      final provider = _ScriptedProvider((call) async* {
        yield const ChatDelta(text: 'ok');
      }, onCall: (call, messages, _) => seen[call] = List.of(messages));
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
        contextBudgetTokens: 1000,
        onCompact: (_) async => 'NICHOR-SUMMARY',
      );
      final result = await loop.run(
        systemPrompt: 'sys',
        history: [
          ChatMessage.user('pehla sawal ${'a' * 3000}'),
          ChatMessage.assistant('pehla jawab ${'b' * 3000}'),
          const ChatMessage.user('doosra sawal'),
        ],
      );
      expect(result.finishReason, 'done');
      final first = seen[1]!;
      // Summary user message ke tor par aani chahiye.
      expect(
        first.where((m) => (m.content ?? '').contains('NICHOR-SUMMARY')),
        hasLength(1),
      );
      // Aakhri user message verbatim bacha hona chahiye.
      expect(first.where((m) => m.content == 'doosra sawal'), hasLength(1));
      // Purana lamba hissa kat gaya hona chahiye.
      expect(
        first.where((m) => (m.content ?? '').contains('pehla sawal')),
        isEmpty,
      );
    });

    test('context overflow par compact + retry hota hai', () async {
      var calls = 0;
      final seen = <int, List<ChatMessage>>{};
      final provider = _ScriptedProvider((call) async* {
        calls = call;
        if (call == 1) {
          throw const ProviderException('maximum context length exceeded', 400);
        }
        yield const ChatDelta(text: 'wapas aa gaya');
      }, onCall: (call, messages, _) => seen[call] = List.of(messages));
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
        onCompact: (_) async => 'NICHOR-SUMMARY',
      );
      final result = await loop.run(
        systemPrompt: 'sys',
        history: [ChatMessage.user('lambi baat ${'x' * 1000}')],
      );
      expect(result.finishReason, 'done');
      expect(calls, 2);
      expect(
        seen[2]!.where((m) => (m.content ?? '').contains('NICHOR-SUMMARY')),
        hasLength(1),
      );
    });
  });

  group('AgentLoop max steps summary', () {
    ToolContext testCtx() =>
        ToolContext(workspaceDir: '/tmp', runner: NativeCommandRunner());

    test('max steps par auto-continue hota hai, agent rukta nahi', () async {
      final provider = _ScriptedProvider((call) async* {
        if (call == 1) {
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 'c1',
              name: 'echo_tool',
              argumentsJson: '{}',
            ),
          );
        } else {
          yield const ChatDelta(text: 'SUMMARY TEXT');
        }
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: [_EchoTool()],
        toolContext: testCtx(),
        maxSteps: 1,
      );
      final events = <AgentEvent>[];
      final result = await loop.run(
        systemPrompt: 'sys',
        history: const [],
        onEvent: events.add,
      );
      // Auto-continue: doosre chunk me model ne jawab diya, done.
      expect(result.finishReason, 'done');
      expect(result.text, 'SUMMARY TEXT');
      expect(
        events.whereType<AgentTextEvent>().map((e) => e.text).join(),
        contains('SUMMARY TEXT'),
      );
    });
  });

  group('AgentLoop tool output file', () {
    test(
      'bara tool output file me save hota hai, path model ko milta hai',
      () async {
        final dir = await Directory.systemTemp.createTemp('mark-out-');
        try {
          final seen = <int, List<ChatMessage>>{};
          final provider = _ScriptedProvider((call) async* {
            if (call == 1) {
              yield const ChatDelta(
                toolCall: ToolCall(
                  id: 'c1',
                  name: 'big_tool',
                  argumentsJson: '{}',
                ),
              );
            } else {
              yield const ChatDelta(text: 'done');
            }
          }, onCall: (call, messages, _) => seen[call] = List.of(messages));
          final loop = AgentLoop(
            provider: provider,
            model: 'm',
            tools: [_BigOutputTool()],
            toolContext: ToolContext(
              workspaceDir: dir.path,
              runner: NativeCommandRunner(),
            ),
          );
          final result = await loop.run(systemPrompt: 'sys', history: const []);
          expect(result.finishReason, 'done');
          final toolMsgs = seen[2]!.where((m) => m.role == 'tool').toList();
          expect(toolMsgs, hasLength(1));
          expect(toolMsgs.first.content, contains('.mark/tool-output'));
          final outDir = Directory('${dir.path}/.mark/tool-output');
          expect(await outDir.exists(), isTrue);
          expect(await outDir.list().toList(), hasLength(1));
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  });

  group('Naye tools (glob/todo/edit/search)', () {
    late Directory dir;
    late ToolContext ctx;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mark-tools-');
      ctx = ToolContext(workspaceDir: dir.path, runner: NativeCommandRunner());
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('glob pattern se files dhoondhta hai', () async {
      await Directory('${dir.path}/a').create();
      await File('${dir.path}/a/b.dart').writeAsString('b');
      await File('${dir.path}/a/c.txt').writeAsString('c');
      await File('${dir.path}/d.dart').writeAsString('d');
      final res = await GlobTool().execute(const {'pattern': '**/*.dart'}, ctx);
      expect(res.ok, isTrue);
      expect(res.output, contains('a/b.dart'));
      expect(res.output, contains('d.dart'));
      expect(res.output, isNot(contains('c.txt')));
      final res2 = await GlobTool().execute(const {'pattern': 'a/*.dart'}, ctx);
      expect(res2.output, contains('a/b.dart'));
      expect(res2.output, isNot(contains('d.dart')));
    });

    test('todo poori list replace karta hai', () async {
      final tool = TodoTool();
      final r1 = await tool.execute({
        'items': ['[ ] pehla', '[ ] doosra'],
      }, ctx);
      expect(r1.output, contains('pehla'));
      final r2 = await tool.execute({
        'items': ['[x] pehla'],
      }, ctx);
      expect(r2.output, contains('[x] pehla'));
      expect(r2.output, isNot(contains('doosra')));
    });

    test('edit multiple match par fail karta hai', () async {
      await File('${dir.path}/f.txt').writeAsString('same\nsame\n');
      final res = await EditFileTool().execute(const {
        'path': 'f.txt',
        'old_text': 'same',
        'new_text': 'alag',
      }, ctx);
      expect(res.ok, isFalse);
      expect(res.asMessage, contains('unique nahi'));
      expect(await File('${dir.path}/f.txt').readAsString(), 'same\nsame\n');
    });

    test('edit fuzzy match karta hai (whitespace farq)', () async {
      await File('${dir.path}/f.txt').writeAsString('hello   \nworld\n');
      final res = await EditFileTool().execute(const {
        'path': 'f.txt',
        'old_text': 'hello\nworld',
        'new_text': 'salam\nduniya',
      }, ctx);
      expect(res.ok, isTrue);
      expect(await File('${dir.path}/f.txt').readAsString(), 'salam\nduniya\n');
    });

    test('search regex se dhoondhta hai', () async {
      await File('${dir.path}/f.txt').writeAsString('foo123\nbar\nfoo999\n');
      final res = await SearchTextTool().execute(const {
        'query': r'foo\d+',
        'regex': true,
      }, ctx);
      expect(res.output, contains('foo123'));
      expect(res.output, contains('foo999'));
      expect(res.output, isNot(contains('bar')));
    });
  });

  group('ask_user + khaali jawab', () {
    ToolContext testCtx() =>
        ToolContext(workspaceDir: '/tmp', runner: NativeCommandRunner());

    test('ask_user options normalize karke JSON output deta hai', () async {
      final tool = AskUserTool();
      final res = await tool.execute({
        'question': 'Theme kaisa ho?',
        'options': [
          'dark',
          {'label': 'light', 'description': 'Roshan'},
        ],
      }, testCtx());
      expect(res.ok, isTrue);
      final j = jsonDecode(res.output) as Map<String, Object?>;
      expect(j['question'], 'Theme kaisa ho?');
      final opts = j['options'] as List;
      expect(opts, hasLength(2));
      expect((opts[0] as Map)['label'], 'dark');
      expect((opts[1] as Map)['description'], 'Roshan');
    });

    test('ask_user khaali sawal par fail hota hai', () async {
      final res = await AskUserTool().execute({'question': '   '}, testCtx());
      expect(res.ok, isFalse);
    });

    test(
      'ask_user ke baad loop waiting_user par turn khatam karta hai',
      () async {
        var calls = 0;
        final provider = _ScriptedProvider((call) async* {
          calls = call;
          // Pehli call me ask_user, doosri kabhi nahi aani chahiye.
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 'c1',
              name: 'ask_user',
              argumentsJson:
                  '{"question":"Platform?","options":[{"label":"web"}]}',
            ),
          );
        });
        final loop = AgentLoop(
          provider: provider,
          model: 'm',
          tools: [AskUserTool()],
          toolContext: testCtx(),
        );
        final result = await loop.run(systemPrompt: 'sys', history: const []);
        expect(result.finishReason, 'waiting_user');
        expect(calls, 1);
      },
    );

    test('khaali jawab par loop ek dafa dobara poochhta hai', () async {
      var calls = 0;
      final provider = _ScriptedProvider((call) async* {
        calls = call;
        if (call == 1) {
          yield const ChatDelta(text: '');
        } else {
          yield const ChatDelta(text: 'asal jawab');
        }
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
      );
      final result = await loop.run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'done');
      expect(result.text, 'asal jawab');
      expect(calls, 2);
    });

    test('do khaali jawab ke baad turn khatam ho jata hai', () async {
      var calls = 0;
      final provider = _ScriptedProvider((call) async* {
        calls = call;
        yield const ChatDelta(text: '');
      });
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: const [],
        toolContext: testCtx(),
      );
      final result = await loop.run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'done');
      expect(calls, 2);
    });
  });

  group('preview + continuation', () {
    test('start_server index.html serve karta hai, dobara wahi URL', () async {
      final dir = await Directory.systemTemp.createTemp('mark-preview-');
      try {
        await File('${dir.path}/index.html').writeAsString('<h1>hi</h1>');
        final ctx = ToolContext(
          workspaceDir: dir.path,
          runner: NativeCommandRunner(),
        );
        final res = await StartServerTool().execute({}, ctx);
        expect(res.ok, isTrue);
        final j = jsonDecode(res.output) as Map<String, Object?>;
        expect(j['responding'], isTrue);
        final url = j['url'] as String;
        expect(url, startsWith('http://127.0.0.1:'));
        // Dobara call — wahi server, wahi URL.
        final res2 = await StartServerTool().execute({}, ctx);
        expect((jsonDecode(res2.output) as Map)['url'], url);
        // Asal HTTP GET — index.html milti hai, missing 404, traversal 403.
        final client = HttpClient();
        try {
          final r1 = await client.getUrl(Uri.parse(url));
          final resp1 = await r1.close();
          expect(resp1.statusCode, 200);
          expect(await resp1.transform(utf8.decoder).join(), '<h1>hi</h1>');
          final r2 = await client.getUrl(Uri.parse('${url}nahi-hai.html'));
          expect((await r2.close()).statusCode, 404);
        } finally {
          client.close();
        }
        // Traversal: HttpServer .. normalize kar deta hai — bahar ki
        // file kabhi serve nahi hoti (404, safe).
        final port = Uri.parse(url).port;
        final sock = await Socket.connect('127.0.0.1', port);
        sock.write(
          'GET /%2e%2e/%2e%2e/etc/passwd HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
        );
        await sock.flush();
        final raw = await sock.map(utf8.decode).join();
        await sock.close();
        expect(raw, contains('404'));
        expect(raw, isNot(contains('root:')));
      } finally {
        await PreviewServer.stopAll();
        await dir.delete(recursive: true);
      }
    });

    test('preview resolve: bahar ka path null, andar ka resolve', () {
      expect(PreviewServer.resolve('/a/b', '/index.html'), '/a/b/index.html');
      expect(
        PreviewServer.resolve('/a/b', '/sub/../index.html'),
        '/a/b/index.html',
      );
      expect(PreviewServer.resolve('/a/b', '/../etc/passwd'), isNull);
      expect(PreviewServer.resolve('/a/b', '/../../etc/passwd'), isNull);
      expect(PreviewServer.resolve('/a/b', '/'), '/a/b/index.html');
    });

    test('start_server index.html ke baghair fail hota hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-preview-');
      try {
        final ctx = ToolContext(
          workspaceDir: dir.path,
          runner: NativeCommandRunner(),
        );
        final res = await StartServerTool().execute({}, ctx);
        expect(res.ok, isFalse);
        expect(res.error, contains('index.html'));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('connect_provider pehle se connected ho to foran wapas', () async {
      final ctx = ToolContext(
        workspaceDir: '/tmp',
        runner: NativeCommandRunner(),
        isProviderConnected: (_) async => true,
      );
      final res = await ConnectProviderTool().execute({
        'provider': 'groq',
        'reason': 'test',
      }, ctx);
      expect(res.ok, isTrue);
      expect(res.output, contains('pehle se connected'));
    });

    test('connect_provider bridge file ka connected jawab leta hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-bridge-');
      try {
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: dir.path,
          isProviderConnected: (_) async => false,
        );
        // User 100ms baad card par Connect dabata hai.
        unawaited(
          Future.delayed(const Duration(milliseconds: 100), () async {
            await File('${dir.path}/connect_provider-groq.json').writeAsString(
              jsonEncode({
                'status': 'connected',
                'ts': DateTime.now().millisecondsSinceEpoch,
              }),
            );
          }),
        );
        final res = await ConnectProviderTool().execute({
          'provider': 'groq',
        }, ctx);
        expect(res.ok, isTrue);
        expect(res.output, contains('connect ho gaya'));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('connect_provider cancelled jawab par fail hota hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-bridge-');
      try {
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: dir.path,
          isProviderConnected: (_) async => false,
        );
        unawaited(
          Future.delayed(const Duration(milliseconds: 100), () async {
            await File('${dir.path}/connect_provider-groq.json').writeAsString(
              jsonEncode({
                'status': 'cancelled',
                'ts': DateTime.now().millisecondsSinceEpoch,
              }),
            );
          }),
        );
        final res = await ConnectProviderTool().execute({
          'provider': 'groq',
        }, ctx);
        expect(res.ok, isFalse);
        expect(res.error, contains('cancel'));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('connect_provider purana jawab ignore karta hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-bridge-');
      try {
        // Purana (1 ghanta pehle ka) connected jawab — ignore hona
        // chahiye. Tool 10 min wait karega, is liye is test me sirf
        // ye check karte hain ke foran wapas NAHI aata.
        await File('${dir.path}/connect_provider-groq.json').writeAsString(
          jsonEncode({
            'status': 'connected',
            'ts': DateTime.now()
                .subtract(const Duration(hours: 1))
                .millisecondsSinceEpoch,
          }),
        );
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: dir.path,
          isProviderConnected: (_) async => false,
        );
        // 2.5 second me koi jawab nahi aana chahiye (poll 1s ka hai,
        // purana jawab ignore hota hai).
        final done = Completer<bool>();
        unawaited(
          ConnectProviderTool()
              .execute({'provider': 'groq'}, ctx)
              .then((_) => done.complete(true)),
        );
        await Future.delayed(const Duration(milliseconds: 2500));
        expect(done.isCompleted, isFalse);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('connect_provider bridgeDir ke baghair graceful fail', () async {
      final ctx = ToolContext(
        workspaceDir: '/tmp',
        runner: NativeCommandRunner(),
        isProviderConnected: (_) async => false,
      );
      final res = await ConnectProviderTool().execute({
        'provider': 'groq',
      }, ctx);
      expect(res.ok, isFalse);
      expect(res.error, contains('Settings'));
    });

    test(
      'tool timeoutOverride loop ke default ko override karta hai',
      () async {
        final provider = _ScriptedProvider((call) async* {
          if (call == 1) {
            yield const ChatDelta(
              toolCall: ToolCall(
                id: 'c1',
                name: 'slow_timeout_tool',
                argumentsJson: '{}',
              ),
            );
          } else {
            yield const ChatDelta(text: 'baad me');
          }
        });
        final loop = AgentLoop(
          provider: provider,
          model: 'm',
          tools: [_SlowTimeoutTool()],
          toolContext: ToolContext(
            workspaceDir: '/tmp',
            runner: NativeCommandRunner(),
          ),
        );
        final sw = Stopwatch()..start();
        final result = await loop.run(systemPrompt: 'sys', history: const []);
        sw.stop();
        // 5s ka tool 1s ke override par timeout hota hai (120s nahi).
        expect(sw.elapsed.inSeconds, lessThan(5));
        expect(result.finishReason, 'done');
        expect(result.text, 'baad me');
      },
    );

    test('bridgeSlug app ke slug rule jaisa hai', () {
      expect(bridgeSlug('Morning News Summary'), 'morning-news-summary');
      expect(bridgeSlug('  STRIPE_SECRET_KEY  '), 'stripe-secret-key');
      expect(bridgeSlug('!!!'), 'task');
      expect(bridgeSlug('a' * 100).length, 60);
    });

    test('readBridgeAnswer sirf taaza jawab deta hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-bridge-');
      try {
        final now = DateTime.now().millisecondsSinceEpoch;
        await File(
          '${dir.path}/ask_user-test.json',
        ).writeAsString(jsonEncode({'status': 'done', 'ts': now}));
        expect(
          await readBridgeAnswer(dir.path, 'ask_user', 'test', now),
          isNotNull,
        );
        expect(
          await readBridgeAnswer(dir.path, 'ask_user', 'test', now + 3600000),
          isNull,
        );
        expect(
          await readBridgeAnswer(dir.path, 'ask_user', 'missing', now),
          isNull,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('send_file maujood file par ok, missing par fail', () async {
      final dir = await Directory.systemTemp.createTemp('mark-send-');
      try {
        await File('${dir.path}/a.txt').writeAsString('x');
        final ctx = ToolContext(
          workspaceDir: dir.path,
          runner: NativeCommandRunner(),
        );
        final ok = await SendFileTool().execute({
          'paths': ['a.txt'],
        }, ctx);
        expect(ok.ok, isTrue);
        final fail = await SendFileTool().execute({
          'paths': ['nahi-hai.txt'],
        }, ctx);
        expect(fail.ok, isFalse);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('show_card aur ui_card validation', () async {
      final ctx = ToolContext(
        workspaceDir: '/tmp',
        runner: NativeCommandRunner(),
      );
      expect(
        (await ShowCardTool().execute({'url': 'https://example.com'}, ctx)).ok,
        isTrue,
      );
      expect(
        (await ShowCardTool().execute({'url': 'not-a-url'}, ctx)).ok,
        isFalse,
      );
      expect(
        (await UiCardTool().execute({'action': 'open_preview'}, ctx)).ok,
        isFalse,
      );
      expect(
        (await UiCardTool().execute({
          'action': 'open_preview',
          'url': 'http://127.0.0.1:8080',
        }, ctx)).ok,
        isTrue,
      );
      expect(
        (await UiCardTool().execute({'action': 'kuch-bhi'}, ctx)).ok,
        isFalse,
      );
    });

    test('set_watchdog likhta, merge karta aur reset karta hai', () async {
      final root = await Directory.systemTemp.createTemp('mark-mui-');
      try {
        final bridge = Directory('${root.path}/.mui/bridge')
          ..createSync(recursive: true);
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: bridge.path,
        );
        final res = await SetWatchdogTool().execute({
          'model_seconds': 300,
        }, ctx);
        expect(res.ok, isTrue);
        final j = jsonDecode(res.output) as Map;
        expect((j['limits'] as Map)['model_seconds'], 300);
        expect((j['limits'] as Map)['command_seconds'], 100);
        final reset = await SetWatchdogTool().execute({'reset': true}, ctx);
        expect(reset.ok, isTrue);
        expect(await File('${root.path}/.mui/watchdog.json').exists(), isFalse);
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('verify_prompt bridge done par ok JSON deta hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-bridge-');
      try {
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: dir.path,
        );
        unawaited(
          Future.delayed(const Duration(milliseconds: 100), () async {
            await File(
              '${dir.path}/verify_prompt-google-number.json',
            ).writeAsString(
              jsonEncode({
                'status': 'done',
                'ts': DateTime.now().millisecondsSinceEpoch,
              }),
            );
          }),
        );
        final res = await VerifyPromptTool().execute({
          'kind': 'number',
          'number': '85',
          'service': 'Google',
        }, ctx);
        expect(res.ok, isTrue);
        expect((jsonDecode(res.output) as Map)['status'], 'done');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('schedule_task validation + bridge created', () async {
      final dir = await Directory.systemTemp.createTemp('mark-bridge-');
      try {
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: dir.path,
        );
        expect(
          (await ScheduleTaskTool().execute({
            'name': 'Test',
            'prompt': 'kuch karo',
            'at': 'kal',
          }, ctx)).ok,
          isFalse,
        );
        expect(
          (await ScheduleTaskTool().execute({
            'name': 'Test',
            'prompt': 'kuch karo',
            'repeat': 'daily',
            'in_minutes': 5,
          }, ctx)).ok,
          isFalse,
        );
        expect(
          (await ScheduleTaskTool().execute({
            'name': 'Test',
            'prompt': 'kuch karo',
            'repeat': 'weekly',
            'at': '09:00',
          }, ctx)).ok,
          isFalse,
        );
        unawaited(
          Future.delayed(const Duration(milliseconds: 100), () async {
            await File('${dir.path}/schedule_task-test.json').writeAsString(
              jsonEncode({
                'status': 'created',
                'id': 's1',
                'ts': DateTime.now().millisecondsSinceEpoch,
              }),
            );
          }),
        );
        final res = await ScheduleTaskTool().execute({
          'name': 'Test',
          'prompt': 'kuch karo',
          'at': '09:00',
        }, ctx);
        expect(res.ok, isTrue);
        expect((jsonDecode(res.output) as Map)['created'], isTrue);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('request_secret login ko dono fields mangta hai', () async {
      final root = await Directory.systemTemp.createTemp('mark-mui-');
      try {
        final bridge = Directory('${root.path}/.mui/bridge')
          ..createSync(recursive: true);
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: bridge.path,
        );
        final fail = await RequestSecretTool().execute({
          'name': 'GOOGLE_PASSWORD',
        }, ctx);
        expect(fail.ok, isFalse);
        expect(fail.error, contains('dono values'));
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('request_secret pehle se saved secret par foran ok', () async {
      final root = await Directory.systemTemp.createTemp('mark-mui-');
      try {
        final bridge = Directory('${root.path}/.mui/bridge')
          ..createSync(recursive: true);
        final mark = Directory('${root.path}/.mark')..createSync();
        await File(
          '${mark.path}/secrets.env',
        ).writeAsString('export TEST_KEY=xyz\n');
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: bridge.path,
        );
        final res = await RequestSecretTool().execute({
          'name': 'TEST_KEY',
        }, ctx);
        expect(res.ok, isTrue);
        expect((jsonDecode(res.output) as Map)['saved'], isTrue);
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('browser tool stub bridge se baat karta hai', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final old = BrowserTool.baseUrl;
      BrowserTool.baseUrl = 'http://${server.address.host}:${server.port}';
      try {
        server.listen((req) async {
          final body = await utf8.decoder.bind(req).join();
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({'echo': req.uri.path, 'got': jsonDecode(body)}),
          );
          await req.response.close();
        });
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          sessionId: 's-1',
        );
        final res = await BrowserTool().execute({'action': 'read'}, ctx);
        expect(res.ok, isTrue);
        final j = jsonDecode(res.output) as Map;
        expect(j['echo'], '/read');
        expect((j['got'] as Map)['_session'], 's-1');
        expect(
          (await BrowserTool().execute({'action': 'fly'}, ctx)).ok,
          isFalse,
        );
      } finally {
        BrowserTool.baseUrl = old;
        await server.close();
      }
    });

    test('wikipedia tool stub se search karta hai', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final old = WikipediaTool.baseUrl;
      WikipediaTool.baseUrl = 'http://${server.address.host}:${server.port}';
      try {
        server.listen((req) async {
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({
              'query': {
                'search': [
                  {'title': 'Lahore', 'snippet': 'City in <b>Pakistan</b>'},
                ],
              },
            }),
          );
          await req.response.close();
        });
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
        );
        final res = await WikipediaTool().execute({
          'action': 'search',
          'query': 'Lahore',
        }, ctx);
        expect(res.ok, isTrue);
        expect(res.output, contains('Lahore'));
        expect(res.output, isNot(contains('<b>')));
      } finally {
        WikipediaTool.baseUrl = old;
        await server.close();
      }
    });

    test('CustomProviders load/upsert/remove round-trip', () async {
      final dir = await Directory.systemTemp.createTemp('mark-custom-');
      try {
        final file = '${dir.path}/custom_providers.json';
        await CustomProviders.upsert(file, {
          'id': 'modal-qwen',
          'label': 'Modal Qwen',
          'baseUrl': 'https://example.com/v1',
          'keyEnv': 'MODAL_QWEN_API_KEY',
          'models': ['qwen2.5-7b'],
        });
        expect(CustomProviders.byId('modal-qwen')?.label, 'Modal Qwen');
        expect(CustomProviders.modelsFor('modal-qwen'), ['qwen2.5-7b']);
        expect(CustomProviders.keyEnvFor('modal-qwen'), 'MODAL_QWEN_API_KEY');
        // Dobara load (dispose jaisa) — file se wapas aata hai.
        CustomProviders.clearForTest();
        await CustomProviders.load(file);
        expect(CustomProviders.byId('modal-qwen'), isNotNull);
        expect(await CustomProviders.remove(file, 'modal-qwen'), isTrue);
        expect(CustomProviders.byId('modal-qwen'), isNull);
        expect(await CustomProviders.remove(file, 'modal-qwen'), isFalse);
      } finally {
        CustomProviders.clearForTest();
        await dir.delete(recursive: true);
      }
    });

    test('ProviderRegistry.build custom provider ko chalata hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-custom-');
      try {
        final file = '${dir.path}/custom_providers.json';
        await CustomProviders.upsert(file, {
          'id': 'modal-qwen',
          'label': 'Modal Qwen',
          'baseUrl': 'https://example.com/v1',
          'keyEnv': 'MODAL_QWEN_API_KEY',
          'models': ['qwen2.5-7b'],
        });
        final p = ProviderRegistry.build(
          providerId: 'modal-qwen',
          apiKey: 'test-key',
        );
        expect(p, isA<OpenAICompatibleProvider>());
        expect(
          () => ProviderRegistry.build(providerId: 'nahi-hai', apiKey: 'x'),
          throwsA(isA<ProviderException>()),
        );
      } finally {
        CustomProviders.clearForTest();
        await dir.delete(recursive: true);
      }
    });

    test(
      'add_provider key save karta hai, file likhta hai, flag chhoota hai',
      () async {
        final root = await Directory.systemTemp.createTemp('mark-mui-');
        try {
          final bridge = Directory('${root.path}/.mui/bridge')
            ..createSync(recursive: true);
          final saved = <String, String>{};
          final ctx = ToolContext(
            workspaceDir: '/tmp',
            runner: NativeCommandRunner(),
            bridgeDir: bridge.path,
            saveSecret: (name, value) async {
              saved[name] = value;
            },
          );
          final res = await AddProviderTool().execute({
            'id': 'modal-qwen',
            'name': 'Modal Qwen',
            'baseUrl': 'https://example.com/v1',
            'api_key': 'sk-secret-123',
            'models': ['qwen2.5-7b'],
          }, ctx);
          expect(res.ok, isTrue);
          // Key kabhi output me nahi aati.
          expect(res.output, isNot(contains('sk-secret-123')));
          expect(saved['MODAL_QWEN_API_KEY'], 'sk-secret-123');
          expect(CustomProviders.byId('modal-qwen'), isNotNull);
          expect(
            await File('${root.path}/.mui/reload-engine').exists(),
            isTrue,
          );
          // Remove.
          final rm = await AddProviderTool().execute({
            'id': 'modal-qwen',
            'remove': true,
          }, ctx);
          expect(rm.ok, isTrue);
          expect(CustomProviders.byId('modal-qwen'), isNull);
        } finally {
          CustomProviders.clearForTest();
          await root.delete(recursive: true);
        }
      },
    );

    test(
      'add_provider {secret:NAME} wali key dobara save nahi karta',
      () async {
        final root = await Directory.systemTemp.createTemp('mark-mui-');
        try {
          final bridge = Directory('${root.path}/.mui/bridge')
            ..createSync(recursive: true);
          var saves = 0;
          final ctx = ToolContext(
            workspaceDir: '/tmp',
            runner: NativeCommandRunner(),
            bridgeDir: bridge.path,
            saveSecret: (_, _) async {
              saves++;
            },
          );
          final res = await AddProviderTool().execute({
            'id': 'modal-qwen',
            'baseUrl': 'https://example.com/v1',
            'api_key': '{secret:MY_MODAL_KEY}',
          }, ctx);
          expect(res.ok, isTrue);
          expect(saves, 0);
          expect(CustomProviders.keyEnvFor('modal-qwen'), 'MY_MODAL_KEY');
        } finally {
          CustomProviders.clearForTest();
          await root.delete(recursive: true);
        }
      },
    );

    test('restart_engine reload flag lagata hai', () async {
      final root = await Directory.systemTemp.createTemp('mark-mui-');
      try {
        final bridge = Directory('${root.path}/.mui/bridge')
          ..createSync(recursive: true);
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: bridge.path,
        );
        final res = await RestartEngineTool().execute({}, ctx);
        expect(res.ok, isTrue);
        expect(await File('${root.path}/.mui/reload-engine').exists(), isTrue);
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('TaskTool subagentRunner se result leta hai', () async {
      final ctx = ToolContext(
        workspaceDir: '/tmp',
        runner: NativeCommandRunner(),
        subagentRunner: ({required description, required prompt}) async =>
            'result for $description',
      );
      final res = await TaskTool().execute({
        'description': 'Search X',
        'prompt': 'X dhoondho',
      }, ctx);
      expect(res.ok, isTrue);
      expect(res.output, contains('Search X'));
      final noRunner = ToolContext(
        workspaceDir: '/tmp',
        runner: NativeCommandRunner(),
      );
      expect(
        (await TaskTool().execute({
          'description': 'X',
          'prompt': 'Y',
        }, noRunner)).ok,
        isFalse,
      );
    });

    test('subagentTools interactive aur self-mutating tools nahi deta', () {
      final names = subagentTools().map((t) => t.definition.name).toSet();
      expect(names.contains('task'), isFalse);
      expect(names.contains('ask_user'), isFalse);
      expect(names.contains('request_secret'), isFalse);
      expect(names.contains('add_provider'), isFalse);
      expect(names.contains('restart_engine'), isFalse);
      expect(names.contains('read_file'), isTrue);
      expect(names.contains('run_command'), isTrue);
      expect(names.contains('wikipedia'), isTrue);
    });

    test('do task calls ek step me parallel chalte hain', () async {
      final provider = _ScriptedProvider((call) async* {
        if (call == 1) {
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 'c1',
              name: 'task',
              argumentsJson: '{"description": "A", "prompt": "pehla kaam"}',
            ),
          );
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 'c2',
              name: 'task',
              argumentsJson: '{"description": "B", "prompt": "doosra kaam"}',
            ),
          );
        } else {
          yield const ChatDelta(text: 'done');
        }
      });
      final resultEvents = <AgentToolResultEvent>[];
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: defaultTools(),
        toolContext: ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
        ),
        // Har subagent ko 300ms lagta hai — parallel hon to kul ~300ms,
        // sequential hon to 600ms+.
        providerFactory: () => _ScriptedProvider((_) async* {
          await Future.delayed(const Duration(milliseconds: 300));
          yield const ChatDelta(text: 'sub done');
        }),
      );
      final sw = Stopwatch()..start();
      final result = await loop.run(
        systemPrompt: 'sys',
        history: const [],
        onEvent: (e) {
          if (e is AgentToolResultEvent) resultEvents.add(e);
        },
      );
      sw.stop();
      expect(result.finishReason, 'done');
      expect(result.text, 'done');
      expect(resultEvents.length, 2);
      // Dono results ki alag call ids (server in se parts map karta hai).
      expect(resultEvents[0].callId, 'c1');
      expect(resultEvents[1].callId, 'c2');
      expect(sw.elapsedMilliseconds, lessThan(550));
    });

    test('wake_alarms req file likhta hai aur response parhta hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-bridge-');
      try {
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: dir.path,
          sessionId: 's-1',
        );
        // App 100ms baad response likhti hai.
        unawaited(
          Future.delayed(const Duration(milliseconds: 100), () async {
            final reqs = await dir
                .list()
                .where((f) => f.path.contains('wake_alarms-req-'))
                .toList();
            expect(reqs, hasLength(1));
            final req =
                jsonDecode(await File(reqs.first.path).readAsString()) as Map;
            expect(req['session'], 's-1');
            expect(req['action'], 'set');
            final key = req['key'] as String;
            await File(
              '${dir.path}/wake_alarms-$key.json',
            ).writeAsString('{"ok": true, "alarms": 5}');
          }),
        );
        final res = await WakeAlarmsTool().execute({
          'action': 'set',
          'estimate_minutes': 60,
          'task': 'Video finish karo',
        }, ctx);
        expect(res.ok, isTrue);
        expect(res.output, contains('"alarms": 5'));
        // Validation: set ko estimate + task chahiye.
        expect(
          (await WakeAlarmsTool().execute({'action': 'set'}, ctx)).ok,
          isFalse,
        );
        // Session ke baghair nahi.
        final noSession = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          bridgeDir: dir.path,
        );
        expect(
          (await WakeAlarmsTool().execute({
            'action': 'set',
            'estimate_minutes': 60,
            'task': 'x',
          }, noSession)).ok,
          isFalse,
        );
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('continuation: continue/live link build history ke saath', () {
      final history = [
        const ChatMessage(
          role: 'user',
          content: 'Mujhe expense tracker bana kar do',
        ),
        const ChatMessage(role: 'assistant', content: 'Theek hai'),
      ];
      expect(
        MarkEngineServer.isAppBuildContinuation(history, 'continue'),
        isTrue,
      );
      expect(
        MarkEngineServer.isAppBuildContinuation(history, 'Mujhe live link do'),
        isTrue,
      );
      expect(
        MarkEngineServer.isAppBuildContinuation(
          history,
          'ye code kya karta hai?',
        ),
        isFalse,
      );
      expect(
        MarkEngineServer.isAppBuildContinuation(const [], 'continue'),
        isFalse,
      );
      expect(
        MarkEngineServer.originalBuildRequest(history),
        'Mujhe expense tracker bana kar do',
      );
      expect(MarkEngineServer.originalBuildRequest(const []), isNull);
    });
  });

  group('modes + skills + MCP + media', () {
    test('ModeConfig: chat/plan/search read-only, website react-web', () {
      final chat = ModeConfig.forAgent('chat');
      expect(chat.allowedTools, {'ask_user'});
      expect(chat.allowsBuilding, isFalse);
      final plan = ModeConfig.forAgent('plan');
      expect(plan.allowedTools, isNot(contains('write_file')));
      expect(plan.allowedTools, isNot(contains('run_command')));
      expect(plan.allowedTools, contains('read_file'));
      expect(plan.allowsBuilding, isFalse);
      final search = ModeConfig.forAgent('search');
      expect(search.allowedTools, {'browser', 'wikipedia', 'ask_user', 'todo'});
      final website = ModeConfig.forAgent('website');
      expect(website.appBuilderPlatform, 'react-web');
      expect(website.allowsBuilding, isTrue);
      final auto = ModeConfig.forAgent(null);
      expect(auto.allowedTools, isNull);
      expect(auto.allowsBuilding, isTrue);
      // Filter: plan mode me sirf allowed tools bachte hain.
      final names = plan
          .filter<Tool>(defaultTools(), (t) => t.definition.name)
          .map((t) => t.definition.name)
          .toSet();
      expect(names, isNot(contains('write_file')));
      expect(names, contains('read_file'));
      expect(names, contains('use_skill'));
    });

    test('Skill loader: list + read frontmatter se', () async {
      final dir = await Directory.systemTemp.createTemp('mark-skills-');
      try {
        for (final s in ['youtube', 'tool-maker']) {
          final d = Directory('${dir.path}/$s');
          await d.create(recursive: true);
          await File('${d.path}/SKILL.md').writeAsString(
            '---\nname: $s\ndescription: $s ki hidayat\n---\n# $s\n\nbody\n',
          );
        }
        final skills = await loadSkills(dir.path);
        expect(skills.map((s) => s.name), ['tool-maker', 'youtube']);
        expect(skills.first.description, 'tool-maker ki hidayat');
        expect(await readSkill(dir.path, 'youtube'), contains('# youtube'));
        expect(await readSkill(dir.path, 'nahi-hai'), isNull);
        expect(
          skillsPromptSection(skills),
          contains('`youtube`: youtube ki hidayat'),
        );
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('use_skill tool: bridge se skill parhta hai', () async {
      final root = await Directory.systemTemp.createTemp('mark-skill-tool-');
      try {
        final bridge = Directory('${root.path}/.mui/bridge');
        await bridge.create(recursive: true);
        final skillDir = Directory(
          '${root.path}/.config/opencode/skills/youtube',
        );
        await skillDir.create(recursive: true);
        await File('${skillDir.path}/SKILL.md').writeAsString(
          '---\nname: youtube\ndescription: Video workflow\n---\n# YouTube\n\nstep 1\n',
        );
        final ctx = ToolContext(
          workspaceDir: root.path,
          runner: NativeCommandRunner(),
          bridgeDir: bridge.path,
        );
        final ok = await UseSkillTool().execute({'name': 'youtube'}, ctx);
        expect(ok.ok, isTrue);
        expect(ok.output, contains('step 1'));
        final missing = await UseSkillTool().execute({'name': 'nahi-hai'}, ctx);
        expect(missing.ok, isFalse);
        expect(missing.asMessage, contains('youtube'));
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('mark_tools: list/read/create/delete + built-in block', () async {
      final root = await Directory.systemTemp.createTemp('mark-tools-');
      try {
        final bridge = Directory('${root.path}/.mui/bridge');
        await bridge.create(recursive: true);
        final toolsRoot = Directory('${root.path}/.config/opencode/mark-tools');
        final video = Directory('${toolsRoot.path}/video/meme-maker');
        await video.create(recursive: true);
        await File('${video.path}/TOOL.md').writeAsString(
          '---\nname: meme-maker\ndescription: Meme banao\n---\n# meme-maker\n\nsteps\n',
        );
        await File('${toolsRoot.path}/.builtin.json').writeAsString(
          jsonEncode({
            'video': ['meme-maker'],
          }),
        );
        final ctx = ToolContext(
          workspaceDir: root.path,
          runner: NativeCommandRunner(),
          bridgeDir: bridge.path,
        );
        final tool = MarkToolsTool();
        final list = await tool.execute({'action': 'list'}, ctx);
        expect(list.ok, isTrue);
        final listed = jsonDecode(list.output) as Map;
        expect((listed['tools'] as List).length, 1);
        expect((listed['tools'] as List).first['built_in'], isTrue);
        final read = await tool.execute({
          'action': 'read',
          'name': 'meme-maker',
        }, ctx);
        expect(read.ok, isTrue);
        expect(read.output, contains('steps'));
        // Built-in delete nahi hota.
        final delBuiltin = await tool.execute({
          'action': 'delete',
          'name': 'meme-maker',
        }, ctx);
        expect(delBuiltin.ok, isFalse);
        // Naya tool banao + delete karo.
        final create = await tool.execute({
          'action': 'create',
          'name': 'pdf-merge',
          'group': 'pdf',
          'description': 'PDFs joro',
          'instructions': 'qpdf se joro.',
          'files': {'merge.py': 'print("hi")'},
        }, ctx);
        expect(create.ok, isTrue);
        expect(
          await File('${toolsRoot.path}/pdf/pdf-merge/TOOL.md').exists(),
          isTrue,
        );
        expect(
          await File('${toolsRoot.path}/pdf/pdf-merge/merge.py').exists(),
          isTrue,
        );
        final del = await tool.execute({
          'action': 'delete',
          'name': 'pdf-merge',
        }, ctx);
        expect(del.ok, isTrue);
        // Built-in naam dobara nahi liya ja sakta.
        final clash = await tool.execute({
          'action': 'create',
          'name': 'meme-maker',
          'description': 'x',
          'instructions': 'y',
        }, ctx);
        expect(clash.ok, isFalse);
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('MCP client: JSON + SSE responses, tools/call', () async {
      // Stub MCP server — tools/list SSE se, baaqi JSON se.
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(server.close);
      var sessionSeen = false;
      server.listen((req) async {
        final bodyText = await utf8.decoder.bind(req).join();
        final body = jsonDecode(bodyText) as Map;
        final method = body['method'] as String;
        final id = body['id'];
        if (req.headers.value('mcp-session-id') == 'sess-1') {
          sessionSeen = true;
        }
        if (method == 'initialize') {
          req.response.headers.set('Mcp-Session-Id', 'sess-1');
          req.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'protocolVersion': '2025-03-26',
                'capabilities': {},
                'serverInfo': {'name': 'stub', 'version': '1'},
              },
            }),
          );
        } else if (method == 'notifications/initialized') {
          req.response.statusCode = 202;
        } else if (method == 'tools/list') {
          req.response.headers.contentType = ContentType.parse(
            'text/event-stream',
          );
          req.response.write(
            'event: message\ndata: ${jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'tools': [
                  {
                    'name': 'web_search',
                    'description': 'Web search',
                    'inputSchema': {
                      'type': 'object',
                      'properties': {
                        'query': {'type': 'string'},
                      },
                      'required': ['query'],
                    },
                  },
                ],
              },
            })}\n\n',
          );
        } else if (method == 'tools/call') {
          final params = body['params'] as Map;
          final args = params['arguments'] as Map;
          req.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'content': [
                  {'type': 'text', 'text': 'result for ${args['query']}'},
                ],
              },
            }),
          );
        } else {
          req.response.statusCode = 400;
        }
        await req.response.close();
      });
      final client = McpClient(
        McpServerConfig(
          name: 'stub',
          type: 'remote',
          url: 'http://127.0.0.1:${server.port}/mcp',
        ),
      );
      try {
        await client.initialize();
        expect(client.isInitialized, isTrue);
        final tools = await client.listTools();
        expect(tools.length, 1);
        expect(tools.first.name, 'web_search');
        expect(
          await client.callTool('web_search', {'query': 'flutter'}),
          'result for flutter',
        );
        expect(sessionSeen, isTrue);
      } finally {
        client.close();
      }
    });

    test('McpManager: remote connect + local stdio fail saaf error', () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(server.close);
      server.listen((req) async {
        final bodyText = await utf8.decoder.bind(req).join();
        final body = jsonDecode(bodyText) as Map;
        final method = body['method'] as String;
        final id = body['id'];
        if (method == 'notifications/initialized') {
          req.response.statusCode = 202;
        } else if (method == 'initialize') {
          req.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'protocolVersion': '2025-03-26'},
            }),
          );
        } else if (method == 'tools/list') {
          req.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'tools': [
                  {
                    'name': 'search',
                    'description': 'Search',
                    'inputSchema': {'type': 'object', 'properties': {}},
                  },
                ],
              },
            }),
          );
        }
        await req.response.close();
      });
      final dir = await Directory.systemTemp.createTemp('mark-mcp-');
      try {
        final configPath = '${dir.path}/opencode.json';
        await File(configPath).writeAsString(
          jsonEncode({
            'mcp': {
              'exa': {
                'type': 'remote',
                'url': 'http://127.0.0.1:${server.port}/mcp',
              },
              'local-one': {
                'type': 'local',
                'command': ['mark-nonexistent-mcp-binary-xyz'],
              },
            },
          }),
        );
        final manager = McpManager(configPath);
        try {
          await manager.reload();
          expect(manager.tools.length, 1);
          expect(manager.tools.first.definition.name, 'mcp_exa_search');
          final status = manager.statusJson();
          // Status bilkul 'connected' hota hai (client isConnected
          // sirf isi par true hota hai).
          expect((status['exa'] as Map)['status'], 'connected');
          expect((status['local-one'] as Map)['status'], 'failed');
          expect(
            (status['local-one'] as Map)['error'],
            contains('start nahi hua'),
          );
          expect(manager.disconnect('exa'), isTrue);
          expect(manager.tools, isEmpty);
        } finally {
          manager.close();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('McpManager: enabled=false server connect nahi hota', () async {
      final dir = await Directory.systemTemp.createTemp('mark-mcp-off-');
      try {
        final configPath = '${dir.path}/opencode.json';
        await File(configPath).writeAsString(
          jsonEncode({
            'mcp': {
              'off-one': {
                'type': 'remote',
                'url': 'http://127.0.0.1:9/mcp',
                'enabled': false,
              },
            },
          }),
        );
        final manager = McpManager(configPath);
        try {
          await manager.reload();
          expect(manager.tools, isEmpty);
          final status = manager.statusJson();
          expect((status['off-one'] as Map)['status'], 'disabled');
        } finally {
          manager.close();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('POST /mcp + GET /mcp: OpenCode wali status map', () async {
      final stub = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(stub.close);
      stub.listen((req) async {
        final bodyText = await utf8.decoder.bind(req).join();
        final body = jsonDecode(bodyText) as Map;
        final method = body['method'] as String;
        final id = body['id'];
        if (method == 'notifications/initialized') {
          req.response.statusCode = 202;
        } else if (method == 'initialize') {
          req.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'protocolVersion': '2025-03-26'},
            }),
          );
        } else if (method == 'tools/list') {
          req.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'tools': [
                  {
                    'name': 'search',
                    'description': 'Search',
                    'inputSchema': {'type': 'object', 'properties': {}},
                  },
                ],
              },
            }),
          );
        }
        await req.response.close();
      });
      final dir = await Directory.systemTemp.createTemp('mark-mcp-api-');
      try {
        final configPath = '${dir.path}/opencode.json';
        await File(configPath).writeAsString(jsonEncode({'mcp': {}}));
        final server = MarkEngineServer(
          config: const EngineConfig(workspaceDir: '/tmp'),
          keyProvider: (_) async => null,
          keySaver: (_, _) async {},
          contextFactory: (_) => throw UnimplementedError(),
          modelsDevCatalog: emptyCatalog(),
          modelFetcher: (_, {apiKey}) async => <String, Object?>{},
          openRouterKeyValidator: (_) async => null,
          mcpConfigPath: configPath,
        );
        await server.start(port: 0);
        try {
          final client = HttpClient();
          final base = 'http://127.0.0.1:${server.port}';
          // POST /mcp — McpService.add isi jawab se connected parhta hai.
          final post = await client.postUrl(Uri.parse('$base/mcp'));
          post.headers.contentType = ContentType.json;
          post.write(
            jsonEncode({
              'name': 'exa',
              'config': {
                'type': 'remote',
                'url': 'http://127.0.0.1:${stub.port}/mcp',
              },
            }),
          );
          final postRes = await post.close();
          expect(postRes.statusCode, 200);
          final postBody =
              jsonDecode(await postRes.transform(utf8.decoder).join()) as Map;
          expect((postBody['exa'] as Map)['status'], 'connected');
          expect((postBody['exa'] as Map)['tools'], contains('search'));
          // GET /mcp — wahi shakal.
          final get = await client.getUrl(Uri.parse('$base/mcp'));
          final getRes = await get.close();
          final getBody =
              jsonDecode(await getRes.transform(utf8.decoder).join()) as Map;
          expect((getBody['exa'] as Map)['status'], 'connected');
          // Ghalat server → failed + error (200, status map).
          final bad = await client.postUrl(Uri.parse('$base/mcp'));
          bad.headers.contentType = ContentType.json;
          bad.write(
            jsonEncode({
              'name': 'bad-one',
              'config': {'type': 'remote', 'url': 'http://127.0.0.1:9/mcp'},
            }),
          );
          final badRes = await bad.close();
          expect(badRes.statusCode, 200);
          final badBody =
              jsonDecode(await badRes.transform(utf8.decoder).join()) as Map;
          expect((badBody['bad-one'] as Map)['status'], 'failed');
          expect((badBody['bad-one'] as Map)['error'], isNotEmpty);
          // Config JSON me save hui (donon servers).
          final saved =
              jsonDecode(await File(configPath).readAsString()) as Map;
          expect((saved['mcp'] as Map).keys, containsAll(['exa', 'bad-one']));
          client.close();
        } finally {
          await server.stop();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test(
      'add_mcp: secret value config me nahi, sirf {env:NAME} reference',
      () async {
        final root = await Directory.systemTemp.createTemp('mark-add-mcp-');
        try {
          final bridge = Directory('${root.path}/.mui/bridge');
          await bridge.create(recursive: true);
          final ctx = ToolContext(
            workspaceDir: root.path,
            runner: NativeCommandRunner(),
            bridgeDir: bridge.path,
            getSecret: (name) async =>
                name == 'EXA_API_KEY' ? 'exa-secret' : null,
          );
          final ok = await AddMcpTool().execute({
            'name': 'exa',
            'type': 'remote',
            'url': 'https://mcp.exa.ai/mcp',
            'headers': {'Authorization': 'Bearer {secret:EXA_API_KEY}'},
          }, ctx);
          expect(ok.ok, isTrue);
          final configText = await File(
            '${root.path}/.config/opencode/opencode.json',
          ).readAsString();
          // Asal secret value file me kahin nahi honi chahiye.
          expect(configText, isNot(contains('exa-secret')));
          final config = jsonDecode(configText) as Map;
          expect(
            (config['mcp'] as Map)['exa']['headers']['Authorization'],
            'Bearer {env:EXA_API_KEY}',
          );
          // Missing secret → fail.
          final missing = await AddMcpTool().execute({
            'name': 'supabase',
            'type': 'remote',
            'url': 'https://mcp.supabase.com/mcp',
            'headers': {'Authorization': 'Bearer {secret:NOPE_KEY}'},
          }, ctx);
          expect(missing.ok, isFalse);
          expect(missing.asMessage, contains('request_secret'));
        } finally {
          await root.delete(recursive: true);
        }
      },
    );

    test('generate_image: stub Imagen se PNG save hoti hai', () async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(server.close);
      server.listen((req) async {
        expect(req.headers.value('x-goog-api-key'), 'test-key');
        await utf8.decoder.bind(req).join();
        req.response.write(
          jsonEncode({
            'predictions': [
              {'bytesBase64Encoded': base64Encode(png)},
            ],
          }),
        );
        await req.response.close();
      });
      final dir = await Directory.systemTemp.createTemp('mark-img-');
      try {
        final old = GenerateImageTool.baseUrl;
        GenerateImageTool.baseUrl = 'http://127.0.0.1:${server.port}';
        try {
          final ctx = ToolContext(
            workspaceDir: dir.path,
            runner: NativeCommandRunner(),
            getSecret: (_) async => 'test-key',
          );
          final res = await GenerateImageTool().execute({
            'prompt': 'a red cat',
            'aspect_ratio': '1:1',
          }, ctx);
          expect(res.ok, isTrue);
          expect(res.output, contains('media/images/'));
          final files = await Directory(
            '${dir.path}/media/images',
          ).list().toList();
          expect(files.length, 1);
          expect(await (files.first as File).readAsBytes(), png);
          // Key na ho to fail.
          final noKey = await GenerateImageTool().execute(
            {'prompt': 'x'},
            ToolContext(workspaceDir: dir.path, runner: NativeCommandRunner()),
          );
          expect(noKey.ok, isFalse);
          expect(noKey.asMessage, contains('request_secret'));
        } finally {
          GenerateImageTool.baseUrl = old;
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('Agent loader: permission deny-all + allow-list', () {
      final def = parseAgentFile('poet.md', '''---
description: Shayari likhta hai.
mode: all
permission:
  "*": deny
  ask_user: allow
---
You are Mark. Shayari likho.
''');
      expect(def, isNotNull);
      expect(def!.name, 'poet');
      expect(def.description, 'Shayari likhta hai.');
      expect(def.allowedTools, {'ask_user'});
      expect(def.allowsBuilding, isFalse);
      expect(def.prompt, 'You are Mark. Shayari likho.');
    });

    test('Agent loader: allow-all minus deny (reviewer style)', () {
      final def = parseAgentFile('rev.md', '''---
description: Reviewer.
mode: all
permission:
  "*": allow
  edit: deny
  write: deny
---
You are Mark. Review karo.
''');
      expect(def, isNotNull);
      expect(def!.allowedTools, isNot(contains('edit_file')));
      expect(def.allowedTools, isNot(contains('write_file')));
      expect(def.allowedTools, contains('read_file'));
      expect(def.allowsBuilding, isFalse);
    });

    test('Agent loader: marker strip + khaali body null', () {
      final withMarker = parseAgentFile('x.md', '''---
description: X.
mode: all
---
You are Mark. [[mark:agent:x]]
''');
      expect(withMarker, isNotNull);
      expect(withMarker!.prompt, 'You are Mark.');
      final empty = parseAgentFile('y.md', '''---
description: Y.
mode: all
---
[[mark:agent:y]]
''');
      expect(empty, isNull);
    });

    test('CustomAgents: ModeConfig fallback + built-in override nahi', () async {
      final dir = await Directory.systemTemp.createTemp('mark-agents-');
      try {
        await File('${dir.path}/poet.md').writeAsString(
          '---\ndescription: Shayari.\nmode: all\n---\nYou are Mark. Shayari likho.\n',
        );
        // Built-in naam wali file — loader skip karega.
        await File('${dir.path}/chat.md').writeAsString(
          '---\ndescription: Fake chat.\nmode: all\n---\nYou are Mark. Fake.\n',
        );
        await CustomAgents.load(dir.path);
        try {
          final custom = ModeConfig.forAgent('poet');
          expect(custom.prompt, 'You are Mark. Shayari likho.');
          expect(custom.allowedTools, isNull);
          // Built-in jeetta hai.
          final chat = ModeConfig.forAgent('chat');
          expect(chat.allowedTools, {'ask_user'});
          expect(CustomAgents.byId('chat'), isNull);
          expect(CustomAgents.all.map((a) => a.name), ['poet']);
        } finally {
          CustomAgents.clearForTest();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('create_agent tool: .md likhta hai + reload flag', () async {
      final root = await Directory.systemTemp.createTemp('mark-create-agent-');
      try {
        final bridge = Directory('${root.path}/.mui/bridge');
        await bridge.create(recursive: true);
        final ctx = ToolContext(
          workspaceDir: root.path,
          runner: NativeCommandRunner(),
          bridgeDir: bridge.path,
        );
        final ok = await CreateAgentTool().execute({
          'name': 'poet',
          'description': 'Shayari likhta hai.',
          'instructions': 'Urdu shayari likho.',
          'read_only': true,
        }, ctx);
        expect(ok.ok, isTrue);
        final file = File('${root.path}/.config/opencode/agents/poet.md');
        expect(await file.exists(), isTrue);
        final text = await file.readAsString();
        expect(text, contains('description: Shayari likhta hai.'));
        expect(text, contains('edit: deny'));
        expect(text, contains('Urdu shayari likho.'));
        expect(await File('${root.path}/.mui/reload-engine').exists(), isTrue);
        // Built-in naam → fail.
        final clash = await CreateAgentTool().execute({
          'name': 'plan',
          'description': 'x',
          'instructions': 'y',
        }, ctx);
        expect(clash.ok, isFalse);
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('GET /agent: built-in + custom agents list karta hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark-agent-api-');
      try {
        await File('${dir.path}/poet.md').writeAsString(
          '---\ndescription: Shayari.\nmode: all\n---\nYou are Mark. Shayari.\n',
        );
        final server = MarkEngineServer(
          config: const EngineConfig(workspaceDir: '/tmp'),
          keyProvider: (_) async => null,
          keySaver: (_, _) async {},
          contextFactory: (_) => throw UnimplementedError(),
          modelsDevCatalog: emptyCatalog(),
          modelFetcher: (_, {apiKey}) async => <String, Object?>{},
          openRouterKeyValidator: (_) async => null,
          agentsDir: dir.path,
        );
        await server.start(port: 0);
        try {
          final client = HttpClient();
          final req = await client.getUrl(
            Uri.parse('http://127.0.0.1:${server.port}/agent'),
          );
          final res = await req.close();
          expect(res.statusCode, 200);
          final body =
              jsonDecode(await res.transform(utf8.decoder).join()) as List;
          final names = body.map((a) => (a as Map)['name']).toSet();
          expect(names, contains('chat'));
          expect(names, contains('plan'));
          expect(names, contains('poet'));
          final poet =
              body.firstWhere((a) => (a as Map)['name'] == 'poet') as Map;
          expect(poet['builtIn'], isFalse);
          expect(poet['description'], 'Shayari.');
          client.close();
        } finally {
          await server.stop();
          CustomAgents.clearForTest();
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('generate_video: stub Veo polling + download', () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(server.close);
      var polls = 0;
      server.listen((req) async {
        if (req.uri.path.endsWith('predictLongRunning')) {
          await utf8.decoder.bind(req).join();
          req.response.write(jsonEncode({'name': 'operations/abc'}));
        } else if (req.uri.path.endsWith('operations/abc')) {
          polls++;
          req.response.write(
            jsonEncode(
              polls < 2
                  ? {'name': 'operations/abc', 'done': false}
                  : {
                      'name': 'operations/abc',
                      'done': true,
                      'response': {
                        'generatedSamples': [
                          {
                            'video': {
                              'uri':
                                  'http://127.0.0.1:${server.port}/video.mp4?alt=media',
                            },
                          },
                        ],
                      },
                    },
            ),
          );
        } else if (req.uri.path.endsWith('video.mp4')) {
          req.response.add([1, 2, 3, 4]);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
      final dir = await Directory.systemTemp.createTemp('mark-vid-');
      try {
        final oldUrl = GenerateVideoTool.baseUrl;
        final oldPoll = GenerateVideoTool.pollInterval;
        GenerateVideoTool.baseUrl = 'http://127.0.0.1:${server.port}';
        GenerateVideoTool.pollInterval = const Duration(milliseconds: 100);
        try {
          final ctx = ToolContext(
            workspaceDir: dir.path,
            runner: NativeCommandRunner(),
            getSecret: (_) async => 'test-key',
          );
          final res = await GenerateVideoTool().execute({
            'prompt': 'a cat dancing',
          }, ctx);
          expect(res.ok, isTrue);
          expect(res.output, contains('media/videos/'));
          final files = await Directory(
            '${dir.path}/media/videos',
          ).list().toList();
          expect(files.length, 1);
          expect(await (files.first as File).readAsBytes(), [1, 2, 3, 4]);
        } finally {
          GenerateVideoTool.baseUrl = oldUrl;
          GenerateVideoTool.pollInterval = oldPoll;
        }
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}

/// Script wala fake provider — har call par tay shuda deltas deta hai.
class _ScriptedProvider extends ChatProvider {
  final Stream<ChatDelta> Function(int call) _script;
  final void Function(int call, List<ChatMessage> messages, int? maxTokens)?
  onCall;
  var _calls = 0;
  _ScriptedProvider(this._script, {this.onCall});

  @override
  String get id => 'scripted';
  @override
  String get label => 'Scripted';

  @override
  Stream<ChatDelta> chatStream({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  }) {
    _calls++;
    onCall?.call(_calls, messages, maxTokens);
    return _script(_calls);
  }
}

/// 5 second lene wala fake tool — cancel-during-tool test ke liye.
class _SlowTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'slow_tool',
    description: 'Slow tool.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{},
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    await Future.delayed(const Duration(seconds: 5));
    return const ToolResult.ok('der se aaya');
  }
}

/// Foran jawab dene wala fake tool — max-steps test ke liye.
class _EchoTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'echo_tool',
    description: 'Echo.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{},
    },
  );

  @override
  Future<ToolResult> execute(
    Map<String, Object?> args,
    ToolContext ctx,
  ) async => const ToolResult.ok('echo ok');
}

/// 5 second lene wala fake tool, 1s timeout override ke saath.
class _SlowTimeoutTool extends Tool {
  @override
  Duration? get timeoutOverride => const Duration(seconds: 1);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'slow_timeout_tool',
    description: 'Slow with override.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{},
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    await Future.delayed(const Duration(seconds: 5));
    return const ToolResult.ok('late');
  }
}

/// 9000 chars ka output dene wala fake tool — output-file test ke liye.
class _BigOutputTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'big_tool',
    description: 'Big output.',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{},
    },
  );

  @override
  Future<ToolResult> execute(
    Map<String, Object?> args,
    ToolContext ctx,
  ) async => ToolResult.ok('x' * 9000);
}
