import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/engine_config.dart';
import 'package:termoox/engine/loop/strict_rules.dart';
import 'package:termoox/engine/providers/models_dev.dart';
import 'package:termoox/engine/server/compat_server.dart';

/// AGENTS.md hidayat + PUT /auth memory-key — physical test
/// (2026-12-24) me pakre gaye gaps ke regression tests.
/// Pehle in dono ka koi test nahi tha.
void main() {
  group('readProjectInstructions (AGENTS.md)', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('agents-md-test-');
    });
    tearDown(() async => dir.delete(recursive: true));

    test('AGENTS.md parhta hai', () async {
      await File(
        '${dir.path}/AGENTS.md',
      ).writeAsString('# Hidayat\nHamesha Roman Urdu.\n');
      expect(
        await readProjectInstructions(dir.path),
        contains('Hamesha Roman Urdu'),
      );
    });

    test('file na ho to null', () async {
      expect(await readProjectInstructions(dir.path), isNull);
    });

    test('khaali file null', () async {
      await File('${dir.path}/AGENTS.md').writeAsString('   \n');
      expect(await readProjectInstructions(dir.path), isNull);
    });

    test('8000 chars par kaat deta hai', () async {
      await File('${dir.path}/AGENTS.md').writeAsString('x' * 9000);
      final text = await readProjectInstructions(dir.path);
      expect(text, isNotNull);
      expect(text!.length, 8000);
    });
  });

  group('Constitution.buildSystemPrompt projectInstructions', () {
    test('hidayat PROJECT INSTRUCTIONS section me jati hai', () {
      final prompt = Constitution.buildSystemPrompt(
        agentIdentity: 'You are Mark.',
        projectInstructions: 'Codeword: AGENTS-MD-ZINDA-HAI-42',
      );
      expect(prompt, contains('[PROJECT INSTRUCTIONS'));
      expect(prompt, contains('AGENTS-MD-ZINDA-HAI-42'));
    });

    test('hidayat na ho to section nahi banta', () {
      final prompt = Constitution.buildSystemPrompt(
        agentIdentity: 'You are Mark.',
      );
      expect(prompt, isNot(contains('[PROJECT INSTRUCTIONS')));
    });
  });

  group('PUT /auth memory key run me use hoti hai', () {
    test('keySaver null ho tab bhi save ki hui key milti hai', () async {
      // Unknown provider: key mil jaye to ProviderRegistry.build
      // "Unknown provider" phenkta hai; key na mile to pehle hi
      // "API key nahi mili" aata hai. Network par kuch nahi jata.
      final server = MarkEngineServer(
        config: const EngineConfig(workspaceDir: '/tmp'),
        keyProvider: (_) async => null,
        // keySaver jaan-boojh kar null — memory mode.
        contextFactory: (_) => throw UnimplementedError(),
        modelsDevCatalog: ModelsDevCatalog(fetcher: (_) async => '{}'),
        modelFetcher: (_, {apiKey}) async => <String, Object?>{},
      );
      await server.start(port: 0);
      final client = HttpClient();
      try {
        final base = 'http://127.0.0.1:${server.port}';
        Future<Object?> send(
          String method,
          String path,
          Map<String, Object?> body,
        ) async {
          final req = await client.openUrl(method, Uri.parse('$base$path'));
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
          final res = await req.close();
          final text = await res.transform(utf8.decoder).join();
          return text.isEmpty ? null : jsonDecode(text);
        }

        await send('PUT', '/auth/fakeprov', {'type': 'api', 'key': 'nakli'});
        final session =
            await send('POST', '/session', {'title': 't'})
                as Map<String, dynamic>;
        await send('POST', '/session/${session['id']}/prompt_async', {
          'model': {'providerID': 'fakeprov', 'modelID': 'koi-model'},
          'parts': [
            {'type': 'text', 'text': 'OK likho'},
          ],
        });

        // Run background me hai — assistant jawab ka intezar karo.
        var reply = '';
        for (var i = 0; i < 50 && reply.isEmpty; i++) {
          await Future.delayed(const Duration(milliseconds: 100));
          final req = await client.getUrl(
            Uri.parse('$base/session/${session['id']}/message'),
          );
          final res = await req.close();
          final msgs =
              jsonDecode(await res.transform(utf8.decoder).join())
                  as List<dynamic>;
          if (msgs.length > 1) {
            final parts = (msgs.last as Map)['parts'] as List<dynamic>;
            reply = parts.map((p) => (p as Map)['text'] ?? '').join(' ');
          }
        }
        expect(
          reply,
          isNot(contains('API key nahi mili')),
          reason: 'memory key run me use honi chahiye thi: $reply',
        );
        expect(reply, contains('Unknown provider'));
      } finally {
        client.close(force: true);
        await server.stop();
      }
    });
  });
}
