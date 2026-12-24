/// MCP client (Model Context Protocol) — Streamable HTTP transport.
///
/// Remote MCP servers se baat karta hai (opencode.json ki `mcp` key se
/// config parhta hai): initialize → tools/list → tools/call. Response
/// JSON ya SSE dono ho sakti hai — dono parse hote hain.
///
/// Local (stdio) servers `mcp_stdio.dart` me hain; OAuth
/// `mcp_oauth.dart` me. Dono transports [McpConnection] interface
/// implement karte hain.
///
/// Secrets config file me kabhi plaintext nahi rehte: values me
/// `{env:NAME}` (canonical, OpenCode bhi samajhta hai) ya purana
/// `{secret:NAME}` reference likha jata hai, aur connect ke waqt
/// [SecretResolver] (app layer me SecretStore / Android Keystore) se
/// resolve hota hai. Purani plaintext entries
/// [McpConfig.migratePlaintextSecrets] secure storage me le jata hai.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class McpException implements Exception {
  final String message;

  /// HTTP status (remote transport) — 401 par OAuth flow chalta hai.
  final int? statusCode;

  /// 401 ke saath aaya `WWW-Authenticate` header (resource_metadata).
  final String? wwwAuthenticate;

  McpException(this.message, {this.statusCode, this.wwwAuthenticate});

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'MCP: $message';
}

/// Secret ki value secure storage se parho (naam → value, null = nahi).
typedef SecretResolver = Future<String?> Function(String name);

/// Secret secure storage me save karo (migration + OAuth tokens).
typedef SecretSaver = Future<void> Function(String name, String value);

/// Config value me secret reference: `{env:NAME}` ya `{secret:NAME}`.
final RegExp mcpSecretRefRe = RegExp(r'\{(?:env|secret):([A-Za-z0-9_]+)\}');

bool mcpHasSecretRef(String value) => mcpSecretRefRe.hasMatch(value);

/// Saare references resolve karo. Na mile to [McpException] — naam
/// batata hai, value kabhi nahi. Pehle secure storage, phir process
/// environment (desktop par env var se bhi chalta hai).
Future<String> resolveMcpSecretRefs(
  String value,
  SecretResolver? resolver, {
  bool urlEncode = false,
}) async {
  var out = value;
  for (final m in mcpSecretRefRe.allMatches(value)) {
    final name = m.group(1)!;
    var secret = await resolver?.call(name);
    secret ??= Platform.environment[name];
    if (secret == null || secret.isEmpty) {
      throw McpException(
        'Secret "$name" save nahi hai — pehle request_secret se save '
        'karwao, phir server dobara connect karo.',
      );
    }
    out = out.replaceAll(
      m.group(0)!,
      urlEncode ? Uri.encodeComponent(secret) : secret,
    );
  }
  return out;
}

class McpServerConfig {
  final String name;
  final String type; // 'remote' | 'local'
  final String? url;
  final Map<String, String> headers;
  final List<String> command;
  final Map<String, String> environment;
  final Duration timeout;

  /// Config `enabled` — false ho to server connect nahi hota.
  final bool enabled;

  /// Remote OAuth: config `oauth: false` band karta hai; object ho to
  /// clientId/clientSecret/scope wahan se aate hain (na hon to dynamic
  /// client registration hota hai).
  final bool oauthEnabled;
  final String? oauthClientId;
  final String? oauthClientSecret;
  final String? oauthScope;

  const McpServerConfig({
    required this.name,
    required this.type,
    this.url,
    this.headers = const {},
    this.command = const [],
    this.environment = const {},
    this.timeout = const Duration(seconds: 30),
    this.enabled = true,
    this.oauthEnabled = true,
    this.oauthClientId,
    this.oauthClientSecret,
    this.oauthScope,
  });

  bool get isRemote => type == 'remote';
  bool get isLocal => type == 'local';

  /// Headers me pehle se Authorization hai to OAuth nahi chahiye.
  bool get hasAuthHeader =>
      headers.keys.any((k) => k.toLowerCase() == 'authorization');

  McpServerConfig copyWith({
    String? url,
    Map<String, String>? headers,
    Map<String, String>? environment,
    String? oauthClientSecret,
  }) => McpServerConfig(
    name: name,
    type: type,
    url: url ?? this.url,
    headers: headers ?? this.headers,
    command: command,
    environment: environment ?? this.environment,
    timeout: timeout,
    enabled: enabled,
    oauthEnabled: oauthEnabled,
    oauthClientId: oauthClientId,
    oauthClientSecret: oauthClientSecret ?? this.oauthClientSecret,
    oauthScope: oauthScope,
  );

  static McpServerConfig fromJson(String name, Map<String, Object?> j) {
    Map<String, String> strMap(Object? v) {
      final out = <String, String>{};
      if (v is Map) {
        for (final e in v.entries) {
          out[e.key.toString()] = e.value.toString();
        }
      }
      return out;
    }

    final cmd = j['command'];
    final oauth = j['oauth'];
    final oauthMap = oauth is Map ? oauth : const {};
    return McpServerConfig(
      name: name,
      type: (j['type'] ?? 'remote').toString(),
      url: (j['url'] as String?)?.trim(),
      headers: strMap(j['headers']),
      command: cmd is List
          ? cmd.map((c) => c.toString()).toList()
          : (cmd is String ? [cmd] : const []),
      environment: strMap(j['environment']),
      timeout: Duration(milliseconds: (j['timeout'] as num?)?.toInt() ?? 30000),
      enabled: j['enabled'] != false,
      oauthEnabled: oauth != false,
      oauthClientId: (oauthMap['clientId'] as String?)?.trim(),
      oauthClientSecret: (oauthMap['clientSecret'] as String?)?.trim(),
      oauthScope: (oauthMap['scope'] as String?)?.trim(),
    );
  }
}

class McpToolDef {
  final String name;
  final String description;
  final Map<String, Object?> inputSchema;
  const McpToolDef({
    required this.name,
    required this.description,
    required this.inputSchema,
  });

  static McpToolDef fromJson(Map<dynamic, dynamic> t) {
    final schema = t['inputSchema'];
    return McpToolDef(
      name: (t['name'] ?? '').toString(),
      description: (t['description'] ?? '').toString(),
      inputSchema: schema is Map
          ? schema.cast<String, Object?>()
          : const {'type': 'object', 'properties': {}},
    );
  }
}

/// Ek MCP server se connection — HTTP ho ya stdio, upar wali layer
/// (McpManager/McpTool) ko farq nahi parta.
abstract class McpConnection {
  bool get isInitialized;
  Future<void> initialize();
  Future<List<McpToolDef>> listTools();

  /// Tool call — text content jor kar wapas (image/audio content ka
  /// note likha jata hai, data nahi).
  Future<String> callTool(String name, Map<String, Object?> args);
  void close();
}

/// Tool call ke result se text nikalo — dono transports ka shared hissa.
String mcpToolResultText(Map<String, Object?> res) {
  final content = (res['content'] as List?) ?? const [];
  final parts = <String>[];
  for (final c in content) {
    if (c is! Map) continue;
    final type = (c['type'] ?? '').toString();
    if (type == 'text') {
      parts.add((c['text'] ?? '').toString());
    } else {
      parts.add('[$type content]');
    }
  }
  // structuredContent ho aur text na ho to wahi dikhao.
  if (parts.isEmpty && res['structuredContent'] != null) {
    parts.add(jsonEncode(res['structuredContent']));
  }
  if (res['isError'] == true) {
    throw McpException(parts.join('\n'));
  }
  return parts.join('\n');
}

/// Ek remote MCP server se JSON-RPC connection (Streamable HTTP).
class McpClient implements McpConnection {
  final McpServerConfig config;
  final HttpClient _http = HttpClient();
  String? _sessionId;
  int _id = 0;
  bool _initialized = false;

  /// OAuth access token — Authorization header config me na ho to ye
  /// `Bearer` ban kar jata hai.
  String? bearerToken;

  /// 401 aaye to naya token lao (refresh / dobara auth). Null wapas
  /// aaye to asal 401 error hi throw hota hai. Ek request par ek hi
  /// retry hoti hai.
  Future<String?> Function()? onUnauthorized;

  McpClient(this.config);

  @override
  bool get isInitialized => _initialized;

  /// initialize + notifications/initialized. Session id save hoti hai.
  @override
  Future<void> initialize() async {
    if (!config.isRemote || config.url == null || config.url!.isEmpty) {
      throw McpException('Server "${config.name}" remote nahi hai.');
    }
    await _rpc('initialize', {
      'protocolVersion': '2025-03-26',
      'capabilities': {},
      'clientInfo': {'name': 'Mark', 'version': '1.0.0'},
    });
    // Notification — jawab ka intezar nahi.
    unawaited(_rpc('notifications/initialized', {}, notification: true));
    _initialized = true;
  }

  @override
  Future<List<McpToolDef>> listTools() async {
    final res = await _rpc('tools/list', {});
    final tools = (res['tools'] as List?) ?? const [];
    return tools.whereType<Map>().map(McpToolDef.fromJson).toList();
  }

  @override
  Future<String> callTool(String name, Map<String, Object?> args) async {
    final res = await _rpc('tools/call', {'name': name, 'arguments': args});
    return mcpToolResultText(res);
  }

  @override
  void close() {
    _http.close(force: true);
  }

  Future<Map<String, Object?>> _rpc(
    String method,
    Map<String, Object?> params, {
    bool notification = false,
  }) async {
    try {
      return await _rpcOnce(method, params, notification: notification);
    } on McpException catch (e) {
      // Token expire ho gaya ho to ek dafa refresh karke dobara.
      if (!e.isUnauthorized || notification || onUnauthorized == null) {
        rethrow;
      }
      final token = await onUnauthorized!();
      if (token == null || token.isEmpty) rethrow;
      bearerToken = token;
      return _rpcOnce(method, params, notification: notification);
    }
  }

  Future<Map<String, Object?>> _rpcOnce(
    String method,
    Map<String, Object?> params, {
    bool notification = false,
  }) async {
    final id = notification ? null : ++_id;
    final body = <String, Object?>{
      'jsonrpc': '2.0',
      'method': method,
      'params': params,
    };
    if (id != null) body['id'] = id;
    final req = await _http.postUrl(Uri.parse(config.url!));
    req.headers.contentType = ContentType.json;
    req.headers.set('Accept', 'application/json, text/event-stream');
    for (final e in config.headers.entries) {
      req.headers.set(e.key, e.value);
    }
    if (bearerToken != null &&
        bearerToken!.isNotEmpty &&
        !config.hasAuthHeader) {
      req.headers.set('Authorization', 'Bearer $bearerToken');
    }
    if (_sessionId != null) {
      req.headers.set('Mcp-Session-Id', _sessionId!);
    }
    req.write(jsonEncode(body));
    final res = await req.close().timeout(config.timeout);
    final session = res.headers.value('mcp-session-id');
    if (session != null && session.isNotEmpty) _sessionId = session;
    final text = await res.transform(utf8.decoder).join();
    if (notification) return const {};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw McpException(
        'HTTP ${res.statusCode} from ${config.name}: '
        '${text.length > 300 ? text.substring(0, 300) : text}',
        statusCode: res.statusCode,
        wwwAuthenticate: res.headers.value('www-authenticate'),
      );
    }
    final json = _parseResponse(text, id);
    final error = json['error'];
    if (error is Map) {
      throw McpException((error['message'] ?? 'Unknown MCP error').toString());
    }
    final result = json['result'];
    if (result is Map) return result.cast<String, Object?>();
    return const {};
  }

  /// JSON ya SSE response parse karo — id match karne wala JSON-RPC
  /// jawab dhoondho.
  static Map<String, Object?> _parseResponse(String text, int? id) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const {};
    if (!trimmed.contains('data:')) {
      final j = jsonDecode(trimmed);
      if (j is Map) return j.cast<String, Object?>();
      return const {};
    }
    Map<String, Object?>? fallback;
    for (final line in trimmed.split('\n')) {
      final t = line.trim();
      if (!t.startsWith('data:')) continue;
      final data = t.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') continue;
      try {
        final j = jsonDecode(data);
        if (j is! Map) continue;
        final m = j.cast<String, Object?>();
        fallback ??= m;
        if (id != null && m['id'] == id) return m;
      } catch (_) {}
    }
    return fallback ?? const {};
  }
}

/// opencode.json ki `mcp` key — parhna + likhna + plaintext migration.
class McpConfig {
  static Future<Map<String, Object?>> _read(String configPath) async {
    try {
      final f = File(configPath);
      if (!await f.exists()) return {};
      final j = jsonDecode(await f.readAsString());
      if (j is Map) return j.cast<String, Object?>();
    } catch (_) {}
    return {};
  }

  static Future<void> _write(
    String configPath,
    Map<String, Object?> json,
  ) async {
    final file = File(configPath);
    await file.parent.create(recursive: true);
    final tmp = File('$configPath.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(json));
    await tmp.rename(configPath);
  }

  static Future<Map<String, McpServerConfig>> load(String configPath) async {
    final j = await _read(configPath);
    final mcp = j['mcp'];
    if (mcp is! Map) return {};
    final out = <String, McpServerConfig>{};
    for (final e in mcp.entries) {
      final name = e.key.toString();
      if (e.value is Map) {
        out[name] = McpServerConfig.fromJson(
          name,
          (e.value as Map).cast<String, Object?>(),
        );
      }
    }
    return out;
  }

  static Future<void> upsert(
    String configPath,
    String name,
    Map<String, Object?> entry,
  ) async {
    final j = await _read(configPath);
    final mcp = (j['mcp'] is Map)
        ? Map<String, Object?>.from(j['mcp'] as Map)
        : <String, Object?>{};
    mcp[name] = entry;
    j['mcp'] = mcp;
    await _write(configPath, j);
  }

  static Future<bool> remove(String configPath, String name) async {
    final j = await _read(configPath);
    final mcp = j['mcp'];
    if (mcp is! Map || !mcp.containsKey(name)) return false;
    mcp.remove(name);
    await _write(configPath, j);
    return true;
  }

  /// Purani plaintext entries secure storage me le jao.
  ///
  /// Jo header/environment values credential lagti hain (Authorization
  /// Bearer/Basic, ya key/token/secret/password naam wali lambi
  /// values), URL ke query params, aur oauth.clientSecret — sab
  /// [saver] se secure storage me save hokar config me `{env:NAME}`
  /// reference ban jate hain. Reference wali values chhooti nahi.
  /// Wapas: kitni values migrate huin. Koi value log/output me nahi
  /// aati.
  ///
  /// shortcut: pehchan naam + lambai se hai — chhoti ya ajeeb naam
  /// wali plaintext value reh sakti hai; aisi entry user ko khud
  /// {env:NAME} se badalni hogi.
  static Future<int> migratePlaintextSecrets(
    String configPath,
    SecretSaver saver,
  ) async {
    final j = await _read(configPath);
    final mcp = j['mcp'];
    if (mcp is! Map) return 0;
    var migrated = 0;
    final usedNames = <String, String>{};

    Future<String> stash(String server, String key, String secret) async {
      var name = 'MCP_${server}_$key'
          .toUpperCase()
          .replaceAll(RegExp(r'[^A-Z0-9_]'), '_')
          .replaceAll(RegExp(r'_+'), '_');
      var n = 2;
      while (usedNames.containsKey(name) && usedNames[name] != secret) {
        name = '${name}_${n++}';
      }
      usedNames[name] = secret;
      await saver(name, secret);
      migrated++;
      return '{env:$name}';
    }

    bool looksSecretKey(String key) {
      final k = key.toLowerCase().replaceAll(RegExp(r'[-_]'), '');
      return k == 'key' ||
          k.endsWith('key') ||
          k.contains('token') ||
          k.contains('secret') ||
          k.contains('password') ||
          k.contains('passwd') ||
          k.contains('authorization') ||
          k.contains('credential') ||
          k == 'auth';
    }

    Future<String> migrateValue(String server, String key, String value) async {
      if (mcpHasSecretRef(value)) return value;
      final bearer = RegExp(
        r'^(Bearer|Basic)\s+(\S{12,})$',
        caseSensitive: false,
      ).firstMatch(value.trim());
      if (bearer != null) {
        final ref = await stash(server, key, bearer.group(2)!);
        return '${bearer.group(1)} $ref';
      }
      if (looksSecretKey(key) &&
          value.trim().length >= 12 &&
          !value.contains(' ')) {
        return stash(server, key, value.trim());
      }
      return value;
    }

    for (final e in mcp.entries) {
      final server = e.key.toString();
      final entry = e.value;
      if (entry is! Map) continue;
      for (final section in ['headers', 'environment']) {
        final values = entry[section];
        if (values is! Map) continue;
        for (final kv in values.entries.toList()) {
          final v = kv.value;
          if (v is! String) continue;
          values[kv.key] = await migrateValue(server, kv.key.toString(), v);
        }
      }
      final url = entry['url'];
      if (url is String && url.contains('?') && !mcpHasSecretRef(url)) {
        final uri = Uri.tryParse(url);
        if (uri != null && uri.queryParameters.isNotEmpty) {
          final params = Map<String, String>.of(uri.queryParameters);
          var changed = false;
          for (final kv in params.entries.toList()) {
            if (looksSecretKey(kv.key) && kv.value.length >= 12) {
              params[kv.key] = await stash(server, kv.key, kv.value);
              changed = true;
            }
          }
          if (changed) {
            // {env:NAME} ko query me raw rakho — Uri encode kar dega
            // braces, is liye haath se joro.
            final query = params.entries
                .map(
                  (kv) =>
                      '${Uri.encodeQueryComponent(kv.key)}='
                      '${mcpHasSecretRef(kv.value) ? kv.value : Uri.encodeQueryComponent(kv.value)}',
                )
                .join('&');
            final base = '${uri.scheme}://${uri.authority}${uri.path}';
            entry['url'] = '$base?$query';
          }
        }
      }
      final oauth = entry['oauth'];
      if (oauth is Map) {
        final cs = oauth['clientSecret'];
        if (cs is String && cs.trim().length >= 8 && !mcpHasSecretRef(cs)) {
          oauth['clientSecret'] = await stash(
            server,
            'OAUTH_CLIENT_SECRET',
            cs.trim(),
          );
        }
      }
    }
    if (migrated > 0) await _write(configPath, j);
    return migrated;
  }
}
