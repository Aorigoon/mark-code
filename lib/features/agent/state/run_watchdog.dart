import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../services/bootstrap_service.dart';
import '../../../services/opencode/models/models.dart';
import '../../../services/proot_runner.dart';
import '../../../services/workspace_service.dart';
import 'agent_controller.dart';

/// How worried the watchdog is about one working chat.
enum StallLevel {
  /// Output or thinking arrived recently.
  none,

  /// Quiet for a while: the chat shows what is running and a Stop button.
  slow,

  /// Quiet for too long: the watchdog stops the run and tells the AI why.
  stuck,
}

/// What the watchdog knows about one working chat.
class StallInfo {
  final String sessionId;
  final StallLevel level;

  /// The command (or tool) still running, when there is one. Null means the
  /// model itself has gone quiet (no thinking, no text, no tool).
  final OcToolPart? tool;

  /// Time since the last sign of life.
  final Duration quiet;

  /// How long the running tool has been going.
  final Duration? toolRunning;

  /// `ps` snapshot of the processes at the moment the run looked stuck.
  final String? processes;

  /// Set once the watchdog stopped this run itself.
  final bool autoStopped;

  /// How much silence this run gets before the watchdog stops it.
  final Duration limit;

  const StallInfo({
    required this.sessionId,
    required this.level,
    required this.quiet,
    this.tool,
    this.toolRunning,
    this.processes,
    this.autoStopped = false,
    this.limit = RunWatchdog.defaultStuckAfter,
  });

  /// Time left before the automatic stop.
  Duration get stopsIn {
    final d = limit - quiet;
    return d.isNegative ? Duration.zero : d;
  }

  /// The command line of a running bash call, else the tool's name.
  String get what {
    final t = tool;
    if (t == null) return 'the model';
    final cmd = asString(t.input['command']).trim();
    if (cmd.isNotEmpty) return cmd;
    return t.title ?? t.tool;
  }

  bool get isCommand => tool != null;
}

/// Watches every working chat. A command that prints nothing, or a model that
/// streams nothing, first shows as "slow" with a Stop button; after
/// [stuckAfter] the watchdog captures the process list, stops the run, and
/// sends the AI a `[Mark watchdog]` note so it explains the problem to the
/// user and continues another way. Each run is recovered at most
/// [maxRecoveries] times so a broken setup never loops.
class RunWatchdog extends ChangeNotifier {
  RunWatchdog(this._agent);

  final AgentController _agent;

  /// Quiet time before the chat shows the slow banner.
  static const slowAfter = Duration(seconds: 40);

  /// Quiet time (no output) before a running command is stopped. The AI can
  /// change these three with its `set_watchdog` tool (~/.mui/watchdog.json).
  static Duration stuckAfter = defaultStuckAfter;
  static const defaultStuckAfter = Duration(seconds: 100);

  /// Quiet time before a silent model (no tool running) is stopped.
  /// 180s stall timeout se lamba hai — loop ki apni recovery pehle
  /// chalti hai, watchdog backstop hai (reasoning models 1-3 minute
  /// chup reh kar sochte hain, unhe jaldi maarna nahi hai).
  static Duration modelStuckAfter = defaultModelStuckAfter;
  static const defaultModelStuckAfter = Duration(seconds: 240);

  /// Transfers and builds that legitimately print nothing for minutes
  /// (`git push` shows no progress without a terminal): they get
  /// [longStuckAfter] instead of [stuckAfter], so a slow upload is not
  /// killed and retried over and over.
  static Duration longStuckAfter = defaultLongStuckAfter;
  static const defaultLongStuckAfter = Duration(minutes: 10);
  static final _longRunning = RegExp(
    r'\b(git\s+(push|pull|clone|fetch|lfs)|npm\s+(i|install|ci)|pnpm|yarn|pip3?\s+install|apt(-get)?\s+(install|update|upgrade)|'
    r'curl|wget|gradlew?|flutter|cargo|docker|make|sleep|rsync|scp|tar|unzip|zip)\b',
  );

  static Duration limitFor(String command) =>
      _longRunning.hasMatch(command) ? longStuckAfter : stuckAfter;

  /// Automatic recoveries per user message.
  static const maxRecoveries = 2;

  /// Turns automatic stopping off (the banner still shows).
  bool autoRecover = true;

  Timer? _timer;
  final Map<String, StallInfo> _info = {};
  final Map<String, int> _recoveries = {};
  final Map<String, String> _recoveryTurn = {};
  final Set<String> _handled = {};
  final Set<String> _probing = {};

  /// Sessions jin ka run user ne khud roka hai — in par watchdog ka note
  /// nahi jayega (warna user ke stop ke baad bhi Working wapas aa jata
  /// hai). Naya user message bhejte hi saaf ho jata hai.
  final Set<String> _userStopped = {};

  void noteUserStop(String sessionId) => _userStopped.add(sessionId);

  void clearUserStop(String sessionId) => _userStopped.remove(sessionId);

  /// True ho to user ne roka tha (aur flag kha jata hai).
  bool consumeUserStop(String sessionId) => _userStopped.remove(sessionId);

  StallInfo? infoFor(String sessionId) => _info[sessionId];

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 3), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// The user tapped Stop on the banner.
  Future<void> stopNow(String sessionId) async {
    final info = _info[sessionId];
    await _agent.abort(sessionId);
    if (info != null) {
      _info[sessionId] = StallInfo(
        sessionId: sessionId,
        level: StallLevel.stuck,
        quiet: info.quiet,
        tool: info.tool,
        toolRunning: info.toolRunning,
        processes: info.processes,
        autoStopped: false,
        limit: info.limit,
      );
      notifyListeners();
    }
  }

  /// The user tapped "Wait": hides the banner until the next quiet period.
  void snooze(String sessionId) {
    _snoozed[sessionId] = DateTime.now();
    _info.remove(sessionId);
    notifyListeners();
  }

  final Map<String, DateTime> _snoozed = {};

  static const limitsFile = '/root/.mui/watchdog.json';
  int _ticks = 0;

  /// Picks up the limits the AI set with `set_watchdog` (every ~9 s).
  Future<void> _loadLimits() async {
    try {
      final f = File(await WorkspaceService.hostPath(limitsFile));
      Duration? sec(Object? v) =>
          v is num && v > 0 ? Duration(seconds: v.round()) : null;
      if (!await f.exists()) {
        stuckAfter = defaultStuckAfter;
        modelStuckAfter = defaultModelStuckAfter;
        longStuckAfter = defaultLongStuckAfter;
        return;
      }
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      modelStuckAfter = sec(j['model_seconds']) ?? defaultModelStuckAfter;
      stuckAfter = sec(j['command_seconds']) ?? defaultStuckAfter;
      longStuckAfter = sec(j['long_command_seconds']) ?? defaultLongStuckAfter;
    } catch (_) {}
  }

  void _tick() {
    if (_ticks++ % 3 == 0) unawaited(_loadLimits());
    final store = _agent.store;
    final now = DateTime.now();
    var changed = false;
    final busy = store.busySessionIds.toSet();

    // Forget chats that finished.
    for (final id in _info.keys.toList()) {
      if (!busy.contains(id) && !(_info[id]?.autoStopped ?? false)) {
        _info.remove(id);
        changed = true;
      }
    }

    for (final sid in busy) {
      if (store.permissionsFor(sid).isNotEmpty)
        continue; // waiting on the user, not stuck
      if (store.status(sid).state == SessionRunState.retry)
        continue; // provider retry shows its own notice
      final last = store.lastActivity(sid);
      if (last == null) continue;
      var since = last;
      final snoozedAt = _snoozed[sid];
      if (snoozedAt != null && snoozedAt.isAfter(since)) since = snoozedAt;
      final quiet = now.difference(since);
      final tool = store.runningTool(sid);
      // Interactive tools wait for the user on purpose.
      if (tool != null &&
          const {
            'ask_user',
            'request_secret',
            'verify_prompt',
            'connect_provider',
            'question',
          }.contains(tool.tool)) {
        continue;
      }
      // The browser waiting for the user (handoff) is not stuck either.
      if (tool != null &&
          tool.tool.endsWith('browser') &&
          tool.input['action'] == 'handoff')
        continue;
      final toolRunning = tool?.start == null
          ? null
          : now.difference(tool!.start!);
      final limit = tool == null
          ? modelStuckAfter
          : limitFor(asString(tool.input['command']));
      final level = quiet >= limit
          ? StallLevel.stuck
          : quiet >= slowAfter
          ? StallLevel.slow
          : StallLevel.none;
      final prev = _info[sid];
      if (level == StallLevel.none) {
        if (prev != null) {
          _info.remove(sid);
          changed = true;
        }
        continue;
      }
      _info[sid] = StallInfo(
        sessionId: sid,
        level: level,
        quiet: quiet,
        tool: tool,
        toolRunning: toolRunning,
        processes: prev?.processes,
        limit: limit,
      );
      changed = true;
      if (level == StallLevel.slow && prev?.processes == null)
        unawaited(_probe(sid));
      if (level == StallLevel.stuck) unawaited(_recover(sid));
    }
    if (changed) notifyListeners();
  }

  /// Captures the newest processes so the user and the AI see what hangs.
  Future<void> _probe(String sid) async {
    if (!_probing.add(sid)) return;
    try {
      final env = await BootstrapService.bootstrap();
      final r = await ProotRunner.run(
        env,
        "ps -eo pid,ppid,stat,etimes,wchan:16,args --sort=start_time 2>/dev/null "
        "| grep -v -e 'ps -eo' -e 'grep -v' | cut -c1-160 | tail -n 14",
        timeout: const Duration(seconds: 8),
      );
      final text = r.output.trim();
      final info = _info[sid];
      if (info != null && text.isNotEmpty) {
        _info[sid] = StallInfo(
          sessionId: sid,
          level: info.level,
          quiet: info.quiet,
          tool: info.tool,
          toolRunning: info.toolRunning,
          processes: text,
          autoStopped: info.autoStopped,
          limit: info.limit,
        );
        notifyListeners();
      }
    } catch (_) {
      // Linux not reachable: the banner still shows what was running.
    } finally {
      _probing.remove(sid);
    }
  }

  Future<void> _recover(String sid) async {
    final info = _info[sid];
    if (info == null || !autoRecover) return;
    final key =
        '$sid:${info.tool?.callId ?? 'model:${_agent.store.lastActivity(sid)?.millisecondsSinceEpoch}'}';
    if (!_handled.add(key)) return;

    // Count recoveries per user message so one turn can never loop.
    final turn = _lastUserMessageId(sid) ?? '';
    if (_recoveryTurn[sid] != turn) {
      _recoveryTurn[sid] = turn;
      _recoveries[sid] = 0;
    }
    final used = _recoveries[sid] ?? 0;

    if (info.processes == null) await _probe(sid);
    final snapshot = _info[sid] ?? info;
    await _agent.abort(sid, byWatchdog: true);
    _info[sid] = StallInfo(
      sessionId: sid,
      level: StallLevel.stuck,
      quiet: snapshot.quiet,
      tool: snapshot.tool,
      toolRunning: snapshot.toolRunning,
      processes: snapshot.processes,
      autoStopped: true,
      limit: snapshot.limit,
    );
    notifyListeners();

    if (used >= maxRecoveries)
      return; // the banner tells the user; no more retries
    _recoveries[sid] = used + 1;
    // Wait until the abort has really settled (a prompt sent while the run
    // is still winding down is dropped and the chat just sits there), then
    // send the follow-up; retry once if the engine refused it.
    await Future.delayed(const Duration(seconds: 2));
    for (var i = 0; i < 10 && _agent.store.isBusy(sid); i++) {
      await Future.delayed(const Duration(seconds: 1));
    }
    // Beech me user ne rok diya ho to note na bhejo — user ka stop aakhri hai.
    if (consumeUserStop(sid)) {
      return;
    }
    final note = watchdogNote(snapshot);
    if (!await _agent.send(sid, note)) {
      await Future.delayed(const Duration(seconds: 3));
      await _agent.send(sid, note);
    }
  }

  String? _lastUserMessageId(String sid) {
    final list = _agent.store.messages(sid);
    for (var i = list.length - 1; i >= 0; i--) {
      if (list[i].info.isUser && !list[i].plainText.startsWith(watchdogTag))
        return list[i].info.id;
    }
    return null;
  }

  /// Start of every note the watchdog sends; the chat shows these as a
  /// small system line instead of a user bubble.
  static const watchdogTag = '[Mark watchdog]';

  /// The message the AI receives after the watchdog stopped a run.
  static String watchdogNote(StallInfo i) {
    final secs = i.quiet.inSeconds;
    final b = StringBuffer(watchdogTag);
    if (i.isCommand) {
      b.write(' I stopped your command because it printed nothing for $secs s');
      if (i.toolRunning != null)
        b.write(' (running ${i.toolRunning!.inSeconds} s in total)');
      b.writeln('.');
      b.writeln('Command: ${i.what}');
    } else {
      b.writeln(
        ' You sent nothing (no thinking, no text, no tool call) for $secs s, so I stopped the run.',
      );
    }
    if (i.processes != null) {
      b.writeln(
        'Processes at that moment (newest last; STAT S = sleeping/waiting, D = waiting on disk, '
        'wchan = what it waits on):',
      );
      b.writeln('```');
      b.writeln(i.processes);
      b.writeln('```');
    }
    b.writeln(
      Platform.isAndroid
          ? 'You run in proot Ubuntu on an Android phone with no terminal behind your commands '
                '(see "Where you are running" in your rules).'
          : 'You run on a desktop computer with the real shell and real tools, '
                'but no terminal behind your commands.',
    );
    b.writeln(
      'Now: 1) work out the most likely cause (waiting for a password or a prompt, network, slow phone '
      'storage, a server running in the foreground, wrong folder); 2) tell the user in one or two plain lines '
      'what went wrong, in their language; 3) continue with a different approach (timeout, non-interactive '
      'flags, run in the background with a log). Do not rerun the same command unchanged. If it fails again, '
      'stop and ask the user.',
    );
    return b.toString();
  }
}
