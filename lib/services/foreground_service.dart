import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android 13+ shows the notification popup by itself the first time an app
/// with targetSdk 28 posts a notification. The foreground service notification
/// waits until the user tapped a notifications button in Mark (onboarding
/// Ready step or Background permissions), so the popup never comes at random.
class NotifGate {
  NotifGate._();
  static const askedKey = 'notif.asked';
  static Future<void> markAsked() async {
    try {
      (await SharedPreferences.getInstance()).setBool(askedKey, true);
    } catch (_) {}
  }

  static Future<bool> mayPost() async {
    try {
      if ((await SharedPreferences.getInstance()).getBool(askedKey) ?? false) return true;
      return await Permission.notification.isGranted;
    } catch (_) {
      return false;
    }
  }
}

@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(TermooxTaskHandler());
}

class TermooxTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp) async {}
}

/// Keeps terminal sessions alive while the app is in the background.
class ForegroundService {
  ForegroundService._();

  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'termoox_service',
        channelName: 'Mark Terminal Service',
        channelDescription: 'Keeps Mark terminal sessions alive in background',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        playSound: false,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // Perf: the repeat handler is empty, so don't wake the task every 30 s.
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: true,
        allowWifiLock: true,
      ),
    );
  }

  static Future<void> startOrUpdate(int sessionCount) async {
    if (!await NotifGate.mayPost()) return;
    final text = '$sessionCount session${sessionCount == 1 ? '' : 's'} running';
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: 'Mark',
        notificationText: text,
      );
    } else {
      await FlutterForegroundTask.startService(
        serviceId: 1001,
        notificationTitle: 'Mark',
        notificationText: text,
        callback: startCallback,
      );
    }
  }

  /// Keeps the agent engine alive while Mui is in the background.
  static Future<void> ensureRunning(String text) async {
    try {
      if (!await NotifGate.mayPost()) return;
      init();
        if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.updateService(notificationTitle: 'Mark', notificationText: text);
      } else {
        await FlutterForegroundTask.startService(
          serviceId: 1001,
          notificationTitle: 'Mark',
          notificationText: text,
          callback: startCallback,
        );
      }
    } catch (_) {
      // Not fatal: the engine still runs while the app is open.
    }
  }
}
