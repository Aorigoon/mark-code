/// MCP client (Model Context Protocol) — Streamable HTTP transport.
///
/// Remote MCP servers se baat karta hai (opencode.json ki `mcp` key se
/// config parhta hai): initialize → tools/list → tools/call. Response
/// JSON ya SSE dono ho sakti hai — dono parse hote hain.
///
/// Local (stdio) servers supported NAHI hain — un ke liye node/npx
/// chahiye jo phone par nahi hai. Wo list me "unsupported" dikhte hain.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class McpException implements Exception {
  final String message;
  McpException(this.message);
  @override
  String toString() => 'MCP: $message';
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

  const McpServerConfig({
    required this.name,
    required this.type,
    this.url,
    this.headers = const {},
    this.command = const [],
    this.environment = const {},
    this.timeout = const Duration(seconds: 30),
    this.enabled = true,
  });

  static McpServerConfig fromJson(String name, Map<String, Object?> j) {
    final headers = <String, String>{};
    final h = j['headers'];
    if (h is Map) {
      for (final e in h.entries) {
        headers[e.key.toString()] = e.value.toString();
      }
    }
    final env = <String, String>{};
    final en = j['environment'];
    if (en is Map) {
      for (final e in en.entries) {
        env[e.key.toString()] = e.value.toString();
      }
    }
    final cmd = j['command'];
    return McpServerConfig(
      name: name,
      type: (j['type'] ?? 'remote').toString(),
      url: (j['url'] as String?)?.trim(),
      headers: headers,
      command: cmd is List
          ? cmd.map((c) => c.toString()).toList()
          : (cmd is String ? [cmd] : const []),
      environment: env,
      timeout: Duration(
        milliseconds: (j['timeout'] as num?)?.toInt() ?? 30000,
      ),
      enabled: j['enabled'] != false,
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
}

/// Ek remote MCP server se JSON-RPC connection.
class McpClient {
  final McpServerConfig config;
  final HttpClient _http = HttpClient();
  String? _sessionId;
  int _id = 0;
  bool _initialized = false;

  McpClient(this.config);

  bool get isInitialized => _initialized;

  /// initialize + notifications/initialized. Session id save hoti hai.
  Future<void> initialize() async {
    if (config.type != 'remote' ||
        config.url == null ||
        config.url!.isEmpty) {
      throw McpException(
        'Server "${config.name}" remote nahi hai (local servers supported nahi).',
      );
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

  Future<List<McpToolDef>> listTools() async {
    final res = await _rpc('tools/list', {});
    final tools = (res['tools'] as List?) ?? const [];
    return tools.whereType<Map>().map((t) {
      final schema = t['inputSchema'];
      return McpToolDef(
        name: (t['name'] ?? '').toString(),
        description: (t['description'] ?? '').toString(),
        inputSchema: schema is Map
            ? schema.cast<String, Object?>()
            : const {'type': 'object', 'properties': {}},
      );
    }).toList();
  }

  /// Tool call — text content jor kar wapas (image/audio content ka
  /// note likha jata hai, data nahi).
  Future<String> callTool(String name, Map<String, Object?> args) async {
    final res = await _rpc('tools/call', {
      'name': name,
      'arguments': args,
    });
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
    if (res['isError'] == true) {
      throw McpException(parts.join('\n'));
    }
    return parts.join('\n');
  }

  void close() {
    _http.close(force: true);
  }

  Future<Map<String, Object?>> _rpc(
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
        'HTTP ${res.statusCode} from ${config.name}: ${text.length > 300 ? text.substring(0, 300) : text}',
      );
    }
    final json = _parseResponse(text, id);
    final error = json['error'];
    if (error is Map) {
      throw McpException(
        (error['message'] ?? 'Unknown MCP error').toString(),
      );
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

/// opencode.json ki `mcp` key — parhna + likhna.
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
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(json),
    );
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
}
