/// LSP tool (fake language server ke saath) aur codesearch tool
/// (stub Exa server) ke tests.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'test_helpers.dart';
import 'package:termoox/engine/tools/command_runner.dart';
import 'package:termoox/engine/tools/extra_tools.dart';
import 'package:termoox/engine/tools/lsp_tool.dart';
import 'package:termoox/engine/tools/tool.dart';

const _fakeLspServer = r'''
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final logPath = Platform.environment['LSP_LOG'];
  void log(String m) {
    if (logPath != null) {
      File(logPath).writeAsStringSync('$m\n', mode: FileMode.append);
    }
  }

  void send(Map m) {
    final body = utf8.encode(jsonEncode(m));
    stdout.add(utf8.encode('Content-Length: ${body.length}\r\n\r\n'));
    stdout.add(body);
  }

  Map result(Object? id, Object? r) =>
      {'jsonrpc': '2.0', 'id': id, 'result': r};
  Map loc(String uri, int line, int ch) => {
        'uri': uri,
        'range': {
          'start': {'line': line, 'character': ch},
          'end': {'line': line, 'character': ch + 4},
        },
      };

  var buffer = <int>[];
  await for (final chunk in stdin) {
    buffer = [...buffer, ...chunk];
    while (true) {
      var headerEnd = -1;
      for (var i = 0; i + 3 < buffer.length; i++) {
        if (buffer[i] == 13 && buffer[i + 1] == 10 &&
            buffer[i + 2] == 13 && buffer[i + 3] == 10) {
          headerEnd = i;
          break;
        }
      }
      if (headerEnd < 0) break;
      final header = utf8.decode(buffer.sublist(0, headerEnd));
      final len = int.parse(
          RegExp(r'Content-Length:\s*(\d+)').firstMatch(header)!.group(1)!);
      if (buffer.length < headerEnd + 4 + len) break;
      final body =
          utf8.decode(buffer.sublist(headerEnd + 4, headerEnd + 4 + len));
      buffer = buffer.sublist(headerEnd + 4 + len);
      final msg = jsonDecode(body) as Map;
      final id = msg['id'];
      final method = msg['method'] as String?;
      if (method == null) continue;
      log(method);
      final params = (msg['params'] as Map?) ?? {};
      final uri =
          ((params['textDocument'] as Map?)?['uri'] ?? '').toString();
      switch (method) {
        case 'initialize':
          send(result(id, {
            'capabilities': {'hoverProvider': true},
          }));
        case 'textDocument/definition':
          send(result(id, [loc(uri, 4, 6)]));
        case 'textDocument/implementation':
          send(result(id, []));
        case 'textDocument/references':
          send(result(id, [loc(uri, 4, 6), loc(uri, 9, 2)]));
        case 'textDocument/hover':
          send(result(id, {
            'contents': {'kind': 'markdown', 'value': '```dart\nint add()\n```'},
          }));
        case 'textDocument/documentSymbol':
          send(result(id, [
            {
              'name': 'Greeter',
              'kind': 5,
              'range': {
                'start': {'line': 0, 'character': 0},
                'end': {'line': 8, 'character': 1},
              },
              'selectionRange': {
                'start': {'line': 0, 'character': 6},
                'end': {'line': 0, 'character': 13},
              },
              'children': [
                {
                  'name': 'greet',
                  'kind': 6,
                  'range': {
                    'start': {'line': 1, 'character': 2},
                    'end': {'line': 3, 'character': 3},
                  },
                  'selectionRange': {
                    'start': {'line': 1, 'character': 9},
                    'end': {'line': 1, 'character': 14},
                  },
                },
              ],
            },
          ]));
        case 'workspace/symbol':
          send(result(id, [
            {
              'name': 'Greeter',
              'kind': 5,
              'location': loc('file:///ws/lib/main.dart', 0, 6),
            },
          ]));
        case 'textDocument/prepareCallHierarchy':
          send(result(id, [
            {
              'name': 'greet',
              'kind': 6,
              'uri': uri,
              'range': {
                'start': {'line': 1, 'character': 2},
                'end': {'line': 3, 'character': 3},
              },
              'selectionRange': {
                'start': {'line': 1, 'character': 9},
                'end': {'line': 1, 'character': 14},
              },
            },
          ]));
        case 'callHierarchy/incomingCalls':
          send(result(id, [
            {
              'from': {
                'name': 'main',
                'kind': 12,
                'uri': ((params['item'] as Map?)?['uri'] ?? '').toString(),
                'range': {
                  'start': {'line': 10, 'character': 0},
                  'end': {'line': 12, 'character': 1},
                },
                'selectionRange': {
                  'start': {'line': 10, 'character': 5},
                  'end': {'line': 10, 'character': 9},
                },
              },
              'fromRanges': [],
            },
          ]));
        case 'callHierarchy/outgoingCalls':
          send(result(id, []));
        case 'shutdown':
          send(result(id, null));
        case 'exit':
          exit(0);
        default:
          if (id != null) send(result(id, null));
      }
    }
  }
}
''';

void main() {
  group('LSP tool', () {
    late Directory dir;
    late File logFile;
    late ToolContext ctx;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mark-lsp-');
      await Directory('${dir.path}/lib').create(recursive: true);
      await File(
        '${dir.path}/lib/main.dart',
      ).writeAsString('class Greeter {\n  String greet() => "hi";\n}\n');
      final script = File('${dir.path}/fake_lsp.dart');
      await script.writeAsString(_fakeLspServer);
      logFile = File('${dir.path}/lsp.log');
      ctx = ToolContext(
        workspaceDir: dir.path,
        runner: NativeCommandRunner(),
        processStarter: (command, {cwd, env}) => Process.start(
          dartExecutable(),
          [script.path],
          environment: {...Platform.environment, 'LSP_LOG': logFile.path},
        ),
      );
    });

    tearDown(() async {
      await LspTool.closeAll();
      await dir.delete(recursive: true);
    });

    Future<ToolResult> lsp(Map<String, Object?> args) =>
        LspTool().execute(args, ctx);

    test('definition/references/hover/symbols/call hierarchy', () async {
      final def = await lsp({
        'operation': 'goToDefinition',
        'file_path': 'lib/main.dart',
        'line': 2,
        'character': 10,
      });
      expect(def.ok, isTrue, reason: def.asMessage);
      expect(def.output, 'lib/main.dart:5:7');

      final refs = await lsp({
        'operation': 'findReferences',
        'file_path': 'lib/main.dart',
        'line': 2,
        'character': 10,
      });
      expect(refs.output, 'lib/main.dart:5:7\nlib/main.dart:10:3');

      final hover = await lsp({
        'operation': 'hover',
        'file_path': 'lib/main.dart',
        'line': 2,
        'character': 10,
      });
      expect(hover.output, contains('int add()'));

      final symbols = await lsp({
        'operation': 'documentSymbol',
        'file_path': 'lib/main.dart',
      });
      expect(symbols.output, contains('Class Greeter (line 1)'));
      expect(symbols.output, contains('  Method greet (line 2)'));

      final impl = await lsp({
        'operation': 'goToImplementation',
        'file_path': 'lib/main.dart',
        'line': 1,
        'character': 7,
      });
      expect(impl.output, 'Kuch nahi mila.');

      final prep = await lsp({
        'operation': 'prepareCallHierarchy',
        'file_path': 'lib/main.dart',
        'line': 2,
        'character': 10,
      });
      expect(prep.output, 'greet (lib/main.dart:2)');

      final incoming = await lsp({
        'operation': 'incomingCalls',
        'file_path': 'lib/main.dart',
        'line': 2,
        'character': 10,
      });
      expect(incoming.output, 'main (lib/main.dart:11)');

      final outgoing = await lsp({
        'operation': 'outgoingCalls',
        'file_path': 'lib/main.dart',
        'line': 2,
        'character': 10,
      });
      expect(outgoing.output, 'Koi callee nahi mila.');
    });

    test('didOpen ek dafa, file badle to didChange', () async {
      await lsp({
        'operation': 'hover',
        'file_path': 'lib/main.dart',
        'line': 1,
        'character': 1,
      });
      await lsp({
        'operation': 'hover',
        'file_path': 'lib/main.dart',
        'line': 1,
        'character': 1,
      });
      var log = await logFile.readAsString();
      expect('textDocument/didOpen'.allMatches(log).length, 1);
      expect(log, isNot(contains('didChange')));
      // Ek hi initialize — client cache se chala.
      expect(log.split('\n').where((l) => l == 'initialize').length, 1);

      await File(
        '${dir.path}/lib/main.dart',
      ).writeAsString('class Greeter {\n  String greet() => "salam";\n}\n');
      await lsp({
        'operation': 'hover',
        'file_path': 'lib/main.dart',
        'line': 1,
        'character': 1,
      });
      log = await logFile.readAsString();
      expect('textDocument/didChange'.allMatches(log).length, 1);
    });

    test('workspaceSymbol query se', () async {
      final res = await lsp({
        'operation': 'workspaceSymbol',
        'file_path': 'lib/main.dart',
        'query': 'Greeter',
      });
      expect(res.ok, isTrue, reason: res.asMessage);
      expect(res.output, contains('Class Greeter'));
    });

    test('unknown extension + ghalat operation saaf fail', () async {
      await File('${dir.path}/notes.xyz').writeAsString('hi');
      final res = await lsp({
        'operation': 'hover',
        'file_path': 'notes.xyz',
        'line': 1,
        'character': 1,
      });
      expect(res.ok, isFalse);
      expect(res.asMessage, contains('search_text'));

      final bad = await lsp({
        'operation': 'rename',
        'file_path': 'lib/main.dart',
      });
      expect(bad.ok, isFalse);
      expect(bad.asMessage, contains('goToDefinition'));
    });

    test('server na mile to install hint ke saath fail', () async {
      final noServerCtx = ToolContext(
        workspaceDir: dir.path,
        runner: NativeCommandRunner(),
        processStarter: (command, {cwd, env}) => Process.start('/bin/sh', [
          '-c',
          'echo "command not found" >&2; exit 127',
        ]),
      );
      final res = await LspTool().execute({
        'operation': 'hover',
        'file_path': 'lib/main.dart',
        'line': 1,
        'character': 1,
      }, noServerCtx);
      expect(res.ok, isFalse);
      expect(res.asMessage, contains('language server nahi chala'));
      expect(res.asMessage, contains('Install:'));
    });
  });

  group('codesearch tool', () {
    test('Exa context API: key header + tokens clamp + jawab', () async {
      String? seenKey;
      Map? seenBody;
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(server.close);
      server.listen((req) async {
        seenKey = req.headers.value('x-api-key');
        seenBody = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'response': 'code example yahan hai'}));
        await req.response.close();
      });
      final old = CodesearchTool.baseUrl;
      CodesearchTool.baseUrl = 'http://127.0.0.1:${server.port}';
      try {
        final ctx = ToolContext(
          workspaceDir: '/tmp',
          runner: NativeCommandRunner(),
          getSecret: (name) async =>
              name == 'EXA_API_KEY' ? 'exa-test-key' : null,
        );
        final res = await CodesearchTool().execute({
          'query': 'riverpod example',
          'tokens_num': 999999,
        }, ctx);
        expect(res.ok, isTrue, reason: res.asMessage);
        expect(res.output, 'code example yahan hai');
        expect(seenKey, 'exa-test-key');
        expect(seenBody?['query'], 'riverpod example');
        expect(seenBody?['tokensNum'], 50000); // clamp
      } finally {
        CodesearchTool.baseUrl = old;
      }
    });

    test('key na ho to request_secret ka mashwara', () async {
      final ctx = ToolContext(
        workspaceDir: '/tmp',
        runner: NativeCommandRunner(),
      );
      final res = await CodesearchTool().execute({'query': 'x'}, ctx);
      expect(res.ok, isFalse);
      expect(res.asMessage, contains('EXA_API_KEY'));
      expect(res.asMessage, contains('request_secret'));
    });
  });
}
