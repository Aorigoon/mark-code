import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/opencode/models/models.dart';
import '../agent/state/agent_controller.dart';
import '../agent/widgets/step_ui.dart';
import '../shared_time.dart';
import '../../core/widgets/simple_sheet.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;

/// Numbers for one chat, read from its OpenCode messages and tool parts.
class ChatStats {
  final List<OcToolPart> commands;
  final Set<String> created;
  final Set<String> edited;
  final int pagesViewed;
  final List<String> pages;
  final int searches;
  final int subAgents;
  final int tokens;
  final double cost;
  final Duration worked;
  final DateTime? createdAt;

  const ChatStats({
    required this.commands,
    required this.created,
    required this.edited,
    required this.pagesViewed,
    required this.pages,
    required this.searches,
    required this.subAgents,
    required this.tokens,
    required this.cost,
    required this.worked,
    required this.createdAt,
  });

  static ChatStats of(String sessionId) {
    final store = AgentController.instance.store;
    final entries = store.messages(sessionId);
    final commands = <OcToolPart>[];
    final created = <String>{};
    final edited = <String>{};
    final pageList = <String>[];
    var pages = 0, searches = 0, subs = 0, tokens = 0;
    var cost = 0.0;
    var worked = Duration.zero;
    for (final e in entries) {
      final i = e.info;
      if (i.isAssistant) {
        tokens += i.tokens.contextTokens;
        cost += i.cost;
        if (i.created != null && i.completed != null) worked += i.completed!.difference(i.created!);
      }
      for (final p in e.parts) {
        if (p is! OcToolPart) continue;
        final path = (p.input['filePath'] ?? p.input['path'] ?? '').toString();
        switch (p.tool) {
          case 'bash':
            commands.add(p);
          case 'write':
            if (path.isNotEmpty) created.add(path);
          case 'edit' || 'multiedit':
            if (path.isNotEmpty && !created.contains(path)) edited.add(path);
          case 'webfetch':
            pages++;
            pageList.add((p.input['url'] ?? '').toString());
          case 'websearch':
            searches++;
            pageList.add('Search: ${p.input['query'] ?? ''}');
          case 'task':
            subs++;
        }
      }
    }
    return ChatStats(
      commands: commands,
      created: created,
      edited: edited,
      pagesViewed: pages,
      pages: pageList,
      searches: searches,
      subAgents: subs,
      tokens: tokens,
      cost: cost,
      worked: worked,
      createdAt: store.session(sessionId)?.created ?? (entries.isEmpty ? null : entries.first.info.created),
    );
  }

  /// Every file the agent wrote or edited, newest list order.
  List<String> get files => [...created, ...edited];
}

String _compact(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(1)}M'
    : n >= 1000
        ? '${(n / 1000).toStringAsFixed(1)}k'
        : '$n';

/// All details: plain rows, no icons. Rows with a list open it in a sheet.
Future<void> showChatStatsSheet(BuildContext context, String sessionId) {
  final title = AgentController.instance.store.session(sessionId)?.title ?? 'Chat';
  final s = ChatStats.of(sessionId);
  return showSmokedSheet(
    context,
    builder: (ctx) => SimpleSheetBody(title: title, children: [
      SheetGroup(children: [
        SheetRow('Pages viewed', s.pages.isEmpty ? null : () => showListSheet(ctx, 'Pages viewed', s.pages),
            value: '${s.pages.length}'),
        SheetRow('Commands run', s.commands.isEmpty ? null : () => showCommandsSheet(ctx, s.commands),
            value: '${s.commands.length}'),
        SheetRow('Files created',
            s.created.isEmpty ? null : () => showListSheet(ctx, 'Files created', s.created.toList()),
            value: '${s.created.length}'),
        SheetRow('Files edited', s.edited.isEmpty ? null : () => showListSheet(ctx, 'Files edited', s.edited.toList()),
            value: '${s.edited.length}'),
        if (s.subAgents > 0) SheetRow('Sub agent tasks', null, value: '${s.subAgents}'),
      ]),
      SheetGroup(children: [
        SheetRow('Tokens used', null, value: _compact(s.tokens)),
        if (s.cost > 0) SheetRow('Cost', null, value: '\$${s.cost.toStringAsFixed(3)}'),
        SheetRow('Time worked', null, value: formatDuration(s.worked)),
        if (s.createdAt != null) SheetRow('Created', null, value: fullDate(s.createdAt!)),
      ]),
    ]),
  );
}

/// A full page listing files or pages the agent touched.
Future<void> showListSheet(BuildContext context, String title, List<String> items) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _ActivityPage(title: title, count: items.length, children: [
            for (var i = 0; i < items.length; i++) _ActivityItem(index: i + 1, main: items[i], mono: !items[i].startsWith('Search:')),
          ])),
    );

/// A full page with every command the agent ran, in order.
void showCommandsSheet(BuildContext context, List<OcToolPart> commands) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _ActivityPage(title: 'Commands', count: commands.length, children: [
            for (var i = 0; i < commands.length; i++)
              _ActivityItem(
                index: i + 1,
                caption: (commands[i].input['description'] ?? '').toString(),
                main: (commands[i].input['command'] ?? '').toString(),
                mono: true,
                failed: commands[i].status == ToolStatus.error,
              ),
          ])),
    );

class _ActivityPage extends StatelessWidget {
  final String title;
  final int count;
  final List<Widget> children;
  const _ActivityPage({required this.title, required this.count, required this.children});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          surfaceTintColor: Colors.transparent,
          title: Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text('$count in this chat', style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary)),
          ),
          ...children,
        ]),
      );
}

class _ActivityItem extends StatelessWidget {
  final int index;
  final String main;
  final String caption;
  final bool mono;
  final bool failed;
  const _ActivityItem({required this.index, required this.main, this.caption = '', this.mono = false, this.failed = false});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: SheetLook.cardDecoration(context, radius: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('$index', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textTertiary)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(caption.isEmpty ? (mono ? 'Ran' : '') : caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
            ),
            if (failed) Text('Failed', style: TextStyle(fontSize: 12, color: AppColors.danger)),
          ]),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.ink.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(main,
                style: TextStyle(
                    fontFamily: mono ? 'monospace' : null,
                    fontSize: 13,
                    height: 1.45,
                    color: AppColors.textPrimary)),
          ),
        ]),
      );
}

