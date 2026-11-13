import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/design/design_tokens.dart';
import 'package:termoox/engine/engine_config.dart';
import 'package:termoox/engine/loop/state_machine.dart' as sm;
import 'package:termoox/engine/loop/tool_call_validator.dart';
import 'package:termoox/engine/providers/openai_compatible.dart';
import 'package:termoox/engine/providers/provider.dart';
import 'package:termoox/engine/server/compat_server.dart';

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
      expect(
        () => c.transitionTo(sm.EnginePhase.execute),
        throwsStateError,
      );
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
    test('PUT /auth key save karta hai, GET /provider connected dikhata hai',
        () async {
      final keys = <String, String>{};
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (id) async => keys[id],
        keySaver: (id, key) async {
          keys[id] = key;
        },
        contextFactory: (_) => throw UnimplementedError(),
        // Network par nahi jana — is test me models se matlab nahi.
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
      );
      await server.start(port: 0);
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        // Pehle connected khaali hona chahiye.
        final pre = await client.getUrl(Uri.parse('$base/provider'));
        final preRes = await pre.close();
        expect(preRes.statusCode, 200);
        final preBody = jsonDecode(
            await preRes.transform(utf8.decoder).join()) as Map<String, dynamic>;
        expect((preBody['connected'] as List).contains('openrouter'), isFalse);
        // PUT key (Providers screen ka flow).
        final putReq = await client.putUrl(Uri.parse('$base/auth/openrouter'));
        putReq.headers.contentType = ContentType.json;
        putReq.write(jsonEncode({'type': 'api', 'key': 'sk-test-123'}));
        final putRes = await putReq.close();
        expect(putRes.statusCode, 200);
        await putRes.drain<void>();
        // Ab connected me openrouter hona chahiye.
        final getReq = await client.getUrl(Uri.parse('$base/provider'));
        final getRes = await getReq.close();
        final body = jsonDecode(await getRes.transform(utf8.decoder).join())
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
    });

    test('PUT /auth khaali key par 400 deta hai', () async {
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
      );
      await server.start(port: 0);
      try {
        final client = HttpClient();
        final req = await client.putUrl(
            Uri.parse('http://127.0.0.1:${server.port}/auth/groq'));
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
        HttpClient client, String base) async {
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

    test('GET /provider live models dikhata hai, unconnected ke nahi',
        () async {
      final asked = <String>[];
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
        modelFetcher: (info, {apiKey}) async {
          asked.add(info.id);
          return {
            'openai/gpt-4o': {'id': 'openai/gpt-4o', 'name': 'GPT-4o'},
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
        expect(models.keys, containsAll(['openai/gpt-4o', 'openrouter/free']));
        expect(models['openai/gpt-4o']['name'], 'GPT-4o');
        // Sirf OpenRouter se poocha gaya (public list); Groq connected
        // nahi hai, is liye us ke models khaali hain.
        expect(asked, ['openrouter']);
        final groq = providerFrom(body, 'groq');
        expect((groq['models'] as Map).isEmpty, isTrue);
        client.close();
      } finally {
        await server.stop();
      }
    });

    test('fetcher fail ho to fallback models aate hain', () async {
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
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
        expect(calls, 1);
        await getProvider(client, base);
        expect(calls, 1); // cached — dobara fetch nahi hua
        // Key save karo → cache clear → agla GET dobara fetch kare.
        final putReq = await client.putUrl(Uri.parse('$base/auth/openrouter'));
        putReq.headers.contentType = ContentType.json;
        putReq.write(jsonEncode({'type': 'api', 'key': 'sk-test-123'}));
        final putRes = await putReq.close();
        expect(putRes.statusCode, 200);
        await putRes.drain<void>();
        await getProvider(client, base);
        expect(calls, 2);
        client.close();
      } finally {
        await server.stop();
      }
    });
  });
}
