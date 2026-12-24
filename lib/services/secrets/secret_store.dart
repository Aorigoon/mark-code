import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../workspace_service.dart';

/// Secrets the user adds for the AI (API keys, tokens). Values are kept
/// encrypted by Android Keystore. For the agent's shell they are exported as
/// environment variables from ~/.mark/secrets.env (mode 600), so commands can
/// use $NAME while the value never appears in the chat.
class SecretStore extends ChangeNotifier {
  SecretStore._();
  static final instance = SecretStore._();

  static const _prefix = 'mui_secret_';
  static const envGuestPath = '/root/.mark/secrets.env';
  static const _sourceLine =
      '[ -f ~/.mark/secrets.env ] && . ~/.mark/secrets.env';

  final _storage = const FlutterSecureStorage();
  final Map<String, String> _values = {};

  /// Website logins (email/username + password from a Login card). They are
  /// typed by the app into the browser (type_secret) and never written to the
  /// Linux file: secrets.env only lists their names as `# browser-only NAME`.
  final Set<String> _browserOnly = {};
  static const _browserOnlyKey = 'mark_browser_only_names';
  bool isBrowserOnly(String name) => _browserOnly.contains(normalize(name));
  bool _loaded = false;

  List<String> get names => _values.keys.toList()..sort();
  bool has(String name) => _values.containsKey(normalize(name));
  String? valueOf(String name) => _values[normalize(name)];

  static String normalize(String name) => name
      .trim()
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9_]'), '_')
      .replaceAll(RegExp(r'^[0-9]+'), '');

  // Desktop (Linux): flutter_secure_storage libsecret/gnome-keyring
  // mangta hai jo har machine par nahi hota. Wahan key ~/Mark/.mark/
  // secrets.json (chmod 600) me rehti hai — connector card se key
  // lagana desktop par bhi lazmi chale.
  bool get _desktop => !Platform.isAndroid;
  File get _desktopFile =>
      File('${Platform.environment['HOME'] ?? ''}/Mark/.mark/secrets.json');

  Future<void> _desktopPersist() async {
    final f = _desktopFile;
    await f.parent.create(recursive: true);
    await f.writeAsString(
      jsonEncode({'values': _values, 'browserOnly': _browserOnly.toList()}),
      flush: true,
    );
    await Process.run('chmod', ['600', f.path]);
  }

  Future<void> load() async {
    if (_loaded) return;
    if (_desktop) {
      try {
        final f = _desktopFile;
        if (await f.exists()) {
          final j = jsonDecode(await f.readAsString()) as Map<String, Object?>;
          final values = j['values'] as Map<String, Object?>? ?? {};
          values.forEach((k, v) => _values[k] = '$v');
          final bo = j['browserOnly'] as List? ?? [];
          _browserOnly.addAll(bo.map((e) => '$e'));
        }
      } catch (_) {}
      _loaded = true;
      await _writeEnv();
      notifyListeners();
      return;
    }
    try {
      final all = await _storage.readAll();
      for (final e in all.entries) {
        if (e.key.startsWith(_prefix))
          _values[e.key.substring(_prefix.length)] = e.value;
        if (e.key == _browserOnlyKey)
          _browserOnly.addAll(e.value.split(',').where((x) => x.isNotEmpty));
      }
      _loaded = true;
      await _writeEnv();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> save(
    String name,
    String value, {
    bool browserOnly = false,
  }) async {
    final n = normalize(name);
    if (n.isEmpty || value.isEmpty) return;
    _values[n] = value;
    final changed = browserOnly ? _browserOnly.add(n) : _browserOnly.remove(n);
    if (_desktop) {
      await _desktopPersist();
    } else {
      await _storage.write(key: '$_prefix$n', value: value);
      if (changed)
        await _storage.write(
          key: _browserOnlyKey,
          value: _browserOnly.join(','),
        );
    }
    await _writeEnv();
    notifyListeners();
  }

  Future<void> delete(String name) async {
    final n = normalize(name);
    _values.remove(n);
    if (_desktop) {
      await _desktopPersist();
    } else {
      await _storage.delete(key: '$_prefix$n');
    }
    await _writeEnv();
    notifyListeners();
  }

  /// Hides any saved value that shows up in text (command output, replies).
  String mask(String text) {
    var t = text;
    for (final v in _values.values) {
      if (v.length >= 6) t = t.replaceAll(v, '••••••');
    }
    return t;
  }

  Future<void> _writeEnv() async {
    try {
      final path = _desktop
          ? '${Platform.environment['HOME'] ?? ''}/Mark/.mark/secrets.env'
          : await WorkspaceService.hostPath(envGuestPath);
      final f = File(path);
      await f.parent.create(recursive: true);
      final b = StringBuffer(
        '# Written by Mark. Values are stored encrypted on the phone.\n',
      );
      for (final e in _values.entries) {
        if (e.key.startsWith('PAUSED__')) continue;
        if (_browserOnly.contains(e.key)) {
          b.writeln('# browser-only ${e.key}');
          continue;
        }
        b.writeln("export ${e.key}='${e.value.replaceAll("'", "'\\''")}'");
      }
      await f.writeAsString(b.toString(), flush: true);
      // The file used to live at ~/.mui/secrets.env: remove that old copy.
      if (!_desktop) {
        try {
          final old = File(
            await WorkspaceService.hostPath('/root/.mui/secrets.env'),
          );
          if (await old.exists()) await old.delete();
        } catch (_) {}
      }
      await Process.run('chmod', ['600', path]);
      for (final rc in ['/root/.bashrc', '/root/.profile']) {
        final r = File(
          _desktop
              ? '${Platform.environment['HOME'] ?? ''}/${rc.split('/').last}'
              : await WorkspaceService.hostPath(rc),
        );
        final cur = await r.exists() ? await r.readAsString() : '';
        if (!cur.contains(_sourceLine))
          await r.writeAsString('$cur\n$_sourceLine\n');
      }
    } catch (_) {}
  }
}
