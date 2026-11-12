import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../features/automations/automation_engine.dart';
import '../../features/automations/automation_delivery.dart';
import '../../features/automations/automation_store.dart';
import '../../features/schedule/schedule_store.dart';
import '../opencode/models/models.dart';
import '../opencode/opencode_client.dart';
import '../engine_selector.dart';
import '../opencode/opencode_settings.dart';
import '../opencode/project_memory_prompt.dart';
import '../opencode/provider_errors.dart';
import 'wake_alarms.dart';

/// Entry point of the headless Flutter engine that MuiTaskService (MuiNative.kt)
/// starts when a scheduled task's alarm fires, also while the app is closed.
@pragma('vm:entry-point')
Future<void> muiScheduledRunMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  ScheduleRunner._channel.setMethodCallHandler((call) async {
    if (call.method == 'wake') unawaited(ScheduleRunner.drain());
  });
  await ScheduleRunner.drain();
}

/// Runs queued scheduled tasks one by one: boots Linux + `opencode serve`,
/// creates a chat, sends the prompt, waits for the agent to finish, then posts
/// a result notification that opens the chat.
class ScheduleRunner {
  ScheduleRunner._();

  static const _channel = MethodChannel('termoox/schedule_bg');
  static const timeout = Duration(minutes: 30);
  static bool _draining = false;
  static bool _startedServer = false;

  /// Called when an automation booted the engine, so it stops after the run.
  static void markStartedServer() => _startedServer = true;

  static Future<void> drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (true) {
        await WakeAlarms.processPending();
        final ids = await _channel.invokeListMethod<String>('takeTasks') ?? const <String>[];
        if (ids.isEmpty) break;
        for (final id in ids) {
          await _runSafely(id);
        }
      }
      await WakeAlarms.processPending();
      final uiAlive = await _channel.invokeMethod<bool>('uiAlive') ?? false;
      // Leave the engine running if the app is open; otherwise free the phone.
      if (_startedServer && !uiAlive) {
        await EngineSupervisor.instance.stop();
        _startedServer = false;
      }
    } catch (_) {
      // Fall through to finished so the service never hangs.
    } finally {
      _draining = false;
    }
    final done = await _channel.invokeMethod<bool>('finished') ?? true;
    if (!done) unawaited(drain());
  }

  static Future<void> _progress(String title, String text) async {
    try {
      await _channel.invokeMethod('progress', {'title': title, 'text': text});
    } catch (_) {}
  }

  /// Runs one queued task: arms its next occurrence, records the run
  /// (running, then its outcome) in the task's history and posts the result
  /// notification. Public so tests can drive it with a fake [engine].
  static Future<ScheduleRun?> runTask(String id, {ScheduleEngine? engine}) async {
    final task = await ScheduleStore.loadTask(id);
    if (task == null || !task.enabled) return null;
    // Arm the next occurrence first, so a crash never breaks the schedule.
    // A failing channel call must not drop the rest of the queue.
    if (task.kind != ScheduleKind.once) {
      final next = task.nextFire(DateTime.now().add(const Duration(seconds: 30)));
      if (next != null) {
        try {
          await _channel
              .invokeMethod('setAlarm', {'id': task.id, 'at': next.millisecondsSinceEpoch, 'title': task.title});
        } catch (_) {}
      }
    }
    if (WakeAlarms.isWake(task.id) && await _chatBusy(task)) {
      // The work is still going: nothing to wake.
      await ScheduleStore.instance.delete(task.id).catchError((_) {});
      return null;
    }
    final started = DateTime.now();
    final history = await ScheduleStore.loadHistory(id);
    final reuse = ScheduleStore.sessionOf(history);
    final running = ScheduleRun(status: 'running', startedAt: started, prompt: task.prompt, sessionId: reuse);
    await ScheduleStore.writeRun(id, running);
    ScheduleRun result;
    try {
      result = await (engine ?? debugEngine ?? const OpenCodeScheduleEngine()).run(task, running);
    } catch (e) {
      result = running.copyWith(status: 'error', finishedAt: DateTime.now(), summary: '$e');
    }
    await ScheduleStore.writeRun(id, result);
    final head = switch (result.status) {
      'done' => task.title,
      'timeout' => '${task.title} · timed out',
      _ => '${task.title} · failed',
    };
    try {
      await _channel.invokeMethod('notify', {
        'title': head,
        'text': (result.summary ?? '').trim().isEmpty ? 'Tap to open the chat.' : result.summary,
        'sessionId': result.sessionId,
        'directory': task.projectDir,
      });
    } catch (_) {}
    return result;
  }

  /// True when [task]'s chat is running right now (only possible while the
  /// engine is up).
  static Future<bool> _chatBusy(ScheduledTask task) async {
    final sid = task.sessionId;
    if (sid == null) return false;
    try {
      if (!await EngineSupervisor.instance.checkHealth()) return false;
      final settings = OpenCodeSettings.instance;
      await settings.load();
      final client = OpenCodeClient(baseUrl: settings.baseUrl)..directory = task.projectDir;
      try {
        return (await client.sessionStatus())[sid]?.isRunning ?? false;
      } finally {
        client.close();
      }
    } catch (_) {
      return false;
    }
  }

  static Future<void> _runSafely(String id) async {
    try {
      if (id.startsWith(kAutoAlarmPrefix)) {
        await _runAutomation(id.substring(kAutoAlarmPrefix.length));
      } else {
        await runTask(id);
      }
    } catch (_) {}
  }

  /// An automation's alarm: arm its next start, run the graph, notify.
  static Future<void> _runAutomation(String id) async {
    final a = await AutomationStore.load(id);
    if (a == null || !a.enabled) return;
    AutomationDelivery.notifier ??= (title, text, sid, dir) =>
        _channel.invokeMethod('notify', {'title': title, 'text': text, 'sessionId': sid, 'directory': dir});
    final next = a.trigger.nextFire(DateTime.now().add(const Duration(seconds: 30)), lastStart: DateTime.now());
    if (next != null) {
      try {
        await _channel.invokeMethod(
            'setAlarm', {'id': '$kAutoAlarmPrefix$id', 'at': next.millisecondsSinceEpoch, 'title': a.title});
      } catch (_) {}
    }
    if (a.trigger.kind == AutoTriggerKind.webhook) {
      // One run per message posted since the last check; nothing new, no run.
      for (final m in await AutomationWebhooks.poll(a)) {
        await runAutomationWith(a, m);
      }
      return;
    }
    String? input;
    if (a.trigger.kind == AutoTriggerKind.app) {
      final last = (await AutomationStore.loadHistory(id)).lastOrNull;
      input = await AutomationEngine.watch(a, since: last?.startedAt);
      // Nothing new: no run, no notification.
      if (input == null) return;
    }
    await runAutomationWith(a, input);
  }

  /// Runs [a] in the background with [input], notifies, delivers its answer
  /// and runs the automations that follow it.
  static Future<void> runAutomationWith(Automation a, String? input, {int depth = 0}) async {
    await _progress(a.title, 'Starting ${a.nodes.length} agents…');
    final run = await AutomationEngine.run(a, source: 'schedule', input: input,
        onProgress: (text) => _progress(a.title, text));
    final failed = run.nodes.values.where((n) => n.status != 'done').length;
    final lastSid = run.nodes.values.map((n) => n.sessionId).whereType<String>().lastOrNull;
    try {
      await _channel.invokeMethod('notify', {
        'title': failed == 0 ? a.title : '${a.title} · $failed agent${failed == 1 ? '' : 's'} failed',
        'text': AutomationEngine.digest(a, run),
        'sessionId': lastSid,
        'directory': a.projectDir,
      });
    } catch (_) {}
    final all = await AutomationStore.loadAll();
    final next = await AutomationDelivery.deliver(a, run, all: all);
    if (depth >= 5) return;
    final answer = AutomationDelivery.finalAnswer(a, run);
    for (final id in next) {
      final f = all.where((x) => x.id == id).firstOrNull;
      if (f != null) await runAutomationWith(f, answer, depth: depth + 1);
    }
  }

  /// Replaces the engine in tests.
  static ScheduleEngine? debugEngine;

  /// Polls `/session/status` until the chat stays idle with a finished reply.
  /// Returns `done`, `timeout`, or `error` with the reason. OpenCode retries a
  /// failing model call forever (status `retry`, e.g. "Upstream request
  /// failed: Endpoint is unavailable."), which used to keep a run "Running"
  /// for 30 minutes with nothing to show: a provider outage that is still
  /// failing after a few attempts now stops the run with that error.
  static Future<(String, String?)> _waitIdle(OpenCodeClient client, String sid, Set<String> before,
      {Duration? limit}) async {
    final deadline = DateTime.now().add(limit ?? timeout);
    final begin = DateTime.now();
    var idlePolls = 0;
    var lastProgress = DateTime(0);
    DateTime? retrySince;
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(pollEvery);
      Map<String, OcSessionStatus> st;
      try {
        st = await client.sessionStatus();
      } catch (_) {
        continue;
      }
      final s = st[sid];
      if (s != null && s.state == SessionRunState.retry) {
        retrySince ??= DateTime.now();
        final msg = s.message ?? 'The model request failed';
        final stuck = DateTime.now().difference(retrySince);
        if ((isProviderOutage(msg) && (s.attempt >= 3 || stuck > const Duration(seconds: 90))) ||
            stuck > const Duration(minutes: 5)) {
          await client.abort(sid).catchError((_) {});
          return ('error', friendlyProviderError(msg));
        }
      } else {
        retrySince = null;
      }
      final busy = s?.isRunning ?? false;
      if (busy) {
        idlePolls = 0;
        if (DateTime.now().difference(lastProgress).inSeconds > 60) {
          lastProgress = DateTime.now();
          final mins = DateTime.now().difference(begin).inMinutes;
          unawaited(_progress('', mins < 1 ? 'Working…' : 'Working… $mins min'));
        }
        continue;
      }
      idlePolls++;
      if (idlePolls < 2 && DateTime.now().difference(begin).inSeconds < 20) continue;
      try {
        final msgs = await client.messages(sid, limit: 4);
        final last = msgs.where((e) => e.info.isAssistant && !before.contains(e.info.id)).lastOrNull;
        if (last != null && (last.info.completed != null || last.info.error != null)) return ('done', null);
      } catch (_) {}
      // Idle for a while without a finished reply: treat as done.
      if (idlePolls >= 4) return ('done', null);
    }
    return ('timeout', null);
  }

  /// How often a run checks the chat's status (shorter in tests).
  static Duration pollEvery = const Duration(seconds: 4);

  /// The model a run uses: the schedule's own, else the app default, but only
  /// if the server still offers it; otherwise the server's default for its
  /// first configured provider. Never sends an id the server does not know.
  static Future<({String? provider, String? model, String? variant})> resolveModel(
      OpenCodeClient client, ScheduledTask task, String? appDefault) async {
    OcProviderCatalog? catalog;
    try {
      catalog = await client.configProviders();
    } catch (_) {}
    ({String? provider, String? model, String? variant}) split(String ref, String? variant) {
      final i = ref.indexOf('/');
      return (provider: ref.substring(0, i), model: ref.substring(i + 1), variant: variant);
    }

    for (final ref in [task.model, appDefault]) {
      if (ref == null || !ref.contains('/')) continue;
      if (catalog == null) return split(ref, ref == task.model ? task.variant : null);
      final m = catalog.findRef(ref);
      if (m != null) {
        final v = ref == task.model && task.variant != null && m.variants.contains(task.variant) ? task.variant : null;
        return (provider: m.providerId, model: m.id, variant: v);
      }
    }
    final def = catalog?.defaults.entries.firstOrNull;
    if (def != null) return (provider: def.key, model: def.value, variant: null);
    return (provider: null, model: null, variant: null);
  }

  /// System note for a run: the user is not watching, so finish on its own.
  static const runNote = 'This message is a scheduled task running in the background. The user is not watching, '
      'so do not ask questions or wait for answers; make sensible assumptions and finish the work. '
      'Other chats (project chats, earlier runs) may have worked on the same thing: check them with the `chats` tool '
      'first and continue from there instead of redoing it. End with a short summary of what you did.';

  static String firstLines(String text) {
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).take(4).join('\n');
    return lines.length > 300 ? '${lines.substring(0, 300)}…' : lines;
  }
}

/// Executes one run of a task and returns its outcome. [running] carries the
/// start time, the prompt snapshot and the session earlier runs used.
abstract class ScheduleEngine {
  const ScheduleEngine();
  Future<ScheduleRun> run(ScheduledTask task, ScheduleRun running);
}

/// The real engine: boots Linux + `opencode serve` if needed, then sends the
/// prompt in the task's own chat (the session earlier runs used, so every run
/// of a schedule stays in one conversation), and waits for the reply.
class OpenCodeScheduleEngine extends ScheduleEngine {
  /// False for automation agents: their runs are recorded by the automation,
  /// not as scheduled-task runs. [system] replaces the scheduled-run note.
  final bool persist;
  final String? system;

  /// Tools switched off for this run (OpenCode tool name -> false).
  final Map<String, bool>? tools;
  const OpenCodeScheduleEngine({this.persist = true, this.system, this.tools});

  @override
  Future<ScheduleRun> run(ScheduledTask task, ScheduleRun running) async {
    final server = EngineSupervisor.instance;
    await ScheduleRunner._progress(task.title, 'Starting Linux and the engine…');
    final wasHealthy = await server.checkHealth();
    if (!wasHealthy) {
      await server.start();
      if (!server.isRunning) {
        return running.copyWith(
            status: 'error', finishedAt: DateTime.now(), summary: server.lastError ?? 'The engine did not start.');
      }
      ScheduleRunner._startedServer = true;
    }

    final settings = OpenCodeSettings.instance;
    await settings.load();
    final client = OpenCodeClient(baseUrl: settings.baseUrl)..directory = task.projectDir;
    try {
      // Reuse the schedule's chat (its own, else the one earlier runs used)
      // when it still exists; otherwise start one.
      String? sid;
      final before = <String>{};
      for (final id in [task.sessionId, running.sessionId]) {
        if (id == null || sid != null) continue;
        try {
          sid = (await client.getSession(id)).id;
          for (final e in await client.messages(sid)) {
            before.add(e.info.id);
          }
        } catch (_) {
          sid = null;
          before.clear();
        }
      }
      sid ??= (await client.createSession(title: task.title)).id;
      final withSession = running.copyWith(sessionId: sid);
      if (persist) await ScheduleStore.writeRun(task.id, withSession);
      await ScheduleRunner._progress(task.title, 'Working…');
      final model = await ScheduleRunner.resolveModel(client, task, settings.defaultModel);
      final memory = projectMemoryInstructions(task.projectDir);
      try {
        await client.promptAsync(
          sid,
          // The prompt alone, so the schedule's chat shows what it was told.
          text: task.prompt,
          providerId: model.provider,
          modelId: model.model,
          variant: model.variant,
          agent: settings.agent,
          system: [?memory, system ?? ScheduleRunner.runNote].join('\n\n'),
          tools: tools,
        );
      } catch (e) {
        // The server refused the prompt: say so instead of waiting.
        return withSession.copyWith(
            status: 'error', finishedAt: DateTime.now(), summary: friendlyProviderError('Could not start the run: $e'));
      }

      // A safety-alarm run continues a long job (a video render): give it hours.
      final wake = WakeAlarms.isWake(task.id);
      final (outcome, failure) =
          await ScheduleRunner._waitIdle(client, sid, before, limit: wake ? const Duration(hours: 6) : null);
      final entries = await client.messages(sid).catchError((_) => <OcMessageEntry>[]);
      // Only this run's reply: earlier runs share the chat.
      final last = entries.where((e) => e.info.isAssistant && !before.contains(e.info.id)).lastOrNull;
      final text = last?.plainText.trim() ?? '';
      if (failure != null) {
        return withSession.copyWith(status: 'error', finishedAt: DateTime.now(), summary: failure, reply: text);
      }
      final error = last?.info.error == null ? null : friendlyProviderError(last!.info.error!);
      final summary = error ?? ScheduleRunner.firstLines(text);
      if (outcome == 'timeout' && !wake) {
        await client.abort(sid).catchError((_) {});
      }
      return withSession.copyWith(
        status: outcome == 'timeout' ? 'timeout' : (error != null ? 'error' : 'done'),
        finishedAt: DateTime.now(),
        summary: outcome == 'timeout'
            ? 'Stopped after ${ScheduleRunner.timeout.inMinutes} minutes. ${ScheduleRunner.firstLines(text)}'
            : summary,
        reply: text.length > 4000 ? '${text.substring(0, 4000)}…' : text,
      );
    } finally {
      client.close();
    }
  }
}
