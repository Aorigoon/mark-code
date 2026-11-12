import '../features/automations/automation_store.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../features/agent/chat_view.dart';
import '../features/agent/composer/attachment.dart';
import '../features/agent/state/agent_controller.dart';
import '../features/projects/project_service.dart';
import '../features/home_widgets/widget_sync.dart';
import '../features/schedule/schedule_store.dart';
import '../features/shell/home_shell.dart';
import 'chat_bridge.dart';
import 'native_bridge.dart';
import 'schedule/schedule_runner.dart';
import 'share_intake.dart';
import '../features/automations/automation_delivery.dart';
import '../features/automations/automation_engine.dart';

/// App-wide background hooks started once from `main()`:
/// - routes Share to Mui, notification taps and widget taps into HomeShell
/// - posts "Task finished" when a long agent run ends while Mui is in the background
/// - keeps the home-screen widget's "Last chat" current
/// - re-registers scheduled-task alarms (after app updates)
/// - runs the chat-card file bridge for the agent's tools ([ChatBridge])
class AppHooks {
  AppHooks._();
  static bool _started = false;

  /// Headless entry point of MuiTaskService; referenced so AOT keeps its library.
  static const Function scheduledRunEntry = muiScheduledRunMain;

  static void start() {
    if (_started) return;
    _started = true;
    NativeBridge.intents.listen(_onIntent);
    ShareIntake.instance.start();
    ShareIntake.instance.stream.listen((_) => _routeShare());
    unawaited(NativeBridge.drainIntents());
    // Schedule chats live in their schedule's page, never in chat lists.
    // Automation agent chats too: they live on the automation's canvas.
    var scheduleIds = <String>{}, autoIds = <String>{};
    void hide() => AgentController.instance.store.setHidden({...scheduleIds, ...autoIds});
    ScheduleStore.onSessionIds = (ids) {
      scheduleIds = ids;
      hide();
    };
    AutomationStore.onSessionIds = (ids) {
      autoIds = ids;
      hide();
    };
    AutomationStore.instance.reload().ignore();
    AgentController.onRefreshSessions = () async {
      await ScheduleStore.instance.reload();
      await AutomationStore.instance.reload();
    };
    ScheduleStore.instance.reload().ignore();
    // Let the first frames and Linux bootstrap go first.
    Future<void>.delayed(const Duration(seconds: 3), () {
      CompletionNotifier.instance.start();
      WidgetSync.instance.start();
      ScheduleStore.instance.registerAll().ignore();
      AutomationStore.instance.registerAll().ignore();
      // Webhook automations answer within seconds while Mark is open.
      AutomationDelivery.notifier = (title, text, sid, dir) =>
          NativeBridge.notify(title: title, text: text, sessionId: sid, directory: dir);
      AutomationWebhooks.start((id, input) async {
        await AutomationLiveRun.run(id, source: 'webhook', input: input);
      });
      ChatBridge.instance.start();
    });
  }

  /// Waits until HomeShell is on screen (after splash and bootstrap).
  static Future<HomeShellState?> _shell() async {
    for (var i = 0; i < 600; i++) {
      final s = HomeShellState.current;
      if (s != null && s.mounted) return s;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return null;
  }

  /// HomeShell, with every page and sheet pushed over it closed. A widget or
  /// notification tap resumes the app where the user left it (often Settings >
  /// Widgets, right after adding the widget); the chat HomeShell opens would
  /// stay hidden under that page, so it has to come to the front first.
  static Future<HomeShellState?> _front() async {
    final shell = await _shell();
    if (shell == null || !shell.mounted) return null;
    final nav = Navigator.maybeOf(shell.context, rootNavigator: true);
    if (nav != null && nav.canPop()) nav.popUntil((r) => r.isFirst);
    return shell.mounted ? shell : null;
  }

  static Future<void> _onIntent(MuiIntent i) async {
    switch (i.type) {
      case 'open_chat':
        if (i.sessionId != null) await openSession(i.sessionId!, directory: i.directory);
      case 'new_chat':
        (await _front())?.openChat(null);
      case 'stop_run':
        // Widget "Stop": end the run, then show that chat.
        if (i.sessionId != null) {
          unawaited(AgentController.instance.abort(i.sessionId!));
          await openSession(i.sessionId!, directory: i.directory);
        }
    }
  }

  /// Opens a chat by id, inside its project when [directory] is a project folder.
  static Future<void> openSession(String sessionId, {String? directory}) async {
    final shell = await _front();
    if (shell == null) return;
    if (directory != null && directory.startsWith('/root/projects/')) {
      try {
        final p = (await ProjectService.list()).where((p) => p.guestPath == directory).firstOrNull;
        if (p != null && shell.mounted) {
          shell.openProject(p, sessionId: sessionId);
          return;
        }
      } catch (_) {}
    }
    if (shell.mounted) shell.openChat(sessionId);
  }

  /// Opens a new chat and sends [prompt] to Mark straight away.
  static Future<void> startChat(String prompt) async {
    final shell = await _front();
    if (shell != null && shell.mounted) shell.openChat(null, prefill: prompt, autoSend: true);
  }

  static Future<void> _routeShare() async {
    final shell = await _front();
    final payload = ShareIntake.instance.take();
    if (shell == null || payload == null || !shell.mounted) return;
    ChatView.pendingAttachments
      ..clear()
      ..addAll(await _attachments(payload));
    shell.openChat(null, prefill: payload.text);
  }

  static Future<List<Attachment>> _attachments(SharedPayload p) async {
    final out = <Attachment>[];
    for (final f in p.files) {
      if (f.isImage) {
        try {
          final bytes = await File(f.hostPath).readAsBytes();
          if (bytes.length <= Attachment.maxInlineBytes) {
            out.add(Attachment.inline(name: f.name, mime: f.mime ?? Attachment.mimeFor(f.name), bytes: bytes));
            continue;
          }
        } catch (_) {}
      }
      out.add(Attachment.workspace(name: f.name, guestPath: f.guestPath, hostPath: f.hostPath));
    }
    return out;
  }
}

/// Posts a notification when a chat that worked for more than 20 seconds
/// becomes idle while the app is not in the foreground.
class CompletionNotifier {
  CompletionNotifier._();
  static final instance = CompletionNotifier._();

  static const minDuration = Duration(seconds: 20);
  final _agent = AgentController.instance;
  final Map<String, DateTime> _busySince = {};
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _agent.store.addListener(_check);
  }

  bool get _inBackground {
    final s = WidgetsBinding.instance.lifecycleState;
    return s != null && s != AppLifecycleState.resumed;
  }

  void _check() {
    final store = _agent.store;
    final now = DateTime.now();
    for (final s in store.rootSessions) {
      final busy = store.isBusy(s.id);
      if (busy) {
        _busySince.putIfAbsent(s.id, () => now);
      } else {
        final since = _busySince.remove(s.id);
        if (since != null && now.difference(since) >= minDuration && _inBackground) {
          unawaited(_notify(s.id));
        }
      }
    }
    _busySince.removeWhere((id, _) => store.session(id) == null);
  }

  Future<void> _notify(String sid) async {
    final store = _agent.store;
    final s = store.session(sid);
    var line = '';
    final entries = store.messages(sid).where((e) => e.info.isAssistant).toList();
    if (entries.isNotEmpty) line = entries.last.plainText;
    if (line.trim().isEmpty) {
      try {
        final fresh = await _agent.client.messages(sid, limit: 3);
        line = fresh.where((e) => e.info.isAssistant).lastOrNull?.plainText ?? '';
      } catch (_) {}
    }
    final first = line.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    final title = (s?.title ?? '').trim();
    final err = store.errorFor(sid);
    await NativeBridge.notify(
      title: err != null ? 'Task stopped' : 'Task finished',
      text: [
        if (title.isNotEmpty && !title.startsWith('New session')) title,
        err ?? (first.length > 160 ? '${first.substring(0, 160)}…' : first),
      ].where((t) => t.isNotEmpty).join('\n'),
      sessionId: sid,
      directory: (s?.directory.isEmpty ?? true) ? null : s!.directory,
    );
  }
}
