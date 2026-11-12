import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/back_icon.dart';
import '../../core/widgets/mui_background.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/opencode/opencode_client.dart';
import '../../services/opencode/opencode_settings.dart';
import '../agent/chat_view.dart';
import '../agent/state/agent_controller.dart';
import '../agent/widgets/model_sheet.dart' show pickModel;
import '../agent/widgets/thinking_sheet.dart' show showThinkingSheet;
import 'automation_editors.dart';
import 'automation_engine.dart';
import 'automation_home.dart' show AutoNameChip;
import 'automation_store.dart';
import 'automations_screen.dart' show showAutomationNameSheet;

/// One agent of an automation as a full chat. Every run of the agent lands
/// here too. Right after Confirm the agent is asked to set itself up, so it
/// asks the user here for keys, accounts and tools before the first run.
class AutomationAgentChatScreen extends StatefulWidget {
  final String automationId;
  final String nodeId;

  /// Send the job as the setup message on open: only right after the user
  /// gave or changed the job somewhere else (the canvas editor).
  final bool sendSetup;
  const AutomationAgentChatScreen(
      {super.key, required this.automationId, required this.nodeId, this.sendSetup = false});

  @override
  State<AutomationAgentChatScreen> createState() => _AutomationAgentChatScreenState();
}

class _AutomationAgentChatScreenState extends State<AutomationAgentChatScreen> {
  final _store = AutomationStore.instance;
  final _agent = AgentController.instance;
  final _compact = ValueNotifier<bool>(false);
  bool _ensuring = false;
  static const _barH = 56.0;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _agent.server.addListener(_onServer);
    (_store.loaded ? Future<void>.value() : _store.reload()).then((_) => _ensureSession(send: widget.sendSetup));
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _agent.server.removeListener(_onServer);
    _compact.dispose();
    super.dispose();
  }

  void _onServer() => _ensureSession();

  void _changed() {
    if (mounted) setState(() {});
  }

  Automation? get _a => _store.byId(widget.automationId);
  AutoNode? get _n => _a?.node(widget.nodeId);

  Future<void> _saveNode(AutoNode n) async {
    final a = _a;
    if (a != null) await _store.upsert(a.withNode(n));
  }

  static String setupMessage(Automation a, AutoNode n) {
    final parents = a.inputsOf(n.id).map((p) => a.node(p)?.name).whereType<String>();
    return 'This is your job in my automation "${a.title}" (${a.trigger.label}):\n\n'
        '${n.instruction.trim()}\n\n'
        '${parents.isEmpty ? '' : 'Each run you also get the results of: ${parents.join(', ')}.\n\n'}'
        '${n.isManager ? 'You are the manager: you check every agent\'s result and deliver ONE final answer to me.\n\n' : ''}'
        '${n.knowledge.trim().isEmpty ? '' : 'Your knowledge:\n${n.knowledge.trim()}\nFetch every link (and the important pages they link to on the same site) now and save the text as files under ${a.projectDir ?? '~'}/knowledge/, so every run can answer from it.\n\n'}'
        'Set yourself up to do this job as well as possible, before the first run. Reply now with what you need from '
        'me (API keys, accounts or logins, GitHub, choices only I can make) and ask for each one with the right card '
        '(request_secret, connect_provider, a login before the browser), one at a time. Build the tools you need '
        'yourself: install CLIs, write and test scripts, add skills or MCP servers. Ask me short questions when '
        'something about the job is unclear. When everything works, do a small test and tell me in one line that '
        'you are ready.';
  }

  String _system(Automation a, AutoNode n) =>
      'This chat is the "${n.name}" agent of the Mark automation "${a.title}" (${a.trigger.label}). '
      'Each run of the automation sends this agent its job here; between runs the user talks to you here to set '
      'you up. Keep what you set up (secret names, accounts, installed tools, file locations) consistent so '
      'background runs can use it. The agent\'s job:\n${n.instruction.trim()}';

  /// The agent's chat: create it on first open. The setup message goes only
  /// when the user just gave or changed the job ([send]); simply opening the
  /// chat never sends the job again.
  Future<void> _ensureSession({bool send = false}) async {
    final a = _a, n = _n;
    if (a == null || n == null || _ensuring || !_agent.server.isRunning) return;
    // A new agent has no job yet: its first message gives it one.
    if (n.instruction.trim().isEmpty) return;
    final known = _store.sessionOf(a.id, n);
    if (known != null && !(send && n.setupPending)) {
      if (n.sessionId != known) await _saveNode(n.copyWith(sessionId: known));
      return;
    }
    _ensuring = true;
    final client = OpenCodeClient(baseUrl: _agent.client.baseUrl)..directory = a.projectDir;
    try {
      String? sid;
      if (known != null) {
        try {
          sid = (await client.getSession(known)).id;
        } catch (_) {}
      }
      if (sid == null) {
        final s = await client.createSession(title: '${a.title} · ${n.name}');
        _agent.store.upsertSession(s);
        _agent.store.setMessages(s.id, []);
        sid = s.id;
      }
      await _saveNode(n.copyWith(sessionId: sid));
      if (send && n.setupPending) {
        final ref = n.model ?? _agent.selectedModelRef;
        final i = ref?.indexOf('/') ?? -1;
        final settings = OpenCodeSettings.instance;
        await client.promptAsync(
          sid,
          text: setupMessage(a, n),
          providerId: i > 0 ? ref!.substring(0, i) : null,
          modelId: i > 0 ? ref!.substring(i + 1) : null,
          variant: n.model == null ? _agent.selectedVariant : n.variant,
          agent: settings.agent,
          system: _system(a, n),
          tools: AgentToolGroup.disabledMap(n.toolsOff),
        );
        // Only a sent setup message counts; a failed one is retried on the
        // next open.
        final cur = _n;
        if (cur != null) await _saveNode(cur.copyWith(sessionId: sid, setupPending: false));
      }
    } catch (_) {
      // The chat creates its own session on first send.
    } finally {
      client.close();
      _ensuring = false;
      if (mounted) setState(() {});
    }
  }

  /// The first message of an agent with no job: it becomes the job (and
  /// the agent's name and icon), then the agent sets itself up.
  Future<void> _giveJob(String text) async {
    final n = _n;
    if (n == null || text.trim().isEmpty) return;
    await _saveNode(n.copyWith(
      instruction: text.trim(),
      name: AgentLook.autoNamed(n) ? AgentLook.nameFor(text) : n.name,
      look: AgentLook.guess(text),
      setupPending: true,
    ));
    await _ensureSession(send: true);
  }

  bool _runningOne = false;

  Future<void> _runOne(Automation a, AutoNode n) async {
    if (_runningOne || n.instruction.trim().isEmpty) return;
    setState(() => _runningOne = true);
    final r = await AutomationLiveRun.runAgent(a.id, n.id);
    if (!mounted) return;
    setState(() => _runningOne = false);
    final st = r?.nodes[n.id]?.status;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(st == 'done' ? '${n.name} finished.' : (r == null ? 'Already running.' : '${n.name} did not finish.')),
          duration: const Duration(seconds: 2)));
  }

  ModelChoice _choice(AutoNode n) =>
      n.model == null ? ModelChoice(_agent.selectedModelRef, _agent.selectedVariant) : ModelChoice(n.model, n.variant);

  Future<void> _edit(Automation a, AutoNode n) async {
    final edited = await Navigator.push<AutoNode>(
        context,
        MaterialPageRoute(
            builder: (_) => AgentEditorScreen(node: n, automation: a, onRunOnce: () => _runOne(a, n))));
    if (edited != null) await _saveNode(edited);
    if (edited?.setupPending == true) await _ensureSession(send: true);
  }

  /// Tapping the name chip names the agent; the name sticks (the job no
  /// longer renames it).
  Future<void> _rename(AutoNode n) async {
    final name = await showAutomationNameSheet(context,
        initial: n.name, title: 'Agent name', hint: 'Name, e.g. Tech news finder');
    final cur = _n;
    if (name != null && cur != null) await _saveNode(cur.copyWith(name: name));
  }

  @override
  Widget build(BuildContext context) {
    final a = _a, n = _n;
    if (a == null || n == null) {
      return MuiPage(
        title: 'Agent',
        empty: Center(
          child: Text(_store.loaded ? 'This agent was deleted.' : '',
              style: TextStyle(fontSize: 16, color: AppColors.textTertiary)),
        ),
      );
    }
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MuiBackground(
        child: Stack(children: [
          Positioned.fill(
            child: ChatView(
              key: ValueKey('auto-chat-${a.id}-${n.id}-${_store.sessionOf(a.id, n)}'),
              sessionId: _store.sessionOf(a.id, n),
              directory: a.projectDir,
              onSessionChanged: (sid) {
                final cur = _n;
                if (cur != null && cur.sessionId != sid) _saveNode(cur.copyWith(sessionId: sid));
              },
              showHeader: false,
              topInset: _barH,
              onSubmit: n.instruction.trim().isEmpty ? (text, _) => _giveJob(text) : null,
              onScroll: (o) {
                final c = o > 56;
                if (c != _compact.value) _compact.value = c;
              },
              modelChoice: _choice(n),
              onPickModel: () async {
                final m = await pickModel(context, selectedRef: n.model ?? _agent.selectedModelRef);
                if (m != null) await _saveNode(n.copyWith(model: m.ref, clearVariant: true));
              },
              onPickThinking: () async {
                final c = _choice(n);
                await showThinkingSheet(
                  context,
                  model: _agent.providers.findRef(c.ref) ?? _agent.selectedModel,
                  current: c.variant,
                  onPick: (v) {
                    final base = c.ref == null ? n : n.copyWith(model: c.ref);
                    _saveNode(v == null ? base.copyWith(clearVariant: true) : base.copyWith(variant: v));
                  },
                );
              },
              extraSystem: _system(a, n),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            top: top + 6,
            child: SizedBox(
              height: 42,
              child: Row(children: [
                GlassCircleButton(
                  tooltip: 'Back',
                  onTap: () => Navigator.maybePop(context),
                  child: MarkBackIcon(size: 23, color: AppColors.textPrimary),
                ),
                const SizedBox(width: 10),
                Expanded(child: AutoNameChip(title: n.name, onTap: () => _rename(n))),
                const SizedBox(width: 10),
                GlassCircleButton(
                  tooltip: 'Agent settings',
                  onTap: () => _edit(a, n),
                  child: Icon(Icons.tune_rounded, size: 21, color: AppColors.textPrimary),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Text-only pill on the job card (Run once, Edit).
