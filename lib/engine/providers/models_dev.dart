/// Models.dev catalog — OpenCode ka asal models source.
///
/// OpenCode provider ke `/models` endpoint ko call NAHI karta (Copilot,
/// Modal, ChatGPT aur local servers ke ilawa); models ek central catalog
/// **models.dev** se aate hain (`packages/core/src/models-dev.ts`).
/// Ye file wahi catalog laati hai, chat models tak trim karke, taake
/// GET /provider har provider ke saare models dikha sake — baghair har
/// provider ko alag call kiye.
///
/// Payload ~10 MB hai (8,608 chat models, 234 providers), is liye:
/// - fetch **background** me hota hai — pehla /provider jawab kabhi
///   block nahi karta; catalog aate hi agla refresh poori list dikhata hai.
/// - cache **24 ghante** memory me rehta hai (OpenCode 5 min karta hai,
///   lekin phone par data + parse cost ke liye 24h behtar hai).
/// - fail ho to khaali map — live `/models` + fallback tab bhi kaam karte
///   hain, catalog kabhi /provider ko 500 nahi karwata.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// Catalog text lane ka tareeqa — production me HTTP, tests me fake.
typedef CatalogFetcher = Future<String> Function(Uri url);

class ModelsDevCatalog {
  /// OpenCode ka catalog proxy — models.dev ka v2 API, sirf chat models.
  static const catalogUrl =
      'https://models.opencode.ai/experimental/v2.0/api.json?type=chat';

  static const cacheTtl = Duration(hours: 24);

  final CatalogFetcher _fetchText;
  Map<String, Map<String, Object?>> _models = {};
  DateTime? _fetchedAt;
  Future<void>? _inFlight;

  ModelsDevCatalog({CatalogFetcher? fetcher})
    : _fetchText = fetcher ?? _defaultFetch;

  /// Abhi tak load hua catalog (khaali ho sakta hai) — kabhi block nahi karta.
  Map<String, Map<String, Object?>> get current => _models;

  bool get isLoaded => _models.isNotEmpty;

  /// Background refresh trigger karo (pehli dafa ya TTL khatam par).
  /// Khaamoshi se fail hota hai — caller ko kabhi error nahi milta.
  void ensureLoaded() {
    if (_inFlight != null) return;
    if (_fetchedAt != null &&
        DateTime.now().difference(_fetchedAt!) < cacheTtl) {
      return;
    }
    _inFlight = _load().whenComplete(() => _inFlight = null);
  }

  /// Tests ke liye: load khatam hone ka intezar karo.
  Future<void> loadForTest() async {
    ensureLoaded();
    await _inFlight;
  }

  Future<void> _load() async {
    try {
      final text = await _fetchText(
        Uri.parse(catalogUrl),
      ).timeout(const Duration(seconds: 20));
      // 10 MB JSON ka parse main isolate par seconds tak UI freeze kar
      // deta tha (app start par Settings waghera hang lagti thi) — is
      // liye parse background isolate me hota hai.
      final parsed = await Isolate.run(() => parseModelsDevCatalog(text));
      if (parsed.isNotEmpty) {
        _models = parsed;
        _fetchedAt = DateTime.now();
      }
    } catch (_) {
      // Catalog na mila to live /models + fallback kaam karenge.
    }
  }

  static Future<String> _defaultFetch(Uri url) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(url);
      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException('models.dev ${resp.statusCode}');
      }
      return await resp.transform(utf8.decoder).join();
    } finally {
      client.close();
    }
  }
}

/// Catalog JSON ko provider -> modelId -> OpenCode model entry me badlo.
/// Sirf chat models rakhe jate hain; har entry me id/name/limit/
/// capabilities hote hain (wahi shakal jo client parhta hai).
Map<String, Map<String, Object?>> parseModelsDevCatalog(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return {};
  }
  if (decoded is! Map<String, Object?>) return {};
  final out = <String, Map<String, Object?>>{};
  for (final entry in decoded.entries) {
    final providerId = entry.key;
    final provider = entry.value;
    if (provider is! Map<String, Object?>) continue;
    final models = provider['models'];
    if (models is! Map<String, Object?>) continue;
    final trimmed = <String, Object?>{};
    for (final m in models.entries) {
      final model = m.value;
      if (model is! Map<String, Object?>) continue;
      if (model['type'] != null && model['type'] != 'chat') continue;
      final id = (model['id'] as String?) ?? m.key;
      if (id.isEmpty) continue;
      // `~` wali ids models.dev ke "latest" alias hain (38 models) — asal
      // provider in ids ko nahi pehchanta, picker me toot-ti.
      if (id.startsWith('~')) continue;
      final limit = model['limit'] as Map<String, Object?>?;
      final caps = model['capabilities'] as Map<String, Object?>?;
      final tools = caps?['tools'] as Map<String, Object?>?;
      final reasoning = caps?['reasoning'] as Map<String, Object?>?;
      trimmed[id] = {
        'id': id,
        'name': (model['name'] as String?) ?? id,
        'limit': {
          'context': (limit?['context'] as num?)?.toInt() ?? 0,
          'output': (limit?['output'] as num?)?.toInt() ?? 0,
        },
        'capabilities': {
          'reasoning': reasoning?['supported'] == true,
          'toolcall': tools?['supported'] == true,
        },
      };
    }
    if (trimmed.isNotEmpty) out[providerId] = trimmed;
  }
  return out;
}
