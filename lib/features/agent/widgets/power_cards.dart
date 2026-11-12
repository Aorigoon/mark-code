import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand_logos.dart';
import '../../../core/widgets/input_card.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../../services/chat_bridge.dart';
import '../../../services/opencode/models/models.dart';
import '../../schedule/background_permissions.dart';
import '../../schedule/schedule_store.dart';
import '../../automations/automation_home.dart';
import '../../automations/automation_engine.dart';
import '../../automations/automation_store.dart';
import '../../settings/providers/copilot_login.dart';
import '../../settings/providers/disabled_providers.dart';
import '../state/agent_controller.dart';

/// In-chat cards for the agent's global "powers" (assets/opencode/*.ts):
/// [ProviderConnectCard] for `connect_provider` and [ScheduleTaskCard] for
/// `schedule_task`. The user's tap is written through [ChatBridge] so the
/// waiting tool gets the result.

const _keyLinks = {
  'openai': 'https://platform.openai.com/api-keys',
  'anthropic': 'https://console.anthropic.com/settings/keys',
  'google': 'https://aistudio.google.com/apikey',
  'openrouter': 'https://openrouter.ai/keys',
  'deepseek': 'https://platform.deepseek.com/api_keys',
  'mistral': 'https://console.mistral.ai/api-keys',
  'groq': 'https://console.groq.com/keys',
  'xai': 'https://console.x.ai',
  'opencode': 'https://opencode.ai/zen',
  'perplexity': 'https://www.perplexity.ai/settings/api',
  'togetherai': 'https://api.together.ai/settings/api-keys',
  'fireworks-ai': 'https://fireworks.ai/account/api-keys',
  'cerebras': 'https://cloud.cerebras.ai',
};

/// Same surface as every input card (see [InputCard]).
class _Frame extends StatelessWidget {
  final Widget child;
  final bool secured;
  const _Frame({required this.child, this.secured = false});

  @override
  Widget build(BuildContext context) => InputCardSurface(secured: secured, child: child);
}

class _Pill extends StatelessWidget {
  final String label;
  final bool filled;
  final VoidCallback? onTap;
  const _Pill({required this.label, this.onTap, this.filled = false});

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: Material(
          color: filled ? AppColors.textPrimary : AppColors.ink.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(26),
          child: InkWell(
            borderRadius: BorderRadius.circular(26),
            onTap: onTap,
            child: SizedBox(
              height: 52,
              child: Center(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: filled ? AppColors.background : AppColors.textPrimary)),
              ),
            ),
          ),
        ),
      );
}

Widget _statusLine(IconData icon, String text) => Row(children: [
      Icon(icon, size: 17, color: AppColors.textSecondary),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary))),
    ]);

// ------------------------------------------------------------ provider card

/// `connect_provider`: logo, name, API key field and Connect, saved with the
/// same calls as Settings > Providers (`PUT /auth/<id>`, then refresh models).
class ProviderConnectCard extends StatefulWidget {
  final OcToolPart part;
  const ProviderConnectCard({super.key, required this.part});

  @override
  State<ProviderConnectCard> createState() => _ProviderConnectCardState();
}

class _ProviderConnectCardState extends State<ProviderConnectCard> {
  final _agent = AgentController.instance;
  final _key = TextEditingController();
  bool _saving = false;
  bool _replace = false;
  String? _error;
  String? _name;
  bool _unknown = false;
  String? _answer;

  String get _id => asString(widget.part.input['provider']).trim().toLowerCase();
  String get _reason => asString(widget.part.input['reason']).trim();

  @override
  void initState() {
    super.initState();
    _lookup();
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final a = await ChatBridge.answerOf('connect_provider', ChatBridge.providerKey(_id), since: widget.part.start);
    if (mounted && a != null) setState(() => _answer = a['status']?.toString());
    final known = _agent.providers.providers.where((p) => p.id == _id).firstOrNull;
    if (known != null) {
      if (mounted) setState(() => _name = known.name);
      return;
    }
    try {
      final all = await _agent.client.allProviders();
      final p = all.providers.where((p) => p.id == _id).firstOrNull;
      if (mounted) {
        setState(() {
          _name = p?.name;
          _unknown = p == null && all.providers.isNotEmpty;
        });
      }
    } catch (_) {}
  }

  bool get _connected => _agent.providers.providers.any((p) => p.id == _id);

  bool get _isCopilot => isCopilotProvider(_id);

  /// GitHub Copilot: device sign-in sheet instead of a key.
  Future<void> _connectCopilot() async {
    setState(() => _error = null);
    final ok = await showCopilotLoginSheet(context);
    if (!ok) return;
    await ChatBridge.respond('connect_provider', ChatBridge.providerKey(_id), 'connected');
    if (mounted) {
      setState(() {
        _replace = false;
        _answer = 'connected';
      });
    }
  }

  Future<void> _connect() async {
    if (_isCopilot) return _connectCopilot();
    final k = _key.text.trim();
    if (k.isEmpty) {
      setState(() => _error = 'Paste your API key first.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _agent.client.setApiKey(_id, k);
      await _agent.refreshCatalog();
      if (DisabledProviders.ids.value.contains(_id)) await DisabledProviders.set(_id, true);
      await ChatBridge.respond('connect_provider', ChatBridge.providerKey(_id), 'connected');
      _key.clear();
      HapticFeedback.selectionClick();
      if (mounted) {
        setState(() {
          _saving = false;
          _replace = false;
          _answer = 'connected';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save the key: $e';
        });
      }
    }
  }

  Future<void> _cancel() async {
    await ChatBridge.respond('connect_provider', ChatBridge.providerKey(_id), 'cancelled');
    if (mounted) setState(() => _answer = 'cancelled');
  }

  @override
  Widget build(BuildContext context) {
    if (_id.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: _agent,
      builder: (context, _) {
        final name = _name ?? _id;
        final connected = _connected;
        final link = _keyLinks[_id];
        final showInput = !_unknown && (!connected || _replace) && (_answer != 'cancelled' || _replace);
        return _Frame(
          secured: showInput && !_isCopilot,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(14)),
                child: LetterLogo(name, size: 26, asset: brandLogo(_id)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(
                    _unknown
                        ? 'Unknown provider'
                        : connected
                            ? 'Connected'
                            : (_reason.isNotEmpty ? _reason : 'Connect to use its models in Mark'),
                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                ]),
              ),
              if (connected) Icon(Icons.check_circle_rounded, size: 22, color: AppColors.textPrimary),
            ]),
            if (showInput && _isCopilot) ...[
              const SizedBox(height: 12),
              Text('Sign in with your GitHub account. You will get a short code to enter on GitHub.',
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textSecondary)),
              const SizedBox(height: 12),
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.danger)),
                const SizedBox(height: 8),
              ],
              Row(children: [
                Expanded(
                  child: _Pill(
                    label: 'Cancel',
                    onTap: _replace ? () => setState(() => _replace = false) : _cancel,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: _Pill(label: 'Sign in with GitHub', filled: true, onTap: _connectCopilot)),
              ]),
            ] else if (showInput) ...[
              const SizedBox(height: 14),
              PillField(
                controller: _key,
                hint: 'API key',
                secret: true,
                onSubmitted: (_) => _connect(),
              ),
              if (link != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Get API key'),
                  ),
                )
              else
                const SizedBox(height: 10),
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.danger)),
                const SizedBox(height: 8),
              ],
              Row(children: [
                Expanded(
                  child: _Pill(
                    label: 'Cancel',
                    onTap: _saving ? null : (_replace ? () => setState(() => _replace = false) : _cancel),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                    child: _Pill(label: _saving ? 'Connecting…' : 'Connect', filled: true, onTap: _saving ? null : _connect)),
              ]),
            ] else ...[
              const SizedBox(height: 12),
              if (connected)
                _Pill(
                    label: _isCopilot ? 'Sign in again' : 'Replace key',
                    onTap: _isCopilot ? _connectCopilot : () => setState(() => _replace = true))
              else if (_unknown)
                _statusLine(Icons.info_outline_rounded, 'Mark has no provider called "$_id".')
              else
                Row(children: [
                  Expanded(child: _statusLine(Icons.close_rounded, 'Not connected')),
                  TextButton(onPressed: () => setState(() => _answer = null), child: const Text('Connect anyway')),
                ]),
            ],
          ]),
        );
      },
    );
  }
}

// ------------------------------------------------------------ schedule card

/// What `schedule_task` asked for, read from the tool input.
class ScheduleRequest {
  final String name;
  final String prompt;
  final ScheduleKind kind;
  final DateTime? at;
  final Set<int> weekdays;
  final String? projectDir;
  final String? error;

  const ScheduleRequest({
    required this.name,
    required this.prompt,
    required this.kind,
    required this.at,
    required this.weekdays,
    this.projectDir,
    this.error,
  });

  static const _days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  /// [base] is when the tool was called (for `in_minutes`), [now] the clock.
  factory ScheduleRequest.parse(Json input, {required DateTime base, required DateTime now, String? sessionDir}) {
    final name = asString(input['name']).trim();
    final prompt = asString(input['prompt']).trim();
    final kind = switch (asString(input['repeat']).trim().toLowerCase()) {
      'daily' => ScheduleKind.daily,
      'weekly' => ScheduleKind.weekly,
      _ => ScheduleKind.once,
    };
    int dayOf(Object? d) {
      if (d is num) return d >= 1 && d <= 7 ? d.toInt() : 0;
      final s = d.toString().trim().toLowerCase();
      return s.length < 3 ? 0 : _days.indexOf(s.substring(0, 3)) + 1;
    }

    final days = <int>{
      for (final d in (input['days'] is List ? input['days'] as List : const [])) dayOf(d),
    }..remove(0);
    final pd = asString(input['project_dir']).trim();
    final projectDir = pd.isNotEmpty
        ? pd
        : (sessionDir != null && sessionDir.startsWith('/root/projects/') ? sessionDir : null);
    DateTime? at;
    String? error;
    final mins = input['in_minutes'];
    final raw = asString(input['at']).trim();
    if (mins is num && mins > 0) {
      at = base.add(Duration(seconds: (mins * 60).round()));
    } else {
      final m = RegExp(r'^(?:(\d{4})-(\d{2})-(\d{2})[ T])?(\d{1,2}):(\d{2})').firstMatch(raw);
      if (m == null) {
        error = 'No valid time was given.';
      } else {
        final h = int.parse(m.group(4)!), mi = int.parse(m.group(5)!);
        if (h > 23 || mi > 59) {
          error = 'No valid time was given.';
        } else if (m.group(1) != null) {
          at = DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!), h, mi);
        } else {
          at = DateTime(now.year, now.month, now.day, h, mi);
          if (kind == ScheduleKind.once && !at.isAfter(now)) at = DateTime(now.year, now.month, now.day + 1, h, mi);
        }
      }
    }
    if (error == null && prompt.isEmpty) error = 'The task has no instructions.';
    if (error == null && kind == ScheduleKind.weekly && days.isEmpty) error = 'Weekly tasks need at least one day.';
    return ScheduleRequest(
      name: name.isEmpty ? (prompt.length > 40 ? '${prompt.substring(0, 40)}…' : prompt) : name,
      prompt: prompt,
      kind: kind,
      at: at,
      weekdays: kind == ScheduleKind.weekly ? days : const {},
      projectDir: projectDir,
      error: error,
    );
  }

  ScheduledTask toTask() => ScheduledTask(
        id: ScheduleStore.newId(),
        title: name,
        prompt: prompt,
        projectDir: projectDir,
        kind: kind,
        at: at!,
        weekdays: weekdays,
        created: DateTime.now(),
      );
}

/// `schedule_task`: a small confirmation card. Create adds the task to
/// Settings > Schedule (ScheduleStore + native alarm).
class ScheduleTaskCard extends StatefulWidget {
  final OcToolPart part;
  const ScheduleTaskCard({super.key, required this.part});

  @override
  State<ScheduleTaskCard> createState() => _ScheduleTaskCardState();
}

class _ScheduleTaskCardState extends State<ScheduleTaskCard> {
  String? _status;
  String? _label;
  bool _busy = false;
  String? _error;

  String get _key => ChatBridge.slug(asString(widget.part.input['name']).isEmpty
      ? asString(widget.part.input['prompt'])
      : asString(widget.part.input['name']));

  @override
  void initState() {
    super.initState();
    ChatBridge.answerOf('schedule_task', _key, since: widget.part.start).then((a) {
      if (mounted && a != null) {
        setState(() {
          _status = a['status']?.toString();
          _label = a['schedule']?.toString();
        });
      }
    });
  }

  ScheduleRequest _request() {
    final dir = AgentController.instance.store.session(widget.part.sessionId)?.directory;
    return ScheduleRequest.parse(widget.part.input,
        base: widget.part.start ?? DateTime.now(), now: DateTime.now(), sessionDir: dir);
  }

  Future<void> _create(ScheduleRequest r) async {
    if (r.kind == ScheduleKind.once && !r.at!.isAfter(DateTime.now())) {
      setState(() => _error = 'That time has passed.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final task = r.toTask();
      final store = ScheduleStore.instance;
      await store.upsert(task);
      final next = task.nextFire(DateTime.now());
      await ChatBridge.respond('schedule_task', _key, 'created', extra: {
        'id': task.id,
        'schedule': task.scheduleLabel,
        if (next != null) 'next_run': next.toIso8601String(),
      });
      unawaited(ChatBridge.writeScheduleMirror());
      HapticFeedback.selectionClick();
      if (mounted) {
        setState(() {
          _busy = false;
          _status = 'created';
          _label = task.scheduleLabel;
        });
        await showBackgroundPermissionsSheet(context, onlyOnce: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not schedule it: $e';
        });
      }
    }
  }

  Future<void> _cancel() async {
    await ChatBridge.respond('schedule_task', _key, 'cancelled');
    if (mounted) setState(() => _status = 'cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final r = _request();
    final when = r.at == null
        ? null
        : ScheduledTask(
                id: '', title: r.name, prompt: r.prompt, kind: r.kind, at: r.at!, weekdays: r.weekdays, created: DateTime.now())
            .scheduleLabel;
    final expired = !widget.part.isActive && _status == null;
    return _Frame(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.schedule_rounded, size: 20, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.name,
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
              const SizedBox(height: 3),
              Text(_label ?? when ?? 'No time',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ]),
          ),
        ]),
        if (r.prompt.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(r.prompt,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textSecondary)),
        ],
        if (r.projectDir != null) ...[
          const SizedBox(height: 6),
          Text('Runs in ${r.projectDir!.split('/').where((s) => s.isNotEmpty).last}',
              style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
        ],
        const SizedBox(height: 12),
        if (_status == 'created')
          _statusLine(Icons.check_circle_outline_rounded, 'Scheduled. It is in Settings > Schedule.')
        else if (_status == 'cancelled')
          _statusLine(Icons.close_rounded, 'Not scheduled')
        else if (r.error != null)
          _statusLine(Icons.info_outline_rounded, r.error!)
        else if (expired)
          _statusLine(Icons.info_outline_rounded, 'This request expired.')
        else ...[
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.danger)),
            const SizedBox(height: 8),
          ],
          Row(children: [
            Expanded(child: _Pill(label: 'Cancel', onTap: _busy ? null : _cancel)),
            const SizedBox(width: 8),
            Expanded(
                child: _Pill(label: _busy ? 'Scheduling…' : 'Create', filled: true, onTap: _busy ? null : () => _create(r))),
          ]),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------ automation card

/// What `create_automation` asked for, as an [Automation] (not saved yet).
Automation automationFromInput(Json input, {DateTime? now, String? sessionDir}) {
  final t = now ?? DateTime.now();
  final name = asString(input['name']).trim();
  final kind = AutoTriggerKind.values.firstWhere(
    (k) => k.name == asString(input['trigger']).trim().toLowerCase(),
    orElse: () => AutoTriggerKind.manual,
  );
  var at = DateTime(t.year, t.month, t.day, 9);
  final m = RegExp(r'^(?:(\d{4})-(\d{2})-(\d{2})[ T])?(\d{1,2}):(\d{2})').firstMatch(asString(input['at']).trim());
  if (m != null) {
    final h = int.parse(m.group(4)!).clamp(0, 23), mi = int.parse(m.group(5)!).clamp(0, 59);
    at = m.group(1) != null
        ? DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!), h, mi)
        : DateTime(t.year, t.month, t.day, h, mi);
    if (kind == AutoTriggerKind.once && m.group(1) == null && !at.isAfter(t)) at = at.add(const Duration(days: 1));
  }
  const dayKeys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
  final days = <int>{
    for (final d in (input['days'] is List ? input['days'] as List : const []))
      if (d.toString().length >= 3) dayKeys.indexOf(d.toString().toLowerCase().substring(0, 3)) + 1,
  }..remove(0);
  final every = (input['every_hours'] is num ? (input['every_hours'] as num).toInt() : 6).clamp(1, 168);
  final raw = input['agents'] is List ? input['agents'] as List : const [];
  final nodes = <AutoNode>[];
  final byName = <String, String>{};
  for (var i = 0; i < raw.length; i++) {
    final a = raw[i] is Map ? (raw[i] as Map).cast<String, Object?>() : <String, Object?>{};
    final id = '${Automation.newNodeId()}$i';
    final n = asString(a['name']).trim().isEmpty ? 'Agent ${i + 1}' : asString(a['name']).trim();
    byName[n.toLowerCase()] = id;
    nodes.add(AutoNode(
      id: id,
      name: n,
      instruction: asString(a['instruction']).trim(),
      look: asString(a['look']).trim().isEmpty ? 'bot' : asString(a['look']).trim(),
      x: 0,
      y: 0,
      setupPending: true,
      role: asString(a['role']).trim().toLowerCase() == 'manager' ? 'manager' : 'agent',
      knowledge: asString(a['knowledge']).trim(),
      deliver: {
        for (final d in (a['deliver'] is List ? a['deliver'] as List : const []))
          if (const {'notify', 'webhook'}.contains(d.toString().trim().toLowerCase())) d.toString().trim().toLowerCase(),
      },
    ));
  }
  final edges = <AutoEdge>[];
  for (var i = 0; i < raw.length; i++) {
    final a = raw[i] is Map ? (raw[i] as Map).cast<String, Object?>() : <String, Object?>{};
    final after = [
      for (final x in (a['after'] is List ? a['after'] as List : const [])) byName[x.toString().trim().toLowerCase()],
    ].whereType<String>().where((p) => p != nodes[i].id).toList();
    if (after.isEmpty) {
      // A manager with no links collects everyone; it never starts on the trigger.
      if (!nodes[i].isManager) edges.add(AutoEdge(kTriggerId, nodes[i].id));
    } else {
      for (final p in after) {
        edges.add(AutoEdge(p, nodes[i].id));
      }
    }
  }
  // Lay out in columns by depth.
  final depth = <String, int>{for (final n in nodes) n.id: 0};
  for (var pass = 0; pass < nodes.length; pass++) {
    for (final e in edges) {
      if (e.from != kTriggerId && depth[e.to]! < depth[e.from]! + 1) depth[e.to] = depth[e.from]! + 1;
    }
  }
  final maxDepth = depth.values.fold(0, (m, d) => d > m ? d : m);
  for (final n in nodes) {
    if (n.isManager && !edges.any((e) => e.to == n.id)) depth[n.id] = maxDepth + 1;
  }
  final rows = <int, int>{};
  final placed = [
    for (final n in nodes)
      n.copyWith(
        x: 240 + depth[n.id]! * 196.0,
        y: 140 + (rows[depth[n.id]!] = (rows[depth[n.id]!] ?? -1) + 1) * 152.0,
      ),
  ];
  final dir = sessionDir != null && sessionDir.startsWith('/root/projects/') ? sessionDir : null;
  return Automation(
    id: Automation.newId(),
    title: name.isEmpty ? 'Automation' : name,
    trigger: AutoTrigger(
      kind: kind,
      at: at,
      weekdays: days,
      everyHours: every,
      source: switch (kind) {
        AutoTriggerKind.webhook => AutoTrigger.newTopic(),
        AutoTriggerKind.after => () {
            final want = asString(input['source']).trim().toLowerCase();
            for (final o in AutomationStore.instance.items) {
              if (o.id == asString(input['source']).trim() || o.title.toLowerCase() == want) return o.id;
            }
            return null;
          }(),
        _ => asString(input['source']).trim().isEmpty ? null : asString(input['source']).trim(),
      },
      watch: asString(input['watch']).trim(),
    ),
    nodes: placed,
    edges: edges,
    projectDir: dir,
    created: t,
    triggerX: 40,
    triggerY: 160,
  );
}

/// [draft] saved into the existing [into]: same id, name, chats and
/// folder; agents with the same name keep their chat.
Automation mergeAutomation(Automation into, Automation draft) {
  final byName = {for (final n in into.nodes) n.name.toLowerCase(): n};
  final nodes = [
    for (final n in draft.nodes)
      if (byName[n.name.toLowerCase()]?.sessionId != null)
        n.copyWith(sessionId: byName[n.name.toLowerCase()]!.sessionId)
      else
        n,
  ];
  return Automation(
    id: into.id,
    title: into.title,
    enabled: into.enabled,
    trigger: draft.trigger,
    nodes: nodes,
    edges: draft.edges,
    projectDir: into.projectDir ?? draft.projectDir,
    created: into.created,
    triggerX: draft.triggerX,
    triggerY: draft.triggerY,
    chats: into.chats,
  );
}

/// `create_automation`: the agents as a short chain of badges with the
/// trigger. Create saves it, sets the alarm and opens nothing by itself;
/// Open goes to the canvas.
class AutomationCreateCard extends StatefulWidget {
  final OcToolPart part;
  const AutomationCreateCard({super.key, required this.part});

  @override
  State<AutomationCreateCard> createState() => _AutomationCreateCardState();
}

class _AutomationCreateCardState extends State<AutomationCreateCard> {
  String? _status;
  String? _id;
  bool _busy = false;
  String? _error;
  late Automation _draft = _build();

  String get _key {
    final name = asString(widget.part.input['name']).isEmpty ? 'automation' : asString(widget.part.input['name']);
    final id = asString(widget.part.input['automation_id']).trim();
    return ChatBridge.slug(id.isEmpty ? name : '$name-$id');
  }

  Automation _build() {
    final dir = AgentController.instance.store.session(widget.part.sessionId)?.directory;
    final draft = automationFromInput(widget.part.input, sessionDir: dir);
    final into = AutomationStore.instance.byId(asString(widget.part.input['automation_id']).trim());
    return into == null ? draft : mergeAutomation(into, draft);
  }

  @override
  void initState() {
    super.initState();
    ChatBridge.answerOf('create_automation', _key, since: widget.part.start).then((a) {
      if (mounted && a != null) {
        setState(() {
          _status = a['status']?.toString();
          _id = a['id']?.toString();
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant AutomationCreateCard old) {
    super.didUpdateWidget(old);
    if (_status == null && old.part.input.toString() != widget.part.input.toString()) _draft = _build();
  }

  Future<void> _create() async {
    final a = _draft;
    if (a.nodes.isEmpty) {
      setState(() => _error = 'No agents were given.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = AutomationStore.instance;
      await store.upsert(a);
      final next = a.trigger.nextFire(DateTime.now());
      final runNow = widget.part.input['run_now'] == true;
      await ChatBridge.respond('create_automation', _key, 'created', extra: {
        'id': a.id,
        'trigger': a.trigger.label,
        if (next != null) 'next_run': next.toIso8601String(),
        if (a.trigger.webhookUrl != null) 'webhook_url': a.trigger.webhookUrl,
        if (a.trigger.webhookReplyUrl != null) 'webhook_reply_url': a.trigger.webhookReplyUrl,
        'started': runNow,
      });
      HapticFeedback.selectionClick();
      if (runNow) unawaited(AutomationLiveRun.run(a.id, source: 'chat'));
      if (mounted) {
        setState(() {
          _busy = false;
          _status = 'created';
          _id = a.id;
        });
        if (a.trigger.kind != AutoTriggerKind.manual) await showBackgroundPermissionsSheet(context, onlyOnce: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not create it: $e';
        });
      }
    }
  }

  Future<void> _cancel() async {
    await ChatBridge.respond('create_automation', _key, 'cancelled');
    if (mounted) setState(() => _status = 'cancelled');
  }

  void _openCanvas() {
    final id = _id;
    if (id == null) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => AutomationHomeScreen(automationId: id)));
  }

  @override
  Widget build(BuildContext context) {
    final a = _draft;
    final expired = !widget.part.isActive && _status == null;
    final light = AppColors.light;
    final managers = a.nodes.where((n) => n.isManager).toList();
    final workers = a.nodes.where((n) => !n.isManager).toList();
    final accent = Color(a.nodes.isEmpty ? 0xFF7C6CF6 : a.nodes.first.colorValue);
    return _Frame(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [accent.withValues(alpha: 0.95), Color.lerp(accent, const Color(0xFFF0607A), 0.55)!],
              ),
            ),
            child: const Icon(Icons.account_tree_rounded, size: 22, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: AppColors.textPrimary)),
              const SizedBox(height: 2),
              Text(
                  '${a.nodes.length} agent${a.nodes.length == 1 ? '' : 's'}'
                  '${managers.isEmpty ? '' : ' · manager'} · ${a.trigger.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.ink.withValues(alpha: light ? 0.04 : 0.05),
            borderRadius: BorderRadius.circular(18),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              _AutoStep(icon: _triggerIcon(a.trigger.kind), tint: const Color(0xFFF9A8D4), label: 'Trigger', sub: a.trigger.label),
              for (final n in [...workers, ...managers]) ...[
                _AutoLink(color: Color(n.colorValue)),
                _AutoStep(
                  icon: n.isManager ? Icons.workspace_premium_rounded : AgentLook.of(n.look).icon,
                  tint: Color(n.colorValue),
                  label: n.name,
                  sub: n.isManager ? 'Manager' : (a.parentsOf(n.id).isEmpty ? 'On trigger' : 'After ${a.node(a.parentsOf(n.id).first)?.name ?? ''}'),
                ),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 12),
        if (_status == 'created')
          Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: light ? 0.12 : 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              const Icon(Icons.check_circle_rounded, size: 18, color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Created and ready',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
              ),
              SizedBox(width: 92, child: _Pill(label: 'Open', filled: true, onTap: _openCanvas)),
            ]),
          )
        else if (_status == 'cancelled')
          _statusLine(Icons.close_rounded, 'Not created')
        else if (expired)
          _statusLine(Icons.info_outline_rounded, 'This request expired.')
        else ...[
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.danger)),
            const SizedBox(height: 8),
          ],
          Row(children: [
            Expanded(child: _Pill(label: 'Cancel', onTap: _busy ? null : _cancel)),
            const SizedBox(width: 8),
            Expanded(child: _Pill(label: _busy ? 'Creating…' : 'Create', filled: true, onTap: _busy ? null : _create)),
          ]),
        ],
      ]),
    );
  }
}

IconData _triggerIcon(AutoTriggerKind k) => switch (k) {
      AutoTriggerKind.webhook => Icons.webhook_rounded,
      AutoTriggerKind.after => Icons.account_tree_outlined,
      AutoTriggerKind.app => Icons.extension_outlined,
      AutoTriggerKind.manual => Icons.play_arrow_rounded,
      _ => Icons.schedule_rounded,
    };

/// A short coloured line between two steps of the card's flow.
class _AutoLink extends StatelessWidget {
  final Color color;
  const _AutoLink({required this.color});
  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(1)),
      );
}

class _AutoStep extends StatelessWidget {
  final IconData icon;
  final Color tint;
  final String label;
  final String? sub;
  const _AutoStep({required this.icon, required this.tint, required this.label, this.sub});

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
      decoration: BoxDecoration(
        color: Color.alphaBlend(tint.withValues(alpha: light ? 0.20 : 0.14), AppColors.surface),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(shape: BoxShape.circle, color: tint.withValues(alpha: 0.9)),
          child: Icon(icon, size: 16, color: Colors.black.withValues(alpha: 0.8)),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            if (sub != null && sub!.isNotEmpty)
              Text(sub!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: AppColors.textTertiary)),
          ]),
        ),
      ]),
    );
  }
}
