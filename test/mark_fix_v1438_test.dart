import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/providers/model_listing.dart';
import 'package:termoox/engine/providers/openai_compatible.dart';
import 'package:termoox/engine/providers/provider.dart';
import 'package:termoox/features/agent/widgets/markdown_text.dart';

void main() {
  group('repairMarkdown', () {
    test('aadha bold band ho jata hai, nishaan nahi dikhta', () {
      expect(repairMarkdown('**Koi existing code'), '**Koi existing code**');
      expect(repairMarkdown('**Images aur videos banana'), '**Images aur videos banana**');
    });
    test('poora markdown waisa hi rehta hai', () {
      expect(repairMarkdown('**theek** hai `code`'), '**theek** hai `code`');
    });
    test('aadha fence band ho jata hai', () {
      expect(repairMarkdown('```dart\ncode'), '```dart\ncode\n```');
    });
  });

  group('OpenRouter free only', () {
    test('paid model free nahi hai', () {
      expect(isFreeOpenRouterModel('openai/gpt-4o'), isFalse);
      expect(isFreeOpenRouterModel('google/gemma-4-26b-a4b-it:free'), isTrue);
      expect(isFreeOpenRouterModel('openrouter/free'), isTrue);
    });
    test('fallback list me paid model nahi', () {
      for (final id in fallbackModels('openrouter').keys) {
        expect(isFreeOpenRouterModel(id), isTrue, reason: id);
      }
    });
  });

  group('SSE kata jawab', () {
    Future<HttpServer> serve(String body) async {
      final s = await HttpServer.bind('127.0.0.1', 0);
      s.listen((req) async {
        req.response.headers.contentType = ContentType('text', 'event-stream');
        req.response.write(body);
        await req.response.close();
      });
      return s;
    }

    OpenAICompatibleProvider provider(HttpServer s) => OpenAICompatibleProvider(
          id: 't',
          label: 'T',
          baseUrl: 'http://127.0.0.1:${s.port}/v1',
          apiKey: 'test',
        );

    test('mid-stream error chunk throw karta hai (chup nahi)', () async {
      final s = await serve(
        'data: {"choices":[{"delta":{"content":"aadha **bold"}}]}\n\n'
        'data: {"error":{"message":"pool busy","code":503}}\n\n',
      );
      try {
        await expectLater(
          provider(s).chatStream(model: 'm', messages: const []).toList(),
          throwsA(isA<ProviderException>()),
        );
      } finally {
        await s.close(force: true);
      }
    });

    test('finish baghair band stream throw karta hai', () async {
      final s = await serve('data: {"choices":[{"delta":{"content":"aadha"}}]}\n\n');
      try {
        await expectLater(
          provider(s).chatStream(model: 'm', messages: const []).toList(),
          throwsA(isA<ProviderException>()),
        );
      } finally {
        await s.close(force: true);
      }
    });

    test('poora jawab finish ke saath aata hai, parts list bhi', () async {
      final s = await serve(
        'data: {"choices":[{"delta":{"content":[{"type":"text","text":"**poora** "}]}}]}\n\n'
        'data: {"choices":[{"delta":{"content":"jawab"},"finish_reason":"stop"}]}\n\n'
        'data: [DONE]\n\n',
      );
      try {
        final deltas = await provider(s).chatStream(model: 'm', messages: const []).toList();
        expect(deltas.map((d) => d.text).whereType<String>().join(), '**poora** jawab');
        expect(deltas.last.finishReason, 'stop');
      } finally {
        await s.close(force: true);
      }
    });
  });
}
