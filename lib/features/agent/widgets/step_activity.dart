part of 'step_ui.dart';

// Activity chip, tasks popup and sub-agent rows.

// ---------------------------------------------------------------- activity chip

/// What the chip above the composer reads: the sub-agents (task tool calls)
/// of the current reply and the newest todo list.
class ActivitySnapshot {
  final List<OcToolPart> agents;
  final List<Json> todos;

  /// Whether the task list is worth showing (running, or items still open).
  final bool showTasks;

  /// A reply is running but no task list or sub-agent exists yet.
  final bool working;
  const ActivitySnapshot(
      {this.agents = const [], this.todos = const [], this.showTasks = false, this.working = false});

  int get runningAgents => agents.where((a) => a.isActive).length;
  int get doneTasks => todos.where((t) => asString(t['status']) == 'completed').length;
  bool get hasAgents => agents.isNotEmpty;
  bool get hasTasks => showTasks && todos.isNotEmpty;

  /// The chip shows while a sub-agent runs or the task list is shown.
  bool get visible => runningAgents > 0 || hasTasks || justWorking;

  /// Only the plain "Working" chip (nothing to open yet).
  bool get justWorking => working && runningAgents == 0 && !hasTasks;

  /// Identifies what the chip shows: the task list's items (not their
  /// status) and the sub-agent calls. "Hide" remembers it, so the chip comes
  /// back only when a new task list or agent starts.
  String get signature => [
        ...todos.map((t) => asString(t['content'])),
        '|',
        ...agents.map((a) => a.callId.isEmpty ? a.id : a.callId),
      ].join('\u0001');
}

/// Chats whose activity chip the user hid, per session, with what it showed
/// then (see [ActivitySnapshot.signature]). Kept in shared preferences.
class ActivityChipHidden extends ChangeNotifier {
  ActivityChipHidden._();
  static final instance = ActivityChipHidden._();
  static const _key = 'mui_hidden_activity_v1';

  final Map<String, String> _hidden = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) {
        _hidden.addAll((jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v')));
        notifyListeners();
      }
    } catch (_) {}
  }

  bool isHidden(String sessionId, ActivitySnapshot s) => _hidden[sessionId] == s.signature;

  Future<void> hide(String sessionId, ActivitySnapshot s) async {
    _hidden[sessionId] = s.signature;
    notifyListeners();
    try {
      // Keep the newest 200 chats.
      while (_hidden.length > 200) {
        _hidden.remove(_hidden.keys.first);
      }
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(_hidden));
    } catch (_) {}
  }
}

/// Short title of a sub-agent call: its description, else its prompt.
String agentTitle(OcToolPart t) {
  final d = asString(t.input['description']).trim();
  if (d.isNotEmpty) return d;
  final p = asString(t.input['prompt']).trim().split('\n').first;
  return p.isEmpty ? 'Sub agent' : p;
}

/// One floating chip above the composer for everything running: "2 agents"
/// (with a spinner), "Tasks 3/5", or both: "2 agents · 3/5". Tapping it pops
/// a panel up from the chip (scale + fade) with Agents and Tasks sections.
class TasksChip extends StatelessWidget {
  final ActivitySnapshot snapshot;
  final bool active;
  final Listenable listenable;
  final ActivitySnapshot Function() read;

  /// Opens a sub-agent's full page (the popup closes first).
  final void Function(OcToolPart task)? onOpenAgent;

  /// "Hide" in the popup: hides the chip until new work starts.
  final VoidCallback? onHide;
  final double bottomGap;
  const TasksChip({
    super.key,
    required this.snapshot,
    required this.active,
    required this.listenable,
    required this.read,
    this.onOpenAgent,
    this.onHide,
    this.bottomGap = 160,
  });

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    if (!s.visible) return const SizedBox.shrink();
    final todos = s.todos;
    final done = s.doneTasks;
    final running = s.runningAgents;
    final finished = s.hasTasks && done == todos.length && running == 0;
    final Widget lead = running > 0 || s.justWorking
        ? CircularProgressIndicator(strokeWidth: 2.2, color: AppColors.textPrimary)
        : TweenAnimationBuilder<double>(
            tween: Tween(end: todos.isEmpty ? 0 : done / todos.length),
            duration: const Duration(milliseconds: 400),
            builder: (_, v, _) => CircularProgressIndicator(
              value: v,
              strokeWidth: 2.4,
              color: finished ? AppColors.success : AppColors.textPrimary,
              backgroundColor: AppColors.ink.withValues(alpha: 0.10),
            ),
          );
    final label = running > 0
        ? (running == 1 ? '1 agent' : '$running agents')
        : s.justWorking
            ? 'Working'
            : (finished ? 'Tasks done' : 'Tasks');
    final count = s.hasTasks ? (running > 0 ? ' · $done/${todos.length}' : '$done/${todos.length}') : null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: AppColors.surface,
          elevation: 3,
          shadowColor: Colors.black26,
          shape: StadiumBorder(side: BorderSide(color: AppColors.ink.withValues(alpha: 0.08))),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: s.justWorking
                ? null
                : () => showTasksPopup(context,
                listenable: listenable,
                read: read,
                active: active,
                bottomGap: bottomGap,
                onOpenAgent: onOpenAgent,
                onHide: onHide),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: running > 0 || s.justWorking ? 15 : 18, height: running > 0 || s.justWorking ? 15 : 18, child: lead),
                const SizedBox(width: 8),
                Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                if (count != null) ...[
                  if (running == 0) const SizedBox(width: 6),
                  Text(count, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The chip's popup: "Agents" (each sub-agent with its status; tap opens its
/// page) above "Tasks" (the checklist). Empty sections are hidden.
Future<void> showTasksPopup(
  BuildContext context, {
  required Listenable listenable,
  required ActivitySnapshot Function() read,
  required bool active,
  double bottomGap = 160,
  void Function(OcToolPart task)? onOpenAgent,
  VoidCallback? onHide,
}) {
  return showGeneralDialog(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Activity',
    barrierColor: Colors.black.withValues(alpha: 0.18),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (ctx, _, _) => SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, bottomGap),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 380, maxHeight: MediaQuery.sizeOf(ctx).height * 0.55),
            child: Material(
              color: AppColors.surface,
              elevation: 8,
              shadowColor: Colors.black38,
              borderRadius: BorderRadius.circular(24),
              child: ListenableBuilder(
                listenable: listenable,
                builder: (ctx, _) {
                  final s = read();
                  final todos = s.todos;
                  final done = s.doneTasks;
                  final running = s.runningAgents;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (s.hasAgents) ...[
                        _PopupHeader(
                          icon: Icons.smart_toy_outlined,
                          title: 'Agents',
                          trailing: running > 0 ? '$running running' : 'Done',
                        ),
                        const SizedBox(height: 6),
                        for (final a in s.agents)
                          _AgentRow(
                            task: a,
                            onTap: onOpenAgent == null
                                ? null
                                : () {
                                    Navigator.of(ctx).pop();
                                    onOpenAgent(a);
                                  },
                          ),
                      ],
                      if (s.hasAgents && s.hasTasks)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Divider(height: 1, thickness: 0.6, color: AppColors.ink.withValues(alpha: 0.08)),
                        ),
                      if (s.hasTasks) ...[
                        _PopupHeader(icon: Icons.checklist_rounded, title: 'Tasks', trailing: '$done of ${todos.length}'),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: todos.isEmpty ? 0 : done / todos.length,
                            minHeight: 4,
                            color: AppColors.textPrimary,
                            backgroundColor: AppColors.ink.withValues(alpha: 0.08),
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final t in todos) _TaskRow(todo: t, active: active),
                      ],
                      if (!s.hasAgents && !s.hasTasks)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text('Nothing running', style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
                        ),
                      if (onHide != null)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.textSecondary,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            icon: const Icon(Icons.visibility_off_outlined, size: 16),
                            label: const Text('Hide', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              onHide();
                            },
                          ),
                        ),
                    ]),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, a, _, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(c), alignment: Alignment.bottomCenter, child: child),
      );
    },
  );
}

class _PopupHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String trailing;
  const _PopupHeader({required this.icon, required this.title, required this.trailing});

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, size: 19, color: AppColors.textPrimary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ),
        Text(trailing, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
      ]);
}

/// A sub-agent in the popup: status, title, kind · status, chevron.
class _AgentRow extends StatelessWidget {
  final OcToolPart task;
  final VoidCallback? onTap;
  const _AgentRow({required this.task, this.onTap});

  @override
  Widget build(BuildContext context) {
    final status = switch (task.status) {
      ToolStatus.pending => 'Starting',
      ToolStatus.running => 'Running',
      ToolStatus.completed => 'Done',
      ToolStatus.error => 'Failed',
    };
    final kind = asString(task.input['subagent_type']).trim();
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          SizedBox(
            width: 20,
            height: 20,
            child: Center(
              child: switch (task.status) {
                ToolStatus.pending || ToolStatus.running => SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 1.8, color: AppColors.textPrimary),
                  ),
                ToolStatus.completed => Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(color: AppColors.textPrimary, shape: BoxShape.circle),
                    child: Icon(Icons.check_rounded, size: 14, color: AppColors.background),
                  ),
                ToolStatus.error => Icon(Icons.error_outline_rounded, size: 19, color: AppColors.textSecondary),
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Shimmer(
                enabled: task.isActive,
                child: Text(agentTitle(task),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
              ),
              const SizedBox(height: 1),
              Text(kind.isEmpty ? status : '${kind[0].toUpperCase()}${kind.substring(1)} · $status',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
            ]),
          ),
          if (onTap != null) Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
        ]),
      ),
    );
  }
}
