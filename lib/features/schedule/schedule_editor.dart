import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/simple_sheet.dart';
import '../projects/project_service.dart';
import '../shell/glass_search_bar.dart';
import 'schedule_store.dart';

/// New schedule (or edit one): a name, what Mark should do, and when.
/// Pops the [ScheduledTask] to save; the caller stores it (which also arms
/// the native alarm).
class ScheduleEditorScreen extends StatefulWidget {
  final ScheduledTask? task;
  const ScheduleEditorScreen({super.key, this.task});

  @override
  State<ScheduleEditorScreen> createState() => _ScheduleEditorScreenState();
}

class _ScheduleEditorScreenState extends State<ScheduleEditorScreen> {
  late final _title = TextEditingController(text: widget.task?.title ?? '');
  late final _prompt = TextEditingController(text: widget.task?.prompt ?? '');
  late ScheduleKind _kind = widget.task?.kind ?? ScheduleKind.daily;
  late DateTime _at = widget.task?.at ?? _defaultTime();
  late Set<int> _days = {...?widget.task?.weekdays};
  late String? _project = widget.task?.projectDir;

  static DateTime _defaultTime() {
    final n = DateTime.now().add(const Duration(hours: 1));
    return DateTime(n.year, n.month, n.day, n.hour);
  }

  @override
  void initState() {
    super.initState();
    if (_days.isEmpty) _days = {DateTime.now().weekday};
  }

  @override
  void dispose() {
    _title.dispose();
    _prompt.dispose();
    super.dispose();
  }

  String get _projectLabel => _project == null ? 'None' : _project!.split('/').last;

  Future<void> _pickProject() async {
    List<Project> projects = const [];
    try {
      projects = await ProjectService.list();
    } catch (_) {}
    if (!mounted) return;
    final names = {for (final p in projects) ProjectNames.instance.display(p): p.guestPath};
    final pick = await showSimpleSheet(context, title: 'Project', rows: ['None', ...names.keys]);
    if (pick == null) return;
    setState(() => _project = pick == 'None' ? null : names[pick]);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _at.isBefore(now) ? now : _at,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (d != null) setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t != null) setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute));
  }

  void _save() {
    final prompt = _prompt.text.trim();
    String? error;
    if (prompt.isEmpty) error = 'Write what Mark should do.';
    if (_kind == ScheduleKind.weekly && _days.isEmpty) error = 'Pick at least one day.';
    if (_kind == ScheduleKind.once && !_at.isAfter(DateTime.now())) error = 'Pick a time in the future.';
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    final title = _title.text.trim().isNotEmpty
        ? _title.text.trim()
        : (prompt.length > 40 ? '${prompt.substring(0, 40)}…' : prompt);
    final base =
        widget.task ??
        ScheduledTask(
          id: ScheduleStore.newId(),
          title: title,
          prompt: prompt,
          kind: _kind,
          at: _at,
          created: DateTime.now(),
        );
    Navigator.pop(
      context,
      base.copyWith(
        title: title,
        prompt: prompt,
        kind: _kind,
        at: _at,
        weekdays: _kind == ScheduleKind.weekly ? _days : const {},
        projectDir: _project,
        clearProject: _project == null,
        enabled: widget.task == null ? true : null,
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500),
    ),
  );

  /// Monochrome segmented control: Once / Daily / Weekly.
  Widget _repeat() {
    final light = AppColors.light;
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (final k in ScheduleKind.values)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _kind = k),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _kind == k ? (light ? const Color(0xFF141416) : const Color(0xFFF4F4F6)) : null,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    switch (k) {
                      ScheduleKind.once => 'Once',
                      ScheduleKind.daily => 'Daily',
                      ScheduleKind.weekly => 'Weekly',
                    },
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _kind == k ? (light ? Colors.white : const Color(0xFF111114)) : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _weekdays() {
    final light = AppColors.light;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var d = 1; d <= 7; d++)
            GestureDetector(
              onTap: () => setState(() => _days.contains(d) ? _days.remove(d) : _days.add(d)),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _days.contains(d)
                      ? (light ? const Color(0xFF141416) : const Color(0xFFF4F4F6))
                      : AppColors.ink.withValues(alpha: 0.06),
                ),
                child: Text(
                  ScheduledTask.dayNames[d - 1].substring(0, 2),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _days.contains(d)
                        ? (light ? Colors.white : const Color(0xFF111114))
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final editing = widget.task != null;
    return MuiPage(
      title: editing ? 'Edit schedule' : 'New schedule',
      actions: [GlassBarAction(label: editing ? 'Save' : 'Create', onTap: _save)],
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        _label('Name'),
        TextField(
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Morning news digest'),
        ),
        const SizedBox(height: 18),
        _label('What should Mark do?'),
        TextField(
          controller: _prompt,
          minLines: 4,
          maxLines: 10,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Summarize the top 5 tech news stories of today and save them to news.md',
          ),
        ),
        const SizedBox(height: 22),
        _label('Repeat'),
        _repeat(),
        if (_kind == ScheduleKind.weekly) _weekdays(),
        const SizedBox(height: 16),
        SettingsGroup(
          margin: const EdgeInsets.only(bottom: 12),
          children: [
            if (_kind == ScheduleKind.once)
              SettingsRow(
                icon: Icons.event_outlined,
                label: 'Date',
                value: '${_at.year}-${two(_at.month)}-${two(_at.day)}',
                onTap: _pickDate,
              ),
            SettingsRow(
              icon: Icons.schedule_rounded,
              label: 'Time',
              value: '${two(_at.hour)}:${two(_at.minute)}',
              onTap: _pickTime,
            ),
            SettingsRow(icon: Icons.folder_outlined, label: 'Project', value: _projectLabel, onTap: _pickProject),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'At this time Mark wakes up in the background, runs the instructions in this schedule\'s chat '
            'and notifies you with the result.',
            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textTertiary),
          ),
        ),
      ],
    );
  }
}
