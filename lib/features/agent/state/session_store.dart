import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../services/opencode/models/models.dart';

/// In-memory mirror of server state, kept current by `/event` bus events.
class SessionStore extends ChangeNotifier {
  final Map<String, OcSession> _sessions = {};
  final Map<String, OcSessionStatus> _status = {};
  final Map<String, List<OcMessageEntry>> _messages = {};
  final Map<String, OcPermission> _permissions = {};
  final Map<String, String> _errors = {};
  final Map<String, String> _errorNames = {};
  Timer? _notifyTimer;

  /// When each session last showed any sign of life (a part or message
  /// update, a status change). The run watchdog reads it to spot a command
  /// or a model that went silent.
  final Map<String, DateTime> _lastActivity = {};

  DateTime? lastActivity(String id) => _lastActivity[id];

  /// Ids of sessions that are working right now.
  Iterable<String> get busySessionIds => _status.entries.where((e) => e.value.isRunning).map((e) => e.key);

  /// The tool call still running in [id], newest first (null when none).
  OcToolPart? runningTool(String id) {
    final list = messages(id);
    for (var i = list.length - 1; i >= 0; i--) {
      final parts = list[i].parts;
      for (var j = parts.length - 1; j >= 0; j--) {
        final p = parts[j];
        if (p is OcToolPart && p.isActive) return p;
      }
      if (list[i].info.isUser) break;
    }
    return null;
  }

  void _touch(String sid) {
    if (sid.isNotEmpty) _lastActivity[sid] = DateTime.now();
  }

  /// Fires after every applied tool part (used to mirror bash output into Logs).
  void Function(OcToolPart part)? onToolPart;

  /// Sessions that belong to a scheduled task: they have their own chat in
  /// the schedule's page and never show in chat lists (see [ScheduleStore]).
  Set<String> hidden = const {};

  void setHidden(Set<String> ids) {
    if (ids.length == hidden.length && ids.containsAll(hidden)) return;
    hidden = ids;
    notifyListeners();
  }

  List<OcSession> get rootSessions {
    final list = _sessions.values.where((s) => !s.isChild && !hidden.contains(s.id)).toList()
      ..sort((a, b) => (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0)));
    return list;
  }

  OcSession? session(String id) => _sessions[id];
  List<OcSession> childrenOf(String id) =>
      _sessions.values.where((s) => s.parentId == id).toList()
        ..sort((a, b) => (a.created ?? DateTime(0)).compareTo(b.created ?? DateTime(0)));

  OcSessionStatus status(String id) => _status[id] ?? OcSessionStatus.idle;
  bool isBusy(String id) => status(id).isRunning;

  /// Sessions (including helper agents) currently working.
  int get runningCount => _status.values.where((s) => s.isRunning).length;
  bool hasMessages(String id) => _messages.containsKey(id);
  List<OcMessageEntry> messages(String id) => _messages[id] ?? const [];
  List<OcPermission> permissionsFor(String id) =>
      _permissions.values.where((p) => p.sessionId == id).toList();
  String? errorFor(String id) => _errors[id];

  /// True when the session's last error is the user stopping the run.
  bool errorIsAbort(String id) => _errors.containsKey(id) && isAbortError(_errorNames[id], _errors[id]);

  /// The session's last error, unless it only says the user stopped the run.
  String? realErrorFor(String id) => errorIsAbort(id) ? null : _errors[id];

  void clearError(String id) {
    _errorNames.remove(id);
    if (_errors.remove(id) != null) _schedule();
  }

  /// Token usage of the most recent assistant message (for the context meter).
  OcMessage? lastAssistant(String id) {
    final list = messages(id);
    for (var i = list.length - 1; i >= 0; i--) {
      final info = list[i].info;
      if (info.isAssistant && !info.tokens.isEmpty) return info;
    }
    return null;
  }

  /// Context window in use for this chat, from OpenCode's own token counts.
  /// A new chat is 0. After a compaction the window starts over from the
  /// summary, so the meter drops to the summary's size.
  int contextUsed(String id) {
    final list = messages(id);
    for (var i = list.length - 1; i >= 0; i--) {
      final info = list[i].info;
      if (!info.isAssistant || info.tokens.isEmpty) continue;
      if (info.isCompaction) return info.tokens.output + info.tokens.reasoning;
      return info.tokens.contextTokens;
    }
    return 0;
  }

  bool _sessionsLoaded = false;
  bool _sessionsCached = false;

  /// True once the server returned the session list for the current scope
  /// (home or a project). Until then an empty list means "not known yet",
  /// never "no chats".
  bool get sessionsLoaded => _sessionsLoaded;

  /// True while the list shown is the copy saved on the phone from the last
  /// run (or the last visit to this scope), not yet confirmed by the server.
  bool get sessionsCached => _sessionsCached;

  /// [cached]: the list comes from the phone's saved copy, not the server.
  void setSessions(List<OcSession> sessions, {bool cached = false}) {
    _sessions
      ..clear()
      ..addEntries(sessions.map((s) => MapEntry(s.id, s)));
    _sessionsLoaded = !cached;
    _sessionsCached = cached;
    _schedule(immediate: true);
  }

  /// The scope changed (another project, or back home): what is in the
  /// store is no longer the server's answer for it.
  void markSessionsStale() {
    if (!_sessionsLoaded) return;
    _sessionsLoaded = false;
    _schedule(immediate: true);
  }

  void upsertSession(OcSession s) {
    _sessions[s.id] = s;
    _schedule(immediate: true);
  }

  void removeSession(String id) {
    _sessions.remove(id);
    _messages.remove(id);
    _status.remove(id);
    _schedule(immediate: true);
  }

  void setStatuses(Map<String, OcSessionStatus> map) {
    _status
      ..clear()
      ..addAll(map);
    _schedule(immediate: true);
  }

  void setMessages(String sessionId, List<OcMessageEntry> list) {
    _messages[sessionId] = list;
    _schedule(immediate: true);
  }

  void removePermission(String id) {
    _permissions.remove(id);
    _schedule(immediate: true);
  }

  OcMessageEntry _entry(String sessionId, String messageId) {
    final list = _messages.putIfAbsent(sessionId, () => []);
    for (final e in list) {
      if (e.info.id == messageId) return e;
    }
    final e = OcMessageEntry(OcMessage(id: messageId, sessionId: sessionId, role: 'assistant'));
    list.add(e);
    return e;
  }

  void apply(OcEvent event) {
    final p = event.properties;
    switch (event.type) {
      case 'session.created':
      case 'session.updated':
        final s = OcSession.fromJson(p['info']);
        if (s.id.isNotEmpty) _sessions[s.id] = s;
      case 'session.deleted':
        final s = OcSession.fromJson(p['info']);
        _sessions.remove(s.id);
        _messages.remove(s.id);
      case 'session.status':
        final sid = asString(p['sessionID']);
        final st = OcSessionStatus.fromJson(p['status']);
        if (st.isRunning && !(_status[sid]?.isRunning ?? false)) _touch(sid);
        _status[sid] = st;
      case 'session.idle':
        _status[asString(p['sessionID'])] = OcSessionStatus.idle;
      case 'session.error':
        final sid = asString(p['sessionID']);
        // Error ke baad Working atka na rahe (idle event kho bhi jaye to).
        if (sid.isNotEmpty) _status[sid] = OcSessionStatus.idle;
        final err = asJson(p['error']);
        if (sid.isNotEmpty) {
          _errors[sid] = asString(asJson(err['data'])['message'], asString(err['name'], 'Unknown error'));
          _errorNames[sid] = asString(err['name']);
        }
      case 'message.updated':
        final info = OcMessage.fromJson(p['info']);
        if (info.id.isEmpty) return;
        _entry(info.sessionId, info.id).info = info;
        _touch(info.sessionId);
      case 'message.removed':
        _messages[asString(p['sessionID'])]?.removeWhere((e) => e.info.id == asString(p['messageID']));
      case 'message.part.updated':
        final part = OcPart.fromJson(p['part']);
        if (part.id.isEmpty) return;
        _entry(part.sessionId, part.messageId).upsertPart(part);
        _touch(part.sessionId);
        if (part is OcToolPart) onToolPart?.call(part);
      case 'message.part.removed':
        for (final e in _messages[asString(p['sessionID'])] ?? const <OcMessageEntry>[]) {
          if (e.info.id == asString(p['messageID'])) e.parts.removeWhere((x) => x.id == asString(p['partID']));
        }
      case 'permission.updated':
        final perm = OcPermission.fromJson(p);
        if (perm.id.isNotEmpty) _permissions[perm.id] = perm;
      case 'permission.replied':
        _permissions.remove(asString(p['permissionID']));
      default:
        return;
    }
    _schedule();
  }

  /// Coalesces bursts of streaming deltas into ~25 rebuilds per second.
  void _schedule({bool immediate = false}) {
    if (immediate) {
      _notifyTimer?.cancel();
      _notifyTimer = null;
      notifyListeners();
      return;
    }
    _notifyTimer ??= Timer(const Duration(milliseconds: 40), () {
      _notifyTimer = null;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _notifyTimer?.cancel();
    super.dispose();
  }
}
