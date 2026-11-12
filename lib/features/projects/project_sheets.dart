import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/simple_sheet.dart';
import 'project_memory.dart';
import 'project_service.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet;

// ------------------------------------------------------------ rename, delete

/// Asks for a new display name (the folder keeps its name).
Future<void> renameProject(BuildContext context, Project p) async {
  final c = TextEditingController(text: ProjectNames.instance.isUntitled(p) ? '' : ProjectNames.instance.display(p));
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Rename project'),
      content: TextField(
        controller: c,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Project name'),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
      ],
    ),
  );
  c.dispose();
  final n = name?.trim() ?? '';
  if (n.isNotEmpty) await ProjectNames.instance.set(p, n.length > 48 ? n.substring(0, 48) : n);
}

/// Confirms, then deletes the project folder and its saved name.
Future<bool> deleteProject(BuildContext context, Project p) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete project?'),
      content: Text(
        '"${ProjectNames.instance.display(p)}" and every file in its folder will be removed from this phone. '
        'This can\'t be undone.',
        style: TextStyle(color: AppColors.textSecondary, height: 1.4),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await ProjectService.delete(p);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Project deleted')));
    return true;
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
    return false;
  }
}

// ------------------------------------------------------------- new project

/// "+" on the project list: a blank project, a cloned repository or a ZIP.
Future<String?> showNewProjectSheet(BuildContext context) => showSimpleSheet(
      context,
      title: 'New project',
      rows: const ['Start from scratch', 'Clone a repository', 'Upload a ZIP file'],
    );

// -------------------------------------------------------------- settings

/// Project settings (long press on a project in the Projects list): Rename,
/// Instructions (the user's AGENTS.md), Memories (the AI's own
/// `.mui/memories.md`, read-only) and Delete. Same sheet as the chat options.
Future<void> showProjectSettingsSheet(BuildContext context, Project project, {required VoidCallback onDeleted}) async {
  final named = !ProjectNames.instance.isUntitled(project);
  final pick = await showSmokedSheet<String>(
    context,
    builder: (ctx) => SimpleSheetBody(
      title: named ? ProjectNames.instance.display(project) : 'Project settings',
      children: [
        SheetGroup(children: [
          SheetRow('Rename', () => Navigator.pop(ctx, 'rename')),
        ]),
        SheetGroup(children: [
          SheetRow('Instructions', () => Navigator.pop(ctx, 'instructions')),
          SheetRow('Memories', () => Navigator.pop(ctx, 'memories')),
        ]),
        SheetGroup(children: [
          SheetRow('Delete project', () => Navigator.pop(ctx, 'delete'), danger: true),
        ]),
      ],
    ),
  );
  if (!context.mounted || pick == null) return;
  switch (pick) {
    case 'rename':
      await renameProject(context, project);
    case 'instructions':
      await showProjectInstructionsSheet(context, project);
    case 'memories':
      await showProjectMemories(context, project);
    case 'delete':
      if (await deleteProject(context, project)) onDeleted();
  }
}
