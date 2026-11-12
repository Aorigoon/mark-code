import 'dart:async';

import 'package:flutter/services.dart';

import 'foreground_service.dart';

/// Intent delivered by Android: a share, a notification tap or a widget button.
class MuiIntent {
  /// `share`, `open_chat`, `new_chat` or `open_app`.
  final String type;
  final String? sessionId;
  final String? directory;
  final String? text;
  final String? subject;
  final List<SharedFile> files;

  const MuiIntent(this.type, {this.sessionId, this.directory, this.text, this.subject, this.files = const []});

  factory MuiIntent.fromMap(Map<Object?, Object?> m) => MuiIntent(
        '${m['type'] ?? ''}',
        sessionId: m['sessionId'] as String?,
        directory: m['directory'] as String?,
        text: m['text'] as String?,
        subject: m['subject'] as String?,
        files: [
          for (final f in (m['files'] as List?) ?? const [])
            if (f is Map) SharedFile('${f['path']}', '${f['name']}', f['mime'] as String?),
        ],
      );
}

/// A shared file already copied into the app cache by MainActivity.
class SharedFile {
  final String path;
  final String name;
  final String? mime;
  const SharedFile(this.path, this.name, this.mime);
}

/// Dart side of the `termoox/native` channel in MainActivity (MuiNative.kt).
/// Only usable from the UI isolate; the scheduled runner has its own channel.
class NativeBridge {
  NativeBridge._();

  static const _ch = MethodChannel('termoox/native');
  static final _intents = StreamController<MuiIntent>.broadcast();
  static bool _listening = false;

  /// Shares, notification taps and widget taps, in arrival order.
  static Stream<MuiIntent> get intents {
    _listen();
    return _intents.stream;
  }

  static void _listen() {
    if (_listening) return;
    _listening = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'intentsReady') await drainIntents();
    });
  }

  /// Pulls intents queued natively (including the one that launched the app).
  static Future<void> drainIntents() async {
    _listen();
    try {
      final list = await _ch.invokeListMethod<Object?>('takeIntents') ?? const [];
      for (final m in list) {
        if (m is Map) _intents.add(MuiIntent.fromMap(m));
      }
    } catch (_) {}
  }

  static Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> setAlarm(String id, DateTime at, String title) =>
      _call('setAlarm', {'id': id, 'at': at.millisecondsSinceEpoch, 'title': title});
  static Future<void> cancelAlarm(String id) => _call('cancelAlarm', {'id': id});

  /// Runs a scheduled task now in the background service.
  static Future<void> runNow(String id, String title) => _call('runNow', {'id': id, 'title': title});

  static Future<bool> canScheduleExact() async => await _call<bool>('canScheduleExact') ?? true;
  static Future<void> requestExactAlarm() => _call('requestExactAlarm');
  static Future<bool> isIgnoringBattery() async => await _call<bool>('isIgnoringBattery') ?? false;

  /// Opens the vendor autostart screen; false when only app details could be opened.
  static Future<bool> openAutostart() async => await _call<bool>('openAutostart') ?? false;
  static Future<String> manufacturer() async => await _call<String>('manufacturer') ?? '';

  static Future<void> notify({required String title, required String text, String? sessionId, String? directory}) async {
    if (!await NotifGate.mayPost()) return;
    await _call('notify', {'title': title, 'text': text, 'sessionId': sessionId, 'directory': directory});
  }

  /// Pushes the cat widget's state (see features/home_widgets/widget_sync.dart).
  static Future<void> updateWidget(Map<String, Object?> state) => _call('updateWidget', state);

  /// Asks the launcher to place the cat widget. False when it cannot.
  static Future<bool> pinWidget([String kind = 'card']) async => await _call<bool>('pinWidget', {'kind': kind}) ?? false;

  /// How many Mark widgets (all kinds) are on the home screen.
  static Future<int> widgetCount() async => await _call<int>('widgetCount') ?? 0;
}
