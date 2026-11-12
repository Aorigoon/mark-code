import 'package:flutter/material.dart';

import '../agent/state/agent_controller.dart';
import '../chats/chat_history_screen.dart';
import '../chats/chat_options_sheet.dart';
import '../../core/theme/app_colors.dart';
import '../shell/glass_search_bar.dart';
import 'project_service.dart';

/// Inside a project: its own chats as big titles (no project-name heading),
/// with the bottom glass search bar filtering them in place. The project's
/// files show only on the Files page (sidebar), not here.
class ProjectChatsList extends StatefulWidget {
  final Project project;
  final ValueChanged<String> onOpen;
  final VoidCallback onNewChat;

  /// Opens a file (host path) in place. Not used by the list itself any more
  /// (files live on the Files page); kept for the shell's wiring.
  final ValueChanged<String>? onOpenFile;

  const ProjectChatsList({
    super.key,
    required this.project,
    required this.onOpen,
    required this.onNewChat,
    this.onOpenFile,
  });

  @override
  State<ProjectChatsList> createState() => _ProjectChatsListState();
}

class _ProjectChatsListState extends State<ProjectChatsList> with ChatSearchMixin<ProjectChatsList> {
  final _searchCtrl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([agent.store, ProjectNames.instance, agent.server]),
      builder: (context, _) {
        final all = agent.store.rootSessions.where((s) => s.directory == widget.project.guestPath).toList()
          ..sort((a, b) => (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0)));
        final sessions = searchChats(all, _q);
        final searching = _q.trim().isNotEmpty;
        return Stack(children: [
          ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
                0, MediaQuery.paddingOf(context).top + 6, 0, 96 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (all.isEmpty && !agent.store.sessionsLoaded)
                // Not known yet: never claim the project has no chats.
                ChatListStatusLine(agent.server.isRunning ? 'Loading chats…' : 'Starting the engine…')
              else if (all.isEmpty)
                BigTitleRow(title: 'Start the first chat', bright: true, onTap: widget.onNewChat)
              else if (sessions.isEmpty && searching)
                Padding(
                  padding: const EdgeInsets.only(top: 120),
                  child: Center(
                    child: Text('No chats found', style: TextStyle(color: AppColors.textTertiary, fontSize: 17)),
                  ),
                )
              else ...[
                if (!agent.server.isRunning && !searching)
                  const ChatListStatusLine('Starting the engine…', small: true),
                for (var i = 0; i < sessions.length; i++)
                  BigTitleRow(
                    title: sessions[i].title,
                    bright: i == 0,
                    busy: agent.store.isBusy(sessions[i].id),
                    onTap: () => widget.onOpen(sessions[i].id),
                    onLongPress: () => showChatOptionsSheet(context, sessions[i].id, onOpenSession: widget.onOpen),
                  ),
              ],
            ],
          ),
          if (all.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: GlassSearchBar(
                controller: _searchCtrl,
                compact: true,
                hint: 'Search chats',
                onChanged: (q) => setState(() => _q = q),
              ),
            ),
        ]);
      },
    );
  }
}
