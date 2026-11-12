import '../features/automations/automation_store.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../features/agent/state/agent_controller.dart';
import '../features/schedule/schedule_store.dart';
import 'opencode/opencode_client.dart';
import 'engine_selector.dart';
import 'workspace_service.dart';
import 'schedule/wake_alarms.dart';

/// File bridge between Mark's chat cards and the custom OpenCode tools in
/// assets/opencode/*.ts (the same mechanism request_secret uses: the tool
/// waits for a file in the rootfs that the app writes).
///
/// - `~/.mui/bridge/<tool>-<key>.json`: the user's answer on a card
///   (`connect_provider`, `schedule_task`), with `ts` in ms so a tool only
///   accepts answers given after it started.
/// - `~/.mui/schedules.json`: read-only mirror of Settings > Schedule plus the
///   phone's local time and UTC offset, for the agent.
/// - `~/.mui/reload-engine`: the agent touches it after editing global config
///   (agents, models, providers, MCP). When no chat is busy the app reloads
///   every engine instance so the change takes effect, then deletes it.
class ChatBridge {
  ChatBridge._();
  static final instance = ChatBridge._();

  static const bridgeDir = '/root/.mui/bridge';
  static const scheduleMirror = '/root/.mui/schedules.json';
  static const reloadFlag = '/root/.mui/reload-engine';

  bool _started = false;
  Timer? _timer;
  bool _reloading = false;

  void start() {
    if (_started) return;
    _started = true;
    ScheduleStore.instance.addListener(_mirrorSoon);
    _mirrorSoon();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      unawaited(_checkReload());
      unawaited(WakeAlarms.processPending());
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    ScheduleStore.instance.removeListener(_mirrorSoon);
    _started = false;
  }

  /// Same key rules as the .ts tools.
  static String slug(String s) {
    final t = s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    final cut = t.length > 60 ? t.substring(0, 60) : t;
    return cut.isEmpty ? 'task' : cut;
  }

  static String providerKey(String id) => id.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');

  static Future<File> _answerFile(String tool, String key) async =>
      File(await WorkspaceService.hostPath('$bridgeDir/$tool-$key.json'));

  /// Writes the user's answer for a waiting tool.
  static Future<void> respond(String tool, String key, String status, {Map<String, Object?> extra = const {}}) async {
    try {
      final f = await _answerFile(tool, key);
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({'status': status, 'ts': DateTime.now().millisecondsSinceEpoch, ...extra}),
          flush: true);
    } catch (_) {}
  }

  /// The answer given at or after [since], if any.
  static Future<Map<String, Object?>?> answerOf(String tool, String key, {DateTime? since}) async {
    try {
      final f = await _answerFile(tool, key);
      if (!await f.exists()) return null;
      final j = (jsonDecode(await f.readAsString()) as Map).cast<String, Object?>();
      final ts = (j['ts'] as num?)?.toInt() ?? 0;
      if (since != null && ts < since.millisecondsSinceEpoch - 2000) return null;
      return j;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ schedules

  Timer? _mirrorDebounce;
  void _mirrorSoon() {
    _mirrorDebounce?.cancel();
    _mirrorDebounce = Timer(const Duration(milliseconds: 400), () => unawaited(writeScheduleMirror()));
  }

  static String _offset(Duration d) {
    final sign = d.isNegative ? '-' : '+';
    final m = d.inMinutes.abs();
    return '$sign${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  static String _local(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  static Future<void> writeScheduleMirror() async {
    try {
      final store = ScheduleStore.instance;
      if (!store.loaded) await store.reload();
      final now = DateTime.now();
      final autos = AutomationStore.instance;
      if (!autos.loaded) await autos.reload();
      final data = {
        'note': 'Written by Mark (read-only). Times are phone-local. Use the schedule_task tool to add tasks, '
            'create_automation for multi-agent automations.',
        'automations': [
          for (final a in autos.items)
            {
              'id': a.id,
              'title': a.title,
              'trigger': a.trigger.label,
              'enabled': a.enabled,
              'agents': [for (final n in a.nodes) n.name],
              'last_run': autos.lastRun(a.id)?.status,
            },
        ],
        'phone_time': _local(now),
        'utc_offset': _offset(now.timeZoneOffset),
        'timezone': now.timeZoneName,
        'tasks': [
          for (final t in store.tasks)
            {
              'id': t.id,
              'title': t.title,
              'prompt': t.prompt,
              'schedule': t.scheduleLabel,
              'enabled': t.enabled,
              'project_dir': t.projectDir,
              'next_run': switch (t.enabled ? t.nextFire(now, lastRun: store.runs[t.id]) : null) {
                final DateTime d => _local(d),
                _ => null,
              },
              'last_run': store.runs[t.id]?.status,
              // Chats this schedule ran in (the `chats` tool labels them).
              'session_ids': {
                ?t.sessionId,
                ?store.runs[t.id]?.sessionId,
                for (final r in store.history[t.id] ?? const []) ?r.sessionId,
              }.toList(),
            },
        ],
      };
      final f = File(await WorkspaceService.hostPath(scheduleMirror));
      await f.parent.create(recursive: true);
      await f.writeAsString(const JsonEncoder.withIndent('  ').convert(data), flush: true);
    } catch (_) {}
  }

  // --------------------------------------------------------------- reload

  static const configFile = '/root/.config/opencode/opencode.json';
  DateTime? _configStamp;

  Future<void> _checkReload() async {
    if (_reloading) return;
    final server = EngineSupervisor.instance;
    if (!server.isRunning) return;
    final File flag;
    try {
      flag = File(await WorkspaceService.hostPath(reloadFlag));
      // The AI may edit mark.json by hand without touching the flag: any
      // change to the config file asks for the same reload.
      final cfg = File(await WorkspaceService.hostPath(configFile));
      final stamp = await cfg.exists() ? (await cfg.stat()).modified : null;
      if (_configStamp != null && stamp != null && stamp != _configStamp) {
        await flag.parent.create(recursive: true);
        await flag.writeAsString('${DateTime.now().millisecondsSinceEpoch}');
      }
      _configStamp = stamp ?? _configStamp;
      if (!await flag.exists()) return;
    } catch (_) {
      return;
    }
    final agent = AgentController.instance;
    final store = agent.store;
    // Never pull the engine out from under a running chat.
    if (store.rootSessions.any((s) => store.isBusy(s.id))) return;
    try {
      final st = await agent.client.sessionStatus();
      if (st.values.any((s) => s.isRunning)) return;
    } catch (_) {
      return;
    }
    _reloading = true;
    try {
      await flag.delete().catchError((_) => flag);
      final dirs = <String?>{
        null,
        agent.client.directory,
        for (final s in store.rootSessions)
          if (s.directory.isNotEmpty) s.directory,
      };
      for (final d in dirs) {
        final c = OpenCodeClient(baseUrl: agent.client.baseUrl)..directory = d;
        try {
          await c.disposeInstance();
        } catch (_) {
        } finally {
          c.close();
        }
      }
      await agent.refreshCatalog();
    } finally {
      _reloading = false;
    }
  }
}
