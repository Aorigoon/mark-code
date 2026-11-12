import 'package:flutter/material.dart';

import '../../../core/widgets/glass.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import '../state/agent_controller.dart';
import '../state/session_store.dart';
import 'tool_call_card.dart';
import 'sub_agent_page.dart';

/// Draggable sheet listing each sub-agent ("helper") with its live work.
Future<void> showHelpersSheet(BuildContext context, String sessionId) {
  return showSmokedSheet<void>(context, builder: (_) => _HelpersSheet(sessionId: sessionId));
}

class _HelpersSheet extends StatefulWidget {
  final String sessionId;
  const _HelpersSheet({required this.sessionId});

  @override
  State<_HelpersSheet> createState() => _HelpersSheetState();
}

class _HelpersSheetState extends State<_HelpersSheet> {
  final _agent = AgentController.instance;

  @override
  void initState() {
    super.initState();
    _loadChildren();
  }

  Future<void> _loadChildren() async {
    try {
      final kids = await _agent.client.children(widget.sessionId);
      for (final k in kids) {
        _agent.store.upsertSession(k);
        if (!_agent.store.hasMessages(k.id)) await _agent.loadMessages(k.id);
      }
    } catch (_) {
      // Older servers may not expose /children; live events still fill in.
    }
  }

  /// Resolve the child session for task #[index]: metadata first, then order.
  String? _childFor(OcToolPart task, int index) {
    final id = task.childSessionId;
    if (id != null) return id;
    final kids = _agent.store.childrenOf(widget.sessionId);
    return index < kids.length ? kids[index].id : null;
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListenableBuilder(
        listenable: _agent.store,
        builder: (context, _) {
          final tasks = taskParts(_agent.store, widget.sessionId);
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
                child: Text('Sub agents', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              ),
              for (var i = 0; i < tasks.length; i++) _HelperTile(task: tasks[i], childSessionId: _childFor(tasks[i], i)),
            ],
          );
        },
      ),
    );
  }
}

class _HelperTile extends StatelessWidget {
  final OcToolPart task;
  final String? childSessionId;
  const _HelperTile({required this.task, required this.childSessionId});

  @override
  Widget build(BuildContext context) {
    final store = AgentController.instance.store;
    final steps = childSessionId == null
        ? 0
        : [for (final e in store.messages(childSessionId!)) if (e.info.isAssistant) ...e.parts].whereType<OcToolPart>().length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SheetPanel(
        child: InkWell(
          onTap: () {
            openSubAgentPage(context, task, childId: childSessionId);
            // Close the sheet so the page shows under the top bar.
            Navigator.of(context).maybePop();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              SizedBox(width: 24, child: Center(child: toolStatusIcon(task.status))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(asString(task.input['description'], 'Task'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text('${asString(task.input['subagent_type'], 'Sub agent')} · $steps steps',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
            ]),
          ),
        ),
      ),
    );
  }
}

/// All `task` tool parts (background child-session runs) in a session, in order.
List<OcToolPart> taskParts(SessionStore store, String sessionId) => [
      for (final e in store.messages(sessionId))
        for (final p in e.parts)
          if (p is OcToolPart && p.isTask) p,
    ];
