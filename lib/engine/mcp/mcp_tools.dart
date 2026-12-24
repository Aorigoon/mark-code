/// MCP servers ke tools — engine tools ki shakal me.
///
/// McpManager config se saare servers connect karta hai — remote
/// (Streamable HTTP, OAuth ke saath) aur local (stdio process, proot
/// ke andar) — un ke tools list karta hai aur har ek ko ek engine
/// Tool banata hai (`mcp_<server>_<tool>`). Server start aur
/// /instance/dispose par reload hota hai.
///
/// Secrets: config me sirf `{env:NAME}` references rehte hain;
/// connect ke waqt [secretResolver] se resolve hote hain. Purani
/// plaintext entries reload par [secretSaver] se secure storage me
/// migrate ho jati hain. OAuth tokens bhi secure storage me hain
/// ([oauthTokenLoad]/[oauthTokenSave], warna secret callbacks).
library;

import 'dart:async';

import '../providers/provider.dart';
import '../tools/tool.dart';
import 'mcp_client.dart';
import 'mcp_oauth.dart';
import 'mcp_stdio.dart';

/// Ek MCP tool, engine Tool ki shakal me.
class McpTool extends Tool {
  final McpConnection client;
  final String serverName;
  final McpToolDef def;

  McpTool({required this.client, required this.serverName, required this.def});

  /// Provider function names me sirf [a-zA-Z0-9_-] chalte hain.
  static String toolName(String server, String tool) {
    final s = '${server}_$tool'.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'mcp_$s';
  }

  @override
  Duration? get timeoutOverride => const Duration(minutes: 2);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: toolName(serverName, def.name),
    description: '[MCP $serverName] ${def.description}',
    parameters: def.inputSchema.isEmpty
        ? const {'type': 'object', 'properties': {}}
        : def.inputSchema,
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final text = await client.callTool(def.name, args);
      return ToolResult.ok(text.isEmpty ? '(khaali jawab)' : text);
    } catch (e) {
      return ToolResult.fail('MCP $serverName/${def.name} fail: $e');
    }
  }
}

/// Sab MCP servers — connect, list, reload, OAuth.
///
/// Status values OpenCode jaisi hain (`connected` / `failed` /
/// `disabled` / `needs_auth`) — client `isConnected` sirf
/// `connected` par true hota hai, is liye status me tool count ya
/// error text nahi aata; error alag `error` field me hota hai.
class McpManager {
  final String configPath;

  /// `{env:NAME}` references resolve karne ke liye (SecretStore).
  final SecretResolver? secretResolver;

  /// Plaintext migration ke liye (SecretStore.save).
  final SecretSaver? secretSaver;

  /// Local stdio servers ka process starter (phone par proot).
  final McpProcessStarter? processStarter;

  /// OAuth authorize URL browser me kholne ke liye (url_launcher).
  final McpOpenBrowser? openBrowser;

  /// OAuth tokens ka secure store (server naam → JSON string).
  /// Na hon to secret callbacks `MCP_OAUTH_<SERVER>` naam se use hote
  /// hain.
  final Future<String?> Function(String server)? oauthTokenLoad;
  final Future<void> Function(String server, String? json)? oauthTokenSave;

  final _clients = <String, McpConnection>{};
  final _tools = <McpTool>[];
  final _status = <String, String>{};
  final _errors = <String, String>{};

  McpManager(
    this.configPath, {
    this.secretResolver,
    this.secretSaver,
    this.processStarter,
    this.openBrowser,
    this.oauthTokenLoad,
    this.oauthTokenSave,
  });

  List<McpTool> get tools => List.unmodifiable(_tools);

  void _set(String name, String status, [String? error]) {
    _status[name] = status;
    if (error != null && error.isNotEmpty) {
      _errors[name] = error;
    } else {
      _errors.remove(name);
    }
  }

  /// Saare servers dobara connect karo (start + dispose par). Ek server
  /// fail ho to baaqi chalte hain.
  Future<void> reload() async {
    for (final c in _clients.values) {
      c.close();
    }
    _clients.clear();
    _tools.clear();
    _status.clear();
    _errors.clear();
    // Purani plaintext secrets pehle secure storage me le jao.
    final saver = secretSaver;
    if (saver != null) {
      try {
        await McpConfig.migratePlaintextSecrets(configPath, saver);
      } catch (_) {
        // Migration fail ho to bhi connect try karo — config waisa hi
        // hai jaisa tha.
      }
    }
    final configs = await McpConfig.load(configPath);
    // Parallel connect — ek slow server baaqi ko rokta nahi.
    await Future.wait(configs.values.map(_connectGuarded));
  }

  Future<void> _connectGuarded(McpServerConfig cfg) async {
    if (!cfg.enabled) {
      _set(cfg.name, 'disabled');
      return;
    }
    if (cfg.isRemote && (cfg.url == null || cfg.url!.isEmpty)) {
      _set(cfg.name, 'failed', 'Server URL khaali hai.');
      return;
    }
    if (cfg.isLocal && cfg.command.isEmpty) {
      _set(cfg.name, 'failed', 'Local server ka command khaali hai.');
      return;
    }
    if (!cfg.isRemote && !cfg.isLocal) {
      _set(cfg.name, 'failed', 'Server type "${cfg.type}" samajh nahi aaya.');
      return;
    }
    await _connect(cfg);
  }

  /// Config ke secret references resolve karo — asal values sirf
  /// memory me rehti hain, file me reference hi rehta hai.
  Future<McpServerConfig> _resolveSecrets(McpServerConfig cfg) async {
    Future<Map<String, String>> resolveMap(Map<String, String> m) async {
      final out = <String, String>{};
      for (final e in m.entries) {
        out[e.key] = await resolveMcpSecretRefs(e.value, secretResolver);
      }
      return out;
    }

    return cfg.copyWith(
      url: cfg.url == null
          ? null
          : await resolveMcpSecretRefs(
              cfg.url!,
              secretResolver,
              urlEncode: true,
            ),
      headers: await resolveMap(cfg.headers),
      environment: await resolveMap(cfg.environment),
      oauthClientSecret: cfg.oauthClientSecret == null
          ? null
          : await resolveMcpSecretRefs(cfg.oauthClientSecret!, secretResolver),
    );
  }

  McpOAuth _oauthFor(McpServerConfig cfg) {
    final tokenName =
        'MCP_OAUTH_${cfg.name.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]'), '_')}';
    return McpOAuth(
      cfg,
      loadTokens: () async => oauthTokenLoad != null
          ? oauthTokenLoad!(cfg.name)
          : secretResolver?.call(tokenName),
      saveTokens: (json) async {
        if (oauthTokenSave != null) {
          await oauthTokenSave!(cfg.name, json);
        } else if (json != null) {
          await secretSaver?.call(tokenName, json);
        }
        // json null + secretSaver wala rasta: delete ka callback nahi
        // hai, token wahi rehta hai — app layer oauthTokenSave deti
        // hai jahan delete asal me hota hai.
      },
      openBrowser: openBrowser,
    );
  }

  bool _oauthApplies(McpServerConfig cfg) =>
      cfg.isRemote && cfg.oauthEnabled && !cfg.hasAuthHeader;

  /// Ek server connect karo (initialize + tools/list + tools banao).
  Future<bool> _connect(McpServerConfig rawCfg) async {
    McpConnection? client;
    try {
      final cfg = await _resolveSecrets(rawCfg);
      if (cfg.isLocal) {
        client = McpStdioClient(cfg, starter: processStarter);
      } else {
        final http = McpClient(cfg);
        client = http;
        if (_oauthApplies(cfg)) {
          final oauth = _oauthFor(cfg);
          http.bearerToken = await oauth.validAccessToken();
          http.onUnauthorized = () async {
            // Beech session me sirf refresh — browser achanak nahi
            // khulta. Refresh mar jaye to needs_auth.
            final token = await oauth.reauthorize(allowBrowser: false);
            if (token == null) {
              _set(
                cfg.name,
                'needs_auth',
                'OAuth login dobara chahiye — server ko authenticate karo.',
              );
            }
            return token;
          };
        }
      }
      await client.initialize();
      final defs = await client.listTools();
      _clients[cfg.name] = client;
      _set(cfg.name, 'connected');
      for (final d in defs) {
        if (d.name.isEmpty) continue;
        _tools.add(McpTool(client: client, serverName: cfg.name, def: d));
      }
      return true;
    } catch (err) {
      client?.close();
      if (err is McpException && err.isUnauthorized && _oauthApplies(rawCfg)) {
        _set(
          rawCfg.name,
          'needs_auth',
          'OAuth login chahiye — server ko authenticate karo.',
        );
      } else {
        _set(rawCfg.name, 'failed', err.toString());
      }
      return false;
    }
  }

  /// Ek naya server live add karo (config likh kar + connect karke).
  /// OpenCode wali shakal wapas: `{name: {status, error?, tools}}` —
  /// McpService.add isi se `connected` parhta hai.
  Future<Map<String, Object?>> addLive(
    String name,
    Map<String, Object?> entry,
  ) async {
    await McpConfig.upsert(configPath, name, entry);
    // Client ne plaintext secret bheja ho to foran migrate karo.
    final saver = secretSaver;
    if (saver != null) {
      try {
        await McpConfig.migratePlaintextSecrets(configPath, saver);
      } catch (_) {}
    }
    final configs = await McpConfig.load(configPath);
    final cfg = configs[name] ?? McpServerConfig.fromJson(name, entry);
    _clients[name]?.close();
    _clients.remove(name);
    _tools.removeWhere((t) => t.serverName == name);
    await _connectGuarded(cfg);
    return statusJson();
  }

  /// OAuth login chalao (browser khulta hai), phir server reconnect
  /// karo. POST /mcp/:name/auth yahi chalata hai.
  Future<Map<String, Object?>> auth(String name) async {
    final configs = await McpConfig.load(configPath);
    final rawCfg = configs[name];
    if (rawCfg == null) {
      _set(name, 'failed', 'Server "$name" config me nahi hai.');
      return statusJson();
    }
    if (!_oauthApplies(rawCfg)) {
      _set(
        name,
        'failed',
        'Server "$name" par OAuth lagu nahi hota (local hai, oauth '
            'band hai, ya Authorization header pehle se hai).',
      );
      return statusJson();
    }
    try {
      final cfg = await _resolveSecrets(rawCfg);
      await _oauthFor(cfg).authorize();
    } catch (err) {
      _set(name, 'needs_auth', err.toString());
      return statusJson();
    }
    _clients[name]?.close();
    _clients.remove(name);
    _tools.removeWhere((t) => t.serverName == name);
    await _connect(rawCfg);
    return statusJson();
  }

  /// OAuth tokens mitao + server band karo.
  /// DELETE /mcp/:name/auth yahi chalata hai.
  Future<Map<String, Object?>> removeAuth(String name) async {
    final configs = await McpConfig.load(configPath);
    final cfg = configs[name];
    if (cfg != null) {
      try {
        await _oauthFor(cfg).clear();
      } catch (_) {}
    }
    disconnect(name);
    if (cfg != null) _set(name, 'needs_auth', 'OAuth login chahiye.');
    return statusJson();
  }

  /// Live server band karo (config rehti hai — dobara connect ke liye
  /// reload/dispose chahiye).
  bool disconnect(String name) {
    final client = _clients.remove(name);
    if (client == null) return false;
    client.close();
    _tools.removeWhere((t) => t.serverName == name);
    _set(name, 'disabled');
    return true;
  }

  /// GET /mcp ka jawab — OpenCode wali shakal
  /// (naam → {status, error?, tools}).
  Map<String, Object?> statusJson() {
    final out = <String, Object?>{};
    for (final e in _status.entries) {
      out[e.key] = {
        'status': e.value,
        if (_errors[e.key] != null) 'error': _errors[e.key],
        'tools': _tools
            .where((t) => t.serverName == e.key)
            .map((t) => t.def.name)
            .toList(),
      };
    }
    return out;
  }

  void close() {
    for (final c in _clients.values) {
      c.close();
    }
    _clients.clear();
    _tools.clear();
  }
}
