import 'package:flutter/material.dart';

import '../shell/home_shell.dart';
import 'project_service.dart';

/// Opens a project inside the home shell (optionally straight into a chat,
/// or a new chat with a prompt typed).
Future<void> openProject(BuildContext context, Project p, {String? sessionId, String? initialText}) async {
  Navigator.of(context).popUntil((r) => r.isFirst);
  HomeShellState.current?.openProject(p, sessionId: sessionId, initialText: initialText);
}

/// Creates a project with no name (it names itself from its first chat).
Future<Project?> createProjectFlow(BuildContext context, {bool open = true}) async {
  try {
    final p = await ProjectService.createUntitled();
    if (open && context.mounted) await openProject(context, p, initialText: '');
    return p;
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    return null;
  }
}
