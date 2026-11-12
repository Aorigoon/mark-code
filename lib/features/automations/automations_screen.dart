import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../schedule/background_permissions.dart';
import '../shell/glass_search_bar.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet;
import 'automation_home.dart';
import 'automation_engine.dart';
import 'automation_store.dart';
import 'automation_templates.dart';

/// Automations: graphs of agents started by a trigger. Separate from
/// Scheduled tasks (one prompt at a time): here several agents work side by
/// side and hand their results to each other.
class AutomationsScreen extends StatefulWidget {
  const AutomationsScreen({super.key});

  @override
  State<AutomationsScreen> createState() => _AutomationsScreenState();
}

class _AutomationsScreenState extends State<AutomationsScreen> {
  final _store = AutomationStore.instance;
  final _search = TextEditingController();
  String _query = '';
  Timer? _poll;
  bool _bgReady = true;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    AutomationEngine.live.addListener(_changed);
    _store.reload();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _store.reload());
    BackgroundStatus.read().then((s) {
      if (mounted) setState(() => _bgReady = s.ready);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    AutomationEngine.live.removeListener(_changed);
    _poll?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _open(Automation a) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => AutomationHomeScreen(automationId: a.id)));

  /// New asks only for a name, then opens the automation's own page.
  Future<void> _new() async {
    final name = await showAutomationNameSheet(context);
    if (name == null || !mounted) return;
    final now = DateTime.now();
    final a = Automation(
      id: Automation.newId(),
      title: name,
      trigger: AutoTrigger(kind: AutoTriggerKind.daily, at: DateTime(now.year, now.month, now.day, 9)),
      created: now,
    );
    await _store.upsert(a);
    if (mounted) _open(a);
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final all = [..._store.items]..sort((a, b) => b.created.compareTo(a.created));
    final list = all.where((a) => q.isEmpty || a.title.toLowerCase().contains(q)).toList();
    return MuiPage(
      title: 'Automations',
      bottomBar: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: GlassSearchBar(
            controller: _search,
            hint: 'Search automations',
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        SafeArea(
          top: false,
          left: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
            child: GlassPillButton(icon: Icons.add_rounded, label: 'New', compact: true, onTap: _new),
          ),
        ),
      ]),
      children: [
        if (!_bgReady && all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: BackgroundPermissionsCard(
              title: 'Allow background runs',
              subtitle: 'Scheduled automations start the agents at their time, even while Mark is closed.',
              onChanged: (s) {
                if (mounted && s.ready != _bgReady) setState(() => _bgReady = s.ready);
              },
            ),
          ),
        if (_store.loaded && all.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 28, 0),
            child: Text(
              'No automations yet. Tap New, give it a name, then tell Mark what it should do.',
              style: TextStyle(color: AppColors.textTertiary, fontSize: 17, height: 1.4),
            ),
          )
        else if (all.isNotEmpty && list.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 100),
            child: Center(child: Text('No automations found', style: TextStyle(color: AppColors.textTertiary, fontSize: 17))),
          ),
        for (final a in list)
          AutoListRow(
            title: a.title,
            dim: !a.enabled,
            line: a.nodes.isEmpty
                ? 'Not set up yet'
                : '${a.nodes.length} agent${a.nodes.length == 1 ? '' : 's'} · ${a.trigger.label}',
            status: _status(a),
            running: AutomationEngine.live.value[a.id]?.status == 'running',
            onTap: () => _open(a),
          ),
      ],
    );
  }

  String? _status(Automation a) {
    if (!a.enabled) return 'Paused';
    final live = AutomationEngine.live.value[a.id];
    final run = live?.status == 'running' ? live : _store.lastRun(a.id);
    return switch (run?.effectiveStatus) {
      'running' => 'Running',
      'done' => 'Done',
      'error' => 'Failed',
      'interrupted' => 'Stopped',
      _ => null,
    };
  }
}

/// A list entry in the chat-list style (like Schedules): big title, a
/// quiet line, and a small status or time at the right.
class AutoListRow extends StatelessWidget {
  final String title;
  final String line;
  final String? status;
  final bool running;
  final bool dim;
  final VoidCallback onTap;
  const AutoListRow({
    super.key,
    required this.title,
    required this.line,
    this.status,
    this.running = false,
    this.dim = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 22, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      letterSpacing: -0.4,
                      fontWeight: FontWeight.w500,
                      color: dim ? AppColors.textPrimary.withValues(alpha: 0.48) : AppColors.textPrimary,
                    )),
                const SizedBox(height: 3),
                Text(line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
              ]),
            ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (running)
                    const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5))
                  else
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: status == 'Done' ? AppColors.textSecondary : null,
                        border: status == 'Done' ? null : Border.all(color: AppColors.textTertiary, width: 1.2),
                      ),
                    ),
                  const SizedBox(width: 6),
                  Text(status!,
                      style: TextStyle(fontSize: 13, color: status == 'Failed' ? AppColors.danger : AppColors.textTertiary)),
                ]),
              ),
          ]),
        ),
      );
}

/// Small round icon of an agent look: monochrome, a soft ink disc.
class LookBadge extends StatelessWidget {
  final AgentLook look;
  final double size;
  final IconData? icon;
  const LookBadge(this.look, {super.key, this.size = 34, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.alphaBlend(AppColors.ink.withValues(alpha: AppColors.light ? 0.07 : 0.10), AppColors.surface),
          border: Border.all(color: AppColors.ink.withValues(alpha: AppColors.light ? 0.10 : 0.12), width: 0.8),
        ),
        child: Icon(icon ?? look.icon, size: size * 0.5, color: AppColors.textPrimary),
      );
}

/// A saved automation: its agents as a row of badges, trigger and status.
class AutomationTile extends StatelessWidget {
  final Automation automation;
  final AutoRun? last;
  final AutoRun? live;
  final VoidCallback onTap;
  const AutomationTile({super.key, required this.automation, this.last, this.live, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final a = automation;
    final run = (live?.status == 'running') ? live : last;
    final status = !a.enabled ? 'Paused' : switch (run?.effectiveStatus) {
      'running' => 'Running',
      'done' => 'Done',
      'error' => 'Failed',
      'interrupted' => 'Stopped',
      _ => 'Not run yet',
    };
    final shown = a.nodes.take(4).toList();
    return SolidCard(
      onTap: onTap,
      radius: 24,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: Row(children: [
          SizedBox(
            width: 34.0 + (shown.length - 1).clamp(0, 3) * 20,
            height: 34,
            child: Stack(children: [
              if (shown.isEmpty) LookBadge(AgentLook.of('bot')),
              for (var i = 0; i < shown.length; i++)
                Positioned(left: i * 20.0, child: LookBadge(AgentLook.of(shown[i].look))),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      color: a.enabled ? AppColors.textPrimary : AppColors.textPrimary.withValues(alpha: 0.5))),
              const SizedBox(height: 3),
              Text('${a.nodes.length} agent${a.nodes.length == 1 ? '' : 's'} · ${a.trigger.label}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
            ]),
          ),
          const SizedBox(width: 8),
          if (status == 'Running')
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6))
          else
            Text(status, style: TextStyle(fontSize: 12.5, color: status == 'Failed' ? AppColors.danger : AppColors.textTertiary)),
        ]),
      ),
    );
  }
}

/// Template card: a mini flow (trigger, then each agent), the title and
/// what it does, the timing and a Start button.
class TemplateCard extends StatelessWidget {
  final AutomationTemplate template;
  final VoidCallback onStart;
  const TemplateCard({super.key, required this.template, required this.onStart});

  String get _when => switch (template.trigger) {
        AutoTriggerKind.daily => 'Daily ${template.hour.toString().padLeft(2, '0')}:00',
        AutoTriggerKind.interval => 'Every ${template.everyHours} h',
        AutoTriggerKind.weekly => 'Weekly',
        AutoTriggerKind.once => 'Once',
        AutoTriggerKind.monthly => 'Monthly',
        AutoTriggerKind.app => 'From an app',
        AutoTriggerKind.webhook => 'Webhook',
        AutoTriggerKind.after => 'After automation',
        AutoTriggerKind.manual => 'Run once',
      };

  Widget _chip(IconData icon, String text) => Container(
        padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
        decoration: BoxDecoration(
          color: AppColors.ink.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.textSecondary)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = template;
    final line = AppColors.ink.withValues(alpha: 0.18);
    return SolidCard(
      radius: 26,
      onTap: onStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            LookBadge(AgentLook.of('bot'), size: 34, icon: Icons.bolt_rounded),
            for (final l in t.looks) ...[
              Expanded(child: Container(height: 1.2, margin: const EdgeInsets.symmetric(horizontal: 6), color: line)),
              LookBadge(AgentLook.of(l), size: 34),
            ],
          ]),
          const SizedBox(height: 14),
          Text(t.title, style: TextStyle(fontSize: 17, letterSpacing: -0.2, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text(t.blurb, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          Row(children: [
            _chip(Icons.schedule_rounded, _when),
            const SizedBox(width: 6),
            _chip(Icons.group_work_outlined, '${t.agents.length} agents'),
            const Spacer(),
            Material(
              color: AppColors.accent,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Start', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.onAccent)),
                    const SizedBox(width: 2),
                    Icon(Icons.arrow_forward_rounded, size: 16, color: AppColors.onAccent),
                  ]),
                ),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Wide chip on top of the list: describe an automation and the AI builds it.
class BuildWithAiChip extends StatelessWidget {
  final VoidCallback onTap;
  final bool active;
  const BuildWithAiChip({super.key, required this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) => SolidCard(
        radius: 24,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.accent),
              child: Icon(Icons.auto_awesome_rounded, size: 20, color: AppColors.onAccent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Build with AI', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                const SizedBox(height: 1),
                Text(active ? 'Write it in the box below' : 'Say what you want, it sets up every agent',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
              ]),
            ),
            Icon(active ? Icons.close_rounded : Icons.arrow_forward_rounded, size: 20, color: AppColors.textSecondary),
          ]),
        ),
      );
}


/// Bottom sheet that asks for a new automation's name.
Future<String?> showAutomationNameSheet(BuildContext context,
    {String initial = '', String? title, String hint = 'Name, e.g. Morning news digest'}) {
  final c = TextEditingController(text: initial);
  return showSmokedSheet<String>(
    context,
    builder: (ctx) {
      void done() {
        final t = c.text.trim();
        if (t.isNotEmpty) Navigator.pop(ctx, t);
      }

      return Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.viewInsetsOf(ctx).bottom + MediaQuery.paddingOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title ?? (initial.isEmpty ? 'New automation' : 'Rename'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 14),
          TextField(
            controller: c,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => done(),
            style: TextStyle(fontSize: 16, color: AppColors.textPrimary),
            decoration: InputDecoration(hintText: hint),
          ),
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: c,
            builder: (context, _) => Material(
              color: c.text.trim().isEmpty ? AppColors.ink.withValues(alpha: 0.08) : AppColors.accent,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: c.text.trim().isEmpty ? null : done,
                child: SizedBox(
                  height: 50,
                  child: Center(
                    child: Text(initial.isEmpty ? 'Create' : 'Save',
                        style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: c.text.trim().isEmpty ? AppColors.textTertiary : AppColors.onAccent)),
                  ),
                ),
              ),
            ),
          ),
        ]),
      );
    },
  );
}
