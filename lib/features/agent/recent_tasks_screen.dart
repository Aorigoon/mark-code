import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/opencode/models/models.dart';
import '../../services/workspace_service.dart';
import '../projects/project_chat_screen.dart';
import '../projects/project_service.dart';
import '../shared_time.dart';
import 'state/agent_controller.dart';

/// Opens the Recent tasks page; a picked task opens in the home chat or in
/// its project.
Future<void> showRecentTasks(BuildContext context, {required ValueChanged<String> onHomeChat}) async {
  final s = await Navigator.push<OcSession>(context, MaterialPageRoute(builder: (_) => const RecentTasksScreen()));
  if (s == null || !context.mounted) return;
  final project = projectNameOf(s.directory);
  if (project == null) {
    onHomeChat(s.id);
  } else {
    await openProject(context, Project(project, s.directory, null), sessionId: s.id);
  }
}

/// Project folder name for a session directory, or null for home chats.
String? projectNameOf(String dir) {
  const root = '${WorkspaceService.projectsRoot}/';
  if (!dir.startsWith(root)) return null;
  final rest = dir.substring(root.length);
  return rest.isEmpty ? null : rest.split('/').first;
}

/// Every task (root chat) across home and projects, newest first.
class RecentTasksScreen extends StatelessWidget {
  const RecentTasksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    return MuiPage(
      title: 'Recent tasks',
      body: ListenableBuilder(
        listenable: agent.store,
        builder: (context, _) {
          final sessions = agent.store.rootSessions;
          if (sessions.isEmpty) {
            return const EmptyHint(icon: Icons.history_rounded, text: 'No tasks yet. Start a chat and it shows up here.');
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
            itemCount: sessions.length,
            separatorBuilder: (_, _) => const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Divider(height: 0.6),
            ),
            itemBuilder: (context, i) {
              final s = sessions[i];
              final busy = agent.store.isBusy(s.id);
              final error = agent.store.realErrorFor(s.id) != null;
              return InkWell(
                onTap: () => Navigator.pop(context, s),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 4),
                        Row(children: [
                          Icon(projectNameOf(s.directory) == null ? Icons.chat_bubble_outline_rounded : Icons.folder_outlined,
                              size: 13, color: AppColors.textTertiary),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              '${projectNameOf(s.directory) ?? 'Chats'} · ${timeAgo(s.updated)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
                            ),
                          ),
                        ]),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Tooltip(
                      message: busy ? 'Running' : (error ? 'Failed' : 'Done'),
                      child: StatusDot(
                        color: busy ? AppColors.warning : (error ? AppColors.danger : AppColors.success),
                        size: 8,
                      ),
                    ),
                  ]),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
