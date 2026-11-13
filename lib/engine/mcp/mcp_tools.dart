/// MCP servers ke tools — engine tools ki shakal me.
///
/// McpManager config se saare remote servers connect karta hai, un ke
/// tools list karta hai aur har ek ko ek engine Tool banata hai
/// (`mcp_<server>_<tool>`). Server start aur /instance/dispose par
/// reload hota hai.
library;

import '../providers/provider.dart';
import '../tools/tool.dart';
import 'mcp_client.dart';

/// Ek MCP tool, engine Tool ki shakal me.
class McpTool extends Tool {
  final McpClient client;
  final String serverName;
  final McpToolDef def;

  McpTool({
    required this.client,
    required this.serverName,
    required this.def,
  });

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
        ? const {
            'type': 'object',
            'properties': {},
          }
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

/// Sab MCP servers — connect, list, reload.
///
/// Status values OpenCode jaisi hain (`connected` / `failed` /
/// `disabled`) — client `isConnected` sirf `connected` par true hota
/// hai, is liye status me tool count ya error text nahi aata; error
/// alag `error` field me hota hai.
class McpManager {
  final String configPath;
  final _clients = <String, McpClient>{};
  final _tools = <McpTool>[];
  final _status = <String, String>{};
  final _errors = <String, String>{};

  McpManager(this.configPath);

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
    final configs = await McpConfig.load(configPath);
    // Parallel connect — ek slow server baaqi ko rokta nahi.
    await Future.wait(
      configs.values.map((cfg) async {
        if (!cfg.enabled) {
          _set(cfg.name, 'disabled');
          return;
        }
        if (cfg.type != 'remote') {
          _set(
            cfg.name,
            'failed',
            'Local MCP servers supported nahi hain — phone par node nahi hai.',
          );
          return;
        }
        if (cfg.url == null || cfg.url!.isEmpty) {
          _set(cfg.name, 'failed', 'Server URL khaali hai.');
          return;
        }
        await _connect(cfg);
      }),
    );
  }

  /// Ek server connect karo (initialize + tools/list + tools banao).
  Future<bool> _connect(McpServerConfig cfg) async {
    final client = McpClient(cfg);
    try {
      await client.initialize();
      final defs = await client.listTools();
      _clients[cfg.name] = client;
      _set(cfg.name, 'connected');
      for (final d in defs) {
        if (d.name.isEmpty) continue;
        _tools.add(
          McpTool(client: client, serverName: cfg.name, def: d),
        );
      }
      return true;
    } catch (err) {
      _set(cfg.name, 'failed', err.toString());
      client.close();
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
    final cfg = McpServerConfig.fromJson(name, entry);
    if (cfg.type != 'remote') {
      _set(
        name,
        'failed',
        'Local MCP servers supported nahi hain — phone par node nahi hai.',
      );
      return statusJson();
    }
    if (cfg.url == null || cfg.url!.isEmpty) {
      _set(name, 'failed', 'Server URL khaali hai.');
      return statusJson();
    }
    _clients[name]?.close();
    _clients.remove(name);
    _tools.removeWhere((t) => t.serverName == name);
    await _connect(cfg);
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
