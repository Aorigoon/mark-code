import '../../../core/brand.dart';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import 'helpers_sheet.dart';

IconData toolIcon(String tool) => switch (tool) {
      'bash' => Icons.terminal_rounded,
      'read' => Icons.description_outlined,
      'write' || 'edit' || 'apply_patch' || 'patch' => Icons.edit_outlined,
      'glob' || 'grep' || 'list' => Icons.search_rounded,
      'webfetch' || 'websearch' => Icons.public_rounded,
      'wikipedia' => Icons.menu_book_rounded,
      'todowrite' || 'todoread' => Icons.checklist_rounded,
      'task' => Icons.auto_awesome_outlined,
      'skill' => Icons.auto_awesome_outlined,
      _ => Icons.extension_outlined,
    };

/// Human label for a tool call ("Ran a command", "Edited a file", ...).
String toolLabel(String tool, bool done) => switch (tool) {
      'bash' => done ? 'Ran a command' : 'Running a command',
      'read' => done ? 'Read a file' : 'Reading a file',
      'write' => done ? 'Created a file' : 'Creating a file',
      'edit' || 'apply_patch' || 'patch' => done ? 'Edited a file' : 'Editing a file',
      'glob' || 'list' => done ? 'Looked through files' : 'Looking through files',
      'grep' => done ? 'Searched the code' : 'Searching the code',
      'websearch' => done ? 'Searched the web' : 'Searching the web',
      'webfetch' => done ? 'Read a web page' : 'Reading a web page',
      'wikipedia' => done ? 'Searched Wikipedia' : 'Searching Wikipedia',
      'todowrite' || 'todoread' => 'Updated the plan',
      'skill' => done ? 'Used a skill' : 'Using a skill',
      _ => tool,
    };

Widget toolStatusIcon(ToolStatus s) => switch (s) {
      ToolStatus.pending || ToolStatus.running =>
        SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6, color: AppColors.accent)),
      ToolStatus.completed => Icon(Icons.check_rounded, size: 16, color: AppColors.textTertiary),
      ToolStatus.error => const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.danger),
    };

/// Compact, collapsible card for one tool call.
class ToolCallCard extends StatefulWidget {
  final OcToolPart part;
  const ToolCallCard({super.key, required this.part});

  @override
  State<ToolCallCard> createState() => _ToolCallCardState();
}

class _ToolCallCardState extends State<ToolCallCard> {
  bool _open = false;

  String get _summary {
    final p = widget.part;
    final i = p.input;
    final v = i['command'] ?? i['filePath'] ?? i['path'] ?? i['pattern'] ?? i['query'] ?? i['url'] ?? i['description'];
    return brandLog(p.title ?? v?.toString() ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.part;
    final body = brandLog(p.error ?? p.output ?? '');
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 0.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(children: [
                Icon(toolIcon(p.tool), size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Text(toolLabel(p.tool, !p.isActive),
                    style: TextStyle(fontWeight: FontWeight.w500, fontSize: 13.5, color: AppColors.textPrimary)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary, fontFamily: 'monospace')),
                ),
                const SizedBox(width: 6),
                toolStatusIcon(p.status),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: AppColors.textTertiary),
              ]),
            ),
          ),
          if (_open) ...[
            const Divider(height: 1),
            _Mono(label: 'Input', text: const JsonEncoder.withIndent('  ').convert(p.input)),
            if (body.isNotEmpty) _Mono(label: p.error != null ? 'Error' : 'Output', text: body),
          ],
        ],
      ),
    );
  }
}

class _Mono extends StatelessWidget {
  final String label;
  final String text;
  const _Mono({required this.label, required this.text});

  @override
  Widget build(BuildContext context) {
    final clipped = text.length > 6000 ? '${text.substring(0, 6000)}\n… (${text.length} chars)' : text;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(clipped, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ),
      ]),
    );
  }
}

/// Neutral "Working…" chip for background (child session) work; opens details.
class WorkingChip extends StatelessWidget {
  final OcToolPart part;
  const WorkingChip({super.key, required this.part});

  @override
  Widget build(BuildContext context) {
    final desc = asString(part.input['description']);
    final label = part.isActive ? 'Working…' : 'Done';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: AppColors.surface,
        shape: StadiumBorder(side: BorderSide(color: AppColors.border.withValues(alpha: 0.8), width: 0.6)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => showHelpersSheet(context, part.sessionId),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              toolStatusIcon(part.status),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
              if (desc.isNotEmpty) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(desc,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                ),
              ],
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.textTertiary),
            ]),
          ),
        ),
      ),
    );
  }
}
