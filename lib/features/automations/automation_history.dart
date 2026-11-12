import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import 'automation_agent_chat.dart';
import 'automation_store.dart';
import 'automations_screen.dart' show LookBadge;

/// Runs of one automation: a 7-day bar chart (finished vs failed agents)
/// and every run with each agent's outcome.
class AutomationHistoryScreen extends StatefulWidget {
  final String automationId;
  const AutomationHistoryScreen({super.key, required this.automationId});

  @override
  State<AutomationHistoryScreen> createState() => _AutomationHistoryScreenState();
}

class _AutomationHistoryScreenState extends State<AutomationHistoryScreen> {
  final _store = AutomationStore.instance;
  Timer? _poll;
  int? _open;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _store.reload();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _store.reload());
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _poll?.cancel();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final a = _store.byId(widget.automationId);
    final runs = (_store.history[widget.automationId] ?? const <AutoRun>[]).reversed.toList();
    return MuiPage(
      title: 'Runs',
      subtitle: a?.title,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        SolidCard(radius: 24, child: Padding(padding: const EdgeInsets.fromLTRB(14, 16, 14, 12), child: RunsChart(runs: runs))),
        const SizedBox(height: 14),
        if (runs.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 20, 8, 0),
            child: Text('No runs yet. Tap Run once on the canvas, or wait for the trigger.',
                style: TextStyle(fontSize: 15, height: 1.4, color: AppColors.textTertiary)),
          ),
        for (var i = 0; i < runs.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _RunCard(
              automation: a,
              run: runs[i],
              open: _open == i,
              onTap: () => setState(() => _open = _open == i ? null : i),
            ),
          ),
      ],
    );
  }
}

/// Last 7 days: three totals on top, then one bar per day (finished agents
/// in a soft gradient, failed ones as a pink cap) over dashed guide lines,
/// today's bar marked, and a legend.
class RunsChart extends StatelessWidget {
  final List<AutoRun> runs;
  const RunsChart({super.key, required this.runs});

  static const okTop = Color(0xFFD7E1EC);
  static const okBottom = Color(0xFF9FB2C6);
  static const bad = Color(0xFFF7A8C4);
  static const _wd = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final days = [for (var i = 6; i >= 0; i--) DateTime(now.year, now.month, now.day - i)];
    final ok = <int>[], fail = <int>[];
    var runCount = 0;
    for (final d in days) {
      var o = 0, f = 0;
      for (final r in runs) {
        final st = r.startedAt;
        if (st.year == d.year && st.month == d.month && st.day == d.day) {
          runCount++;
          for (final n in r.nodes.values) {
            if (n.status == 'done') {
              o++;
            } else if (n.status != 'waiting' && n.status != 'running') {
              f++;
            }
          }
        }
      }
      ok.add(o);
      fail.add(f);
    }
    final okSum = ok.fold<int>(0, (a, v) => a + v), failSum = fail.fold<int>(0, (a, v) => a + v);
    var peak = 1;
    for (var i = 0; i < 7; i++) {
      if (ok[i] + fail[i] > peak) peak = ok[i] + fail[i];
    }
    final rate = okSum + failSum == 0 ? null : (okSum * 100 / (okSum + failSum)).round();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('Last 7 days', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        const Spacer(),
        if (rate != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(12)),
            child: Text('$rate% finished', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          ),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        _Stat(label: 'Runs', value: '$runCount'),
        const SizedBox(width: 8),
        _Stat(label: 'Finished', value: '$okSum', dot: okBottom),
        const SizedBox(width: 8),
        _Stat(label: 'Failed', value: '$failSum', dot: bad),
      ]),
      const SizedBox(height: 18),
      SizedBox(
        height: 168,
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _Guides(AppColors.ink.withValues(alpha: 0.10)))),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: _Bar(ok: ok[i], bad: fail[i], peak: peak, today: i == 6),
                ),
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Column(children: [
              Text(_wd[days[i].weekday - 1],
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == 6 ? FontWeight.w700 : FontWeight.w500,
                      color: i == 6 ? AppColors.textPrimary : AppColors.textSecondary)),
              const SizedBox(height: 1),
              Text('${days[i].day}', style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
            ]),
          ),
      ]),
    ]);
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color? dot;
  const _Stat({required this.label, required this.value, this.dot});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            const SizedBox(height: 2),
            Row(children: [
              if (dot != null) ...[
                Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: dot)),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
              ),
            ]),
          ]),
        ),
      );
}

class _Bar extends StatelessWidget {
  final int ok, bad, peak;
  final bool today;
  const _Bar({required this.ok, required this.bad, required this.peak, this.today = false});

  @override
  Widget build(BuildContext context) {
    final total = ok + bad;
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight - 22;
      if (total == 0) {
        return Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Container(
            height: 10,
            decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(6)),
          ),
        ]);
      }
      final full = (h * total / peak).clamp(18.0, h);
      final badH = bad == 0 ? 0.0 : (full * bad / total).clamp(10.0, full - (ok > 0 ? 14 : 0));
      final okH = full - badH;
      return Column(mainAxisAlignment: MainAxisAlignment.end, children: [
        Text('$total',
            style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: today ? AppColors.textPrimary : AppColors.textTertiary)),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Column(children: [
            if (badH > 0) Container(height: badH, color: RunsChart.bad),
            if (badH > 0 && okH > 0) Container(height: 2, color: AppColors.surface),
            if (okH > 0)
              Container(
                height: (okH - (badH > 0 ? 2 : 0)).clamp(0, double.infinity),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [RunsChart.okTop, RunsChart.okBottom],
                  ),
                ),
              ),
          ]),
        ),
      ]);
    });
  }
}

/// Three dashed guide lines and the baseline.
class _Guides extends CustomPainter {
  final Color color;
  _Guides(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (final f in const [0.25, 0.5, 0.75]) {
      final y = size.height - 22 - (size.height - 22) * f + 22;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(x + 4, y), p);
      }
    }
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), p..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(_Guides old) => old.color != color;
}

class _RunCard extends StatelessWidget {
  final Automation? automation;
  final AutoRun run;
  final bool open;
  final VoidCallback onTap;
  const _RunCard({required this.automation, required this.run, required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final s = run.startedAt;
    final status = run.effectiveStatus;
    final dur = run.finishedAt?.difference(s);
    final head = switch (status) {
      'running' => 'Running',
      'done' => 'Finished',
      'error' => 'Some agents failed',
      'interrupted' => 'Stopped',
      _ => status,
    };
    final a = automation;
    return SolidCard(
      radius: 22,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${s.day}/${s.month} ${two(s.hour)}:${two(s.minute)}  ·  $head',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            ),
            Text(
              [
                if (dur != null) dur.inMinutes < 1 ? '${dur.inSeconds}s' : '${dur.inMinutes} min',
                run.source == 'schedule' ? 'Trigger' : (run.source == 'chat' ? 'Chat' : 'Manual'),
              ].join(' · '),
              style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in run.nodes.entries) _NodeChip(name: a?.node(e.key)?.name ?? 'Agent', status: e.value.status),
          ]),
          if (open && a != null)
            for (final e in run.nodes.entries)
              if (a.node(e.key) != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    LookBadge(AgentLook.of(a.node(e.key)!.look), size: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a.node(e.key)!.name,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                        const SizedBox(height: 2),
                        Text((e.value.summary ?? '').trim().isEmpty ? e.value.status : e.value.summary!.trim(),
                            maxLines: 5,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary)),
                      ]),
                    ),
                    IconButton(
                      tooltip: 'Open chat',
                      icon: Icon(Icons.chat_bubble_outline_rounded, size: 19, color: AppColors.textSecondary),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => AutomationAgentChatScreen(automationId: a.id, nodeId: e.key)),
                      ),
                    ),
                  ]),
                ),
        ]),
      ),
    );
  }
}

class _NodeChip extends StatelessWidget {
  final String name;
  final String status;
  const _NodeChip({required this.name, required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'done' => AppColors.success,
      'running' || 'waiting' => AppColors.textTertiary,
      'skipped' => AppColors.textTertiary,
      _ => AppColors.danger,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
      decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
        const SizedBox(width: 6),
        Text(name, style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
      ]),
    );
  }
}
