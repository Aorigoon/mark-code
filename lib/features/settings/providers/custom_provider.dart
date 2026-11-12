import '../../../services/opencode/mark_brain.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart';
import '../../../services/bootstrap_service.dart';
import '../../../services/opencode/models/models.dart';
import '../../agent/state/agent_controller.dart';

/// One hand-added OpenAI-compatible provider (Modal, vLLM, LM Studio...).
class CustomProvider {
  final String id;
  final String name;
  final String baseUrl;

  /// Model id -> display name.
  final Map<String, String> models;
  const CustomProvider({required this.id, required this.name, required this.baseUrl, required this.models});
}

/// Reads and writes `provider.<id>` in `~/.config/opencode/opencode.json`
/// (`@ai-sdk/openai-compatible`). The key lives in `~/.mui/keys/<id>`
/// (chmod 600) and the config only holds a `{file:...}` reference, so the
/// key is never written in plain text in the config or a log. Every other
/// key in the file (`mcp`, other providers, ...) is kept as it is.
class CustomProviders {
  static const _configRel = '.config/opencode/opencode.json';
  static const _sdk = '@ai-sdk/openai-compatible';
  static final idPattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

  static Future<String> _home() async => (await BootstrapService.bootstrap()).homePath;
  static Future<File> _config() async => File('${await _home()}/$_configRel');
  static Future<File> _keyFile(String id) async => File('${await _home()}/.mui/keys/$id');

  /// The guest path the engine reads the key from.
  static String _keyRef(String id) => '{file:/root/.mui/keys/$id}';

  static Future<Json> _read() async {
    final f = await _config();
    if (!await f.exists()) return {r'$schema': 'https://opencode.ai/config.json'};
    final text = await f.readAsString();
    if (text.trim().isEmpty) return {r'$schema': 'https://opencode.ai/config.json'};
    final v = jsonDecode(text); // throws on broken JSON: never overwrite a file we cannot read
    if (v is! Map) throw const FormatException('The Mark config file is not a JSON object.');
    return Map<String, dynamic>.from(v);
  }

  static Future<void> _write(Json config) async {
    final text = const JsonEncoder.withIndent('  ').convert(config);
    jsonDecode(text); // validate before touching the file
    final f = await _config();
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(f.path);
  }

  static Future<List<CustomProvider>> list() async {
    final Json config;
    try {
      config = await _read();
    } catch (_) {
      return const [];
    }
    final out = <CustomProvider>[];
    asJson(config['provider']).forEach((id, v) {
      final p = asJson(v);
      if (asString(p['npm']) != _sdk) return;
      out.add(CustomProvider(
        id: id,
        name: asString(p['name']).isEmpty ? id : asString(p['name']),
        baseUrl: MarkBrain.unwrap(asString(asJson(p['options'])['baseURL'])),
        models: {for (final e in asJson(p['models']).entries) e.key: asString(asJson(e.value)['name'], e.key)},
      ));
    });
    return out;
  }

  static Future<bool> isCustom(String id) async => (await list()).any((p) => p.id == id);

  static Future<void> save(CustomProvider p, {String? apiKey}) async {
    if (!idPattern.hasMatch(p.id)) throw const FormatException('Provider ID: lowercase letters, numbers and dashes.');
    final config = await _read();
    final providers = Map<String, dynamic>.from(asJson(config['provider']));
    final old = asJson(providers[p.id]);
    providers[p.id] = {
      ...old, // keep anything the user added by hand (headers, limits...)
      'npm': _sdk,
      'name': p.name,
      'options': {...asJson(old['options']), 'baseURL': p.baseUrl, 'apiKey': _keyRef(p.id)},
      'models': {
        for (final e in p.models.entries) e.key: {...asJson(asJson(old['models'])[e.key]), 'name': e.value},
      },
    };
    config['provider'] = providers;
    final key = await _keyFile(p.id);
    if (apiKey != null && apiKey.isNotEmpty) {
      await key.parent.create(recursive: true);
      await key.writeAsString(apiKey, flush: true);
    } else if (!await key.exists()) {
      // A server without auth: the SDK still sends a header.
      await key.parent.create(recursive: true);
      await key.writeAsString('none', flush: true);
    }
    await _chmod600(key);
    await _write(config);
    await _reload();
  }

  static Future<void> delete(String id) async {
    final config = await _read();
    final providers = Map<String, dynamic>.from(asJson(config['provider']))..remove(id);
    if (providers.isEmpty) {
      config.remove('provider');
    } else {
      config['provider'] = providers;
    }
    await _write(config);
    final key = await _keyFile(id);
    if (await key.exists()) await key.delete();
    await _reload();
  }

  static Future<void> _chmod600(File f) async {
    try {
      await Process.run('chmod', ['600', f.path]);
    } catch (_) {}
  }

  /// The engine reads its config only at start: reload it now, and leave the
  /// flag too so a busy engine reloads after its turn.
  static Future<void> _reload() async {
    try {
      final flag = File('${await _home()}/.mui/reload-engine');
      await flag.parent.create(recursive: true);
      await flag.writeAsString(DateTime.now().toIso8601String());
    } catch (_) {}
    final agent = AgentController.instance;
    try {
      await agent.client.disposeInstance();
    } catch (_) {}
    try {
      await agent.refreshCatalog();
    } catch (_) {}
  }

  /// GET <baseURL>/models with the key. Returns the model IDs it lists.
  static Future<List<String>> test(String baseUrl, String apiKey) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await http.getUrl(Uri.parse('$baseUrl/models'));
      if (apiKey.isNotEmpty) req.headers.set('Authorization', 'Bearer $apiKey');
      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 401 || res.statusCode == 403) throw const HttpException('Wrong API key (the server said no).');
      if (res.statusCode == 404) throw const HttpException('Nothing at /models. Check the URL ends with /v1.');
      if (res.statusCode >= 400) throw HttpException('Server answered ${res.statusCode}.');
      final data = asJson(jsonDecode(body))['data'];
      return [if (data is List) for (final m in data) asString(asJson(m)['id'])].where((s) => s.isNotEmpty).toList();
    } on TimeoutException {
      throw const HttpException('No answer in 60 s. A Modal app may still be waking up: try again.');
    } on SocketException {
      throw const HttpException('Could not reach that URL.');
    } on FormatException {
      throw const HttpException('The server did not answer like an OpenAI API.');
    } finally {
      http.close(force: true);
    }
  }
}

/// Opens the add page (or the edit page for [existing]); true when saved or deleted.
Future<bool> showCustomProviderPage(BuildContext context, {CustomProvider? existing, Set<String> takenIds = const {}}) async {
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (_) => CustomProviderScreen(existing: existing, takenIds: takenIds)),
  );
  return ok ?? false;
}

class CustomProviderScreen extends StatefulWidget {
  final CustomProvider? existing;

  /// Provider IDs already in use (built-in or custom).
  final Set<String> takenIds;
  const CustomProviderScreen({super.key, this.existing, this.takenIds = const {}});

  @override
  State<CustomProviderScreen> createState() => _CustomProviderScreenState();
}

class _ModelRow {
  final id = TextEditingController();
  final name = TextEditingController();
  void dispose() {
    id.dispose();
    name.dispose();
  }
}

class _CustomProviderScreenState extends State<CustomProviderScreen> {
  final _id = TextEditingController();
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _key = TextEditingController();
  final _models = <_ModelRow>[];
  bool _hidden = true;
  bool _busy = false;
  bool _idTouched = false;
  String? _error;
  String? _ok;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _id.text = e.id;
      _name.text = e.name;
      _url.text = e.baseUrl;
      for (final m in e.models.entries) {
        _models.add(_ModelRow()
          ..id.text = m.key
          ..name.text = m.value);
      }
    }
    if (_models.isEmpty) _models.add(_ModelRow());
    _name.addListener(() {
      if (!_editing && !_idTouched) _id.text = _slug(_name.text);
    });
  }

  @override
  void dispose() {
    for (final c in [_id, _name, _url, _key]) {
      c.dispose();
    }
    for (final m in _models) {
      m.dispose();
    }
    super.dispose();
  }

  static String _slug(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

  String get _baseUrl => _url.text.trim().replaceAll(RegExp(r'/+$'), '');

  void _status({String? error, String? ok}) => setState(() {
    _error = error;
    _ok = ok;
  });

  Future<void> _test() async {
    if (!_baseUrl.startsWith('http')) return _status(error: 'Base URL should start with https://');
    setState(() => _busy = true);
    try {
      final ids = await CustomProviders.test(_baseUrl, _key.text.trim());
      // Fill the model list when it is still empty.
      if (ids.isNotEmpty && _models.every((m) => m.id.text.trim().isEmpty)) {
        for (final m in _models) {
          m.dispose();
        }
        _models
          ..clear()
          ..addAll(ids.take(5).map((id) => _ModelRow()..id.text = id));
      }
      _status(ok: ids.isEmpty ? 'Connected.' : 'Connected. Models: ${ids.take(3).join(', ')}${ids.length > 3 ? '…' : ''}');
    } catch (e) {
      _status(error: e is HttpException ? e.message : 'Test failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final id = _id.text.trim();
    final models = <String, String>{
      for (final m in _models)
        if (m.id.text.trim().isNotEmpty) m.id.text.trim(): m.name.text.trim().isEmpty ? m.id.text.trim() : m.name.text.trim(),
    };
    String? err;
    if (_name.text.trim().isEmpty) {
      err = 'Give it a display name.';
    } else if (!CustomProviders.idPattern.hasMatch(id)) {
      err = 'Provider ID: lowercase letters, numbers and dashes (like modal-qwen).';
    } else if (!_baseUrl.startsWith('http')) {
      err = 'Base URL should start with https:// and usually ends with /v1.';
    } else if (models.isEmpty) {
      err = 'Add at least one model ID.';
    } else if (!_editing && widget.takenIds.contains(id)) {
      err = 'A provider called "$id" already exists. Pick another ID.';
    }
    if (err != null) return _status(error: err);
    setState(() => _busy = true);
    try {
      await CustomProviders.save(
        CustomProvider(id: id, name: _name.text.trim(), baseUrl: _baseUrl, models: models),
        apiKey: _key.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _status(error: 'Could not save: ${e is FormatException ? e.message : e}');
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    setState(() => _busy = true);
    try {
      await CustomProviders.delete(widget.existing!.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _status(error: 'Could not delete: $e');
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
    child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textSecondary)),
  );

  @override
  Widget build(BuildContext context) {
    return MuiPage(
      title: _editing ? widget.existing!.name : 'Add provider',
      subtitle: 'Any OpenAI-compatible API: Modal, vLLM, LM Studio, Ollama.',
      padding: const EdgeInsets.symmetric(horizontal: 18),
      children: [
        _label('Display name'),
        TextField(controller: _name, decoration: const InputDecoration(hintText: 'Modal Qwen3-Coder')),
        _label('Provider ID'),
        TextField(
          controller: _id,
          enabled: !_editing,
          autocorrect: false,
          onChanged: (_) => _idTouched = true,
          decoration: const InputDecoration(hintText: 'modal-qwen'),
        ),
        _label('Base URL'),
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(hintText: 'https://workspace--app-server.modal.run/v1'),
        ),
        _label('API key'),
        TextField(
          controller: _key,
          obscureText: _hidden,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: _editing ? 'Saved. Type a new one to replace it' : 'Leave empty if it needs none',
            suffixIcon: IconButton(
              icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
          ),
        ),
        _label('Models'),
        for (var i = 0; i < _models.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _models[i].id,
                  autocorrect: false,
                  decoration: const InputDecoration(hintText: 'Model ID'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(controller: _models[i].name, decoration: const InputDecoration(hintText: 'Name')),
              ),
              if (_models.length > 1)
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => setState(() => _models.removeAt(i).dispose()),
                ),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _models.add(_ModelRow())),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add model'),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: AppColors.danger, height: 1.35)),
        ],
        if (_ok != null) ...[
          const SizedBox(height: 8),
          Text(_ok!, style: TextStyle(color: AppColors.textSecondary, height: 1.35)),
        ],
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: SizedBox(
              height: 52,
              child: OutlinedButton(onPressed: _busy ? null : _test, child: const Text('Test connection')),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 52,
              child: FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Working…' : 'Save')),
            ),
          ),
        ]),
        if (_editing) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: TextButton(
              onPressed: _busy ? null : _delete,
              child: const Text('Delete provider', style: TextStyle(color: AppColors.danger)),
            ),
          ),
        ],
      ],
    );
  }
}
