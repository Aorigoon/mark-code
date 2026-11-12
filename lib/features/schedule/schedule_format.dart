import '../../services/schedule/schedule_runner.dart' show ScheduleRunner;
import 'schedule_store.dart';

/// "today 08:00", "tomorrow 08:00", "Mon 12/10 08:00".
String scheduleWhen(DateTime d, {DateTime? now}) {
  final n = now ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final time = '${two(d.hour)}:${two(d.minute)}';
  final today = DateTime(n.year, n.month, n.day);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  if (diff == 0) return 'today $time';
  if (diff == 1) return 'tomorrow $time';
  if (diff == -1) return 'yesterday $time';
  return '${ScheduledTask.dayNames[d.weekday - 1]} ${d.day}/${d.month} $time';
}

/// A run still marked running long after the runner's timeout was cut off
/// (process killed, phone rebooted).
String effectiveStatus(ScheduleRun r, {DateTime? now}) {
  if (r.status != 'running') return r.status;
  final s = r.startedAt;
  if (s != null && (now ?? DateTime.now()).difference(s) > ScheduleRunner.timeout + const Duration(minutes: 10)) {
    return 'interrupted';
  }
  return 'running';
}

String statusLabel(String status) => switch (status) {
  'running' => 'Running',
  'done' => 'Done',
  'error' => 'Failed',
  'timeout' => 'Timed out',
  'interrupted' => 'Interrupted',
  _ => status,
};

/// "Daily · 08:00 · next tomorrow 08:00" for list rows and the chat header.
String scheduleSummary(ScheduledTask t, ScheduleRun? last, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final next = t.enabled ? t.nextFire(n, lastRun: last) : null;
  final tail = !t.enabled ? 'Paused' : (next == null ? 'No upcoming run' : 'Next ${scheduleWhen(next, now: n)}');
  return '${t.scheduleLabel} · $tail';
}
