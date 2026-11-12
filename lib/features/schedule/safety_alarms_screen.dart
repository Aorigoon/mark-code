import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/app_hooks.dart';
import '../../services/schedule/wake_alarms.dart';
import 'schedule_store.dart';

/// Safety alarms the AI set for long jobs (wake_alarms tool), one card per
/// chat: what the job is, the next alarm, how many are left, and buttons to
/// open that chat or turn its alarms off.
class SafetyAlarmsScreen extends StatefulWidget {
  const SafetyAlarmsScreen({super.key});

  @override
  State<SafetyAlarmsScreen> createState() => _SafetyAlarmsScreenState();
}

class _SafetyAlarmsScreenState extends State<SafetyAlarmsScreen> {
  final _store = ScheduleStore.instance;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _store.reload();
    _poll = Timer.periodic(const Duration(seconds: 5), (t) {
      _store.reload();
      if (t.tick % 6 == 0) _changed();
    });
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

  Future<void> _turnOff(List<ScheduledTask> group) async {
    for (final t in group) {
      await _store.delete(t.id);
    }
  }

  void _openChat(ScheduledTask t) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    AppHooks.openSession(t.sessionId!, directory: t.projectDir);
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<ScheduledTask>>{};
    for (final t in _store.tasks) {
      if (WakeAlarms.isWake(t.id) && t.sessionId != null) (groups[t.sessionId!] ??= []).add(t);
    }
    final list = groups.values.map((g) => g..sort((a, b) => a.at.compareTo(b.at))).toList()
      ..sort((a, b) => a.first.at.compareTo(b.first.at));
    return MuiPage(
      title: 'Safety alarms',
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
          child: Text(
            'Before a long job Mark guesses the longest it can take and sets alarms until 3 hours after that. '
            'An alarm only wakes the chat if the work stopped, and all of them turn off when the job is done.',
            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textTertiary),
          ),
        ),
        if (_store.loaded && list.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 30, 8, 0),
            child: Text(
              'No alarms right now.',
              style: TextStyle(color: AppColors.textTertiary, fontSize: 17),
            ),
          ),
        for (final g in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _AlarmCard(group: g, onOpen: () => _openChat(g.first), onOff: () => _turnOff(g)),
          ),
      ],
    );
  }
}

class _AlarmCard extends StatelessWidget {
  final List<ScheduledTask> group;
  final VoidCallback onOpen;
  final VoidCallback onOff;
  const _AlarmCard({required this.group, required this.onOpen, required this.onOff});

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String get _job {
    final p = group.first.prompt;
    final m = RegExp(r'^Task: (.*)$', multiLine: true).firstMatch(p);
    final s = (m?.group(1) ?? group.first.title).trim();
    return s.isEmpty ? 'Long job' : s;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final left = group.where((t) => t.enabled && t.at.isAfter(now)).toList();
    final line = left.isEmpty
        ? 'Last alarm at ${_hm(group.last.at)}'
        : 'Next ${_hm(left.first.at)} · ${left.length} left · until ${_hm(group.last.at)}';
    return SolidCard(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
        child: Row(
          children: [
            Icon(Icons.alarm_rounded, size: 22, color: AppColors.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _job,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 3),
                  Text(line, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
                ],
              ),
            ),
            TextButton(
              onPressed: onOff,
              child: Text('Turn off', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }
}
