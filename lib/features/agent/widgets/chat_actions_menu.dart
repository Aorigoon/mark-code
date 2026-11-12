import 'package:flutter/material.dart';

import '../state/agent_controller.dart';
import 'diff_sheet.dart';
import 'text_prompt_dialog.dart';

enum _Action { summarize, fork, revert, unrevert, abort, diff, rename }

/// Overflow menu: summarize, fork, revert/unrevert, abort, view diff, rename.
class ChatActionsMenu extends StatelessWidget {
  final String sessionId;
  final ValueChanged<String>? onOpenSession;
  const ChatActionsMenu({super.key, required this.sessionId, this.onOpenSession});

  Future<void> _run(BuildContext context, _Action a) async {
    final agent = AgentController.instance;
    final messenger = ScaffoldMessenger.of(context);
    void toast(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
    switch (a) {
      case _Action.summarize:
        toast('Summarizing…');
        if (await agent.summarize(sessionId)) toast('Chat summarized');
      case _Action.fork:
        final s = await agent.fork(sessionId);
        if (s != null) onOpenSession?.call(s.id);
      case _Action.revert:
        await agent.revertLast(sessionId);
        toast('Last message reverted');
      case _Action.unrevert:
        await agent.unrevert(sessionId);
      case _Action.abort:
        await agent.abort(sessionId);
      case _Action.diff:
        if (context.mounted) await showDiffSheet(context, sessionId);
      case _Action.rename:
        final current = agent.store.session(sessionId)?.title ?? '';
        if (!context.mounted) return;
        final t = await showTextPromptDialog(context, title: 'Rename chat', initial: current);
        if (t != null && t.trim().isNotEmpty) await agent.renameSession(sessionId, t.trim());
    }
    if (agent.lastError != null) toast(agent.lastError!);
  }

  @override
  Widget build(BuildContext context) {
    final store = AgentController.instance.store;
    final reverted = store.session(sessionId)?.revertMessageId != null;
    final busy = store.isBusy(sessionId);
    return PopupMenuButton<_Action>(
      onSelected: (a) => _run(context, a),
      itemBuilder: (_) => [
        const PopupMenuItem(value: _Action.diff, child: ListTile(leading: Icon(Icons.difference_outlined), title: Text('View diff'))),
        const PopupMenuItem(value: _Action.summarize, child: ListTile(leading: Icon(Icons.compress), title: Text('Summarize'))),
        const PopupMenuItem(value: _Action.fork, child: ListTile(leading: Icon(Icons.call_split), title: Text('Fork'))),
        reverted
            ? const PopupMenuItem(value: _Action.unrevert, child: ListTile(leading: Icon(Icons.redo), title: Text('Unrevert')))
            : const PopupMenuItem(value: _Action.revert, child: ListTile(leading: Icon(Icons.undo), title: Text('Revert last'))),
        if (busy)
          const PopupMenuItem(value: _Action.abort, child: ListTile(leading: Icon(Icons.stop_circle_outlined), title: Text('Abort'))),
        const PopupMenuItem(value: _Action.rename, child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Rename'))),
      ],
    );
  }
}
