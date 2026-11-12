part of 'step_ui.dart';

// Plan checklist (todowrite) card.

// ---------------------------------------------------------------- plan checklist

/// Task list written by the agent (todowrite): a soft card with a progress
/// line and a tick for each finished task. Folds away once everything is done.
class PlanChecklist extends StatefulWidget {
  final List<Json> todos;
  final bool active;
  const PlanChecklist({super.key, required this.todos, this.active = false});

  static List<Json> todosOf(OcToolPart p) =>
      asList(p.input['todos']).map(asJson).where((t) => asString(t['content']).isNotEmpty).toList();

  @override
  State<PlanChecklist> createState() => _PlanChecklistState();
}

class _PlanChecklistState extends State<PlanChecklist> {
  bool? _open;

  @override
  Widget build(BuildContext context) {
    final todos = widget.todos;
    final done = todos.where((t) => asString(t['status']) == 'completed').length;
    final finished = todos.every((t) => const {'completed', 'cancelled'}.contains(asString(t['status'])));
    final open = _open ?? !finished;
    final progress = todos.isEmpty ? 0.0 : done / todos.length;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.ink.withValues(alpha: 0.07)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => setState(() => _open = !open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(finished ? Icons.task_alt_rounded : Icons.checklist_rounded,
                    size: 19, color: finished ? AppColors.success : AppColors.textPrimary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(finished ? 'All tasks done' : 'Tasks',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                ),
                Text('$done of ${todos.length}', style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(Icons.expand_more_rounded, size: 20, color: AppColors.textTertiary),
                ),
              ]),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: progress),
                  duration: const Duration(milliseconds: 400),
                  builder: (_, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 4,
                    color: finished ? AppColors.success : AppColors.textPrimary,
                    backgroundColor: AppColors.ink.withValues(alpha: 0.08),
                  ),
                ),
              ),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: !open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Column(children: [
                    for (final t in todos) _TaskRow(todo: t, active: widget.active),
                  ]),
                ),
        ),
      ]),
    );
  }
}

class _TaskRow extends StatelessWidget {
  final Json todo;
  final bool active;
  const _TaskRow({required this.todo, required this.active});

  @override
  Widget build(BuildContext context) {
    final status = asString(todo['status']);
    final running = status == 'in_progress' && active;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
          child: SizedBox(
            key: ValueKey(status),
            width: 20,
            height: 20,
            child: switch (status) {
              'completed' => Container(
                  decoration: const BoxDecoration(color: AppColors.success, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                ),
              'in_progress' when running =>
                const Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 1.8)),
              'cancelled' => Icon(Icons.remove_circle_outline_rounded, size: 20, color: AppColors.textTertiary),
              _ => Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.ink.withValues(alpha: 0.28), width: 1.5),
                  ),
                ),
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Shimmer(
            enabled: running,
            child: Text(asString(todo['content']),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.35,
                  color: status == 'completed' || status == 'cancelled' ? AppColors.textSecondary : AppColors.textPrimary,
                  decoration: status == 'cancelled' ? TextDecoration.lineThrough : null,
                )),
          ),
        ),
      ]),
    );
  }
}
