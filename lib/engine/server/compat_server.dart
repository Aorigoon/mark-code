/// OpenCode-compatible HTTP+SSE server — "apne aap ko OpenCode banana".
///
/// mark-app ka Flutter client pehle se OpenCode ki API se baat karta hai
/// (GET /global/health, POST /session, POST /session/:id/prompt_async,
/// GET /event SSE...). Ye server wahi endpoints Dart me implement karta
/// hai, taake client ko pata bhi na chale ke peeche OpenCode nahi,
/// Mark Engine hai. Koi UI change nahi chahiye.
///
/// Ye OpenCode ka protocol implement karta hai (MIT open-source spec),
/// OpenCode ki free-tier service ka istemal NAHI karta — requests user
/// ki apni key se uske apne provider ko jati hain (BYOK).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../app_builder/app_builder.dart';
import '../engine_config.dart';
import '../loop/agent_loop.dart';
import '../loop/strict_rules.dart';
import '../mcp/mcp_client.dart';
import '../mcp/mcp_oauth.dart';
import '../mcp/mcp_stdio.dart';
import '../mcp/mcp_tools.dart';
import '../memory/engine_memory.dart';
import '../modes/agent_loader.dart';
import '../loop/tool_hooks.dart';
import '../modes/mode_config.dart';
import '../plugins/plugin_loader.dart';
import '../skills/skill_loader.dart';
import '../providers/custom_providers.dart';
import '../providers/model_listing.dart';
import '../providers/models_dev.dart';
import '../providers/provider.dart';
import '../providers/registry.dart';
import '../tools/builtin_tools.dart';
import '../tools/lsp_tool.dart';
import '../tools/tool.dart';
import '../verify/verify_loop.dart';
import 'session_persistence.dart';

/// Project ki AGENTS.md (ho to) — model ki hidayat ke liye.
/// Workspace root ki file parhti hai, 8000 chars par kaat deti hai,
/// khaali/na-maujood ho to null. Top-level hai taake test ho sake.
Future<String?> readProjectInstructions(String hostDir) async {
  try {
    final file = File('$hostDir/AGENTS.md');
    if (!await file.exists()) return null;
    final text = await file.readAsString();
    if (text.trim().isEmpty) return null;
    if (text.length <= 8000) return text;
    // Kaatna chup-chaap nahi — model ko pata ho ke baaqi hidayat
    // parhi hi nahi gayi (kul lambai phir bhi 8000 hi rehti hai).
    const marker =
        '\n[AGENTS.md yahan 8000 chars par kaati gayi — is ke baad '
        'ki hidayat parhi nahi gayi]';
    return '${text.substring(0, 8000 - marker.length)}$marker';
  } catch (_) {
    return null;
  }
}

/// Server ki taraf se rakha hua ek message — history endpoint
/// (`GET /session/:id/message` → `{info, parts}` entries) aur loop ki
/// history dono isi se bante hain. Client ko id + waqt chahiye hota hai,
/// is liye ye yahan save rehta hai (sirf role/content kaafi nahi).
class EngineMessage {
  final String id;
  final String role; // user | assistant
  String content;
  final DateTime createdAt;
  DateTime? completedAt;
  final String? providerId;
  final String? modelId;

  /// Reasoning model ki soch (agar thi) — history me thinking block ke
  /// tor par wapas aati hai.
  String reasoning;

  EngineMessage({
    required this.id,
    required this.role,
    required this.content,
    this.providerId,
    this.modelId,
    this.reasoning = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  /// Disk copy ki shakal (sessions.json).
  Map<String, Object?> toFileJson() => {
    'id': id,
    'role': role,
    'content': content,
    'createdAt': createdAt.millisecondsSinceEpoch,
    if (completedAt != null) 'completedAt': completedAt!.millisecondsSinceEpoch,
    if (providerId != null) 'providerId': providerId,
    if (modelId != null) 'modelId': modelId,
    if (reasoning.isNotEmpty) 'reasoning': reasoning,
  };

  static EngineMessage? fromFileJson(Map<String, Object?> j) {
    final id = j['id'] as String?;
    final role = j['role'] as String?;
    final content = j['content'] as String?;
    if (id == null || role == null || content == null) return null;
    final created = (j['createdAt'] as num?)?.toInt();
    final completed = (j['completedAt'] as num?)?.toInt();
    final msg = EngineMessage(
      id: id,
      role: role,
      content: content,
      providerId: j['providerId'] as String?,
      modelId: j['modelId'] as String?,
      reasoning: j['reasoning'] as String? ?? '',
      createdAt: created == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(created),
    );
    if (completed != null) {
      msg.completedAt = DateTime.fromMillisecondsSinceEpoch(completed);
    }
    return msg;
  }

  /// OcMessage ki shakal — client `message.updated` me `info` se parhta hai.
  Map<String, Object?> infoJson(String sessionId) => {
    'id': id,
    'sessionID': sessionId,
    'role': role,
    'time': {
      'created': createdAt.millisecondsSinceEpoch,
      if (completedAt != null) 'completed': completedAt!.millisecondsSinceEpoch,
    },
    if (providerId != null) 'providerID': providerId,
    if (modelId != null) 'modelID': modelId,
  };

  /// OcMessageEntry ki shakal: `{info, parts}`.
  Map<String, Object?> entryJson(String sessionId) => {
    'info': infoJson(sessionId),
    'parts': [
      if (reasoning.isNotEmpty)
        {
          'id': 'prt_${id}_reasoning',
          'sessionID': sessionId,
          'messageID': id,
          'type': 'reasoning',
          'text': reasoning,
          'time': {
            if (completedAt != null) 'end': completedAt!.millisecondsSinceEpoch,
          },
        },
      {
        'id': 'prt_$id',
        'sessionID': sessionId,
        'messageID': id,
        'type': 'text',
        'text': content,
      },
    ],
  };

  ChatMessage toChatMessage() => ChatMessage(role: role, content: content);
}

class EngineSession {
  final String id;
  final String directory;
  String title;
  final List<EngineMessage> messages = [];
  final DateTime createdAt;
  DateTime updatedAt;

  EngineSession({
    required this.id,
    required this.directory,
    required this.title,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  Map<String, Object?> toJson() => {
    'id': id,
    'projectID': 'mark-code',
    'directory': directory,
    'title': title,
    'version': '0.1.0',
    'time': {
      'created': createdAt.millisecondsSinceEpoch,
      'updated': updatedAt.millisecondsSinceEpoch,
    },
  };

  /// Disk copy ki shakal (sessions.json) — messages ke saath.
  Map<String, Object?> toFileJson() => {
    'id': id,
    'directory': directory,
    'title': title,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'messages': messages.map((m) => m.toFileJson()).toList(),
  };

  static EngineSession? fromFileJson(Map<String, Object?> j) {
    final id = j['id'] as String?;
    final directory = j['directory'] as String?;
    final title = j['title'] as String?;
    if (id == null || directory == null || title == null) return null;
    final created = (j['createdAt'] as num?)?.toInt();
    final updated = (j['updatedAt'] as num?)?.toInt();
    final session = EngineSession(
      id: id,
      directory: directory,
      title: title,
      createdAt: created == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(created),
      updatedAt: updated == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(updated),
    );
    final msgs = j['messages'];
    if (msgs is List) {
      for (final raw in msgs) {
        if (raw is Map<String, Object?>) {
          final m = EngineMessage.fromFileJson(raw);
          if (m != null) session.messages.add(m);
        }
      }
    }
    return session;
  }
}

/// Ek chal rahe run ka handle — abort isi ko pakar kar run rokta hai.
/// Handle object run ke closure me bhi rehta hai, is liye map se nikalne
/// ke baad bhi `cancelled` zinda rehta hai (orphan run agle step par rukta hai).
class _RunHandle {
  bool cancelled = false;
  ChatProvider? provider;
}

/// Ek provider ki cached model list + fetch ka waqt.
class _CachedModels {
  final Map<String, Object?> models;
  final DateTime fetchedAt;
  const _CachedModels(this.models, this.fetchedAt);
}

/// Mark Engine ka local server.
class MarkEngineServer {
  static const defaultHost = '127.0.0.1';
  static const defaultPort = 4096;

  final EngineConfig config;
  final Future<String?> Function(String providerId) keyProvider;

  /// PUT /auth/:id se aane wali key ko save karta hai. Production me
  /// SecretStore se wired hota hai (Android Keystore-encrypted); null ho
  /// to key sirf memory me rehti hai (tests ke liye).
  final Future<void> Function(String providerId, String key)? keySaver;

  /// Async hai kyunki mobile par workspace (guest path) ko host path me
  /// badalne ke liye proot env chahiye jo bootstrap par milta hai.
  final Future<ToolContext> Function(String workspaceDir) contextFactory;
  final EngineMemory? memory;

  /// Models lane ka tareeqa — null ho to asal [fetchProviderModels]
  /// (live /models + fallback). Tests fake dete hain.
  final ModelFetcher? modelFetcher;

  /// OpenRouter key validator (test seam — default asal /auth/key jaanch).
  final Future<String?> Function(String key)? openRouterKeyValidator;

  /// Models.dev catalog (OpenCode ka asal source) — 239 providers ke
  /// models ek hi fetch se. Tests apna catalog de sakte hain.
  final ModelsDevCatalog modelsDevCatalog;

  /// Sessions ki disk file (null = sirf memory, purana behaviour).
  /// Production me app support dir ke andar `mark-engine/sessions.json`.
  final String? sessionsFile;

  /// Custom providers ki file (null = koi custom provider nahi).
  /// Production me `<proot-root>/.mark/custom_providers.json`.
  final String? customProvidersPath;

  /// MCP config ki file (opencode.json; null = MCP band).
  /// Production me `<proot-root>/.config/opencode/opencode.json`.
  final String? mcpConfigPath;

  /// Custom agents ki directory (null = custom agents band).
  /// Production me `<proot-root>/.config/opencode/agents`.
  final String? agentsDir;

  /// User ke shell hooks ki file (workspace se bahar, trusted).
  /// Null = hooks band. Production me
  /// `<proot-root>/.config/opencode/hooks.json`.
  final String? hooksFile;

  /// Plugins ki directory (`<name>/plugin.json` wale folder).
  /// Null = plugins band.
  final String? pluginsDir;

  /// MCP secret references resolve/save karne ke callbacks (app layer
  /// SecretStore deti hai). Null hon to sirf process env chalta hai
  /// aur plaintext migration nahi hoti.
  final SecretResolver? mcpSecretResolver;
  final SecretSaver? mcpSecretSaver;

  /// Local (stdio) MCP servers ka process starter — phone par proot.
  /// Null ho to seedha OS process (desktop/tests).
  final McpProcessStarter? mcpProcessStarter;

  /// MCP OAuth authorize URL browser me kholna (url_launcher).
  /// Null ho to OAuth servers needs_auth me rehte hain.
  final McpOpenBrowser? mcpOpenBrowser;

  /// MCP OAuth tokens ka secure store (server naam → JSON).
  final Future<String?> Function(String server)? mcpOAuthTokenLoad;
  final Future<void> Function(String server, String? json)? mcpOAuthTokenSave;

  McpManager? _mcp;

  /// Ek run ki zyada se zyada muddat — is ke baad run zabardasti khatam
  /// aur UI idle (aakhri hifazat; stall timeout aam tor par pehle hi
  /// rok deta hai).
  final Duration runTimeout;

  HttpServer? _server;
  final Map<String, EngineSession> _sessions = {};
  final List<StreamController<String>> _sseClients = [];
  SessionFileStore? _sessionStore;

  /// Chal rahe runs — ek session me beech me message aane par do runs
  /// parallel chal sakte hain (user sawal poochhta hai, pehla kaam jaari
  /// rehta hai). Abort saare handles cancel karta hai; idle tabhi emit
  /// hota hai jab aakhri run khatam ho.
  final Map<String, List<_RunHandle>> _activeRuns = {};

  /// Chal rahe SSE handlers — stop() in ke khatam hone ka intezar karta
  /// hai taake response aaram se band ho (force-close se client ko aadha
  /// chunk milta hai aur "Connection closed while receiving data" aata hai).
  final Set<Completer<void>> _sseHandlers = {};

  /// keySaver null ho to PUT /auth ki keys yahan rehti hain.
  final Map<String, String> _memoryKeys = {};

  /// Provider models ki cache (30 min TTL) + in-flight fetches, taake
  /// GET /provider har dafa network par na jaye.
  final Map<String, _CachedModels> _modelCache = {};
  final Map<String, Future<Map<String, Object?>>> _modelFetches = {};

  /// Catalog pehli dafa load hua ya nahi — load hote hi _modelCache
  /// clear hoti hai (warna khaali-catalog wali entries 30 min rehti).
  bool _catalogWasLoaded = false;

  /// Jin sessions me abhi run chal raha hai (GET /session/status ke liye).
  final Set<String> _busySessions = {};
  int _seq = 0;

  /// Approval ka intezar karti permission requests (id → completer).
  /// Khatarnak command par loop yahan rukta hai, UI card se jawab
  /// aata hai (POST /session/:id/permissions/:pid).
  final Map<String, ({Completer<bool> completer, String command})>
  _pendingPermissions = {};

  /// "Always" approve ki gayi exact commands — dobara nahi poochhte.
  final Set<String> _alwaysApproved = {};

  bool get isRunning => _server != null;
  int get port => _server?.port ?? defaultPort;

  MarkEngineServer({
    required this.config,
    required this.keyProvider,
    required this.contextFactory,
    this.keySaver,
    this.memory,
    this.modelFetcher,
    this.openRouterKeyValidator,
    ModelsDevCatalog? modelsDevCatalog,
    this.sessionsFile,
    this.customProvidersPath,
    this.mcpConfigPath,
    this.agentsDir,
    this.hooksFile,
    this.pluginsDir,
    this.mcpSecretResolver,
    this.mcpSecretSaver,
    this.mcpProcessStarter,
    this.mcpOpenBrowser,
    this.mcpOAuthTokenLoad,
    this.mcpOAuthTokenSave,
    this.runTimeout = const Duration(minutes: 15),
  }) : modelsDevCatalog = modelsDevCatalog ?? ModelsDevCatalog();

  Future<void> start({
    String host = defaultHost,
    int port = defaultPort,
  }) async {
    if (_server != null) return;
    // Pehle purani chats load karo, phir serve karo — taake pehli
    // GET /session call par hi poori list mile.
    if (sessionsFile != null) {
      _sessionStore = SessionFileStore(sessionsFile!);
      final saved = await _sessionStore!.load();
      for (final j in saved) {
        final s = EngineSession.fromFileJson(j);
        if (s != null) _sessions[s.id] = s;
      }
    }
    if (customProvidersPath != null) {
      await CustomProviders.load(customProvidersPath!);
    }
    if (agentsDir != null) {
      await CustomAgents.load(agentsDir!);
    }
    // MCP background me connect hota hai — slow server start na roke.
    if (mcpConfigPath != null) {
      _mcp = McpManager(
        mcpConfigPath!,
        secretResolver: mcpSecretResolver,
        secretSaver: mcpSecretSaver,
        processStarter: mcpProcessStarter,
        openBrowser: mcpOpenBrowser,
        oauthTokenLoad: mcpOAuthTokenLoad,
        oauthTokenSave: mcpOAuthTokenSave,
      );
      unawaited(_mcp!.reload().then((_) {}, onError: (_) {}));
    }
    _server = await HttpServer.bind(host, port);
    _server!.listen(_handle);
  }

  /// Sessions disk par save karo (fire-and-forget; store khud chain
  /// karta hai). sessionsFile null ho to kuch nahi hota.
  void _persist() {
    final store = _sessionStore;
    if (store == null) return;
    unawaited(
      store
          .save(_sessions.values.map((s) => s.toFileJson()).toList())
          .then((_) {}, onError: (_) {}),
    );
  }

  Future<void> stop() async {
    // Copy par iterate karo — close() SSE handler ka finally chalata hai
    // jo isi list se remove karta hai (concurrent modification).
    for (final c in List.of(_sseClients)) {
      await c.close();
    }
    _sseClients.clear();
    // Handlers ko response band karne do, phir server band karo.
    await Future.wait([for (final d in List.of(_sseHandlers)) d.future]);
    await _server?.close(force: true);
    _server = null;
    _mcp?.close();
    _mcp = null;
    await LspTool.closeAll();
  }

  String _nextId(String prefix) =>
      '${prefix}_${++_seq}_'
      '${DateTime.now().millisecondsSinceEpoch}';

  /// SSE event — OpenCode ki shakal `{type, properties}` hai. Client
  /// (OcEvent.fromJson) sirf `properties` parhta hai; flat fields bhejoge
  /// to har event khaamoshi se drop ho jata hai aur chat me kuch nahi dikhta.
  void _emit(String type, Map<String, Object?> properties) {
    final line =
        'data: ${jsonEncode({'type': type, 'properties': properties})}\n\n';
    for (final c in List.of(_sseClients)) {
      try {
        // Band hone wala controller add() par throw karta hai — ek mara
        // hua client poora event loop nahi maar sakta (warna zinda client
        // ko bhi `session.idle` kabhi nahi milta).
        if (!c.isClosed) c.add(line);
      } catch (_) {
        _sseClients.remove(c);
      }
    }
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type');
    if (req.method == 'OPTIONS') {
      res.statusCode = 200;
      await res.close();
      return;
    }
    try {
      final segments = req.uri.pathSegments;
      if (req.method == 'GET' && req.uri.path == '/global/health') {
        return await _json(res, {
          'healthy': true,
          'version': 'mark-engine/0.1.0',
        });
      }
      if (req.method == 'GET' && req.uri.path == '/event') {
        return await _handleSse(req);
      }
      if (req.method == 'GET' && req.uri.path == '/config') {
        return await _json(res, {
          'providers': ProviderCatalog.all
              .map(
                (p) => {
                  'id': p.id,
                  'name': p.label,
                  'available': p.availableNow,
                },
              )
              .toList(),
        });
      }
      if (req.method == 'GET' && req.uri.path == '/provider') {
        return await _json(res, await _providerCatalogJson());
      }
      if (req.method == 'GET' && req.uri.path == '/config/providers') {
        return await _json(res, await _providerCatalogJson());
      }
      // Client refreshCatalog me ye teeno mangta hai (catchError ke saath,
      // GET /agent — built-in modes/agents + custom agents.
      if (req.method == 'GET' && req.uri.path == '/agent') {
        final agents = <Map<String, Object?>>[
          for (final a in ModeConfig.builtInAgents)
            {'name': a.$1, 'description': a.$2, 'mode': a.$3, 'builtIn': true},
          for (final a in CustomAgents.all) a.toJson(),
        ];
        return await _json(res, agents);
      }
      if (req.method == 'GET' && req.uri.path == '/command') {
        return await _json(res, []);
      }
      if (req.method == 'GET' && req.uri.path == '/mcp') {
        return await _json(res, _mcp?.statusJson() ?? {});
      }
      // POST /mcp — body {name, config}: server live add karo. Jawab
      // hamesha status map hota hai ({name: {status, error?, tools}})
      // — OpenCode jaisa; McpService.add isi se connected parhta hai.
      if (req.method == 'POST' && req.uri.path == '/mcp') {
        final mcp = _mcp;
        if (mcp == null) {
          res.statusCode = 400;
          return await _json(res, {'error': 'MCP configured nahi hai.'});
        }
        final body = await _readJson(req);
        final name = (body['name'] as String?)?.trim() ?? '';
        final config = body['config'];
        if (name.isEmpty || config is! Map) {
          res.statusCode = 400;
          return await _json(res, {'error': 'name + config chahiye.'});
        }
        final result = await mcp.addLive(name, config.cast<String, Object?>());
        return await _json(res, result);
      }
      // POST /mcp/:name/disconnect — live server band karo.
      if (req.method == 'POST' &&
          segments.length == 3 &&
          segments[0] == 'mcp' &&
          segments[2] == 'disconnect') {
        final ok = _mcp?.disconnect(segments[1]) ?? false;
        if (!ok) {
          res.statusCode = 404;
          return await _json(res, {'error': 'Server nahi mila.'});
        }
        return await _json(res, {'ok': true});
      }
      // POST /mcp/:name/auth — OAuth login (browser khulta hai),
      // phir server reconnect hota hai. Jawab status map hai.
      if (req.method == 'POST' &&
          segments.length == 3 &&
          segments[0] == 'mcp' &&
          segments[2] == 'auth') {
        final mcp = _mcp;
        if (mcp == null) {
          res.statusCode = 400;
          return await _json(res, {'error': 'MCP configured nahi hai.'});
        }
        return await _json(res, await mcp.auth(segments[1]));
      }
      // DELETE /mcp/:name/auth — OAuth tokens mitao.
      if (req.method == 'DELETE' &&
          segments.length == 3 &&
          segments[0] == 'mcp' &&
          segments[2] == 'auth') {
        final mcp = _mcp;
        if (mcp == null) {
          res.statusCode = 400;
          return await _json(res, {'error': 'MCP configured nahi hai.'});
        }
        return await _json(res, await mcp.removeAuth(segments[1]));
      }
      // POST /instance/dispose — OpenCode ka reload endpoint: ChatBridge
      // is se engine reload karwata hai (reload-engine flag ke baad).
      // Custom providers + agents + MCP dobara parho + cache saaf karo.
      if (req.method == 'POST' && req.uri.path == '/instance/dispose') {
        if (customProvidersPath != null) {
          await CustomProviders.load(customProvidersPath!);
        }
        if (agentsDir != null) {
          await CustomAgents.load(agentsDir!);
        }
        await _mcp?.reload();
        _modelCache.clear();
        return await _json(res, {'ok': true});
      }
      if (segments.isNotEmpty && segments[0] == 'auth') {
        return await _handleAuth(req, segments);
      }
      if (segments.isNotEmpty && segments[0] == 'session') {
        return await _handleSession(req, segments);
      }
      res.statusCode = 404;
      return await _json(res, {'error': 'Unknown route: ${req.uri.path}'});
    } catch (e) {
      res.statusCode = 500;
      return await _json(res, {'error': e.toString()});
    }
  }

  /// GET /provider aur GET /config/providers ka jawab — OpenCode wali
  /// shakal (`all`/`providers`, `default`, `connected`). `connected` me
  /// wahi provider aate hain jin ki key save hai, taake Providers screen
  /// "Connected" dikhaye aur MarkBrain wiring kaam kare. `models` pehle
  /// models.dev catalog se aate hain (OpenCode ka asal rasta — har
  /// provider ke saare models), phir connected providers ke liye live
  /// `/models` se merge hote hain (catalog se nayi ids bhi aa jati hain).
  /// Sirf connected providers ko models milte hain — unconnected ko
  /// khaali map (Zain ka rule: Models page/sheet me sirf connected
  /// providers dikhte hain; is se jawab bhi chhota aur tez hota hai).
  Future<Map<String, Object?>> _providerCatalogJson() async {
    // Catalog background me load hota hai — pehli call kabhi is ka
    // intezar nahi karti; load hote hi cache clear ho kar agli call me
    // poori list aa jati hai.
    modelsDevCatalog.ensureLoaded();
    if (modelsDevCatalog.isLoaded && !_catalogWasLoaded) {
      _catalogWasLoaded = true;
      _modelCache.clear();
    }
    final catalog = modelsDevCatalog.current;
    // 239 providers ki keys parallel parho — sequential parhna slow hai.
    final allInfos = [...ProviderCatalog.all, ...CustomProviders.all];
    final keys = await Future.wait(allInfos.map((p) => keyProvider(p.id)));
    final connected = <String>[];
    final entries = <({ProviderInfo info, String? key, bool isConnected})>[];
    for (var i = 0; i < allInfos.length; i++) {
      final p = allInfos[i];
      final key = keys[i];
      final isConnected =
          (key != null && key.isNotEmpty) || _memoryKeys.containsKey(p.id);
      if (isConnected) connected.add(p.id);
      entries.add((info: p, key: key, isConnected: isConnected));
    }
    // Models sirf connected providers ke liye — unconnected ko khaali map
    // (gate yahan hai taake koi bhi UI ghalti se unconnected models na dikhaye).
    final modelsList = await Future.wait(
      entries.map((e) {
        if (!e.isConnected) return Future.value(<String, Object?>{});
        // Custom provider ke models models.dev me nahi hote — file me
        // save ki hui list hi us ka catalog hai (live /models se merge
        // hoti hai, _loadModels me).
        final stored = CustomProviders.modelsFor(e.info.id);
        final base = stored.isEmpty
            ? catalog[e.info.id] ?? {}
            : {
                for (final id in stored) id: {'id': id, 'name': id},
              };
        return _modelsFor(e.info, e.key, true, base);
      }),
    );
    final all = <Map<String, Object?>>[];
    for (var i = 0; i < entries.length; i++) {
      final p = entries[i].info;
      all.add({
        'id': p.id,
        'name': p.label,
        'env': p.envVars,
        'models': modelsList[i],
      });
    }
    return {
      'all': all,
      'providers': all,
      // Default hamesha OpenRouter Free Router (jab connected ho) —
      // pehle default khaali tha, is liye app koi model chunti hi
      // nahi thi ya purana paid model utha leti thi.
      'default': <String, Object?>{
        if (connected.contains('openrouter')) 'openrouter': 'openrouter/free',
      },
      'connected': connected,
    };
  }

  /// Ek provider ke models — cache, warna catalog + live merge (ya fallback).
  Future<Map<String, Object?>> _modelsFor(
    ProviderInfo info,
    String? key,
    bool connected,
    Map<String, Object?> catalogModels,
  ) async {
    final cached = _modelCache[info.id];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) <
            const Duration(minutes: 30)) {
      return cached.models;
    }
    final inFlight = _modelFetches[info.id];
    if (inFlight != null) return inFlight;
    final fut = _loadModels(info, key, connected, catalogModels);
    _modelFetches[info.id] = fut;
    try {
      final models = await fut;
      _modelCache[info.id] = _CachedModels(models, DateTime.now());
      return models;
    } catch (_) {
      // Fetcher phat gaya to bhi /provider 500 nahi hoga — fallback dikhega.
      return fallbackModels(info.id);
    } finally {
      _modelFetches.remove(info.id);
    }
  }

  /// Catalog models + live `/models` ka union. Catalog wali entry jeetti
  /// hai (us ke paas poora metadata hota hai); live sirf nayi ids add
  /// karta hai. Live /models sirf connected providers ke liye (unconnected
  /// ko _providerCatalogJson ka gate pehle hi rok deta hai).
  Future<Map<String, Object?>> _loadModels(
    ProviderInfo info,
    String? key,
    bool connected,
    Map<String, Object?> catalogModels,
  ) async {
    final merged = Map<String, Object?>.of(catalogModels);
    if (connected) {
      try {
        final live = await (modelFetcher ?? fetchProviderModels)(
          info,
          apiKey: key,
        );
        if (live.isNotEmpty) {
          // Live list hi sach hai: catalog me jo model live me nahi hai wo
          // mar chuka hai (free models roz rotate hote hain) — hata do
          // taake user mara hua model chun hi na sake. Live khaali ho to
          // catalog rehne do (transient khaali jawab sab kuch na mita de).
          merged.removeWhere((id, _) => !live.containsKey(id));
        }
        for (final e in live.entries) {
          merged.putIfAbsent(e.key, () => e.value);
        }
      } catch (_) {
        // Live fail ho to catalog hi kaafi hai.
      }
    }
    if (merged.isEmpty) return fallbackModels(info.id);
    // OpenRouter par sirf free models — paid list me aayein hi nahi.
    // Free Router hamesha list me pehle ho (live /models me kabhi
    // nahi bhi aata), taake default hamesha chun sakay.
    if (info.id == 'openrouter') {
      merged.removeWhere((id, _) => !isFreeOpenRouterModel(id));
      if (merged.isEmpty) return fallbackModels(info.id);
      // Free Router hamesha pehle (default hai) + saaf naam; catalog
      // me na ho to khud entry banao taake default hamesha mile.
      final free = merged.remove('openrouter/free');
      if (free != null) {
        final entry = Map<String, Object?>.of(free as Map<String, Object?>);
        entry['name'] = 'OpenRouter Free Router';
        return {'openrouter/free': entry, ...merged};
      }
      return <String, Object?>{
        'openrouter/free': {
          'id': 'openrouter/free',
          'name': 'OpenRouter Free Router',
          'limit': {'context': 0, 'output': 0},
        },
        ...merged,
      };
    }
    return merged;
  }

  Future<void> _handleAuth(HttpRequest req, List<String> segments) async {
    final res = req.response;
    // GET /auth — save ki hui keys ki list.
    if (req.method == 'GET' && segments.length == 1) {
      final list = <Map<String, Object?>>[];
      for (final p in [...ProviderCatalog.all, ...CustomProviders.all]) {
        final key = await keyProvider(p.id);
        if ((key != null && key.isNotEmpty) || _memoryKeys.containsKey(p.id)) {
          list.add({'type': 'api', 'providerID': p.id});
        }
      }
      return _json(res, list);
    }
    if (segments.length < 2) {
      res.statusCode = 404;
      return _json(res, {'error': 'Provider id chahiye.'});
    }
    final providerId = segments[1];
    // PUT /auth/:id — key save karo (BYOK). App ka Providers screen isi
    // se key bhejta hai; is route ke baghair "Unknown route" 404 aata tha.
    if (req.method == 'PUT' && segments.length == 2) {
      final body = await _readJson(req);
      final type = (body['type'] as String?) ?? 'api';
      String key = '';
      if (type == 'oauth') {
        // OAuth: access token ho to wahi key hai, warna refresh token.
        key = (body['access'] as String?) ?? '';
        if (key.isEmpty) key = (body['refresh'] as String?) ?? '';
      } else {
        key = (body['key'] as String?) ?? '';
      }
      key = key.trim();
      if (key.isEmpty) {
        res.statusCode = 400;
        return _json(res, {'error': 'Key khaali hai.'});
      }
      // OpenRouter ki key save se pehle check karo: /models baghair key
      // ke bhi 200 deta hai, is liye model list key valid honay ka saboot
      // nahi thi — adhoori key save ho kar har prompt par 401 deti thi.
      // /auth/key asal jaanch hai. Network fail ho to save rokna nahi
      // (offline ho sakta hai), sirf pakka 401/403 par reject.
      if (providerId == 'openrouter' && type == 'api') {
        final verdict = await (openRouterKeyValidator ?? _validateOpenRouterKey)(key);
        if (verdict != null) {
          res.statusCode = 400;
          return _json(res, {'error': verdict, 'message': verdict});
        }
      }
      if (keySaver != null) {
        await keySaver!(providerId, key);
      } else {
        _memoryKeys[providerId] = key;
      }
      // Nayi key = models dobara fetch hon (purani cache bekaar hai).
      _modelCache.remove(providerId);
      return _json(res, {'type': type, 'providerID': providerId});
    }
    res.statusCode = 404;
    return _json(res, {'error': 'Unknown auth route.'});
  }

  /// OpenRouter key ki asal jaanch — reject ho to wajah, warna null
  /// (valid ya network ki wajah se jaanch na ho saki).
  static Future<String?> _validateOpenRouterKey(String key) async {
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse('https://openrouter.ai/api/v1/auth/key'))
          .timeout(const Duration(seconds: 10));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      await resp.drain<void>();
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        return 'OpenRouter ne key reject ki (${resp.statusCode}) — key '
            'adhoori ya ghalat hai. Poori key dobara copy karke lagao. '
            'Key save nahi hui.';
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _handleSse(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Content-Type', 'text/event-stream');
    res.headers.set('Cache-Control', 'no-cache');
    res.headers.set('Connection', 'keep-alive');
    final controller = StreamController<String>();
    final done = Completer<void>();
    _sseClients.add(controller);
    _sseHandlers.add(done);
    controller.add(': connected\n\n');
    // Heartbeat: khaamosh connection chup-chaap mar jata hai aur
    // client ko pata nahi chalta (Working atka rehta tha). Har 15s
    // comment bhejo; client 40s khaamoshi par reconnect karta hai.
    final heartbeat = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!controller.isClosed) controller.add(': ping\n\n');
    });
    // Client is par sessions + busy chats ke messages dobara parhta hai —
    // reconnect ke beech khoye hue events ki kami poori ho jati hai.
    _emit('server.connected', {});
    try {
      await for (final line in controller.stream) {
        res.write(line);
        // Flush zaroori hai — is ke baghair HttpResponse events ko apne
        // buffer me rok kar rakhta hai aur client ko kabhi kuch nahi
        // milta (ye bhi "message nahi ja raha" ki ek wajah thi).
        await res.flush();
      }
    } catch (_) {
      // Client disconnect ho gaya — connection band kar do.
    } finally {
      heartbeat.cancel();
      _sseClients.remove(controller);
      await controller.close();
      try {
        await res.close();
      } catch (_) {}
      _sseHandlers.remove(done);
      done.complete();
    }
  }

  Future<void> _handleSession(HttpRequest req, List<String> segments) async {
    final res = req.response;
    // POST /session — nayi session.
    if (req.method == 'POST' && segments.length == 1) {
      final body = await _readJson(req);
      final session = EngineSession(
        id: _nextId('ses'),
        directory: (body['directory'] as String?) ?? config.workspaceDir,
        title: (body['title'] as String?) ?? 'New session',
      );
      _sessions[session.id] = session;
      _persist();
      _emit('session.created', {'info': session.toJson()});
      res.statusCode = 201;
      return _json(res, session.toJson());
    }
    // GET /session — list (optional ?directory= filter).
    if (req.method == 'GET' && segments.length == 1) {
      final dir = req.uri.queryParameters['directory'];
      final list = _sessions.values
          .where((s) => dir == null || s.directory == dir)
          .map((s) => s.toJson())
          .toList();
      return _json(res, list);
    }
    if (segments.length < 2) {
      res.statusCode = 404;
      return _json(res, {'error': 'Session id chahiye.'});
    }
    // GET /session/status — refreshSessions har dafa mangta hai. Ye
    // session id nahi hai, is liye lookup se pehle pakro.
    if (req.method == 'GET' &&
        segments.length == 2 &&
        segments[1] == 'status') {
      return _json(res, {
        for (final s in _sessions.values)
          s.id: {'type': _busySessions.contains(s.id) ? 'busy' : 'idle'},
      });
    }
    final session = _sessions[segments[1]];
    if (session == null) {
      res.statusCode = 404;
      return _json(res, {'error': 'Session nahi mili.'});
    }
    // GET /session/:id
    if (req.method == 'GET' && segments.length == 2) {
      return _json(res, session.toJson());
    }
    // PATCH /session/:id — rename.
    if (req.method == 'PATCH' && segments.length == 2) {
      final body = await _readJson(req);
      final title = body['title'] as String?;
      if (title != null && title.isNotEmpty) {
        session.title = title;
        session.updatedAt = DateTime.now();
        _persist();
        _emit('session.updated', {'info': session.toJson()});
      }
      return _json(res, session.toJson());
    }
    // DELETE /session/:id
    if (req.method == 'DELETE' && segments.length == 2) {
      final gone = session.toJson();
      _sessions.remove(session.id);
      _busySessions.remove(session.id);
      _persist();
      _emit('session.deleted', {'info': gone});
      return _json(res, {'deleted': true});
    }
    // GET /session/:id/message — client top-level list chahta hai
    // (`[{info, parts}]`), wrapper map nahi. `?limit=` aakhri N deta hai.
    if (req.method == 'GET' &&
        segments.length == 3 &&
        segments[2] == 'message') {
      var list = session.messages.map((m) => m.entryJson(session.id)).toList();
      final limit = int.tryParse(req.uri.queryParameters['limit'] ?? '');
      if (limit != null && limit > 0 && list.length > limit) {
        list = list.sublist(list.length - limit);
      }
      return _json(res, list);
    }
    // GET /session/:id/children — Mark Engine v1 me sub-agent nahi hai.
    if (req.method == 'GET' &&
        segments.length == 3 &&
        segments[2] == 'children') {
      return _json(res, []);
    }
    // POST /session/:id/abort — run ko asal me roko: handle cancel karo
    // (loop agle step par rukta hai) aur provider ki stream band karo
    // (atakaa hua stream foran khatam hota hai). Pehle sirf idle emit
    // hota tha — run background me chalta rehta tha aur Working dobara
    // aa jata tha.
    if (req.method == 'POST' &&
        segments.length == 3 &&
        segments[2] == 'abort') {
      final handles = _activeRuns[session.id];
      if (handles != null) {
        for (final h in handles) {
          h.cancelled = true;
          h.provider?.cancelActive();
        }
      }
      _busySessions.remove(session.id);
      _persist();
      _emit('session.idle', {'sessionID': session.id});
      return _json(res, {});
    }
    // POST /session/:id/permissions/:pid — approval card ka jawab
    // (once/always/reject). Loop isi par ruka hota hai.
    if (req.method == 'POST' &&
        segments.length == 4 &&
        segments[2] == 'permissions') {
      final body = await _readJson(req);
      final response = body['response']?.toString() ?? 'reject';
      final pending = _pendingPermissions.remove(segments[3]);
      if (pending != null && !pending.completer.isCompleted) {
        if (response == 'always' && pending.command.isNotEmpty) {
          _alwaysApproved.add(pending.command);
        }
        pending.completer.complete(response == 'once' || response == 'always');
      }
      _emit('permission.replied', {
        'sessionID': session.id,
        'permissionID': segments[3],
        'response': response,
      });
      return _json(res, {'ok': true});
    }
    // POST /session/:id/prompt_async — turant jawab, kaam background me.
    if (req.method == 'POST' &&
        segments.length == 3 &&
        segments[2] == 'prompt_async') {
      final body = await _readJson(req);
      final text = _extractPromptText(body);
      final isFirst = session.messages.isEmpty;
      final userMsg = EngineMessage(
        id: _nextId('msg'),
        role: 'user',
        content: text,
      );
      session.messages.add(userMsg);
      session.updatedAt = DateTime.now();
      // Pehla message — list me "New session" ke bajaye asal mauzu dikhe.
      if (isFirst && session.title == 'New session') {
        final firstLine = text.trim().split('\n').first.trim();
        if (firstLine.isNotEmpty) {
          session.title = firstLine.length > 40
              ? '${firstLine.substring(0, 40)}…'
              : firstLine;
          _emit('session.updated', {'info': session.toJson()});
        }
      }
      _persist();
      // Store ke paas `message.created` ka case hi nahi hai — sirf
      // `message.updated` + `info` chalta hai, phir text part alag se.
      _emit('message.updated', {'info': userMsg.infoJson(session.id)});
      _emit('message.part.updated', {
        'part': {
          'id': 'prt_${userMsg.id}',
          'sessionID': session.id,
          'messageID': userMsg.id,
          'type': 'text',
          'text': text,
        },
      });
      final selection = _parseModelSelection(body);
      _busySessions.add(session.id);
      _emit('session.status', {
        'sessionID': session.id,
        'status': {'type': 'busy'},
      });
      // Background run — response turant. Client mode ka agent naam
      // bhejta hai (chat/search/plan/... ya null = auto).
      unawaited(
        _runPrompt(session, selection, agent: (body['agent'] as String?)),
      );
      res.statusCode = 201;
      return _json(res, userMsg.infoJson(session.id));
    }
    res.statusCode = 404;
    return _json(res, {'error': 'Unknown session route.'});
  }

  /// Client `model` ko Map bhejta hai (`{providerID, modelID}`) — String
  /// cast yahan TypeError phainkta tha aur poora run khaamoshi se mar
  /// jata tha. `"provider/model"` string bhi qabool hai; kuch na ho to
  /// config ke defaults.
  ({String providerId, String modelId}) _parseModelSelection(
    Map<String, Object?> body,
  ) {
    // Agent ne select_model se agla model chuna ho to wo chalao,
    // ek dafa use karke file delete kar do.
    try {
      final f = File('${config.workspaceDir}/.mark/selected-model.json');
      if (f.existsSync()) {
        final j = jsonDecode(f.readAsStringSync());
        f.deleteSync();
        if (j is Map) {
          final pid = j['providerID'] as String?;
          final mid = j['modelID'] as String?;
          if (pid != null && pid.isNotEmpty && mid != null && mid.isNotEmpty) {
            return _freeGuard(pid, mid);
          }
        }
      }
    } catch (_) {}
    final raw = body['model'];
    if (raw is Map) {
      final pid = raw['providerID'] as String?;
      final mid = raw['modelID'] as String?;
      if (pid != null && pid.isNotEmpty && mid != null && mid.isNotEmpty) {
        return _freeGuard(pid, mid);
      }
    } else if (raw is String && raw.contains('/')) {
      final i = raw.indexOf('/');
      final pid = raw.substring(0, i);
      final mid = raw.substring(i + 1);
      if (pid.isNotEmpty && mid.isNotEmpty) {
        return _freeGuard(pid, mid);
      }
    }
    return _freeGuard(config.providerId, config.model);
  }

  /// OpenRouter paid model kabhi na chale — purani selection paid ho to
  /// free router par gira do.
  ({String providerId, String modelId}) _freeGuard(String pid, String mid) =>
      (pid == 'openrouter' && !isFreeOpenRouterModel(mid))
      ? (providerId: pid, modelId: 'openrouter/free')
      : (providerId: pid, modelId: mid);

  /// Background run — har raasta `session.idle` par khatam hota hai
  /// (finally), warna UI ka spinner hamesha ke liye atak jata hai. Koi bhi
  /// throw yahan pakra jata hai aur `session.error` ke zariye UI tak
  /// pohanchta hai; pehle throw khaamoshi se run maar deta tha.
  ///
  /// Atakne ke khilaf teen hifazatein hain: provider stream ka stall
  /// timeout (180s beech me chup — reasoning models 1-3 minute sochte
  /// hain), abort ka asli cancel (stream band + loop rukta hai), aur
  /// [runTimeout] ka backstop (15 min).
  ///
  /// Model ki limits (models.dev catalog se). Catalog load na hua ho
  /// ya model na mile to (0, 0) — phir defaults chalte hain.
  ({int context, int output}) _modelLimits(String providerId, String modelId) {
    modelsDevCatalog.ensureLoaded();
    final models = modelsDevCatalog.current[providerId];
    final model = models?[modelId] as Map<String, Object?>?;
    final limit = model?['limit'] as Map<String, Object?>?;
    return (
      context: (limit?['context'] as num?)?.toInt() ?? 0,
      output: (limit?['output'] as num?)?.toInt() ?? 0,
    );
  }

  /// Provider ki key — pehle asal store ([keyProvider]), warna PUT /auth
  /// se memory me save hui key. Pehle run sirf [keyProvider] dekhta tha,
  /// is liye keySaver null (memory mode) me save ki hui key run me
  /// "API key nahi mili" deti thi (physical test, 2026-12-24).
  Future<String?> _keyFor(String providerId) async {
    final key = await keyProvider(providerId);
    if (key != null && key.isNotEmpty) return key;
    return _memoryKeys[providerId];
  }

  /// Kya user app/website banana chahta hai? (AppBuilder routing)
  static bool _isAppBuildRequest(String text) {
    final t = text.toLowerCase();
    final wantsBuild =
        t.contains('bana') ||
        t.contains('build') ||
        t.contains('create') ||
        t.contains('develop');
    if (!wantsBuild) return false;
    return t.contains('app') ||
        t.contains('website') ||
        t.contains('web app') ||
        t.contains('web page') ||
        t.contains('tracker') ||
        t.contains('game') ||
        t.contains('dashboard') ||
        t.contains('landing') ||
        t.contains('portfolio') ||
        t.contains('shop') ||
        t.contains('store') ||
        t.contains('calculator') ||
        t.contains('todo') ||
        t.contains('chat') ||
        t.contains('quiz') ||
        t.contains('timer') ||
        t.contains('converter') ||
        t.contains('editor') ||
        t.contains('player') ||
        t.contains('manager') ||
        t.contains('clone') ||
        t.contains('site') ||
        t.contains('tool') ||
        t.contains('platform') ||
        t.contains('system') ||
        t.contains('page');
  }

  /// Kya ye turn pehle ki app-build ka continuation hai — jaise
  /// "continue", "live link do", "preview dikhao"? Aise turn bhi
  /// AppBuilder se guzarte hain (verify ke saath), warna model text
  /// likh kar ruk jata hai aur app adhoori reh jati hai.
  static bool isAppBuildContinuation(List<ChatMessage> history, String text) {
    final t = text.toLowerCase();
    final isContinuation =
        t.contains('continue') ||
        t.contains('jaari') ||
        t.contains('aage') ||
        t.contains('live link') ||
        t.contains('preview') ||
        t.contains('deploy') ||
        t.contains('bana do') ||
        t.contains('kar do') ||
        t.contains('karo') ||
        t.contains('complete') ||
        t.contains('khatam') ||
        t.contains('finish') ||
        t.contains('chalao') ||
        t.contains('dikhao') ||
        t.contains('fix') ||
        t.contains('theek') ||
        t.contains('add') ||
        t.contains('shamil');
    if (!isContinuation) return false;
    return history.any(
      (m) => m.role == 'user' && _isAppBuildRequest(m.content ?? ''),
    );
  }

  /// History me pehli app-build request (continuation ka brief).
  static String? originalBuildRequest(List<ChatMessage> history) {
    for (final m in history) {
      if (m.role == 'user' && _isAppBuildRequest(m.content ?? '')) {
        return m.content;
      }
    }
    return null;
  }

  /// App kis platform par bane — default react-web (phone par viewable).
  static String _detectPlatform(String text) {
    final t = text.toLowerCase();
    if (t.contains('flutter') ||
        t.contains('android app') ||
        t.contains('mobile app') ||
        t.contains('ios app')) {
      return 'flutter';
    }
    return 'react-web';
  }

  Future<void> _runPrompt(
    EngineSession session,
    ({String providerId, String modelId}) selection, {
    String? agent,
  }) async {
    // Mode (client ka agent naam) — hidayat + tool filter + platform.
    final mode = ModeConfig.forAgent(agent);
    final assistantMsg = EngineMessage(
      id: _nextId('msg'),
      role: 'assistant',
      content: '',
      providerId: selection.providerId,
      modelId: selection.modelId,
    );
    final partId = 'prt_${assistantMsg.id}';
    session.messages.add(assistantMsg);
    // Abort isi handle se run rokta hai (cancel flag + provider stream).
    final handle = _RunHandle();
    (_activeRuns[session.id] ??= []).add(handle);
    _emit('message.updated', {'info': assistantMsg.infoJson(session.id)});

    void emitTextPart(String text) {
      _emit('message.part.updated', {
        'part': {
          'id': partId,
          'sessionID': session.id,
          'messageID': assistantMsg.id,
          'type': 'text',
          'text': text,
        },
      });
    }

    void emitError(String name, String message) {
      var text = message;
      // Model mar gaya ho to user ko seedha rasta batao — raw 404 se
      // samajh nahi aata ke karna kya hai.
      final lower = message.toLowerCase();
      if (lower.contains('no longer available') ||
          (lower.contains('404') && lower.contains('openrouter')) ||
          lower.contains('rate limit')) {
        // Engine free models khud badal kar dekh chuka hai; user ko
        // model chunne ka sawal nahi dena.
        text =
            'Free models is waqt jawab nahi de rahe (rate limit / model '
            'khatam). Thori dair baad wohi message dobara bhejo — app '
            'khud free model chune gi.';
      }
      if (assistantMsg.content.isEmpty) assistantMsg.content = text;
      emitTextPart(assistantMsg.content);
      _emit('session.error', {
        'sessionID': session.id,
        'error': {
          'name': name,
          'data': {'message': text},
        },
      });
    }

    // Timeout ke baad orphan loop ke events ignore karo — warna woh
    // khatam shuda run me text daalta rehta hai.
    var stopped = false;
    final reasoningBuf = StringBuffer();
    String? reasoningPartId;

    void emitReasoningPart({bool done = false}) {
      reasoningPartId ??= _nextId('prt');
      _emit('message.part.updated', {
        'part': {
          'id': reasoningPartId,
          'sessionID': session.id,
          'messageID': assistantMsg.id,
          'type': 'reasoning',
          'text': reasoningBuf.toString(),
          if (done) 'time': {'end': DateTime.now().millisecondsSinceEpoch},
        },
      });
    }

    try {
      // User ne picker me jo provider/model chuna, wahi chalta hai —
      // pehle hamesha config ka default (openrouter) chalta tha.
      final apiKey = await _keyFor(selection.providerId);
      if (apiKey == null || apiKey.isEmpty) {
        emitError(
          'MissingApiKey',
          'API key nahi mili. Settings me ${selection.providerId} '
              'ki key lagao (BYOK).',
        );
        return;
      }
      late final ChatProvider provider;
      try {
        provider = ProviderRegistry.build(
          providerId: selection.providerId,
          apiKey: apiKey,
        );
      } catch (e) {
        emitError('ProviderError', e.toString());
        return;
      }
      handle.provider = provider;
      // Bootstrap bhi atak sakta hai (proot) — is ka bhi waqt muqarrar hai.
      final ctx =
          (await contextFactory(session.directory).timeout(
            runTimeout,
            onTimeout: () => throw TimeoutException(
              'Workspace tayyar nahi hua — ${_timeoutLabel()} se zyada lag gaya.',
            ),
          )).copyWith(
            sessionId: session.id,
            // Khatarnak command/tool par approval card — loop yahan
            // rukta hai jab tak user once/always/reject na kare.
            // 10 minute jawab na aaye to reject (run latka nahi rehta).
            onAskPermission: (tool, args) async {
              final command = args['command']?.toString() ?? '';
              if (command.isNotEmpty && _alwaysApproved.contains(command)) {
                return true;
              }
              final id = _nextId('per');
              final completer = Completer<bool>();
              _pendingPermissions[id] = (
                completer: completer,
                command: command,
              );
              _emit('permission.updated', {
                'id': id,
                'type': tool.name,
                'sessionID': session.id,
                'title': 'Permission needed: ${tool.name}',
                'pattern': command.isNotEmpty ? command : tool.name,
              });
              final approved = await completer.future.timeout(
                const Duration(minutes: 10),
                onTimeout: () => false,
              );
              _pendingPermissions.remove(id);
              return approved;
            },
          );
      // Skills (SKILL.md list) — system prompt me jayengi.
      // Plugins ke skills bhi judte hain (user ki skill jeetti hai).
      var skillsSection = '';
      var runHooks = ToolHooks.none;
      try {
        final plugins = pluginsDir == null
            ? const <PluginInfo>[]
            : await loadPlugins(pluginsDir!);
        final skills = <SkillInfo>[];
        final bridgeDir = ctx.bridgeDir;
        if (bridgeDir != null && bridgeDir.isNotEmpty) {
          skills.addAll(
            await loadSkills(
              '${prootRootFromBridge(bridgeDir)}/.config/opencode/skills',
            ),
          );
        }
        final seen = skills.map((s) => s.name.toLowerCase()).toSet();
        for (final skill in await pluginSkills(plugins)) {
          if (seen.add(skill.name.toLowerCase())) skills.add(skill);
        }
        skillsSection = skillsPromptSection(skills);
        // Hooks: user ki hooks.json + plugins ke hooks.
        if (hooksFile != null) {
          runHooks = runHooks + await loadShellHooks(hooksFile!, ctx.runner);
        }
        runHooks = runHooks + await pluginHooks(plugins, ctx.runner);
      } catch (_) {}
      // Run ke tools: built-in + MCP, mode se filter.
      final runTools = mode.filter<Tool>([
        ...defaultTools(),
        ...?_mcp?.tools,
      ], (t) => t.definition.name);
      final buf = StringBuffer();
      String? loopError;
      // Tool result event me call id nahi hoti, is liye naam se map karo.
      final toolParts = <String, Map<String, Object?>>{};
      // Chal raha assistant message history me nahi jata.
      final history = session.messages
          .where((m) => m != assistantMsg)
          .map((m) => m.toChatMessage())
          .toList();
      // User ka prompt — aakhri user message.
      var userText = '';
      for (var i = session.messages.length - 1; i >= 0; i--) {
        if (session.messages[i].role == 'user') {
          userText = session.messages[i].content;
          break;
        }
      }

      void handleEvent(AgentEvent event) {
        if (stopped || handle.cancelled) return;
        if (event is AgentTextRollbackEvent) {
          // Stall recovery: is step ka aadha text/reasoning UI se
          // hata do (dobara koshish shuru se likhegi) — warna
          // kamzor model wahi baat dohra deta hai.
          final full = buf.toString();
          final keep = (full.length - event.chars).clamp(0, full.length);
          buf
            ..clear()
            ..write(full.substring(0, keep));
          assistantMsg.content = buf.toString();
          emitTextPart(buf.toString());
          final fullReasoning = reasoningBuf.toString();
          final keepReasoning = (fullReasoning.length - event.reasoningChars)
              .clamp(0, fullReasoning.length);
          reasoningBuf
            ..clear()
            ..write(fullReasoning.substring(0, keepReasoning));
          emitReasoningPart();
        } else if (event is AgentTextEvent) {
          buf.write(event.text);
          assistantMsg.content = buf.toString();
          emitTextPart(buf.toString());
        } else if (event is AgentReasoningEvent) {
          reasoningBuf.write(event.text);
          emitReasoningPart();
        } else if (event is AgentToolCallEvent) {
          final tpId = _nextId('prt');
          final input = _safeJsonArgs(event.call.argumentsJson);
          toolParts[event.call.id] = {
            'id': tpId,
            'callID': event.call.id,
            'tool': event.call.name,
            'input': input,
          };
          _emit('message.part.updated', {
            'part': {
              'id': tpId,
              'sessionID': session.id,
              'messageID': assistantMsg.id,
              'type': 'tool',
              'tool': event.call.name,
              'callID': event.call.id,
              'state': {'status': 'running', 'input': input},
            },
          });
        } else if (event is AgentToolResultEvent) {
          // Call id se map karo — parallel calls (do task) me naam
          // ek jaisa hota hai. Purane events (callId null) ke liye
          // naam se fallback.
          final prev = event.callId != null
              ? toolParts[event.callId]
              : toolParts.values.firstWhere(
                  (p) => p['tool'] == event.toolName,
                  orElse: () => {},
                );
          if (prev != null && prev.isNotEmpty) {
            _emit('message.part.updated', {
              'part': {
                'id': prev['id'],
                'sessionID': session.id,
                'messageID': assistantMsg.id,
                'type': 'tool',
                'tool': event.toolName,
                'callID': prev['callID'],
                'state': {
                  'status': event.ok ? 'completed' : 'error',
                  'input': prev['input'],
                  if (event.ok) 'output': event.output,
                  if (!event.ok) 'error': event.output,
                },
              },
            });
          }
        } else if (event is AgentErrorEvent) {
          loopError = event.message;
        }
      }

      // Backstop — orphan loop ke events `stopped` ki wajah se ignore
      // hote hain, aur woh agle step par cancelled dekh kar rukta hai.
      AgentResult timeoutResult() {
        loopError =
            'Run ka waqt khatam ho gaya — ${_timeoutLabel()} se zyada '
            'chal raha tha, is liye rok diya gaya.';
        stopped = true;
        handle.cancelled = true;
        return AgentResult(
          text: buf.toString(),
          stepsUsed: 0,
          toolCallsMade: 0,
          finishReason: 'error',
          estimatedInputTokens: 0,
          estimatedOutputTokens: 0,
        );
      }

      // Model limits (catalog se) — context budget + output limit fit karo.
      final limits = _modelLimits(selection.providerId, selection.modelId);
      final fittedBudget = limits.context > 0
          ? min(
              config.contextBudgetTokens,
              max(2000, (limits.context * 0.85).toInt()),
            )
          : config.contextBudgetTokens;
      // Catalog na mile (router/custom model) to 4096 bohat kam tha:
      // reasoning tokens hi kha jate the, jawab '**...' beech me kat jata
      // tha. 16384 do — fitMaxTokens window ke hisab se khud cap karta hai.
      final maxOutput = limits.output > 0 ? limits.output : 16384;

      // Project ki apni hidayat (AGENTS.md) — model in par amal kare.
      final instructions = await readProjectInstructions(ctx.workspaceDir);

      // Compaction handler — chhote model se structured summary.
      CompactionHandler makeCompactionHandler(ChatProvider p, String modelId) {
        return (messages) async {
          try {
            final transcript = messages
                .where((m) => m.role != 'system')
                .map((m) => '[${m.role}] ${m.content ?? ''}')
                .join('\n');
            final capped = transcript.length > 30000
                ? '…${transcript.substring(transcript.length - 30000)}'
                : transcript;
            final res = await p.chat(
              model: config.smallModel ?? modelId,
              messages: [
                const ChatMessage.system(
                  'You write precise session summaries for a coding agent.',
                ),
                ChatMessage.user(Constitution.compactionSummaryPrompt(capped)),
              ],
              temperature: 0.2,
              maxTokens: 2000,
            );
            return res.text.isNotEmpty ? res.text : 'Summary khaali aaya.';
          } catch (e) {
            return 'Summary ban nahi saka ($e) — purani history ka nichor maujood nahi.';
          }
        };
      }

      Future<AgentResult> runNormalLoop(ChatProvider p, String modelId) async {
        final loop = AgentLoop(
          provider: p,
          model: modelId,
          // 404/429 par khud free model badlo (sirf OpenRouter par,
          // sirf free chain) — user ko error/sawal nahi milta.
          fallbackModels: selection.providerId == 'openrouter'
              ? openRouterFreeFallbacks
              : const [],
          tools: runTools,
          toolContext: ctx,
          providerFactory: () => ProviderRegistry.build(
            providerId: selection.providerId,
            apiKey: apiKey,
          ),
          maxSteps: config.maxSteps,
          contextBudgetTokens: fittedBudget,
          isCancelled: () => handle.cancelled,
          maxOutputTokens: maxOutput,
          onCompact: makeCompactionHandler(p, modelId),
          // AGENTS.md loop ko alag se bhi — chunk reminder aur
          // subagents tak jaye, sirf system prompt par na rukay.
          projectInstructions: instructions,
          // Done-gate: file badli ho to engine khud analyze/test
          // chalaye ga, model ke "ho gaya" par done nahi hoga.
          // Pehle normal chat me verify sirf model ki marzi thi.
          verifyChecksProvider: () => detectVerifyChecks(ctx),
          maxVerifyAttempts: config.maxVerifyAttempts,
          hooks: runHooks,
        );
        return loop.run(
          systemPrompt: Constitution.buildSystemPrompt(
            agentIdentity:
                'You are Mark, a helpful AI coding agent inside '
                'the Mark Code app. You work in the project at '
                '${session.directory}.\n\nMode: ${mode.prompt}'
                '${skillsSection.isEmpty ? '' : '\n\n$skillsSection'}',
            environment: Constitution.environmentBlock(
              workspaceDir: Platform.isAndroid
                  ? (ctx.guestWorkspaceDir ?? session.directory)
                  : ctx.workspaceDir,
              listing: workspaceListing(ctx),
              desktop: !Platform.isAndroid,
            ),
            projectMemory: memory?.buildBlock(),
            projectInstructions: instructions,
          ),
          history: history,
          onEvent: handleEvent,
        );
      }

      Future<AgentResult> runAppBuilder(String briefPrompt) async {
        final builder = AppBuilder(
          config: config.copyWith(
            providerId: selection.providerId,
            model: selection.modelId,
            workspaceDir: session.directory,
            contextBudgetTokens: fittedBudget,
            maxOutputTokens: maxOutput,
          ),
          keyProvider: _keyFor,
          contextFactory: contextFactory,
        );
        final build = await builder.runBrief(
          briefPrompt,
          platform: mode.appBuilderPlatform ?? _detectPlatform(briefPrompt),
          workspaceDir: session.directory,
          historyPrefix: history,
          isCancelled: () => handle.cancelled,
          onCompact: makeCompactionHandler(provider, selection.modelId),
          onEvent: handleEvent,
          sessionId: session.id,
          projectInstructions: instructions,
        );
        if (build.summary.isNotEmpty) {
          handleEvent(AgentTextEvent('\n\n${build.summary}'));
        }
        return AgentResult(
          text: buf.toString(),
          stepsUsed: build.stepsUsed,
          toolCallsMade: 0,
          finishReason: (build.success || build.awaitingUser)
              ? 'done'
              : 'error',
          estimatedInputTokens: 0,
          estimatedOutputTokens: 0,
        );
      }

      // Read-only/talk-only modes me AppBuilder band hai.
      final appRequest = mode.allowsBuilding && _isAppBuildRequest(userText);
      // Pehle ki build ka continuation ("continue", "live link do") bhi
      // AppBuilder se guzre — asal request brief ke liye history se lo.
      final continuation =
          mode.allowsBuilding &&
          !appRequest &&
          isAppBuildContinuation(history, userText);
      final briefPrompt = continuation
          ? (originalBuildRequest(history) ?? userText)
          : userText;
      final runFuture = (appRequest || continuation)
          ? runAppBuilder(briefPrompt)
          : runNormalLoop(provider, selection.modelId);
      final result = await runFuture.timeout(
        runTimeout,
        onTimeout: timeoutResult,
      );

      assistantMsg.content = result.text;
      assistantMsg.reasoning = reasoningBuf.toString();
      assistantMsg.completedAt = DateTime.now();
      session.updatedAt = DateTime.now();
      if (reasoningBuf.isNotEmpty) emitReasoningPart(done: true);
      _emit('message.updated', {'info': assistantMsg.infoJson(session.id)});
      if (result.finishReason == 'error') {
        emitError(
          'MarkEngineError',
          loopError ?? 'Run fail ho gaya (finish: error).',
        );
      }
    } catch (e) {
      emitError('MarkEngineError', e.toString());
    } finally {
      // Sirf apna handle hatao — doosra parallel run chal raha ho to
      // session busy rehti hai, idle tabhi jab aakhri run khatam ho.
      final handles = _activeRuns[session.id];
      handles?.remove(handle);
      if (handles == null || handles.isEmpty) {
        _activeRuns.remove(session.id);
        _busySessions.remove(session.id);
        _persist();
        _emit('session.idle', {'sessionID': session.id});
      } else {
        _persist();
      }
    }
  }

  String _timeoutLabel() => runTimeout.inMinutes >= 1
      ? '${runTimeout.inMinutes} minute'
      : '${runTimeout.inSeconds} second';

  /// Tool call ke arguments JSON hain to map, warna raw string lapet kar.
  Map<String, Object?> _safeJsonArgs(String args) {
    try {
      final decoded = jsonDecode(args);
      if (decoded is Map<String, Object?>) return decoded;
      return {'value': decoded};
    } catch (_) {
      return {'raw': args};
    }
  }

  String _extractPromptText(Map<String, Object?> body) {
    final parts = body['parts'] as List?;
    if (parts != null) {
      final texts = <String>[];
      for (final p in parts) {
        if (p is Map<String, Object?> && p['type'] == 'text') {
          texts.add((p['text'] as String?) ?? '');
        }
      }
      if (texts.isNotEmpty) return texts.join('\n');
    }
    return (body['text'] as String?) ?? '';
  }

  Future<Map<String, Object?>> _readJson(HttpRequest req) async {
    try {
      final text = await utf8.decoder.bind(req).join();
      if (text.isEmpty) return {};
      final decoded = jsonDecode(text);
      return decoded is Map<String, Object?> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _json(HttpResponse res, Object data) async {
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(data));
    await res.close();
  }
}
