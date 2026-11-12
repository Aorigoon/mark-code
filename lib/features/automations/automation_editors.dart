import 'package:flutter/cupertino.dart' show CupertinoDatePicker, CupertinoDatePickerMode, CupertinoTheme, CupertinoThemeData, CupertinoTextThemeData;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../agent/state/agent_controller.dart';
import '../connectors/connector_registry.dart';
import '../mcp/mcp_service.dart';
import '../agent/widgets/model_sheet.dart' show pickModel;
import '../schedule/schedule_store.dart' show ScheduledTask;
import '../shell/glass_search_bar.dart' show GlassBarAction;
import 'automation_store.dart';

Color get _on => AppColors.light ? const Color(0xFF141416) : const Color(0xFFF4F4F6);
Color get _onText => AppColors.light ? Colors.white : const Color(0xFF111114);

/// Agent setup: name, look, model and the instruction box. Confirm saves it;
/// the canvas then opens the agent's own chat.
class AgentEditorScreen extends StatefulWidget {
  final AutoNode node;
  final Automation automation;
  final bool isNew;

  /// Shown as a "Run once" button when the agent already has a job.
  final VoidCallback? onRunOnce;
  const AgentEditorScreen(
      {super.key, required this.node, required this.automation, this.isNew = false, this.onRunOnce});

  @override
  State<AgentEditorScreen> createState() => _AgentEditorScreenState();
}

class _AgentEditorScreenState extends State<AgentEditorScreen> {
  late final _instruction = TextEditingController(text: widget.node.instruction);
  late final String _look = widget.node.look;
  late String? _model = widget.node.model;
  late final Set<String> _off = {...widget.node.toolsOff};
  late final _knowledge = TextEditingController(text: widget.node.knowledge);
  late bool _manager = widget.node.isManager;
  late final Set<String> _deliver = {...widget.node.deliver};
  late int? _color = widget.node.color;

  @override
  void dispose() {
    _instruction.dispose();
    _knowledge.dispose();
    super.dispose();
  }

  Widget _switchRow(IconData icon, String label, String hint, bool value, ValueChanged<bool> onChanged) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 19, color: AppColors.textPrimary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                Text(hint, style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
              ]),
            ),
            Switch(value: value, onChanged: onChanged),
          ]),
        ),
      );

  Future<void> _pickModel() async {
    final m = await pickModel(context, selectedRef: _model ?? AgentController.instance.selectedModelRef);
    if (m != null) setState(() => _model = m.ref);
  }

  void _confirm() {
    final text = _instruction.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Write what this agent should do.')));
      return;
    }
    final changedJob = text != widget.node.instruction.trim();
    final keep = !widget.isNew && !changedJob && widget.node.name.trim().isNotEmpty;
    // A name the user chose is kept; only an automatic name follows the job.
    final name = (keep || !AgentLook.autoNamed(widget.node)) ? widget.node.name : AgentLook.nameFor(text);
    final look = keep ? _look : AgentLook.guess(text);
    Navigator.pop(
      context,
      widget.node.copyWith(
        name: name,
        instruction: text,
        look: look,
        model: _model,
        clearModel: _model == null,
        clearVariant: _model != widget.node.model,
        setupPending: widget.isNew || changedJob || _knowledge.text.trim() != widget.node.knowledge.trim() ? true : null,
        toolsOff: {..._off},
        role: _manager ? 'manager' : 'agent',
        deliver: {..._deliver},
        knowledge: _knowledge.text.trim(),
        color: _color,
      ),
    );
  }

  Widget _section(String title, Widget child, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SolidCard(
          radius: 24,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: Text(title,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textTertiary)),
                ),
                ?trailing,
              ]),
              const SizedBox(height: 10),
              child,
            ]),
          ),
        ),
      );

  InputDecoration _bare(String hint) => InputDecoration(
        hintText: hint,
        filled: false,
        isDense: true,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      );

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    final ref = _model ?? agent.selectedModelRef;
    final m = ref == null ? null : agent.providers.findRef(ref);
    final modelName = m?.name ?? (ref?.split('/').last ?? 'Chat model');
    final provider = ref == null ? '' : ref.split('/').first;
    final parents =
        widget.automation.inputsOf(widget.node.id).map((p) => widget.automation.node(p)?.name).whereType<String>();
    final on = AgentToolGroup.all.length - _off.length;
    return MuiPage(
      title: widget.isNew ? 'New agent' : 'Agent settings',
      subtitle: widget.automation.title,
      actions: [GlassBarAction(label: 'Confirm', onTap: _confirm)],
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        _section(
          'Job',
          TextField(
            controller: _instruction,
            minLines: 4,
            maxLines: 12,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(fontSize: 15.5, height: 1.45, color: AppColors.textPrimary),
            autofocus: widget.isNew,
            decoration: _bare('Tell it its job, e.g. every morning find the 5 biggest tech stories and give me '
                'a short summary with links.'),
          ),
        ),
        _section(
          'Model',
          Material(
            color: AppColors.ink.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _pickModel,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(children: [
                  Icon(Icons.memory_rounded, size: 22, color: AppColors.textPrimary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(modelName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                      Text(_model == null ? 'Same as chat${provider.isEmpty ? '' : ' · $provider'}' : provider,
                          style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                    ]),
                  ),
                  Text('Change', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                  Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
                ]),
              ),
            ),
          ),
          trailing: _model == null
              ? null
              : GestureDetector(
                  onTap: () => setState(() => _model = null),
                  child: Text('Use chat model', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                ),
        ),
        _section(
          'Role',
          _switchRow(Icons.workspace_premium_outlined, 'Manager',
              'Gets every agent\'s result, checks them and delivers one final answer', _manager,
              (v) => setState(() => _manager = v)),
        ),
        _section(
          'Knowledge',
          TextField(
            controller: _knowledge,
            minLines: 2,
            maxLines: 8,
            style: TextStyle(fontSize: 15, height: 1.45, color: AppColors.textPrimary),
            decoration: _bare('Website links and notes it should answer from, e.g. https://myshop.com, '
                'https://myshop.com/faq'),
          ),
          trailing: Text('Scraped at setup', style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
        ),
        _section(
          'Deliver the answer',
          Column(children: [
            _switchRow(Icons.notifications_none_rounded, 'Notify me', 'A phone notification with its answer',
                _deliver.contains('notify'), (v) => setState(() => v ? _deliver.add('notify') : _deliver.remove('notify'))),
            _switchRow(Icons.webhook_rounded, 'Webhook reply', 'Sends its answer back to the webhook (your website)',
                _deliver.contains('webhook'), (v) => setState(() => v ? _deliver.add('webhook') : _deliver.remove('webhook'))),
          ]),
        ),
        _section(
          'Colour',
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (var i = 0; i < AutoNode.palette.length; i++)
              GestureDetector(
                onTap: () => setState(() => _color = i),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Color(AutoNode.palette[i]),
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: (_color ?? AutoNode.palette.indexOf(widget.node.colorValue)) == i
                            ? AppColors.textPrimary
                            : Colors.transparent,
                        width: 2.5),
                  ),
                ),
              ),
          ]),
        ),
        _section(
          'Tools',
          Column(children: [
            for (final g in AgentToolGroup.all)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _off.contains(g.key) ? _off.remove(g.key) : _off.add(g.key)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.ink.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(g.icon, size: 19, color: AppColors.textPrimary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(g.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                          Text(g.hint, style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                        ]),
                      ),
                      Switch(
                        value: !_off.contains(g.key),
                        onChanged: (v) => setState(() => v ? _off.remove(g.key) : _off.add(g.key)),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
          trailing: Text('$on of ${AgentToolGroup.all.length} on', style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
          child: Text(
            '${parents.isEmpty ? 'Starts when the trigger fires.' : 'Gets the results of ${parents.join(', ')}.'} '
            'After Confirm its chat opens and it gets this job: it tells you what it needs (keys, accounts), '
            'builds its own tools and sets itself up with you.',
            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textTertiary),
          ),
        ),
        if (widget.onRunOnce != null && widget.node.instruction.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
            child: Center(
              child: GlassPillButton(
                icon: Icons.play_arrow_rounded,
                label: 'Run once',
                onTap: () {
                  Navigator.pop(context);
                  widget.onRunOnce!();
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// An MCP server or a connected account an app trigger can watch.
class AutoSource {
  final String name;
  final bool mcp;
  const AutoSource(this.name, this.mcp);
}

/// MCP servers that are on, then connected accounts.
Future<List<AutoSource>> automationSources() async {
  final out = <AutoSource>[];
  try {
    for (final e in await McpService.list()) {
      if (e.enabled) out.add(AutoSource(e.name, true));
    }
  } catch (_) {}
  try {
    await ConnectorRegistry.refreshConnected();
  } catch (_) {}
  for (final c in ConnectorRegistry.connected.value) {
    if (!out.any((s) => s.name.toLowerCase() == c.id.toLowerCase() || s.name.toLowerCase() == c.name.toLowerCase())) {
      out.add(AutoSource(c.name, false));
    }
  }
  return out;
}

/// What the trigger page returns: the trigger, and whether to run now.
class TriggerResult {
  final AutoTrigger trigger;
  final bool runNow;
  const TriggerResult(this.trigger, {this.runNow = false});
}

/// When the automation starts: run once by hand, once, daily, weekly,
/// monthly, every few hours, or when an app (MCP / account) has news.
class TriggerEditorScreen extends StatefulWidget {
  final AutoTrigger trigger;
  final bool canRun;

  /// The automation being edited (left out of "After another automation").
  final String? selfId;
  const TriggerEditorScreen({super.key, required this.trigger, this.canRun = true, this.selfId});

  @override
  State<TriggerEditorScreen> createState() => _TriggerEditorScreenState();
}

class _TriggerEditorScreenState extends State<TriggerEditorScreen> {
  late AutoTriggerKind _kind = widget.trigger.kind;
  late DateTime _at = widget.trigger.at;
  late final Set<int> _days = {...widget.trigger.weekdays};
  late int _every = widget.trigger.everyHours;
  late String? _source = widget.trigger.source;
  // Each kind keeps its own source: a webhook topic, an automation id, an app.
  late String _topic = widget.trigger.kind == AutoTriggerKind.webhook && (widget.trigger.source ?? '').isNotEmpty
      ? widget.trigger.source!
      : AutoTrigger.newTopic();
  late String? _afterId = widget.trigger.kind == AutoTriggerKind.after ? widget.trigger.source : null;
  late final _watch = TextEditingController(text: widget.trigger.watch);
  List<AutoSource>? _sources;

  static const _names = {
    AutoTriggerKind.manual: 'Run once',
    AutoTriggerKind.once: 'Once',
    AutoTriggerKind.daily: 'Daily',
    AutoTriggerKind.weekly: 'Weekly',
    AutoTriggerKind.monthly: 'Monthly',
    AutoTriggerKind.interval: 'Every few hours',
    AutoTriggerKind.app: 'From an app',
    AutoTriggerKind.webhook: 'Webhook',
    AutoTriggerKind.after: 'After automation',
  };
  static const _icons = {
    AutoTriggerKind.manual: Icons.play_arrow_rounded,
    AutoTriggerKind.once: Icons.event_outlined,
    AutoTriggerKind.daily: Icons.wb_sunny_outlined,
    AutoTriggerKind.weekly: Icons.view_week_outlined,
    AutoTriggerKind.monthly: Icons.calendar_month_outlined,
    AutoTriggerKind.interval: Icons.repeat_rounded,
    AutoTriggerKind.app: Icons.extension_outlined,
    AutoTriggerKind.webhook: Icons.webhook_rounded,
    AutoTriggerKind.after: Icons.account_tree_outlined,
  };

  @override
  void initState() {
    super.initState();
    automationSources().then((s) {
      if (mounted) setState(() => _sources = s);
    });
  }

  @override
  void dispose() {
    _watch.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _at.isBefore(now) ? now : _at,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 730)),
    );
    if (d != null) setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
  }

  AutoTrigger get _trigger => AutoTrigger(
        kind: _kind,
        at: _at,
        weekdays: {..._days},
        everyHours: _every,
        source: switch (_kind) {
          AutoTriggerKind.app => _source,
          AutoTriggerKind.webhook => _topic,
          AutoTriggerKind.after => _afterId,
          _ => null,
        },
        watch: _kind == AutoTriggerKind.app ? _watch.text.trim() : '',
      );

  void _save({bool runNow = false}) {
    String? error;
    if (_kind == AutoTriggerKind.weekly && _days.isEmpty) error = 'Pick at least one day.';
    if (_kind == AutoTriggerKind.once && !_at.isAfter(DateTime.now()) && !runNow) error = 'Pick a time in the future.';
    if (_kind == AutoTriggerKind.app && _source == null) error = 'Pick the app to watch.';
    if (_kind == AutoTriggerKind.after && _afterId == null) error = 'Pick the automation to follow.';
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    Navigator.pop(context, TriggerResult(_trigger, runNow: runNow));
  }

  Widget _chip(AutoTriggerKind k) {
    final on = _kind == k;
    return GestureDetector(
      onTap: () => setState(() => _kind = k),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
        decoration: BoxDecoration(
          color: on ? _on : AppColors.ink.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_icons[k], size: 17, color: on ? _onText : AppColors.textSecondary),
          const SizedBox(width: 6),
          Text(_names[k]!,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? _onText : AppColors.textSecondary)),
        ]),
      ),
    );
  }

  Widget _card(String title, Widget child, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SolidCard(
          radius: 24,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                    child: Text(title,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textTertiary))),
                ?trailing,
              ]),
              const SizedBox(height: 8),
              child,
            ]),
          ),
        ),
      );

  /// The selected time, big, over a wheel.
  Widget _timeCard() {
    final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String two(int n) => n.toString().padLeft(2, '0');
    final h = h24 ? _at.hour : (_at.hour % 12 == 0 ? 12 : _at.hour % 12);
    final big = '${h24 ? two(h) : h}:${two(_at.minute)}';
    return _card(
      'Time',
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(big,
                style: TextStyle(
                    fontSize: 52,
                    height: 1.05,
                    letterSpacing: -1.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: AppColors.textPrimary)),
            if (!h24) ...[
              const SizedBox(width: 6),
              Text(_at.hour < 12 ? 'AM' : 'PM',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
            ],
          ]),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 132,
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: AppColors.light ? Brightness.light : Brightness.dark,
              textTheme: CupertinoTextThemeData(
                dateTimePickerTextStyle: TextStyle(fontSize: 21, color: AppColors.textPrimary),
              ),
            ),
            child: CupertinoDatePicker(
              key: ValueKey(h24),
              mode: CupertinoDatePickerMode.time,
              use24hFormat: h24,
              initialDateTime: DateTime(2000, 1, 1, _at.hour, _at.minute),
              onDateTimeChanged: (t) =>
                  setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute)),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _dayDot(String label, bool on, VoidCallback onTap, {double size = 40}) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: on ? _on : AppColors.ink.withValues(alpha: 0.06)),
          child: Text(label,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: on ? _onText : AppColors.textSecondary)),
        ),
      );

  Widget _everyCard() => _card(
        _kind == AutoTriggerKind.app ? 'Check every' : 'Every',
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final v in const [1, 2, 3, 6, 12, 24])
            GestureDetector(
              onTap: () => setState(() => _every = v),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: _every == v ? _on : AppColors.ink.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text('$v h',
                    style: TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600, color: _every == v ? _onText : AppColors.textSecondary)),
              ),
            ),
        ]),
      );

  Widget _copyRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(
          color: AppColors.ink.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text('$label copied'), duration: const Duration(seconds: 1)));
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                    const SizedBox(height: 2),
                    Text(value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontFamily: 'monospace', color: AppColors.textPrimary)),
                  ]),
                ),
                Icon(Icons.copy_rounded, size: 18, color: AppColors.textSecondary),
              ]),
            ),
          ),
        ),
      );

  Widget _webhookCard() {
    final url = '$kWebhookRelay/$_topic';
    return _card(
      'Webhook',
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _copyRow('Post messages to', url),
        _copyRow('Answers come back on', '$url-reply'),
        _copyRow('Try it', 'curl -d "Hi, what are your opening hours?" $url'),
      ]),
      trailing: GestureDetector(
        onTap: () => setState(() => _topic = AutoTrigger.newTopic()),
        child: Text('New link', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
      ),
    );
  }

  Widget _afterCard() {
    final others = AutomationStore.instance.items.where((a) => a.id != widget.selfId).toList();
    return _card(
      'Follow',
      others.isEmpty
          ? Text('Make another automation first.', style: TextStyle(fontSize: 14, color: AppColors.textTertiary))
          : Wrap(spacing: 8, runSpacing: 8, children: [
              for (final a in others)
                GestureDetector(
                  onTap: () => setState(() => _afterId = a.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: _afterId == a.id ? _on : AppColors.ink.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(a.title,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: _afterId == a.id ? _onText : AppColors.textPrimary)),
                  ),
                ),
            ]),
    );
  }

  Widget _sourceCard() {
    final list = _sources;
    return _card(
      'Watch',
      list == null
          ? const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 1.6)))
          : list.isEmpty
              ? Text('No MCP server or account is connected yet. Add one in Settings > Accounts, then pick it here.',
                  style: TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary))
              : Column(children: [
                  for (final s in list)
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _source = s.name),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                                color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
                            child: Icon(s.mcp ? Icons.hub_outlined : Icons.account_circle_outlined,
                                size: 19, color: AppColors.textPrimary),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(s.name,
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                              Text(s.mcp ? 'MCP server' : 'Connected account',
                                  style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                            ]),
                          ),
                          Icon(_source == s.name ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                              size: 21, color: _source == s.name ? AppColors.textPrimary : AppColors.textTertiary),
                        ]),
                      ),
                    ),
                ]),
    );
  }

  Widget _watchCard() => _card(
        'Start when',
        TextField(
          controller: _watch,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 15.5, height: 1.4, color: AppColors.textPrimary),
          decoration: const InputDecoration(
            hintText: 'e.g. a new email from my bank, a new issue in my repo',
            filled: false,
            isDense: true,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final next = _trigger.nextFire(DateTime.now());
    return MuiPage(
      title: 'Trigger',
      subtitle: 'When the agents start.',
      actions: [GlassBarAction(label: 'Save', onTap: _save)],
      padding: const EdgeInsets.symmetric(horizontal: 16),
      bottomBar: widget.canRun
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Center(
                  child: GlassPillButton(
                    icon: Icons.play_arrow_rounded,
                    label: 'Save and run now',
                    compact: true,
                    onTap: () => _save(runNow: true),
                  ),
                ),
              ),
            )
          : null,
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [for (final k in AutoTriggerKind.values) _chip(k)]),
        const SizedBox(height: 16),
        if (_kind == AutoTriggerKind.app) ...[_sourceCard(), _watchCard(), _everyCard()],
        if (_kind == AutoTriggerKind.webhook) _webhookCard(),
        if (_kind == AutoTriggerKind.after) _afterCard(),
        if (_kind == AutoTriggerKind.interval) _everyCard(),
        if (_kind == AutoTriggerKind.weekly)
          _card(
            'Days',
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (var d = 1; d <= 7; d++)
                _dayDot(ScheduledTask.dayNames[d - 1].substring(0, 2), _days.contains(d),
                    () => setState(() => _days.contains(d) ? _days.remove(d) : _days.add(d))),
            ]),
          ),
        if (_kind == AutoTriggerKind.monthly)
          _card(
            'Day of the month',
            LayoutBuilder(builder: (context, c) {
              final size = ((c.maxWidth - 6 * 6) / 7).clamp(28.0, 40.0);
              return Wrap(spacing: 6, runSpacing: 6, children: [
                for (var d = 1; d <= 31; d++)
                  _dayDot('$d', _at.day == d, () {
                    final now = DateTime.now();
                    setState(() => _at = DateTime(now.year, now.month, d, _at.hour, _at.minute));
                  }, size: size),
              ]);
            }),
          ),
        if (_kind == AutoTriggerKind.once || _kind == AutoTriggerKind.interval || _kind == AutoTriggerKind.app)
          SettingsGroup(margin: const EdgeInsets.only(bottom: 12), children: [
            SettingsRow(
              icon: Icons.event_outlined,
              label: _kind == AutoTriggerKind.once ? 'Date' : 'Starting',
              value: '${_at.year}-${two(_at.month)}-${two(_at.day)}',
              onTap: _pickDate,
            ),
          ]),
        if (!const {AutoTriggerKind.manual, AutoTriggerKind.webhook, AutoTriggerKind.after}.contains(_kind)) _timeCard(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            _kind == AutoTriggerKind.manual
                ? 'Runs only when you tap Run once (or ask Mark in a chat).'
                : _kind == AutoTriggerKind.webhook
                ? 'Whatever is posted to this link starts a run, with the message as input. While Mark is open it '
                    'answers within seconds, in the background about every 15 minutes. Turn on Webhook reply on the '
                    'last agent or the Manager to send the answer back.'
                : _kind == AutoTriggerKind.after
                ? 'Starts right after that automation finishes and gets its final answer.'
                : '${_kind == AutoTriggerKind.app ? 'First check' : 'Next start'}: '
                    '${next == null ? 'never' : '${next.day}/${next.month} ${two(next.hour)}:${two(next.minute)}'}. '
                    '${_kind == AutoTriggerKind.app ? 'An agent looks at ${_source ?? 'the app'}; the automation runs only when it finds something new, and gets what it found.' : 'Mark wakes up in the background, runs every agent and notifies you.'}',
            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textTertiary),
          ),
        ),
      ],
    );
  }
}
