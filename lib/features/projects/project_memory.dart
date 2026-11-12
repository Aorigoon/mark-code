import 'package:termoox/core/widgets/back_icon.dart';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/simple_sheet.dart';
import '../../core/widgets/mui_background.dart';
import '../agent/widgets/markdown_text.dart';
import '../shell/top_bar.dart' show GlassBlur;
import 'project_service.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;

/// The two kinds of project memory:
/// - Instructions: the project's AGENTS.md, written by the user. OpenCode
///   loads it into every chat that runs in the project folder.
/// - Memories: `.mui/memories.md`, written by the AI itself (see
///   project_memory_prompt.dart). Shown read-only here.
class ProjectMemory {
  ProjectMemory._();

  static const instructionsFileName = 'AGENTS.md';
  static const memoriesPath = '.mui/memories.md';

  static Future<File> instructionsFile(Project p) async =>
      File('${await ProjectService.hostDir(p)}/$instructionsFileName');

  static Future<File> memoriesFile(Project p) async => File('${await ProjectService.hostDir(p)}/$memoriesPath');
}

// ------------------------------------------------------------ instructions

/// Sheet to write the project's instructions (AGENTS.md). Same container,
/// handle, title and grouped card as the app's other bottom sheets.
Future<void> showProjectInstructionsSheet(BuildContext context, Project project) async {
  final text = TextEditingController();
  try {
    final f = await ProjectMemory.instructionsFile(project);
    if (await f.exists()) text.text = await f.readAsString();
  } catch (_) {}
  if (!context.mounted) return;
  await showSmokedSheet<void>(
    context,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SimpleSheetBody(
        title: 'Instructions',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
            child: Text(
              'Mark reads these instructions in every chat of this project.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary),
            ),
          ),
          Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.45),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: SheetLook.cardDecoration(ctx, radius: 18),
            child: TextField(
              controller: text,
              minLines: 8,
              maxLines: null,
              style: TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.45, color: AppColors.textPrimary),
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: 'Goals, rules, stack, style: anything Mark should always follow in this project…',
              ),
            ),
          ),
          const SizedBox(height: 4),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: AppColors.textPrimary,
              foregroundColor: AppColors.background,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onPressed: () async {
              try {
                final f = await ProjectMemory.instructionsFile(project);
                await f.writeAsString(text.text);
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(content: Text('Could not save: $e')));
                }
              }
            },
            child: const Text('Save', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    ),
  );
  text.dispose();
}

// ---------------------------------------------------------------- memories

/// Opens the AI's own memory file read-only.
Future<void> showProjectMemories(BuildContext context, Project project) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => ProjectMemoriesScreen(project: project)));

/// Read-only view of `.mui/memories.md`, rendered like a chat message.
class ProjectMemoriesScreen extends StatefulWidget {
  final Project project;
  const ProjectMemoriesScreen({super.key, required this.project});

  @override
  State<ProjectMemoriesScreen> createState() => _ProjectMemoriesScreenState();
}

class _ProjectMemoriesScreenState extends State<ProjectMemoriesScreen> {
  late final Future<String?> _text = _load();

  Future<String?> _load() async {
    try {
      final f = await ProjectMemory.memoriesFile(widget.project);
      if (!await f.exists()) return null;
      final s = await f.readAsString();
      return s.trim().isEmpty ? null : s;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MuiBackground(
        child: FutureBuilder<String?>(
          future: _text,
          builder: (context, snap) {
            final done = snap.connectionState == ConnectionState.done;
            final text = snap.data;
            return ListView(
              padding: EdgeInsets.fromLTRB(16, top + 10, 16, 48),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _BackPill(onTap: () => Navigator.pop(context)),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Memories',
                    style: TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      letterSpacing: -0.4,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                  child: Text(
                    ProjectMemory.memoriesPath,
                    style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
                  ),
                ),
                const SizedBox(height: 14),
                if (!done)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                else if (text == null)
                  Container(
                    decoration: ChatCodeStyle.decoration(),
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'No memories yet. Mark writes here as it works in this project.',
                      style: TextStyle(fontSize: 14.5, color: AppColors.textSecondary, height: 1.4),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: MarkdownText(text: text),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BackPill extends StatelessWidget {
  final VoidCallback onTap;
  const _BackPill({required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Back',
    child: GlassBlur(
      radius: 18,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MarkBackIcon(size: 19, color: AppColors.textPrimary),
                const SizedBox(width: 6),
                Text(
                  'Back',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
