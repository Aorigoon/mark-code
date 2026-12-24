/// OpenRouter provider — test ke liye pehla provider (Zain ka faisla).
///
/// OpenRouter ek key se 400+ models deta hai. `:free` wale models $0 hain:
/// 20 req/min, 50 req/day (aur $10 credits khareedne par 1,000/day —
/// paise kharch nahi hote, balance me rehte hain). Free list har mahine
/// badalti hai, is liye [fetchFreeModels] live list laata hai.
///
/// Docs: https://openrouter.ai/docs
library;

import 'dart:convert';
import 'dart:io';

import 'openai_compatible.dart';
import 'provider.dart';

class OpenRouterProvider extends OpenAICompatibleProvider {
  static const defaultBaseUrl = 'https://openrouter.ai/api/v1';

  /// `openrouter/free` — OpenRouter khud free models me se chunta hai.
  /// Model IDs badalne par bhi code nahi toot-ta.
  static const freeRouterModel = 'openrouter/free';

  OpenRouterProvider({required super.apiKey})
    : super(
        id: 'openrouter',
        label: 'OpenRouter',
        baseUrl: defaultBaseUrl,
        extraHeaders: const {
          'HTTP-Referer': 'https://github.com/Aorigoon/mark-code',
          'X-Title': 'Mark Code',
        },
      );

  /// Live `:free` models ki list — GET /models se, sirf $0 wale.
  /// Free list badalti rehti hai, is liye hardcode par bharosa nahi.
  Future<List<OpenRouterModel>> fetchFreeModels() async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse('$defaultBaseUrl/models'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw ProviderException(
          'OpenRouter /models ${resp.statusCode}',
          resp.statusCode,
        );
      }
      final text = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(text) as Map<String, Object?>;
      final data = decoded['data'] as List? ?? [];
      final free = <OpenRouterModel>[];
      for (final raw in data) {
        final m = raw as Map<String, Object?>;
        final id = m['id'] as String? ?? '';
        if (!id.endsWith(':free')) continue;
        final pricing = m['pricing'] as Map<String, Object?>?;
        free.add(
          OpenRouterModel(
            id: id,
            name: (m['name'] as String?) ?? id,
            contextLength: (m['context_length'] as num?)?.toInt() ?? 0,
            promptPrice: pricing?['prompt'] as String? ?? '0',
          ),
        );
      }
      return free;
    } finally {
      client.close(force: true);
    }
  }
}

class OpenRouterModel {
  final String id;
  final String name;
  final int contextLength;
  final String promptPrice;
  const OpenRouterModel({
    required this.id,
    required this.name,
    required this.contextLength,
    required this.promptPrice,
  });
}
