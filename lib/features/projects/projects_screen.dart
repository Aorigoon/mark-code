import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../agent/state/agent_controller.dart';
import '../chats/chat_history_screen.dart';
import 'project_service.dart';
import 'project_sheets.dart';

/// Projects tab: large Hark-style titles (newest bright, the rest dimmed).
/// "+" in the top bar creates a new project (blank or cloned); long press
/// shows its size with Rename and Delete.
class ProjectsScreen extends StatefulWidget {
  final ValueChanged<Project> onOpen;

  /// Opens a project straight on its files page (long press → Browse files).
  final ValueChanged<Project>? onBrowse;
  const ProjectsScreen({super.key, required this.onOpen, this.onBrowse});

  @override
  State<ProjectsScreen> createState() => ProjectsScreenState();
}

class ProjectsScreenState extends State<ProjectsScreen> {
  String? _error;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    ProjectNames.instance.load();
    reload();
  }

  Future<void> reload() async {
    try {
      await ProjectService.refresh();
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    if (mounted) setState(() => _loaded = true);
  }

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([ProjectService.projects, ProjectNames.instance, agent.store]),
      builder: (context, _) {
        final projects = ProjectService.projects.value;
        if (projects != null) ProjectNames.instance.sync(projects, agent.store.rootSessions);
        return RefreshIndicator(
          onRefresh: reload,
          color: AppColors.textPrimary,
          backgroundColor: AppColors.surfaceHigh,
          child: ListView(
            padding: EdgeInsets.fromLTRB(0, MediaQuery.paddingOf(context).top + 6, 0, 60),
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Text(_error!, style: const TextStyle(color: AppColors.danger)),
                )
              else if (projects == null && !_loaded)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
              else if (projects == null || projects.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 20, 28, 0),
                  child: Text('No projects yet. Tap + and just start talking, the project names itself.',
                      style: TextStyle(color: AppColors.textTertiary, fontSize: 17, height: 1.4)),
                )
              else
                for (var i = 0; i < projects.length; i++)
                  BigTitleRow(
                    title: ProjectNames.instance.display(projects[i]),
                    bright: i == 0,
                    onTap: () => widget.onOpen(projects[i]),
                    onLongPress: () => showProjectSettingsSheet(context, projects[i],
                        onDeleted: reload),
                  ),
            ],
          ),
        );
      },
    );
  }
}
