/// Custom providers — model (add_provider tool) ya user ke add kiye hue.
///
/// Static registry (239 providers, generated) ke saath merge hote hain:
/// `ProviderRegistry.build` pehle yahan dekhta hai, phir static catalog
/// me. File `<proot-root>/.mark/custom_providers.json` me rehti hai;
/// server start aur `/instance/dispose` par dobara parhi jati hai.
///
/// File ki shakal:
/// ```json
/// {"providers": [{"id": "modal-qwen", "label": "Modal Qwen",
///   "baseUrl": "https://.../v1", "keyEnv": "MODAL_QWEN_API_KEY",
///   "models": ["qwen2.5-7b"]}]}
/// ```
library;

import 'dart:convert';
import 'dart:io';

import 'registry.dart';

class CustomProviders {
  static final _byId = <String, ProviderInfo>{};
  static final _models = <String, List<String>>{};
  static final _keyEnvs = <String, String>{};

  static List<ProviderInfo> get all => _byId.values.toList();
  static ProviderInfo? byId(String id) => _byId[id];
  static List<String> modelsFor(String id) => _models[id] ?? const [];
  static String? keyEnvFor(String id) => _keyEnvs[id];

  /// Tests ke liye — production me sirf load() use hota hai.
  static void clearForTest() {
    _byId.clear();
    _models.clear();
    _keyEnvs.clear();
  }

  static Future<Map<String, Object?>> _readFile(String filePath) async {
    try {
      final f = File(filePath);
      if (!await f.exists()) return {'providers': <Object?>[]};
      final j = jsonDecode(await f.readAsString());
      if (j is Map) return j.cast<String, Object?>();
    } catch (_) {}
    return {'providers': <Object?>[]};
  }

  static Future<void> _writeFile(
    String filePath,
    Map<String, Object?> json,
  ) async {
    final file = File(filePath);
    await file.parent.create(recursive: true);
    final tmp = File('$filePath.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(json),
    );
    await tmp.rename(filePath);
  }

  /// File se parho (start + dispose par). Kharab file = khaali list.
  static Future<void> load(String filePath) async {
    _byId.clear();
    _models.clear();
    _keyEnvs.clear();
    final j = await _readFile(filePath);
    final list = (j['providers'] as List?) ?? const [];
    for (final e in list) {
      if (e is! Map) continue;
      final id = (e['id'] ?? '').toString().trim().toLowerCase();
      final baseUrl = (e['baseUrl'] ?? '').toString().trim();
      if (id.isEmpty || baseUrl.isEmpty) continue;
      final keyEnv = (e['keyEnv'] ?? '').toString().trim();
      _byId[id] = ProviderInfo(
        id: id,
        label: (e['label'] ?? id).toString(),
        baseUrl: baseUrl,
        envVars: keyEnv.isEmpty ? const [] : [keyEnv],
        adapter: AdapterType.openAICompatible,
        keyHint: 'Custom provider (add_provider se add hua).',
      );
      _models[id] = ((e['models'] as List?) ?? const [])
          .map((m) => m.toString())
          .where((m) => m.isNotEmpty)
          .toList();
      if (keyEnv.isNotEmpty) _keyEnvs[id] = keyEnv;
    }
  }

  /// Entry add/update karo (file + memory dono).
  static Future<void> upsert(
    String filePath,
    Map<String, Object?> entry,
  ) async {
    final j = await _readFile(filePath);
    final list = ((j['providers'] as List?) ?? const [])
        .map((e) => e is Map ? Map<String, Object?>.from(e) : null)
        .whereType<Map<String, Object?>>()
        .toList();
    final id = (entry['id'] ?? '').toString();
    list.removeWhere((e) => (e['id'] ?? '').toString() == id);
    list.add(entry);
    await _writeFile(filePath, {'providers': list});
    await load(filePath);
  }

  /// Entry hatao (file + memory dono). Na ho to kuch nahi hota.
  static Future<bool> remove(String filePath, String id) async {
    final j = await _readFile(filePath);
    final list = ((j['providers'] as List?) ?? const [])
        .map((e) => e is Map ? Map<String, Object?>.from(e) : null)
        .whereType<Map<String, Object?>>()
        .toList();
    final before = list.length;
    list.removeWhere((e) => (e['id'] ?? '').toString() == id);
    if (list.length == before) return false;
    await _writeFile(filePath, {'providers': list});
    await load(filePath);
    return true;
  }
}
