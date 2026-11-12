import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/simple_sheet.dart';
import '../shell/glass_search_bar.dart';
import 'background_permissions.dart';
import 'schedule_chat_screen.dart';
import 'schedule_editor.dart';
import 'schedule_format.dart';
import 'schedule_store.dart';

export 'schedule_chat_screen.dart' show ScheduleChatScreen;
export 'schedule_editor.dart' show ScheduleEditorScreen;

/// Schedules, like Grok Tasks: prompts Mark runs at a set time, also while
/// the app is closed (exact alarm → background service → headless engine).
///
/// Until every background permission is granted the page shows only the
/// permissions card; once all are allowed it disappears and the list shows.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> with WidgetsBindingObserver {
  final _store = ScheduleStore.instance;
  Timer? _poll;
  final _search = TextEditingController();
  String _query = '';

  /// Null while the first permission check runs.
  bool? _ready;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_changed);
    _store.reload();
    _checkPermissions();
    // Runs are written by the background runner; pick them up while visible.
    _poll = Timer.periodic(const Duration(seconds: 5), (t) {
      _store.reload(); // only rebuilds when a run or task was saved
      if (t.tick % 12 == 0) _changed(); // keeps "Next today 08:00" style labels current
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_changed);
    _poll?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _store.reload();
      _checkPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    bool ready;
    try {
      ready = (await BackgroundStatus.read()).ready;
    } catch (_) {
      ready = false;
    }
    if (mounted && ready != _ready) setState(() => _ready = ready);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _new() async {
    final saved = await Navigator.push<ScheduledTask>(
      context,
      MaterialPageRoute(builder: (_) => const ScheduleEditorScreen()),
    );
    if (saved == null || !mounted) return;
    await _store.upsert(saved);
    if (mounted) _open(saved);
  }

  void _open(ScheduledTask t) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => ScheduleChatScreen(taskId: t.id)));
  }

  /// Long press: edit, pause/resume or delete without opening the schedule.
  Future<void> _menu(ScheduledTask t) async {
    final pick = await showSimpleSheet(
      context,
      title: t.title,
      rows: ['Edit', t.enabled ? 'Pause' : 'Resume', 'Delete'],
      danger: {'Delete'},
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'Edit':
        final saved = await Navigator.push<ScheduledTask>(
          context,
          MaterialPageRoute(builder: (_) => ScheduleEditorScreen(task: t)),
        );
        if (saved != null) await _store.upsert(saved);
      case 'Pause':
        await _store.setEnabled(t.id, false);
      case 'Resume':
        await _store.setEnabled(t.id, true);
      case 'Delete':
        final sure = await showSimpleSheet(context, title: 'Delete "${t.title}"?', rows: ['Delete'], danger: {'Delete'});
        if (sure == 'Delete') await _store.delete(t.id);
    }
  }

  bool _match(ScheduledTask t) {
    final q = _query.trim().toLowerCase();
    return q.isEmpty || t.title.toLowerCase().contains(q) || t.prompt.toLowerCase().contains(q);
  }

  Widget _permissionsOnly() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BackgroundPermissionsCard(
        title: 'Allow Mark to run in the background',
        subtitle: 'Schedules start Linux and the agent at the time you pick, even while Mark is closed.',
        onChanged: (s) {
          if (s.ready != _ready && mounted) setState(() => _ready = s.ready);
        },
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 0),
        child: Text(
          'Mark only wakes up when a schedule is due, then stops again. '
          'Your schedules appear here once everything above is allowed.',
          style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textTertiary),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final ready = _ready;
    if (ready != true) {
      return MuiPage(
        title: 'Schedules',
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          if (ready == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
            )
          else
            _permissionsOnly(),
        ],
      );
    }

    final all = _store.tasks.where((t) => !t.id.startsWith('wake-')).toList()..sort((a, b) => b.created.compareTo(a.created));
    final tasks = all.where(_match).toList();
    return MuiPage(
      title: 'Schedules',
      bottomBar: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: GlassSearchBar(
              controller: _search,
              hint: 'Search schedules',
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SafeArea(
            top: false,
            left: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
              child: Tooltip(
                message: 'New schedule',
                child: GlassPillButton(icon: Icons.add_rounded, label: 'New', compact: true, onTap: _new),
              ),
            ),
          ),
        ],
      ),
      children: [
        if (_store.loaded && all.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 28, 0),
            child: Text(
              'No schedules yet. Tap New and tell Mark what to do and when: '
              'a morning news digest, a weekly backup, a check on a site.',
              style: TextStyle(color: AppColors.textTertiary, fontSize: 17, height: 1.4),
            ),
          )
        else if (all.isNotEmpty && tasks.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 100),
            child: Center(
              child: Text('No schedules found', style: TextStyle(color: AppColors.textTertiary, fontSize: 17)),
            ),
          ),
        for (final t in tasks)
          ScheduleRow(task: t, last: _store.runs[t.id], onTap: () => _open(t), onLongPress: () => _menu(t)),
      ],
    );
  }
}

/// A list entry in the chat-list style: big title, a quiet schedule line,
/// and a small status at the right.
class ScheduleRow extends StatelessWidget {
  final ScheduledTask task;
  final ScheduleRun? last;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const ScheduleRow({super.key, required this.task, required this.last, required this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final run = last;
    final status = !task.enabled ? 'paused' : (run == null ? null : effectiveStatus(run));
    final label = status == null ? null : (status == 'paused' ? 'Paused' : statusLabel(status));
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 22, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      letterSpacing: -0.4,
                      fontWeight: FontWeight.w500,
                      color: task.enabled ? AppColors.textPrimary : AppColors.textPrimary.withValues(alpha: 0.48),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    scheduleSummary(task, run),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: AppColors.textTertiary),
                  ),
                ],
              ),
            ),
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (status == 'running')
                      const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5))
                    else
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: status == 'done' ? AppColors.textSecondary : null,
                          border: status == 'done' ? null : Border.all(color: AppColors.textTertiary, width: 1.2),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Text(label, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
