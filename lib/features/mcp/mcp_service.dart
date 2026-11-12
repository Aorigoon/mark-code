import 'dart:convert';
import 'dart:io';

import '../../services/bootstrap_service.dart';
import '../../services/opencode/models/models.dart';
import '../agent/state/agent_controller.dart';

/// One MCP server: its saved config (if any) and live status (if any).
class McpEntry {
  final String name;
  final Json? config;
  final OcMcpServer? status;
  const McpEntry(this.name, this.config, this.status);

  /// Only a server saved in Mark's config is on. A live-only entry (a failed
  /// or half-finished Connect) never counts as connected.
  bool get enabled => config != null && asBool(config!['enabled'], true);
  bool get isRemote => asString(config?['type']) == 'remote';
  String get statusLabel => status?.status ?? (asBool(config?['enabled'], true) ? 'not loaded' : 'disabled');
}

/// Adds servers live via `POST /mcp` and persists them in the global OpenCode
/// config (`~/.config/opencode/opencode.json`, key `mcp`) so they survive
/// restarts. Removal edits that file and calls `POST /instance/dispose` to
/// reload, since the server API documents no MCP delete endpoint.
class McpService {
  McpService._();

  static const configRel = '.config/opencode/opencode.json';

  static Future<File> _file() async => File('${(await BootstrapService.bootstrap()).homePath}/$configRel');

  static Future<Json> _readConfig() async {
    final f = await _file();
    if (!await f.exists()) return {r'$schema': 'https://opencode.ai/config.json'};
    final text = await f.readAsString();
    try {
      return asJson(jsonDecode(text));
    } catch (_) {
      throw const FormatException('Could not read the Mark config file (comments/JSONC?). Edit it manually.');
    }
  }

  static Future<void> _writeConfig(Json config) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(config));
  }

  static Future<List<McpEntry>> list() async {
    final agent = AgentController.instance;
    List<OcMcpServer> live = const [];
    try {
      live = await agent.client.mcpStatus();
      agent.mcpServers = live;
    } catch (_) {}
    Json saved = {};
    try {
      saved = asJson((await _readConfig())['mcp']);
    } catch (_) {}
    // Live servers that are not saved only show while actually connected
    // (e.g. one added by a project's own config); dropped ones stay hidden.
    final names = {
      ...saved.keys,
      ...live.where((s) => s.isConnected).map((s) => s.name),
    }.toList()
      ..sort();
    return [
      for (final n in names)
        McpEntry(n, saved.containsKey(n) ? asJson(saved[n]) : null, live.where((s) => s.name == n).firstOrNull),
    ];
  }

  static Json localConfig(List<String> command, Map<String, String> env) => {
        'type': 'local',
        'command': command,
        if (env.isNotEmpty) 'environment': env,
        'enabled': true,
      };

  static Json remoteConfig(String url, Map<String, String> headers) => {
        'type': 'remote',
        'url': url,
        if (headers.isNotEmpty) 'headers': headers,
        // Give up on a slow server instead of holding the reply, and never
        // start an OAuth flow for a server that already has a key.
        'timeout': 10000,
        'oauth': false,
        'enabled': true,
      };

  /// Run before the engine starts: drops the GitHub MCP server older builds
  /// added on sign-in, and adds a timeout to remote servers, so no MCP
  /// server can keep the AI from answering.
  static Future<bool> sanitize() async {
    final f = await _file();
    if (!await f.exists()) return false;
    final Json cfg;
    try {
      cfg = asJson(jsonDecode(await f.readAsString()));
    } catch (_) {
      return false;
    }
    final mcp = asJson(cfg['mcp']);
    if (mcp.isEmpty) return false;
    var changed = false;
    final gh = asJson(mcp['github']);
    if ('${gh['url']}'.contains('githubcopilot.com')) {
      mcp.remove('github');
      changed = true;
    }
    for (final name in mcp.keys.toList()) {
      final e = asJson(mcp[name]);
      if (e['type'] != 'remote') continue;
      if (e['timeout'] == null) {
        e['timeout'] = 10000;
        changed = true;
      }
      if (asJson(e['headers']).isNotEmpty && e['oauth'] == null) {
        e['oauth'] = false;
        changed = true;
      }
      mcp[name] = e;
    }
    if (!changed) return false;
    cfg['mcp'] = mcp;
    await _writeConfig(cfg);
    return true;
  }

  /// Connects a server and saves it only once the engine says it is
  /// connected. A server that fails (wrong key, bad address, no internet) is
  /// dropped again and nothing is saved, so a failed Connect never leaves a
  /// half-added account that shows as "Connected" later.
  static Future<void> add(String name, Json config) async {
    final client = AgentController.instance.client;
    OcMcpServer? st;
    Object? err;
    try {
      final r = asJson(await client.addMcp(name, config));
      if (r.containsKey(name)) st = OcMcpServer.fromEntry(name, r[name]);
    } catch (e) {
      err = e;
    }
    // The engine may still be connecting (slow phone or network): wait a bit.
    for (var i = 0; i < 8 && (st == null || _pending(st.status)); i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        st = (await client.mcpStatus()).where((s) => s.name == name).firstOrNull ?? st;
      } catch (_) {}
    }
    if (st?.isConnected != true) {
      try {
        await client.disconnectMcp(name);
      } catch (_) {}
      throw friendlyError(st?.error ?? (err == null ? null : '$err'), hasKey: _hasKey(config));
    }
    final cfg = await _readConfig();
    final mcp = asJson(cfg['mcp']);
    mcp[name] = config;
    cfg['mcp'] = mcp;
    await _writeConfig(cfg);
  }

  static bool _pending(String s) => s == 'pending' || s == 'connecting' || s == 'unknown';

  static bool _hasKey(Json config) =>
      asJson(config['headers']).isNotEmpty ||
      asJson(config['environment']).isNotEmpty ||
      RegExp(r'[?&][a-zA-Z]*(key|token)=', caseSensitive: false).hasMatch(asString(config['url']));

  /// A short reason the user can act on.
  static String friendlyError(String? raw, {bool hasKey = false}) {
    final e = (raw ?? '').toLowerCase();
    if (RegExp(r'\b(401|403)\b|unauthor|forbidden|needs_auth|invalid.*(key|token)').hasMatch(e)) {
      return hasKey ? 'The key was not accepted. Check it and try again.' : 'This service needs a key to connect.';
    }
    if (RegExp(r'\b(404|405)\b|not found').hasMatch(e)) return 'This server address did not answer as an MCP server.';
    if (RegExp(r'timeout|timed out|socket|host|network|connection').hasMatch(e)) {
      return 'The server did not answer in time. Check your internet and try again.';
    }
    if (e.isEmpty) return 'Could not connect. Try again in a moment.';
    return 'Could not connect: ${raw!.length > 120 ? '${raw.substring(0, 120)}…' : raw}';
  }

  static Future<void> remove(String name) async {
    final cfg = await _readConfig();
    final mcp = asJson(cfg['mcp'])..remove(name);
    cfg['mcp'] = mcp;
    await _writeConfig(cfg);
    final client = AgentController.instance.client;
    // Drop the live connection too, then reload so the engine forgets it.
    try {
      await client.disconnectMcp(name);
    } catch (_) {}
    try {
      await client.disposeInstance();
    } catch (_) {}
  }

  /// Turns a saved server on or off (config `enabled`) and reloads the engine.
  static Future<void> setEnabled(String name, bool enabled) async {
    final cfg = await _readConfig();
    final mcp = asJson(cfg['mcp']);
    final entry = asJson(mcp[name]);
    if (entry.isEmpty) return;
    entry['enabled'] = enabled;
    mcp[name] = entry;
    cfg['mcp'] = mcp;
    await _writeConfig(cfg);
    try {
      await AgentController.instance.client.disposeInstance();
    } catch (_) {}
  }

  static Future<bool> exists(String name) async => (await list()).any((e) => e.name == name);
}
