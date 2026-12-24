/// Provider models ki listing — live fetch + fallback.
///
/// GET /provider ke `models` ke liye: har OpenAI-compatible provider ka
/// `GET {baseUrl}/models` OpenAI shape me list deta hai
/// (`{data: [{id, ...}]}`). OpenRouter ke models me `name` aur
/// `context_length` bhi hota hai. Fetch fail ho (offline / 401 / timeout)
/// to curated fallback list aati hai, taake model picker kabhi khaali
/// na dikhe.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'registry.dart';

/// Model list lane ka tareeqa — production me [fetchProviderModels],
/// tests me fake.
typedef ModelFetcher =
    Future<Map<String, Object?>> Function(ProviderInfo info, {String? apiKey});

/// Ek provider ke models lao — live fetch, fail par fallback.
/// `apiKey` null ho to baghair auth try hota hai (OpenRouter ka /models
/// public hai).
Future<Map<String, Object?>> fetchProviderModels(
  ProviderInfo info, {
  String? apiKey,
}) async {
  if (info.adapter != AdapterType.openAICompatible) {
    return fallbackModels(info.id);
  }
  try {
    final models = await _fetchModels(
      info.baseUrl,
      apiKey,
    ).timeout(const Duration(seconds: 10));
    if (models.isNotEmpty) return models;
  } catch (_) {
    // Neeche fallback.
  }
  return fallbackModels(info.id);
}

Future<Map<String, Object?>> _fetchModels(
  String baseUrl,
  String? apiKey,
) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse('$baseUrl/models'));
    if (apiKey != null && apiKey.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
    }
    final resp = await req.close();
    if (resp.statusCode < 200 || resp.statusCode >= 300) return {};
    final text = await resp.transform(utf8.decoder).join();
    final json = jsonDecode(text) as Map<String, Object?>;
    final data = json['data'] as List?;
    if (data == null) return {};
    final out = <String, Object?>{};
    for (final item in data) {
      if (item is! Map<String, Object?>) continue;
      final id = item['id'] as String?;
      if (id == null || id.isEmpty) continue;
      // OpenRouter: sirf free models list hon, paid kabhi nahi.
      if (baseUrl.contains('openrouter.ai') && !isFreeOpenRouterModel(id)) {
        continue;
      }
      final top = item['top_provider'] as Map<String, Object?>?;
      out[id] = {
        'id': id,
        // Live naam 'Free Models Router' hai — picker me saaf naam do.
        'name': id == 'openrouter/free'
            ? 'OpenRouter Free Router'
            : (item['name'] as String?) ?? _prettyName(id),
        'limit': {
          'context': (item['context_length'] as num?)?.toInt() ?? 0,
          // Asal output limit — 0 rehne par engine chhota default leta tha
          // aur reasoning model ka jawab beech me kat jata tha.
          'output': (top?['max_completion_tokens'] as num?)?.toInt() ?? 0,
        },
      };
    }
    return out;
  } finally {
    client.close();
  }
}

/// `meta-llama/llama-3.3-70b-instruct` → `Meta-llama Llama 3.3 70b Instruct`.
String _prettyName(String id) {
  if (id == 'openrouter/free') return 'OpenRouter Free Router';
  final parts = id.split('/');
  final words = parts.last
      .split(RegExp(r'[-_]'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1));
  final name = words.join(' ');
  if (parts.length > 1) {
    final vendor = parts.first;
    return '${vendor[0].toUpperCase()}${vendor.substring(1)} $name';
  }
  return name;
}

/// OpenRouter free model? (`:free` suffix ya free router).
bool isFreeOpenRouterModel(String id) =>
    id == 'openrouter/free' || id.endsWith(':free');

Map<String, Object?> _modelEntry(String id) => {
  'id': id,
  'name': _prettyName(id),
  'limit': {'context': 0, 'output': 0},
};

/// OpenRouter free fallback chain — free router pehle, phir stable
/// :free slugs. 404/429 par engine isi tartib me khud badalta hai.
const openRouterFreeFallbacks = <String>[
  'openrouter/free',
  'google/gemma-4-26b-a4b-it:free',
  'cohere/north-mini-code:free',
];

/// Curated fallback — fetch fail ho to bhi kuch dikhe. Sirf lambi
/// muddat se stable slugs hain; live fetch hi asal source hai.
Map<String, Object?> fallbackModels(String providerId) {
  const lists = <String, List<String>>{
    'openrouter': openRouterFreeFallbacks,
    'groq': [
      'openai/gpt-oss-120b',
      'openai/gpt-oss-20b',
      'llama-3.3-70b-versatile',
      'qwen/qwen3-32b',
    ],
    'deepseek': ['deepseek-chat', 'deepseek-reasoner'],
    'openai': ['gpt-4o', 'gpt-4o-mini'],
  };
  final ids = lists[providerId];
  if (ids == null) return {};
  return {for (final id in ids) id: _modelEntry(id)};
}
