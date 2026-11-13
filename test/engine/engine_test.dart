import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/design/design_tokens.dart';
import 'package:termoox/engine/engine_config.dart';
import 'package:termoox/engine/loop/state_machine.dart' as sm;
import 'package:termoox/engine/loop/tool_call_validator.dart';
import 'package:termoox/engine/providers/models_dev.dart';
import 'package:termoox/engine/providers/openai_compatible.dart';
import 'package:termoox/engine/providers/provider.dart';
import 'package:termoox/engine/providers/registry.dart';
import 'package:termoox/engine/server/compat_server.dart';

/// Khaali models.dev catalog — tests me asal 10 MB fetch nahi hota.
ModelsDevCatalog emptyCatalog() =>
    ModelsDevCatalog(fetcher: (_) async => '{}');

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
        modelsDevCatalog: emptyCatalog(),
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
        modelsDevCatalog: emptyCatalog(),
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

    test('GET /provider live models dikhata hai, unconnected ko fallback',
        () async {
      final asked = <String>[];
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: emptyCatalog(),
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
        // Live sirf public/local lists se poocha gaya (OpenRouter +
        // Ollama/vLLM); Groq connected nahi hai, is liye us se live
        // nahi poocha gaya — us ko curated fallback milta hai.
        expect(asked, containsAll(['openrouter', 'ollama', 'vllm']));
        expect(asked, isNot(contains('groq')));
        final groq = providerFrom(body, 'groq');
        final groqModels = groq['models'] as Map<String, dynamic>;
        expect(groqModels.keys, contains('openai/gpt-oss-120b'));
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
        // 3 live calls: openrouter + ollama + vllm (public/local lists).
        expect(calls, 3);
        await getProvider(client, base);
        expect(calls, 3); // cached — dobara fetch nahi hua
        // Key save karo → sirf openrouter ki cache clear → agla GET sirf
        // us ko dobara fetch kare.
        final putReq = await client.putUrl(Uri.parse('$base/auth/openrouter'));
        putReq.headers.contentType = ContentType.json;
        putReq.write(jsonEncode({'type': 'api', 'key': 'sk-test-123'}));
        final putRes = await putReq.close();
        expect(putRes.statusCode, 200);
        await putRes.drain<void>();
        await getProvider(client, base);
        expect(calls, 4);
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
        })> openSse(HttpClient client, String base) async {
      final req = await client.getUrl(Uri.parse('$base/event'));
      final res = await req.close();
      final events = <Map<String, dynamic>>[];
      final sub = res.transform(utf8.decoder).transform(const LineSplitter())
          .listen(
        (line) {
          if (line.startsWith('data: ')) {
            events.add(jsonDecode(line.substring(6)) as Map<String, dynamic>);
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

    test('session.created {type, properties.info} shakal me aata hai',
        () async {
      final server = await startServer();
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final sse = await openSse(client, base);
        final created = await postJson(
            client, '$base/session', {'title': 'Test chat'});
        expect(created['id'], isNotEmpty);
        await Future.delayed(const Duration(milliseconds: 300));
        await server.stop();
        await sse.done.timeout(const Duration(seconds: 5));
        final ev = sse.events
            .firstWhere((e) => e['type'] == 'session.created');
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
    });

    test('prompt_async model Map par crash nahi karta, idle zaroor aata hai',
        () async {
      final server = await startServer();
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final sse = await openSse(client, base);
        final created = await postJson(
            client, '$base/session', {'title': 'Prompt test'});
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
        final stBody = jsonDecode(await stRes.transform(utf8.decoder).join())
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
        final err = sse.events
            .firstWhere((e) => e['type'] == 'session.error');
        final errProps = err['properties'] as Map<String, dynamic>;
        expect(errProps['sessionID'], sid);
        expect((errProps['error'] as Map)['name'], 'MissingApiKey');
        await sse.close();
        client.close();
      } finally {
        await server.stop();
      }
    });

    test('GET /session/:id/message top-level [{info, parts}] list deta hai',
        () async {
      final server = await startServer();
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final created = await postJson(
            client, '$base/session', {'title': 'History test'});
        final sid = created['id'] as String;
        await postJson(client, '$base/session/$sid/prompt_async', {
          'parts': [
            {'type': 'text', 'text': 'doosra message'},
          ],
        });
        // Run khatam hone do (no-key raasta foran khatam hota hai).
        await Future.delayed(const Duration(milliseconds: 300));
        final req =
            await client.getUrl(Uri.parse('$base/session/$sid/message'));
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
            greaterThan(0));
        final parts = userEntry['parts'] as List;
        expect(parts.length, 1);
        expect((parts[0] as Map)['type'], 'text');
        expect((parts[0] as Map)['text'], 'doosra message');
        expect((parts[0] as Map)['messageID'],
            (userEntry['info'] as Map)['id']);
        final asstEntry = body[1] as Map<String, dynamic>;
        expect((asstEntry['info'] as Map)['role'], 'assistant');
        // ?limit=1 sirf aakhri message de.
        final limReq = await client
            .getUrl(Uri.parse('$base/session/$sid/message?limit=1'));
        final limRes = await limReq.close();
        final limBody = jsonDecode(await limRes.transform(utf8.decoder).join())
            as List;
        expect(limBody.length, 1);
        expect((limBody[0] as Map<String, dynamic>)['info']['role'],
            'assistant');
        client.close();
      } finally {
        await server.stop();
      }
    });

    test('PATCH rename + DELETE session.deleted {info} bhejte hain', () async {
      final server = await startServer();
      try {
        final base = 'http://127.0.0.1:${server.port}';
        final client = HttpClient();
        final sse = await openSse(client, base);
        final created = await postJson(
            client, '$base/session', {'title': 'Purana naam'});
        final sid = created['id'] as String;
        final patchReq = await client.patchUrl(Uri.parse('$base/session/$sid'));
        patchReq.headers.contentType = ContentType.json;
        patchReq.write(jsonEncode({'title': 'Naya naam'}));
        final patchRes = await patchReq.close();
        expect(patchRes.statusCode, 200);
        final patched = jsonDecode(
            await patchRes.transform(utf8.decoder).join()) as Map;
        expect(patched['title'], 'Naya naam');
        final delReq = await client.deleteUrl(Uri.parse('$base/session/$sid'));
        final delRes = await delReq.close();
        expect(delRes.statusCode, 200);
        await delRes.drain<void>();
        await Future.delayed(const Duration(milliseconds: 300));
        await server.stop();
        await sse.done.timeout(const Duration(seconds: 5));
        final updated = sse.events
            .firstWhere((e) => e['type'] == 'session.updated');
        expect(
            ((updated['properties'] as Map)['info'] as Map)['title'],
            'Naya naam');
        final del = sse.events
            .firstWhere((e) => e['type'] == 'session.deleted');
        expect(
            ((del['properties'] as Map)['info'] as Map)['id'], sid);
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
      expect(ProviderCatalog.byId('openrouter')!.baseUrl,
          'https://openrouter.ai/api/v1');
      expect(ProviderCatalog.byId('zai')!.baseUrl,
          'https://api.z.ai/api/paas/v4');
    });

    test('215 providers chat ke liye available hain', () {
      final available =
          ProviderCatalog.all.where((p) => p.availableNow).length;
      expect(available, 215);
    });

    test('build() openai-compatible provider banata hai', () {
      final p = ProviderRegistry.build(
          providerId: '302ai', apiKey: 'test-key');
      expect(p.id, '302ai');
    });

    test('build() native/template/oauth providers par saaf error deta hai',
        () {
      expect(
        () => ProviderRegistry.build(
            providerId: 'anthropic', apiKey: 'test-key'),
        throwsA(isA<ProviderException>().having(
            (e) => e.message, 'message', contains('Phase 2'))),
      );
      expect(
        () => ProviderRegistry.build(
            providerId: 'databricks', apiKey: 'test-key'),
        throwsA(isA<ProviderException>().having(
            (e) => e.message, 'message', contains('extra setup'))),
      );
      expect(
        () => ProviderRegistry.build(
            providerId: 'chatgpt', apiKey: 'test-key'),
        throwsA(isA<ProviderException>()),
      );
      expect(
        () => ProviderRegistry.build(
            providerId: 'koi-nahi', apiKey: 'test-key'),
        throwsA(isA<ProviderException>().having(
            (e) => e.message, 'message', contains('Unknown provider'))),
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
      "openai/gpt-4o": {
        "id": "openai/gpt-4o", "type": "chat", "name": "GPT-4o",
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

    test('fetch fail ho to catalog khaali rehta hai, throw nahi hota',
        () async {
      final catalog = ModelsDevCatalog(
        fetcher: (_) async => throw const SocketException('offline'),
      );
      await catalog.loadForTest();
      expect(catalog.isLoaded, isFalse);
      expect(catalog.current, isEmpty);
    });

    test('GET /provider catalog + live models merge karta hai', () async {
      final catalog = ModelsDevCatalog(fetcher: (_) async => sample);
      await catalog.loadForTest();
      expect(catalog.isLoaded, isTrue);
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: catalog,
        // Live fetcher sirf OpenRouter ke liye ek nayi id deta hai.
        modelFetcher: (info, {apiKey}) async {
          if (info.id != 'openrouter') return <String, Object?>{};
          return {
            'live-only-model': {
              'id': 'live-only-model',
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
        final body = jsonDecode(await res.transform(utf8.decoder).join())
            as Map<String, dynamic>;
        final all = body['all'] as List;
        expect(all.length, 239);
        Map<String, dynamic> providerFrom(String id) => all
            .firstWhere((p) => p['id'] == id) as Map<String, dynamic>;
        // Groq connected nahi hai, phir bhi catalog se models dikhte hain.
        final groq = providerFrom('groq');
        final groqModels = groq['models'] as Map<String, dynamic>;
        expect(groqModels.keys, contains('llama-3.3-70b-versatile'));
        expect(groqModels.keys, isNot(contains('~groq/latest')));
        expect(groqModels.keys, isNot(contains('image-model')));
        expect(groq['env'], contains('GROQ_API_KEY'));
        // OpenRouter: catalog model + live-only model dono.
        final orModels =
            providerFrom('openrouter')['models'] as Map<String, dynamic>;
        expect(orModels.keys, contains('openai/gpt-4o'));
        expect(orModels.keys, contains('live-only-model'));
        client.close();
      } finally {
        await server.stop();
      }
    });
  });
}
