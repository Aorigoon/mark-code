import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/secrets/secret_store.dart';
import 'connector_registry.dart';

/// An app the user connected with a key from a Secret box (`request_secret`
/// with `app`/`domain`), for services Mui has no built-in account for.
/// Only the env var names are kept here; the values live in [SecretStore].
class CustomAccount {
  final String name;
  final String domain;
  final List<String> envVars;

  /// Cached logo file in app storage; null until downloaded (or when both
  /// favicon sources failed, then a letter avatar is shown).
  final String? logoPath;
  final DateTime added;

  const CustomAccount({
    required this.name,
    required this.domain,
    required this.envVars,
    required this.added,
    this.logoPath,
  });

  String get id => CustomAccountStore.idFor(name);

  CustomAccount copyWith({List<String>? envVars, String? domain, String? logoPath, bool clearLogo = false}) =>
      CustomAccount(
        name: name,
        domain: domain ?? this.domain,
        envVars: envVars ?? this.envVars,
        added: added,
        logoPath: clearLogo ? null : (logoPath ?? this.logoPath),
      );

  Map<String, Object?> toJson() => {
    'name': name,
    'domain': domain,
    'envVars': envVars,
    'logoPath': logoPath,
    'added': added.toIso8601String(),
  };

  static CustomAccount? fromJson(Object? j) {
    if (j is! Map) return null;
    final name = (j['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    return CustomAccount(
      name: name,
      domain: (j['domain'] ?? '').toString(),
      envVars: [for (final v in (j['envVars'] as List? ?? const [])) v.toString()],
      logoPath: j['logoPath'] as String?,
      added: DateTime.tryParse((j['added'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

/// Custom accounts, persisted as JSON in shared preferences.
class CustomAccountStore extends ChangeNotifier {
  CustomAccountStore._();
  static final instance = CustomAccountStore._();

  static const _prefsKey = 'mui_custom_accounts_v1';

  final List<CustomAccount> _items = [];
  bool _loaded = false;

  /// Accounts not shadowed by a built-in connector, newest first.
  List<CustomAccount> get accounts => [
    for (final a in _items)
      if (!isBuiltIn(a.name)) a,
  ]..sort((a, b) => b.added.compareTo(a.added));

  static String idFor(String name) => name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

  /// True when Mui has a built-in connector with this name; the built-in
  /// one is used instead of a custom account.
  static bool isBuiltIn(String name) {
    final id = idFor(name);
    final compact = id.replaceAll('-', '');
    return ConnectorRegistry.all.any(
      (c) =>
          idFor(c.name) == id ||
          c.id.toLowerCase() == id ||
          c.id.toLowerCase() == compact ||
          idFor(c.name).replaceAll('-', '') == compact,
    );
  }

  /// Turns "https://www.youtube.com/watch" into "youtube.com".
  static String cleanDomain(String raw) {
    var d = raw.trim().toLowerCase();
    d = d.replaceFirst(RegExp(r'^[a-z]+://'), '');
    d = d.split('/').first.split('?').first.split('#').first;
    d = d.replaceFirst(RegExp(r':\d+$'), '');
    if (d.startsWith('www.')) d = d.substring(4);
    return RegExp(r'^[a-z0-9.-]+\.[a-z]{2,}$').hasMatch(d) ? d : '';
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null) {
        for (final j in (jsonDecode(raw) as List)) {
          final a = CustomAccount.fromJson(j);
          if (a != null) _items.add(a);
        }
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode([for (final a in _items) a.toJson()]));
    } catch (_) {}
  }

  CustomAccount? byName(String name) {
    final id = idFor(name);
    for (final a in _items) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Adds or updates an account after the user saved its key. Does nothing
  /// for names that match a built-in connector. The logo is fetched once.
  Future<CustomAccount?> register({required String name, String? domain, required List<String> envVars}) async {
    await load();
    final clean = name.trim();
    if (clean.isEmpty || isBuiltIn(clean)) return null;
    final d = cleanDomain(domain ?? '');
    final vars = [for (final v in envVars) SecretStore.normalize(v)].where((v) => v.isNotEmpty).toList();
    final i = _items.indexWhere((a) => a.id == idFor(clean));
    CustomAccount a;
    if (i >= 0) {
      final old = _items[i];
      a = old.copyWith(
        envVars: {...old.envVars, ...vars}.toList(),
        domain: d.isEmpty ? old.domain : d,
        clearLogo: d.isNotEmpty && d != old.domain,
      );
      _items[i] = a;
    } else {
      a = CustomAccount(name: clean, domain: d, envVars: vars, added: DateTime.now());
      _items.add(a);
    }
    await _persist();
    notifyListeners();
    if (a.logoPath == null && a.domain.isNotEmpty) _fetchLogo(a).ignore();
    return a;
  }

  /// Deletes the account, its secrets (secure store and ~/.mark/secrets.env)
  /// and its cached logo.
  Future<void> remove(CustomAccount a) async {
    for (final v in a.envVars) {
      await SecretStore.instance.delete(v);
    }
    _items.removeWhere((x) => x.id == a.id);
    await _persist();
    final logo = a.logoPath;
    if (logo != null) {
      try {
        await File(logo).delete();
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Logo sources, tried in order.
  static List<Uri> logoSources(String domain) => [
    Uri.parse('https://www.google.com/s2/favicons?domain=$domain&sz=128'),
    Uri.parse('https://icons.duckduckgo.com/ip3/$domain.ico'),
  ];

  @visibleForTesting
  static Future<Directory> Function()? debugLogoDir;

  Future<void> _fetchLogo(CustomAccount a) async {
    final dir =
        await (debugLogoDir ?? () async => Directory('${(await getApplicationSupportDirectory()).path}/app_logos'))();
    await dir.create(recursive: true);
    for (final (i, uri) in logoSources(a.domain).indexed) {
      final bytes = await _download(uri);
      if (bytes == null) continue;
      final f = File('${dir.path}/${a.domain}${i == 0 ? '.png' : '.ico'}');
      await f.writeAsBytes(bytes, flush: true);
      final idx = _items.indexWhere((x) => x.id == a.id);
      if (idx < 0) return;
      _items[idx] = _items[idx].copyWith(logoPath: f.path);
      await _persist();
      notifyListeners();
      return;
    }
  }

  static Future<Uint8List?> _download(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final type = res.headers.contentType?.mimeType ?? '';
      final b = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 12))) {
        b.add(chunk);
        if (b.length > 512 * 1024) return null;
      }
      final bytes = b.takeBytes();
      if (bytes.length < 64) return null;
      if (type.isNotEmpty && !type.startsWith('image/') && type != 'application/octet-stream') return null;
      return bytes;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Tests: replaces the stored list.
  @visibleForTesting
  void debugSet(List<CustomAccount> items) {
    _items
      ..clear()
      ..addAll(items);
    _loaded = true;
    notifyListeners();
  }
}
