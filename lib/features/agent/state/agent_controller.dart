import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/widgets/animated_mascot/mascot.dart';
import '../../../services/foreground_service.dart';
import '../../../services/log_hub.dart';
import '../../../services/opencode/models/models.dart';
import '../../../services/opencode/opencode_client.dart';
import '../../../services/engine_selector.dart';
import '../../../services/opencode/opencode_server_manager.dart';
import '../../../services/opencode/opencode_settings.dart';
import '../../../services/opencode/sse_event_stream.dart';
import '../../../services/opencode/project_memory_prompt.dart';
import 'run_watchdog.dart';
import 'session_store.dart';

/// App-wide agent state: HTTP client, live event stream, catalog data and the
/// per-chat model/agent selection. Screens listen to it (and to [store]).
class AgentController extends ChangeNotifier {
  AgentController._() {
    _sse = SseEventStream(() => client.eventUri);
    _sse.events.listen(_onEvent);
    store.onToolPart = _mirrorToolLogs;
    server.addListener(_onServerChanged);
  }
  static final instance = AgentController._();

  final settings = OpenCodeSettings.instance;
  final server = EngineSupervisor.instance;
  final store = SessionStore();
  final client = OpenCodeClient();
  late final SseEventStream _sse;

  /// Spots commands and model runs that went silent, stops them and tells
  /// the AI why (see [RunWatchdog]).
  late final RunWatchdog watchdog = RunWatchdog(this);

  OcProviderCatalog providers = OcProviderCatalog.empty;
  List<OcCommand> commands = const [];
  List<OcAgent> agents = const [];
  List<OcMcpServer> mcpServers = const [];
  String? selectedModelRef;
  String? lastError;
  bool _initialized = false;

  ValueListenable<SseState> get connection => _sse.state;
  OcModel? get selectedModel => providers.findRef(selectedModelRef);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    // The chats from last time show at once, while the engine starts.
    await loadSessionCache();
    await settings.load();
    client.baseUrl = settings.baseUrl;
    selectedModelRef = settings.defaultModel;
    await loadVariants();
    _sse.start();
    _startBusyPoll();
    watchdog.start();
    if (await server.checkHealth()) {
      await refreshAll();
    } else if (settings.autoStart &&
        settings.baseUrl == OpenCodeClient.defaultBaseUrl) {
      unawaited(server.start());
    }
  }

  /// Project directory the chat is scoped to (null = home chats in /root).
  String? get directory => client.directory;

  /// Switches the HTTP client and event stream to another project directory.
  Future<void> setDirectory(String? dir) async {
    if (client.directory == dir) return;
    client.directory = dir;
    // What the store holds was the other scope's answer; show this scope's
    // saved list (if any) until the server answers.
    store.markSessionsStale();
    _applySessionCache(dir);
    notifyListeners();
    if (!server.isRunning) return;
    _sse.restart();
    await refreshSessions();
  }

  /// Root sessions that belong to the current scope. OpenCode groups every
  /// non-git folder into one "global" project, so filter by directory here.
  List<OcSession> get scopedSessions {
    final dir = client.directory;
    return store.rootSessions.where((s) {
      if (s.directory.isEmpty) return dir == null;
      if (dir == null) return !s.directory.startsWith('/root/projects/');
      return s.directory == dir;
    }).toList();
  }

  Future<void> setBaseUrl(String url) async {
    await settings.setBaseUrl(url);
    client.baseUrl = settings.baseUrl;
    _sse.restart();
    await refreshAll();
  }

  bool _wasRunning = false;

  /// Reconnect + reload only on the stopped → running transition.
  void _onServerChanged() {
    final running = server.isRunning;
    if (running && !_wasRunning) {
      _sse.restart();
      refreshAll();
      unawaited(ForegroundService.ensureRunning('Mark engine is running'));
    }
    _wasRunning = running;
    notifyListeners();
  }

  void _onEvent(OcEvent e) {
    if (e.type == 'server.connected') {
      unawaited(_resyncAfterConnect());
      return;
    }
    store.apply(e);
  }

  /// SSE (dobara) connect hua — beech me khoye hue events ki kami poori
  /// karo: pehle sessions + statuses server se, phir jo chats abhi bhi
  /// busy hain un ke messages (warna Working atka rehta hai aur watchdog
  /// khatam shuda run ko dobara shuru kar deta hai).
  Future<void> _resyncAfterConnect() async {
    // Jo chats disconnect se pehle busy theen un ke messages lazmi dobara
    // parho — jawab unhi ke beech aaya hota hai aur idle ho chuki chat
    // purani busy list me nahi aati, is liye pehle jawab screen par
    // nahi aata tha (app dobara kholne par hi dikhta tha).
    final wasBusy = store.busySessionIds.toSet();
    await refreshSessions();
    for (final id in {...wasBusy, ...store.busySessionIds}) {
      unawaited(loadMessages(id));
    }
  }

  Timer? _busyPoll;
  bool _polling = false;

  /// SSE zinda ho ya na ho, busy chat ka haal har 5s server se confirm
  /// karo. Jawab aa chuka ho to messages + idle yahin se screen par aa
  /// jate hain; Working kabhi atka nahi rehta.
  void _startBusyPoll() {
    _busyPoll ??= Timer.periodic(const Duration(seconds: 5), (_) async {
      if (_polling || store.busySessionIds.isEmpty || !server.isRunning) return;
      _polling = true;
      try {
        final busy = store.busySessionIds.toList();
        store.setStatuses(await client.sessionStatus());
        for (final id in busy) {
          await loadMessages(id);
        }
      } catch (_) {
      } finally {
        _polling = false;
      }
    });
  }

  Future<T?> _guard<T>(Future<T> Function() action) async {
    try {
      final r = await action();
      return r;
    } catch (e) {
      lastError = '$e';
      notifyListeners();
      return null;
    }
  }

  Future<void> refreshAll() async {
    lastError = null;
    await Future.wait([refreshSessions(), refreshCatalog()]);
  }

  /// Runs before each session list refresh (the app reloads the schedule
  /// store here, so new schedule chats are hidden from the lists at once).
  static Future<void> Function()? onRefreshSessions;

  Future<void> refreshSessions() => _guard(() async {
    final dir = client.directory;
    await onRefreshSessions?.call().catchError((_) {});
    final list = await client.listSessions();
    // The scope changed while this was on its way: its own refresh follows.
    if (client.directory != dir) return;
    store.setSessions(list);
    unawaited(_saveSessionCache(dir, list));
    store.setStatuses(await client.sessionStatus());
  });

  // ------------------------------------------------------ chat list cache

  /// The root chat list per scope ('' = home, else the project directory),
  /// saved after every server answer so the next launch (or the next visit
  /// to a project) shows it at once, before the engine is up.
  static const _sessionCacheKey = 'mark.sessions.cache.v1';
  static const _sessionCacheMax = 300;
  final Map<String, List<OcSession>> _sessionCache = {};

  static String _scopeKey(String? dir) => dir ?? '';

  Future<void> loadSessionCache() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_sessionCacheKey);
      if (raw != null) {
        final j = jsonDecode(raw);
        if (j is Map) {
          j.forEach((k, v) {
            if (v is List) {
              _sessionCache['$k'] = v
                  .map(OcSession.fromJson)
                  .where((s) => s.id.isNotEmpty)
                  .toList();
            }
          });
        }
      }
    } catch (_) {
      // A broken cache only costs the instant list.
    }
    _applySessionCache(client.directory);
  }

  /// Puts the saved list for [dir] in the store (marked cached), unless the
  /// server's answer is already there.
  void _applySessionCache(String? dir) {
    if (store.sessionsLoaded) return;
    final cached = _sessionCache[_scopeKey(dir)];
    if (cached != null && cached.isNotEmpty)
      store.setSessions(cached, cached: true);
  }

  /// A deleted chat never comes back from the saved list on the next launch.
  void _forgetCachedSession(String id) {
    for (final e in _sessionCache.entries.toList()) {
      final kept = e.value.where((s) => s.id != id).toList();
      if (kept.length == e.value.length) continue;
      _sessionCache[e.key] = kept;
    }
    final dir = client.directory;
    unawaited(
      _saveSessionCache(dir, _sessionCache[_scopeKey(dir)] ?? const []),
    );
  }

  Future<void> _saveSessionCache(String? dir, List<OcSession> list) async {
    final hidden = store.hidden;
    final roots =
        list.where((s) => !s.isChild && !hidden.contains(s.id)).toList()..sort(
          (a, b) =>
              (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0)),
        );
    _sessionCache[_scopeKey(dir)] = roots.take(_sessionCacheMax).toList();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _sessionCacheKey,
        jsonEncode({
          for (final e in _sessionCache.entries)
            e.key: [for (final s in e.value) s.toJson()],
        }),
      );
    } catch (_) {}
  }

  /// A cold engine (first start, or right after a config reload) can take
  /// well over a minute before it lists providers; keep asking every few
  /// seconds until the list arrives instead of leaving the picker empty.
  Timer? _catalogRetry;
  int _catalogTries = 0;

  Future<void> refreshCatalog() async {
    _catalogRetry?.cancel();
    var ok = false;
    await _guard(() async {
      await _loadCatalog();
      ok = providers.providers.isNotEmpty;
    });
    if (ok) {
      _catalogTries = 0;
      if (lastError != null && lastError!.contains('/config/providers'))
        lastError = null;
      return;
    }
    if (_catalogTries++ >= 40 || !server.isRunning) {
      _catalogTries = 0;
      return;
    }
    _catalogRetry = Timer(
      const Duration(seconds: 3),
      () => unawaited(refreshCatalog()),
    );
  }

  Future<void> _loadCatalog() async {
    final results = await Future.wait([
      client.configProviders(),
      client.commands().catchError((_) => <OcCommand>[]),
      client.agents().catchError((_) => <OcAgent>[]),
      client.mcpStatus().catchError((_) => <OcMcpServer>[]),
    ]);
    providers = results[0] as OcProviderCatalog;
    commands = results[1] as List<OcCommand>;
    agents = results[2] as List<OcAgent>;
    mcpServers = results[3] as List<OcMcpServer>;
    // OpenRouter ka default hamesha Free Router hai — paid selection
    // purani save ho to bhi free router par gira do.
    final ref = selectedModelRef ?? '';
    if (ref.startsWith('openrouter/') &&
        ref != 'openrouter/openrouter/free' &&
        !ref.endsWith(':free')) {
      selectedModelRef = 'openrouter/openrouter/free';
    }
    if (selectedModel == null) {
      // Default OpenRouter Free Router hai; na ho to server default.
      final free = providers.findRef('openrouter/openrouter/free');
      if (free != null) {
        selectedModelRef = free.ref;
      } else {
        final def = providers.defaults.entries.firstOrNull;
        selectedModelRef = def == null ? null : '${def.key}/${def.value}';
      }
    }
    notifyListeners();
  }

  /// Re-reads the server's slash commands (skills the AI adds show up here).
  Future<void> refreshCommands() async {
    try {
      commands = await client.commands();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadMessages(String sessionId) => _guard(() async {
    store.setMessages(sessionId, await client.messages(sessionId));
  });

  void selectModel(OcModel model) {
    selectedModelRef = model.ref;
    // Save bhi karo — pehle sirf memory me rehta tha, app dobara
    // khulne par purana/default model wapas aa jata tha.
    unawaited(settings.setDefaultModel(model.ref));
    notifyListeners();
  }

  /// Thinking level per model ref; missing = OpenCode's default.
  final Map<String, String> _variants = {};

  String? get selectedVariant {
    final m = selectedModel;
    if (m == null) return null;
    final v = _variants[m.ref];
    return v != null && m.variants.contains(v) ? v : null;
  }

  Future<void> loadVariants() async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where((k) => k.startsWith('mui.variant.'))) {
      final v = p.getString(k);
      if (v != null) _variants[k.substring('mui.variant.'.length)] = v;
    }
  }

  Future<void> selectVariant(String? variant) async {
    final m = selectedModel;
    if (m == null) return;
    final p = await SharedPreferences.getInstance();
    if (variant == null) {
      _variants.remove(m.ref);
      await p.remove('mui.variant.${m.ref}');
    } else {
      _variants[m.ref] = variant;
      await p.setString('mui.variant.${m.ref}', variant);
    }
    notifyListeners();
  }

  /// Reverts the chat to just before [messageId] (OpenCode keeps it undoable).
  Future<void> revertTo(String sessionId, String messageId) => _guard(() async {
    await client.revert(sessionId, messageId: messageId);
    store.upsertSession(await client.getSession(sessionId));
  });

  Future<OcSession?> createSession({String? title}) => _guard(() async {
    final s = await client.createSession(title: title);
    store.upsertSession(s);
    store.setMessages(s.id, []);
    return s;
  });

  Future<void> renameSession(String id, String title) => _guard(() async {
    store.upsertSession(await client.renameSession(id, title));
  });

  Future<void> deleteSession(String id) => _guard(() async {
    await client.deleteSession(id, inDirectory: store.session(id)?.directory);
    store.removeSession(id);
    _forgetCachedSession(id);
  });

  /// Sends a prompt; false when the server refused it (see [lastError]).
  ///
  /// [model] (`provider/model`) and [variant] override the chat's picked
  /// model (a schedule's chat uses the schedule's own); [extraSystem] is
  /// added to the system instructions.
  Future<bool> send(
    String sessionId,
    String text, {
    String? agent,
    List<Json> files = const [],
    ModelChoice? model,
    String? extraSystem,
  }) async =>
      await _guard(() async {
        store.clearError(sessionId);
        // A schedule's model that is no longer configured falls back to the
        // chat's model, never to an unknown id the server would reject.
        final picked = model == null ? null : providers.findRef(model.ref);
        final m = picked ?? selectedModel;
        final dir = store.session(sessionId)?.directory;
        final memory = projectMemoryInstructions(
          (dir == null || dir.isEmpty) ? client.directory : dir,
        );
        watchdog.clearUserStop(sessionId);
        final created = await client.promptAsync(
          sessionId,
          text: text,
          providerId: m?.providerId,
          modelId: m?.id,
          agent: agent ?? settings.agent,
          variant: picked == null
              ? selectedVariant
              : (picked.variants.contains(model!.variant)
                    ? model.variant
                    : null),
          system: (memory == null && extraSystem == null)
              ? null
              : [?memory, ?extraSystem].join('\n\n'),
          files: files,
        );
        // Bheja hua message jawab se foran store me lagao — sirf SSE event
        // par bharosa tha, aur event kho jane par message gayab rehta tha
        // (dobara kholne par hi dikhta tha). Server wala event bhi aaye to
        // upsert wahi id dobara lagata hai, duplicate nahi banta.
        final createdId = asString(created['id']);
        if (createdId.isNotEmpty) {
          store.apply(OcEvent('message.updated', {'info': created}));
          if (text.isNotEmpty) {
            store.apply(
              OcEvent('message.part.updated', {
                'part': {
                  'id': 'prt_$createdId',
                  'sessionID': sessionId,
                  'messageID': createdId,
                  'type': 'text',
                  'text': text,
                },
              }),
            );
          }
        }
        return true;
      }) ??
      false;

  Future<void> runCommand(
    String sessionId,
    OcCommand cmd,
    String args, {
    ModelChoice? model,
  }) => _guard(() async {
    await client.runCommand(
      sessionId,
      command: cmd.name,
      arguments: args,
      model: model?.ref ?? selectedModelRef,
      agent: cmd.agent ?? settings.agent,
    );
  });

  /// Run roko. POST kamyab ho to Working foran band karo — `session.idle`
  /// event ka intezar nahi (SSE gap me wo kho jaye to pill hamesha atka
  /// rehta hai aur watchdog dobara run shuru kar deta hai). [byWatchdog]
  /// true ho to watchdog ki apni recovery hai, user ka stop nahi.
  Future<void> abort(String sessionId, {bool byWatchdog = false}) =>
      _guard(() async {
        await client.abort(sessionId);
        store.apply(OcEvent('session.idle', {'sessionID': sessionId}));
        if (!byWatchdog) watchdog.noteUserStop(sessionId);
      });

  Future<bool> summarize(String sessionId) async {
    final m = selectedModel;
    if (m == null) {
      lastError = 'Select a model first';
      notifyListeners();
      return false;
    }
    return await _guard(() async {
          await client.summarize(
            sessionId,
            providerId: m.providerId,
            modelId: m.id,
          );
          return true;
        }) ??
        false;
  }

  Future<OcSession?> fork(String sessionId, {String? messageId}) =>
      _guard(() async {
        final s = await client.fork(sessionId, messageId: messageId);
        store.upsertSession(s);
        return s;
      });

  Future<void> revertLast(String sessionId) => _guard(() async {
    final users = store
        .messages(sessionId)
        .where((e) => e.info.isUser)
        .toList();
    if (users.isEmpty) return;
    await client.revert(sessionId, messageId: users.last.info.id);
    store.upsertSession(await client.getSession(sessionId));
  });

  Future<void> unrevert(String sessionId) => _guard(() async {
    await client.unrevert(sessionId);
    store.upsertSession(await client.getSession(sessionId));
    await loadMessages(sessionId);
  });

  Future<List<OcFileDiff>> diff(String sessionId) async =>
      await _guard(() => client.diff(sessionId)) ?? const [];

  Future<void> answerPermission(OcPermission p, String response) =>
      _guard(() async {
        await client.respondPermission(p.sessionId, p.id, response);
        store.removePermission(p.id);
      });

  /// Overall mascot mood derived from the active chat.
  MascotState moodFor(String? sessionId) {
    if (!server.isRunning)
      return server.status == ServerStatus.error
          ? MascotState.error
          : MascotState.idle;
    if (sessionId == null) return MascotState.idle;
    if (store.realErrorFor(sessionId) != null) return MascotState.error;
    if (!store.isBusy(sessionId)) return MascotState.idle;
    final list = store.messages(sessionId);
    final last = list.isEmpty ? null : list.last;
    if (last != null && last.parts.isNotEmpty && last.parts.last is OcTextPart)
      return MascotState.typing;
    return MascotState.thinking;
  }

  static final _devPattern = RegExp(
    r'\b(npm|pnpm|yarn|bun)\s+(run\s+)?(dev|start|serve)\b|vite|next dev|http\.server',
  );
  static final _buildPattern = RegExp(
    r'\bbuild\b|gradle|assemble|apk|tsc\b|cargo\s+build',
  );

  final Set<String> _mirrored = {};

  void _mirrorToolLogs(OcToolPart part) {
    if (part.tool != 'bash' || part.status != ToolStatus.completed) return;
    if (!_mirrored.add(part.id)) return;
    final cmd = asString(part.input['command']);
    final channel = _devPattern.hasMatch(cmd)
        ? LogHub.instance.dev
        : _buildPattern.hasMatch(cmd)
        ? LogHub.instance.build
        : null;
    if (channel == null) return;
    channel.add('\$ $cmd');
    channel.add(part.output ?? '');
  }
}

/// A model picked for one chat instead of the app-wide one (a schedule's).
class ModelChoice {
  final String? ref;
  final String? variant;
  const ModelChoice(this.ref, [this.variant]);
}
