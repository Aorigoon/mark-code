import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/widgets/simple_sheet.dart';

import '../../core/theme/app_colors.dart';
import '../../services/opencode/models/models.dart';
import '../agent/state/agent_controller.dart';
import '../agent/widgets/context_meter.dart' show ChatUsage;
import '../agent/widgets/text_prompt_dialog.dart';
import '../projects/project_chat_screen.dart';
import '../projects/project_service.dart';
import 'chat_files_screen.dart';
import 'chat_meta.dart';
import 'chat_stats.dart';
import '../agent/widgets/step_ui.dart' show formatDuration;
import 'chat_transfer.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet;

/// Glass bottom sheet behind a chat's ⋯: rename, files, pin, favorite,
/// archive, move to project, merge into another chat, delete.
/// [onOpenSession] opens another chat (after a move); [onDeleted] leaves this one.
Future<void> showChatOptionsSheet(
  BuildContext context,
  String sessionId, {
  ValueChanged<String>? onOpenSession,
  VoidCallback? onDeleted,
}) async {
  final agent = AgentController.instance;
  final meta = ChatMeta.instance;
  await meta.load();
  if (!context.mounted) return;
  final s = agent.store.session(sessionId);
  final inProject = (s?.directory ?? '').startsWith('/root/projects/');
  // Before the engine is up (a chat from the saved list) the sheet opens at
  // once instead of waiting on a request that cannot answer yet.
  if (agent.server.isRunning && !agent.store.hasMessages(sessionId)) {
    try {
      await agent.loadMessages(sessionId);
    } catch (_) {}
  }
  if (!context.mounted) return;
  final st = ChatStats.of(sessionId);
  final usage = ChatUsage.of(agent.store.messages(sessionId));
  final pinned = meta.pinned.contains(sessionId);
  final fav = meta.favorites.contains(sessionId);
  final arch = meta.archived.contains(sessionId);
  final action = await showSmokedSheet<String>(
    context,
    builder: (ctx) => SimpleSheetBody(title: s?.title ?? 'Chat', children: [
      SheetGroup(children: [
        SheetRow('Commands', st.commands.isEmpty ? null : () => showCommandsSheet(ctx, st.commands),
            value: '${st.commands.length}'),
        SheetRow('Files', () => Navigator.pop(ctx, 'files'), value: '${st.created.length + st.edited.length}'),
        SheetRow('Time worked', null, value: formatDuration(st.worked)),
        if (usage.total > 0) SheetRow('Usage', null, value: usage.label),
        if (usage.total > 0) SheetRow('Input / output', null, value: usage.detail),
      ]),
      SheetGroup(children: [
        SheetRow(pinned ? 'Unpin' : 'Pin', () => Navigator.pop(ctx, 'pin')),
        SheetRow('Rename', () => Navigator.pop(ctx, 'rename')),
        SheetRow('All details', () => Navigator.pop(ctx, 'stats')),
        SheetRow('Share conversation', () => Navigator.pop(ctx, 'share')),
        SheetRow('Download conversation', () => Navigator.pop(ctx, 'download')),
      ]),
      SheetGroup(children: [
        SheetRow(fav ? 'Remove from favorites' : 'Add to favorites', () => Navigator.pop(ctx, 'fav')),
        SheetRow(arch ? 'Unarchive' : 'Archive', () => Navigator.pop(ctx, 'archive')),
        SheetRow(inProject ? 'Move to another project' : 'Add to project', () => Navigator.pop(ctx, 'move')),
        SheetRow('Add to another chat', () => Navigator.pop(ctx, 'merge')),
      ]),
      SheetGroup(children: [
        SheetRow('Delete', () => Navigator.pop(ctx, 'delete'), danger: true),
      ]),
    ]),
  );

  if (action == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  void toast(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  switch (action) {
    case 'rename':
      final t = await showTextPromptDialog(context, title: 'Rename chat', initial: s?.title ?? '');
      if (t != null && t.trim().isNotEmpty) await agent.renameSession(sessionId, t.trim());
    case 'files':
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ChatFilesScreen(sessionId: sessionId)));
    case 'stats':
      await showChatStatsSheet(context, sessionId);
    case 'share':
      await SharePlus.instance.share(ShareParams(text: ChatTransfer.markdown(sessionId), subject: s?.title ?? 'Mark chat'));
    case 'download':
      final name = '${(s?.title ?? 'chat').replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim().replaceAll(' ', '-')}.md';
      try {
        final saved = await FilePicker.saveFile(
          dialogTitle: 'Save conversation',
          fileName: name.length < 4 ? 'chat.md' : name,
          bytes: Uint8List.fromList(utf8.encode(ChatTransfer.markdown(sessionId))),
        );
        if (saved != null) toast('Conversation saved');
      } catch (e) {
        toast('Could not save: $e');
      }
    case 'pin':
      await meta.toggle(meta.pinned, sessionId);
    case 'fav':
      await meta.toggle(meta.favorites, sessionId);
    case 'archive':
      await meta.toggle(meta.archived, sessionId);
      toast(meta.archived.contains(sessionId) ? 'Chat archived' : 'Chat restored');
    case 'move':
      final p = await _pickProject(context, current: s?.directory);
      if (p == null || !context.mounted) return;
      toast('Moving to ${p.name}…');
      final moved = await ChatTransfer.moveTo(sessionId, p.guestPath);
      if (moved == null || !context.mounted) return;
      await meta.toggle(meta.archived, sessionId);
      toast('Added to ${p.name}. The old chat is archived.');
      if (context.mounted) await openProject(context, p, sessionId: moved.id);
    case 'merge':
      final target = await _pickChat(context, exclude: sessionId, directory: s?.directory);
      if (target == null || !context.mounted) return;
      await ChatTransfer.mergeInto(sessionId, target.id);
      toast('Added to "${target.title}"');
      onOpenSession?.call(target.id);
    case 'delete':
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete chat?'),
          content: const Text('This chat and its messages will be removed.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
            ),
          ],
        ),
      );
      if (ok != true) return;
      await agent.deleteSession(sessionId);
      if (agent.store.session(sessionId) != null) {
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(const SnackBar(content: Text("Couldn't delete this chat. Try again in a moment.")));
        }
        return;
      }
      await meta.forget(sessionId);
      onDeleted?.call();
  }
}

Future<Project?> _pickProject(BuildContext context, {String? current}) async {
  var projects = ProjectService.projects.value ?? const <Project>[];
  try {
    projects = await ProjectService.refresh();
  } catch (_) {}
  if (!context.mounted) return null;
  final picked = await showSmokedSheet<Object>(
    context,
    isScrollControlled: false,
    builder: (ctx) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 4, 12, 20), children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: Text('Add to project', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      ),
      for (final p in projects.where((p) => p.guestPath != current))
        ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text(p.name),
          onTap: () => Navigator.pop(ctx, p),
        ),
      ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: const Icon(Icons.add_rounded),
        title: const Text('New project'),
        onTap: () => Navigator.pop(ctx, 'new'),
      ),
    ]),
  );
  if (picked is Project) return picked;
  if (picked == 'new' && context.mounted) return createProjectFlow(context, open: false);
  return null;
}

Future<OcSession?> _pickChat(BuildContext context, {required String exclude, String? directory}) {
  final agent = AgentController.instance;
  final chats = agent.store.rootSessions.where((x) => x.id != exclude && x.directory == directory).toList();
  return showSmokedSheet<OcSession>(
    context,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(12, 4, 12, 20), children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(10, 0, 10, 4),
          child: Text('Add to another chat', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Text('This conversation is added to the chat you pick as context.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        ),
        if (chats.isEmpty)
          Padding(
            padding: EdgeInsets.all(20),
            child: Text('No other chats here', style: TextStyle(color: AppColors.textTertiary)),
          ),
        for (final c in chats)
          ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            leading: const Icon(Icons.chat_bubble_outline_rounded),
            title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => Navigator.pop(ctx, c),
          ),
      ]),
    ),
  );
}
