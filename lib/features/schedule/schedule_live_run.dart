import 'package:flutter/foundation.dart';

import '../../services/schedule/schedule_runner.dart';
import 'schedule_store.dart';

/// "Run now" while the app is open: runs the task right here in the UI
/// isolate (same engine as the background runner), so the schedule's chat
/// streams the run live through the app's event stream like any chat:
/// thinking, tool steps and the reply. Alarm runs still go through the
/// background service.
class ScheduleLiveRun extends ChangeNotifier {
  ScheduleLiveRun._();
  static final instance = ScheduleLiveRun._();

  final Set<String> _running = {};

  bool isRunning(String taskId) => _running.contains(taskId);

  /// Runs [taskId] once; null when it is already running or was paused.
  Future<ScheduleRun?> run(String taskId, {ScheduleEngine? engine}) async {
    if (!_running.add(taskId)) return null;
    notifyListeners();
    final store = ScheduleStore.instance;
    try {
      final r = await ScheduleRunner.runTask(taskId, engine: engine);
      await store.reload();
      // runTask arms the next alarm through the background channel, which
      // only exists in the runner isolate; re-arm from here.
      final t = store.tasks.where((t) => t.id == taskId).firstOrNull;
      if (t != null) await store.register(t).catchError((_) => null);
      return r;
    } finally {
      _running.remove(taskId);
      notifyListeners();
    }
  }
}
