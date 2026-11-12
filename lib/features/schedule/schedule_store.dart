import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/native_bridge.dart';

enum ScheduleKind { once, daily, weekly }

/// A prompt the agent runs on a schedule, even while the app is closed.
class ScheduledTask {
  final String id;
  final String title;
  final String prompt;

  /// Guest project folder (`/root/projects/x`), null = home chats.
  final String? projectDir;
  final ScheduleKind kind;

  /// Date and time for [ScheduleKind.once]; only the time is used otherwise.
  final DateTime at;

  /// 1 = Monday … 7 = Sunday, for [ScheduleKind.weekly].
  final Set<int> weekdays;
  final bool enabled;
  final DateTime created;

  /// The schedule's own chat (OpenCode session), shared by every run and
  /// kept out of the main chat history.
  final String? sessionId;

  /// Model for runs and for the schedule's chat (`provider/model`), null =
  /// the app's default model.
  final String? model;

  /// Thinking level (OpenCode variant) for [model], null = default.
  final String? variant;

  const ScheduledTask({
    required this.id,
    required this.title,
    required this.prompt,
    this.projectDir,
    required this.kind,
    required this.at,
    this.weekdays = const {},
    this.enabled = true,
    required this.created,
    this.sessionId,
    this.model,
    this.variant,
  });

  ScheduledTask copyWith({
    String? title,
    String? prompt,
    String? projectDir,
    bool clearProject = false,
    ScheduleKind? kind,
    DateTime? at,
    Set<int>? weekdays,
    bool? enabled,
    String? sessionId,
    String? model,
    bool clearModel = false,
    String? variant,
    bool clearVariant = false,
  }) => ScheduledTask(
    id: id,
    title: title ?? this.title,
    prompt: prompt ?? this.prompt,
    projectDir: clearProject ? null : (projectDir ?? this.projectDir),
    kind: kind ?? this.kind,
    at: at ?? this.at,
    weekdays: weekdays ?? this.weekdays,
    enabled: enabled ?? this.enabled,
    created: created,
    sessionId: sessionId ?? this.sessionId,
    model: clearModel ? null : (model ?? this.model),
    variant: (clearVariant || clearModel) ? null : (variant ?? this.variant),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'prompt': prompt,
    'projectDir': projectDir,
    'kind': kind.name,
    'at': at.millisecondsSinceEpoch,
    'weekdays': weekdays.toList()..sort(),
    'enabled': enabled,
    'created': created.millisecondsSinceEpoch,
    if (sessionId != null) 'sessionId': sessionId,
    if (model != null) 'model': model,
    if (variant != null) 'variant': variant,
  };

  factory ScheduledTask.fromJson(Map<String, Object?> j) => ScheduledTask(
    id: '${j['id']}',
    title: '${j['title'] ?? 'Task'}',
    prompt: '${j['prompt'] ?? ''}',
    projectDir: j['projectDir'] as String?,
    kind: ScheduleKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => ScheduleKind.once),
    at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
    weekdays: {for (final d in (j['weekdays'] as List?) ?? const []) (d as num).toInt()},
    enabled: j['enabled'] != false,
    created: DateTime.fromMillisecondsSinceEpoch((j['created'] as num?)?.toInt() ?? 0),
    sessionId: j['sessionId'] as String?,
    model: j['model'] as String?,
    variant: j['variant'] as String?,
  );

  /// Next time this task should run strictly after [from], or null if never.
  DateTime? nextFire(DateTime from, {ScheduleRun? lastRun}) {
    switch (kind) {
      case ScheduleKind.once:
        if (lastRun != null && lastRun.startedAt != null && !lastRun.startedAt!.isBefore(at)) return null;
        return at.isAfter(from) ? at : null;
      case ScheduleKind.daily:
        var d = DateTime(from.year, from.month, from.day, at.hour, at.minute);
        if (!d.isAfter(from)) d = DateTime(from.year, from.month, from.day + 1, at.hour, at.minute);
        return d;
      case ScheduleKind.weekly:
        if (weekdays.isEmpty) return null;
        for (var i = 0; i < 8; i++) {
          final d = DateTime(from.year, from.month, from.day + i, at.hour, at.minute);
          if (d.isAfter(from) && weekdays.contains(d.weekday)) return d;
        }
        return null;
    }
  }

  static const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String get scheduleLabel {
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(at.hour)}:${two(at.minute)}';
    switch (kind) {
      case ScheduleKind.once:
        return 'Once · ${at.year}-${two(at.month)}-${two(at.day)} $time';
      case ScheduleKind.daily:
        return 'Daily · $time';
      case ScheduleKind.weekly:
        final days = (weekdays.toList()..sort()).map((d) => dayNames[d - 1]).join(', ');
        return 'Weekly · ${days.isEmpty ? 'no days' : days} · $time';
    }
  }
}

/// One run of a scheduled task, written by the background runner. The latest
/// is kept under `mui.schedule.run.<id>`, every run under
/// `mui.schedule.history.<id>` (newest last, capped).
class ScheduleRun {
  /// `running`, `done`, `error` or `timeout`.
  final String status;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? sessionId;
  final String? summary;

  /// The instructions the run was given (snapshot of the task's prompt).
  final String? prompt;

  /// The agent's final reply, trimmed.
  final String? reply;

  const ScheduleRun({
    required this.status,
    this.startedAt,
    this.finishedAt,
    this.sessionId,
    this.summary,
    this.prompt,
    this.reply,
  });

  ScheduleRun copyWith({String? status, DateTime? finishedAt, String? sessionId, String? summary, String? reply}) =>
      ScheduleRun(
        status: status ?? this.status,
        startedAt: startedAt,
        finishedAt: finishedAt ?? this.finishedAt,
        sessionId: sessionId ?? this.sessionId,
        summary: summary ?? this.summary,
        prompt: prompt,
        reply: reply ?? this.reply,
      );

  Map<String, Object?> toJson() => {
    'status': status,
    'startedAt': startedAt?.millisecondsSinceEpoch,
    'finishedAt': finishedAt?.millisecondsSinceEpoch,
    'sessionId': sessionId,
    'summary': summary,
    if (prompt != null) 'prompt': prompt,
    if (reply != null) 'reply': reply,
  };

  factory ScheduleRun.fromJson(Map<String, Object?> j) {
    DateTime? t(Object? v) => v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
    return ScheduleRun(
      status: '${j['status'] ?? 'done'}',
      startedAt: t(j['startedAt']),
      finishedAt: t(j['finishedAt']),
      sessionId: j['sessionId'] as String?,
      summary: j['summary'] as String?,
      prompt: j['prompt'] as String?,
      reply: j['reply'] as String?,
    );
  }
}

/// Something the user said in a schedule's chat (it updated the instructions).
class ScheduleNote {
  final DateTime at;
  final String text;
  const ScheduleNote(this.at, this.text);

  Map<String, Object?> toJson() => {'at': at.millisecondsSinceEpoch, 'text': text};
  factory ScheduleNote.fromJson(Map<String, Object?> j) =>
      ScheduleNote(DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0), '${j['text'] ?? ''}');
}

/// Scheduled tasks in shared_preferences. The task list is written only by
/// the UI; each run record (`mui.schedule.run.<id>`) only by the runner, so
/// the two isolates never overwrite each other. Always [reload] first.
class ScheduleStore extends ChangeNotifier {
  ScheduleStore._();
  static final instance = ScheduleStore._();

  static const _kTasks = 'mui.schedule.tasks';
  static const _kRunPrefix = 'mui.schedule.run.';
  static const _kHistoryPrefix = 'mui.schedule.history.';
  static const _kNotesPrefix = 'mui.schedule.notes.';
  static const kBatteryAsked = 'mui.schedule.batteryAsked';
  static const historyCap = 60;

  List<ScheduledTask> tasks = [];
  Map<String, ScheduleRun> runs = {};

  /// Every run per task, oldest first.
  Map<String, List<ScheduleRun>> history = {};

  /// What the user said in each task's chat, oldest first.
  Map<String, List<ScheduleNote>> notes = {};
  bool loaded = false;

  static Future<SharedPreferences> _prefs() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p;
  }

  /// Raw stored schedule data at the last reload (see [reload]).
  String? _lastRaw;

  Future<void> reload() async {
    final p = await _prefs();
    // Perf: the Schedules screens poll every 5 s. Only rebuild (and rewrite the
    // agent's schedules.json mirror) when something was actually saved.
    final raw = _rawSignature(p);
    if (loaded && raw == _lastRaw) return;
    _lastRaw = raw;
    tasks = readTasks(p);
    runs = {
      for (final t in tasks)
        if (readRun(p, t.id) != null) t.id: readRun(p, t.id)!,
    };
    history = {for (final t in tasks) t.id: readHistory(p, t.id)};
    notes = {for (final t in tasks) t.id: readNotes(p, t.id)};
    loaded = true;
    _publishSessionIds();
    notifyListeners();
  }

  static String _rawSignature(SharedPreferences p) {
    final keys = p.getKeys().where((k) => k.startsWith('mui.schedule.')).toList()..sort();
    final b = StringBuffer();
    for (final k in keys) {
      b
        ..write(k)
        ..write('=')
        ..write(p.get(k))
        ..write('\u0000');
    }
    return b.toString();
  }

  /// Every chat session that belongs to a schedule (its own chat and every
  /// run's). These stay out of the main chat history, like project chats.
  Set<String> get sessionIds => {
    // Safety alarms (wake-…) run inside the user's own chat; keep it listed.
    for (final t in tasks)
      if (!t.id.startsWith('wake-')) ?t.sessionId,
    for (final e in history.entries)
      if (!e.key.startsWith('wake-'))
        for (final r in e.value) ?r.sessionId,
  };

  /// Set by the UI: receives [sessionIds] after every reload, so the chat
  /// lists can hide schedule chats (the runner isolate leaves it null).
  static void Function(Set<String> ids)? onSessionIds;

  void _publishSessionIds() => onSessionIds?.call(sessionIds);

  static List<ScheduledTask> readTasks(SharedPreferences p) {
    try {
      final raw = p.getString(_kTasks);
      if (raw == null) return [];
      return [for (final j in jsonDecode(raw) as List) ScheduledTask.fromJson((j as Map).cast<String, Object?>())];
    } catch (_) {
      return [];
    }
  }

  static ScheduleRun? readRun(SharedPreferences p, String id) {
    // (see writeRun)
    try {
      final raw = p.getString('$_kRunPrefix$id');
      return raw == null ? null : ScheduleRun.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  /// All runs of one task, oldest first. Older installs only have the latest
  /// run record; it stands in as a one-entry history.
  static List<ScheduleRun> readHistory(SharedPreferences p, String id) {
    try {
      final raw = p.getString('$_kHistoryPrefix$id');
      if (raw != null) {
        return [for (final j in jsonDecode(raw) as List) ScheduleRun.fromJson((j as Map).cast<String, Object?>())];
      }
    } catch (_) {}
    final last = readRun(p, id);
    return last == null ? [] : [last];
  }

  static List<ScheduleNote> readNotes(SharedPreferences p, String id) {
    try {
      final raw = p.getString('$_kNotesPrefix$id');
      if (raw == null) return [];
      return [for (final j in jsonDecode(raw) as List) ScheduleNote.fromJson((j as Map).cast<String, Object?>())];
    } catch (_) {
      return [];
    }
  }

  /// Runner side: loads one task fresh from disk.
  static Future<ScheduledTask?> loadTask(String id) async {
    final p = await _prefs();
    return readTasks(p).where((t) => t.id == id).firstOrNull;
  }

  static Future<ScheduleRun?> loadRun(String id) async => readRun(await _prefs(), id);

  static Future<List<ScheduleRun>> loadHistory(String id) async => readHistory(await _prefs(), id);

  /// Runner side: records [run] as the latest run and in the history. A run
  /// with the same start time replaces its earlier record (running → done).
  static Future<void> writeRun(String id, ScheduleRun run) async {
    final p = await _prefs();
    final list = readHistory(p, id);
    await p.setString('$_kRunPrefix$id', jsonEncode(run.toJson()));
    // Stored times are whole milliseconds; compare at that precision.
    final ms = run.startedAt?.millisecondsSinceEpoch;
    final i = ms == null ? -1 : list.indexWhere((r) => r.startedAt?.millisecondsSinceEpoch == ms);
    if (i >= 0) {
      list[i] = run;
    } else {
      list.add(run);
    }
    while (list.length > historyCap) {
      list.removeAt(0);
    }
    await p.setString('$_kHistoryPrefix$id', jsonEncode([for (final r in list) r.toJson()]));
  }

  /// The chat session a task's runs share (the latest run that has one).
  static String? sessionOf(List<ScheduleRun> history) =>
      history.reversed.map((r) => r.sessionId).whereType<String>().firstOrNull;

  /// UI side: the user refined the task in its chat. The text is added to the
  /// task's instructions, so every later run follows it.
  Future<ScheduledTask?> addNote(String id, String text, {DateTime? at}) async {
    final msg = text.trim();
    if (msg.isEmpty) return null;
    await reload();
    final t = tasks.where((t) => t.id == id).firstOrNull;
    if (t == null) return null;
    final p = await _prefs();
    final list = readNotes(p, id)..add(ScheduleNote(at ?? DateTime.now(), msg));
    await p.setString('$_kNotesPrefix$id', jsonEncode([for (final n in list) n.toJson()]));
    notes[id] = list;
    final updated = t.copyWith(prompt: '${t.prompt.trimRight()}\n\n$msg');
    await upsert(updated);
    return updated;
  }

  Future<void> _saveTasks() async {
    final p = await _prefs();
    await p.setString(_kTasks, jsonEncode([for (final t in tasks) t.toJson()]));
  }

  Future<void> upsert(ScheduledTask task) async {
    await reload();
    final i = tasks.indexWhere((t) => t.id == task.id);
    if (i >= 0) {
      tasks[i] = task;
    } else {
      tasks.add(task);
    }
    await _saveTasks();
    await register(task);
    _publishSessionIds();
    notifyListeners();
  }

  Future<void> delete(String id) async {
    await reload();
    tasks.removeWhere((t) => t.id == id);
    runs.remove(id);
    history.remove(id);
    notes.remove(id);
    await _saveTasks();
    final p = await _prefs();
    await p.remove('$_kRunPrefix$id');
    await p.remove('$_kHistoryPrefix$id');
    await p.remove('$_kNotesPrefix$id');
    await NativeBridge.cancelAlarm(id);
    notifyListeners();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    await reload();
    final t = tasks.where((t) => t.id == id).firstOrNull;
    if (t == null) return;
    await upsert(t.copyWith(enabled: enabled));
  }

  /// Sets (or cancels) the alarm for one task.
  Future<DateTime?> register(ScheduledTask t) async {
    final next = t.enabled ? t.nextFire(DateTime.now(), lastRun: runs[t.id]) : null;
    if (next == null) {
      await NativeBridge.cancelAlarm(t.id);
    } else {
      await NativeBridge.setAlarm(t.id, next, t.title);
    }
    return next;
  }

  /// Re-registers every alarm (app start, after an update).
  Future<void> registerAll() async {
    await reload();
    for (final t in tasks) {
      await register(t);
    }
  }

  static String newId() => 't${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
}
