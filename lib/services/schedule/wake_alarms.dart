import 'dart:convert';
import 'dart:io';

import '../../features/schedule/schedule_store.dart';
import '../chat_bridge.dart';
import '../workspace_service.dart';

/// Safety alarms for long jobs (the `wake_alarms` tool). The agent writes a
/// request into ~/.mui/bridge; this turns it into one-time scheduled tasks in
/// the agent's own chat, from now until estimate + 3 h. The runner skips a
/// wake when that chat is still busy, so it only nudges work that stopped.
class WakeAlarms {
  WakeAlarms._();

  static const prefix = 'wake-';
  static const extraMinutes = 180;
  static bool _busy = false;

  static bool isWake(String taskId) => taskId.startsWith(prefix);

  /// Applies every waiting request. Safe to call often.
  static Future<void> processPending() async {
    if (_busy) return;
    _busy = true;
    try {
      final dir = Directory(await WorkspaceService.hostPath(ChatBridge.bridgeDir));
      if (!await dir.exists()) return;
      final reqs = await dir
          .list()
          .where((e) => e is File && e.uri.pathSegments.last.startsWith('wake_alarms-req-'))
          .cast<File>()
          .toList();
      for (final f in reqs) {
        Map<String, Object?> r;
        try {
          r = (jsonDecode(await f.readAsString()) as Map).cast<String, Object?>();
        } catch (_) {
          await f.delete().catchError((_) => f);
          continue;
        }
        await f.delete().catchError((_) => f);
        final out = await apply(r);
        await ChatBridge.respond('wake_alarms', '${r['key']}', out['ok'] == true ? 'done' : 'error', extra: out);
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  static Future<Map<String, Object?>> apply(Map<String, Object?> r) async {
    final session = '${r['session'] ?? ''}';
    if (session.isEmpty) return {'ok': false, 'error': 'no chat id'};
    final store = ScheduleStore.instance;
    await store.reload();
    final old = store.tasks.where((t) => isWake(t.id) && t.sessionId == session).map((t) => t.id).toList();
    for (final id in old) {
      await store.delete(id);
    }
    if (r['action'] == 'clear') {
      return {'ok': true, 'cleared': old.length, 'note': 'All safety alarms for this chat are off.'};
    }
    final est = ((r['estimate_minutes'] as num?) ?? 60).round().clamp(5, 24 * 60);
    final every = ((r['every_minutes'] as num?) ?? 40).round().clamp(15, 180);
    final now = DateTime.now();
    final end = now.add(Duration(minutes: est + extraMinutes));
    final dir = '${r['directory'] ?? ''}';
    final task = '${r['task'] ?? ''}'.trim();
    final times = <DateTime>[];
    for (var t = now.add(Duration(minutes: every)); !t.isAfter(end); t = t.add(Duration(minutes: every))) {
      times.add(t);
    }
    if (times.isEmpty || times.last.isBefore(end.subtract(const Duration(minutes: 5)))) times.add(end);
    for (var i = 0; i < times.length; i++) {
      await store.upsert(ScheduledTask(
        id: '$prefix$session-$i',
        title: 'Keep going: ${task.length > 40 ? '${task.substring(0, 40)}…' : task}',
        prompt: wakePrompt(task),
        projectDir: dir.startsWith('/root/projects/') ? dir : null,
        kind: ScheduleKind.once,
        at: times[i],
        created: now,
        sessionId: session,
      ));
    }
    String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return {
      'ok': true,
      'alarms': times.map(hm).toList(),
      'until': hm(end),
      'note': 'Alarms set (phone time). Each wakes this chat only if the work stopped. Call wake_alarms clear when done.',
    };
  }

  static String wakePrompt(String task) =>
      'Safety alarm (you set it with wake_alarms). The app may have been closed while you were working.\n'
      'Task: $task\n'
      'If the task is already finished, call wake_alarms with action clear and reply in one line. '
      'Otherwise continue from where it stopped: reuse files already made (markvideo reuses finished chapters, '
      'clips and pictures), finish it, check the result, then call wake_alarms clear and give a short summary.';
}
