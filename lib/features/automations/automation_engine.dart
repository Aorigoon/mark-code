import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../services/engine_selector.dart';
import '../../services/schedule/schedule_runner.dart';
import '../schedule/schedule_store.dart';
import 'automation_delivery.dart';
import 'automation_store.dart';

/// Runs an automation's graph. Every agent whose inputs are ready starts at
/// once (in its own OpenCode chat), so independent agents work in parallel;
/// an agent starts when all agents before it finished, and is skipped when
/// one of them failed. Each agent gets the final replies of the agents
/// before it as input.
class AutomationEngine {
  AutomationEngine._();

  /// Live state of runs started in this isolate, for the canvas.
  static final live = ValueNotifier<Map<String, AutoRun>>({});

  static bool isRunning(String id) => live.value[id]?.status == 'running';

  /// Replaces the agent engine in tests.
  static ScheduleEngine Function(String system)? debugEngine;

  static const replyCap = 3500;

  static Future<AutoRun> run(
    Automation a, {
    String source = 'manual',
    void Function(String text)? onProgress,
    String? input,
  }) async {
    var run = AutoRun(
      status: 'running',
      startedAt: DateTime.now(),
      source: source,
      nodes: {for (final n in a.nodes) n.id: const NodeRun(status: 'waiting')},
    );
    Future<void> save() async {
      live.value = {...live.value, a.id: run};
      await AutomationStore.writeRun(a.id, run).catchError((_) {});
    }

    await AutomationStore.instance.reload().catchError((_) {});
    await save();
    if (a.nodes.isEmpty) {
      run = run.copyWith(status: 'done', finishedAt: DateTime.now());
      await save();
      return run;
    }

    // Boot the engine once, before agents start side by side.
    final bootError = await _boot(onProgress);
    if (bootError != null) {
      run = run.copyWith(
        status: 'error',
        finishedAt: DateTime.now(),
        nodes: {for (final n in a.nodes) n.id: NodeRun(status: 'error', summary: bootError)},
      );
      await save();
      return run;
    }

    final results = <String, NodeRun>{};
    final pending = {for (final n in a.nodes) n.id};
    while (pending.isNotEmpty) {
      final ready = <AutoNode>[];
      final skip = <String>[];
      for (final id in pending) {
        final parents = a.inputsOf(id);
        if (parents.any((p) => results[p] != null && results[p]!.status != 'done')) {
          skip.add(id);
        } else if (parents.every((p) => results[p]?.status == 'done')) {
          ready.add(a.node(id)!);
        }
      }
      for (final id in skip) {
        pending.remove(id);
        results[id] = const NodeRun(status: 'skipped', summary: 'An agent before this one failed.');
      }
      if (ready.isEmpty) {
        if (skip.isNotEmpty) {
          run = run.copyWith(nodes: {...run.nodes, ...results});
          await save();
          continue;
        }
        // A loop or a dangling link: nothing can start any more.
        for (final id in pending) {
          results[id] = const NodeRun(status: 'skipped', summary: 'Its inputs never finished.');
        }
        break;
      }
      onProgress?.call(ready.length == 1 ? '${ready.first.name} is working…' : '${ready.length} agents working…');
      for (final n in ready) {
        pending.remove(n.id);
        results[n.id] = NodeRun(status: 'running', startedAt: DateTime.now(), sessionId: AutomationStore.instance.sessionOf(a.id, n) ?? n.sessionId);
      }
      run = run.copyWith(nodes: {...run.nodes, ...results});
      await save();
      await Future.wait([
        for (final n in ready)
          _runNode(a, n, results, input).then((r) async {
            results[n.id] = r;
            run = run.copyWith(nodes: {...run.nodes, n.id: r});
            await save();
          }),
      ]);
    }
    final ok = results.values.every((r) => r.status == 'done');
    run = run.copyWith(status: ok ? 'done' : 'error', finishedAt: DateTime.now(), nodes: {...run.nodes, ...results});
    await save();
    return run;
  }

  /// What one agent is told: its instructions plus its inputs.
  static String promptFor(Automation a, AutoNode n, Map<String, NodeRun> results, [String? input]) {
    final b = StringBuffer(n.instruction.trim());
    final fromTrigger = a.edges.any((e) => e.from == kTriggerId && e.to == n.id);
    if (fromTrigger && (input ?? '').trim().isNotEmpty) {
      b.write('\n\n---\nWhat started this run (${a.trigger.source ?? 'trigger'}):\n${input!.trim()}\n');
    }
    final parents = a.inputsOf(n.id);
    if (parents.isNotEmpty) {
      b.write(n.isManager
          ? '\n\n---\nResults from your team (every agent of this automation):\n'
          : '\n\n---\nResults from the agents before you:\n');
      for (final p in parents) {
        final reply = (results[p]?.reply ?? '').trim();
        final cut = reply.length > replyCap ? '${reply.substring(0, replyCap)}…' : reply;
        b.write('\n### ${a.node(p)?.name ?? p}\n${cut.isEmpty ? '(no reply)' : cut}\n');
      }
    }
    return b.toString();
  }

  static String systemFor(Automation a, AutoNode n) {
    final after = [
      for (final e in a.edges)
        if (e.from == n.id) a.node(e.to)?.name,
    ].whereType<String>();
    final know = n.knowledge.trim();
    final head = n.isManager
        ? 'You are "${n.name}", the manager of the Mark automation "${a.title}", running in the background. '
            'Every other agent of the automation reports to you. Check their results, fix gaps or contradictions, '
            'and turn them into ONE final answer for the user: clear, short, in the user\'s language, with the '
            'important links. Your reply is what the user receives. '
        : 'You are the "${n.name}" agent in the Mark automation "${a.title}", running in the background. ';
    return '$head'
        '${know.isEmpty ? '' : 'Your knowledge (answer from it first; during setup you saved what these links contain under ${a.projectDir ?? '~'}/knowledge/, re-read those files, and fetch a link again only when a file is missing):\n$know\n'}'
        'The user is not watching: do not ask questions or wait; make sensible choices and finish. '
        'Use the secrets, accounts and tools set up in this chat earlier. '
        '${n.toolsOff.isEmpty ? '' : 'Tools you may not use: ${AgentToolGroup.all.where((g) => n.toolsOff.contains(g.key)).map((g) => g.label).join(', ')}. '}'
        '${n.isManager ? '' : after.isEmpty ? 'You are the last agent. ' : 'Your final reply is handed to: ${after.join(', ')}. '}'
        '${n.deliver.contains('webhook') ? 'Your final reply is sent back as the answer to the message that started this run, so write only that answer. ' : ''}'
        'End with the concrete results (file paths, links, data, what you did) in a short final message.';
  }

  /// Null when the engine is up, else why it did not start.
  static Future<String?> _boot(void Function(String text)? onProgress) async {
    if (debugEngine != null) return null;
    final server = EngineSupervisor.instance;
    if (await server.checkHealth()) return null;
    onProgress?.call('Starting Linux and the engine…');
    await server.start();
    if (!server.isRunning) return server.lastError ?? 'The engine did not start.';
    ScheduleRunner.markStartedServer();
    return null;
  }

  static const nothingNew = 'NOTHING_NEW';

  static String watchPrompt(Automation a, DateTime? since) {
    final t = a.trigger;
    return 'Check ${t.source ?? 'the connected app'} (use its MCP tools or the account set up for it) for: '
        '${t.watch.trim().isEmpty ? 'anything new' : t.watch.trim()}.\n'
        '${since == null ? 'Look at the last ${t.everyHours} hours.' : 'Only count things since ${since.toIso8601String()}.'}\n'
        'If there is nothing new, reply with exactly $nothingNew and nothing else. Otherwise reply with the new '
        'items (titles, senders, links, ids, the important text) so the next agents can act on them.';
  }

  /// The trigger check of an app trigger: what is new in its source, or
  /// null when nothing is (then the automation does not run).
  static Future<String?> watch(Automation a, {DateTime? since}) async {
    if (await _boot(null) != null) return null;
    final now = DateTime.now();
    final task = ScheduledTask(
      id: '$kAutoAlarmPrefix${a.id}:watch',
      title: '${a.title} · check',
      prompt: watchPrompt(a, since),
      projectDir: a.projectDir,
      kind: ScheduleKind.once,
      at: now,
      created: now,
    );
    final system = 'You are the trigger check of the Mark automation "${a.title}", running in the background. '
        'Do not ask questions. Be quick: only look, never change anything.';
    try {
      final engine = debugEngine?.call(system) ?? OpenCodeScheduleEngine(persist: false, system: system);
      final r = await engine.run(task, ScheduleRun(status: 'running', startedAt: now, prompt: task.prompt));
      final reply = (r.reply ?? '').trim();
      if (r.status != 'done' || reply.isEmpty || reply.contains(nothingNew)) return null;
      return reply;
    } catch (_) {
      return null;
    }
  }

  static Future<NodeRun> _runNode(Automation a, AutoNode n, Map<String, NodeRun> results, [String? input]) async {
    final started = DateTime.now();
    final task = ScheduledTask(
      id: '$kAutoAlarmPrefix${a.id}:${n.id}',
      title: '${a.title} · ${n.name}',
      prompt: promptFor(a, n, results, input),
      projectDir: a.projectDir,
      kind: ScheduleKind.once,
      at: started,
      created: started,
      sessionId: AutomationStore.instance.sessionOf(a.id, n) ?? n.sessionId,
      model: n.model,
      variant: n.variant,
    );
    final running = ScheduleRun(status: 'running', startedAt: started, prompt: task.prompt, sessionId: task.sessionId);
    final system = systemFor(a, n);
    try {
      final engine = debugEngine?.call(system) ??
          OpenCodeScheduleEngine(persist: false, system: system, tools: AgentToolGroup.disabledMap(n.toolsOff));
      final r = await engine.run(task, running);
      return NodeRun(
        status: r.status,
        startedAt: started,
        finishedAt: r.finishedAt ?? DateTime.now(),
        sessionId: r.sessionId,
        summary: r.summary,
        reply: r.reply,
      );
    } catch (e) {
      return NodeRun(status: 'error', startedAt: started, finishedAt: DateTime.now(), summary: '$e', sessionId: task.sessionId);
    }
  }

  /// One-line notification text for a finished run.
  static String digest(Automation a, AutoRun run) {
    final done = run.nodes.values.where((n) => n.status == 'done').length;
    final last = a.finalNodes.map((n) => run.nodes[n.id]).lastOrNull;
    final text = (last?.summary ?? '').trim();
    return text.isEmpty ? '$done of ${a.nodes.length} agents finished.' : text;
  }
}

/// Run once from the app: runs in the UI isolate so every agent's chat
/// streams live, then re-arms the alarm.
class AutomationLiveRun {
  AutomationLiveRun._();

  static final Set<String> _running = {};

  static bool isRunning(String id) => _running.contains(id);

  /// Runs just one agent of [id], started by the trigger (its Run once).
  static Future<AutoRun?> runAgent(String id, String nodeId) async {
    final store = AutomationStore.instance;
    await store.reload();
    final a = store.byId(id);
    final n = a?.node(nodeId);
    if (a == null || n == null || !_running.add(id)) return null;
    try {
      return await AutomationEngine.run(
        a.copyWith(nodes: [n], edges: [AutoEdge(kTriggerId, n.id)]),
        source: 'agent',
      );
    } finally {
      _running.remove(id);
    }
  }

  /// Runs [id] in the app. [input] is what started it (a webhook message,
  /// another automation's answer); then its result is delivered and the
  /// automations that follow it run.
  static Future<AutoRun?> run(String id, {String source = 'manual', String? input, int depth = 0}) async {
    final store = AutomationStore.instance;
    await store.reload();
    final a = store.byId(id);
    if (a == null || !_running.add(id)) return null;
    List<String> next = const [];
    AutoRun? r;
    try {
      if (input == null && a.trigger.kind == AutoTriggerKind.app) {
        input = await AutomationEngine.watch(a) ?? 'Nothing new in ${a.trigger.source ?? 'the app'} right now (manual run).';
      }
      r = await AutomationEngine.run(a, source: source, input: input);
      next = await AutomationDelivery.deliver(a, r);
      await store.reload();
      final cur = store.byId(id);
      if (cur != null) await store.register(cur);
    } finally {
      _running.remove(id);
    }
    // A chain never loops forever.
    if (depth < 5) {
      final answer = AutomationDelivery.finalAnswer(a, r);
      for (final f in next) {
        await run(f, source: 'after', input: answer, depth: depth + 1);
      }
    }
    return r;
  }
}
