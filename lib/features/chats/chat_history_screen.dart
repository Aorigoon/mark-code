import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../services/opencode/models/models.dart';
import '../agent/state/agent_controller.dart';
import '../shell/glass_search_bar.dart';
import 'chat_meta.dart';
import 'chat_options_sheet.dart';

enum ChatFilter { all, pinned, favorites, archived }

/// In-place chat search by title and first user message. The first user
/// message is read from the local store, or fetched once and cached.
mixin ChatSearchMixin<T extends StatefulWidget> on State<T> {
  final Map<String, String> _firstUser = {};
  final Set<String> _fetching = {};

  String _firstUserText(String id) {
    final agent = AgentController.instance;
    final local = agent.store.messages(id);
    if (local.isNotEmpty) {
      for (final e in local) {
        if (e.info.isUser) return e.plainText;
      }
      return '';
    }
    final cached = _firstUser[id];
    if (cached != null) return cached;
    if (!_fetching.contains(id)) {
      _fetching.add(id);
      () async {
        try {
          final msgs = await agent.client.messages(id);
          var t = '';
          for (final e in msgs) {
            if (e.info.isUser) {
              t = e.plainText;
              break;
            }
          }
          _firstUser[id] = t;
          if (mounted) setState(() {});
        } catch (_) {
          // leave uncached; title match still works
        }
      }();
    }
    return '';
  }

  /// [list] filtered by [query] (title or first user message).
  List<OcSession> searchChats(List<OcSession> list, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return list;
    return list
        .where((s) => s.title.toLowerCase().contains(q) || _firstUserText(s.id).toLowerCase().contains(q))
        .toList();
  }
}

/// Chat tab list: big Hark-style titles with wide gaps (newest bright, the
/// rest dimmed). Search and ⋯ (filter sheet, Pinned first) sit at the top.
class ChatHistoryScreen extends StatefulWidget {
  final ValueChanged<String> onOpen;
  const ChatHistoryScreen({super.key, required this.onOpen});

  @override
  State<ChatHistoryScreen> createState() => _ChatHistoryScreenState();
}

class _ChatHistoryScreenState extends State<ChatHistoryScreen> with ChatSearchMixin<ChatHistoryScreen> {
  ChatFilter _filter = ChatFilter.all;
  String _q = '';
  final _searchCtrl = TextEditingController();
  List<OcSession> _visible(List<OcSession> all) {
    final m = ChatMeta.instance;
    final home = all.where((s) => s.directory.isEmpty || !s.directory.startsWith('/root/projects/')).toList();
    final list = switch (_filter) {
      ChatFilter.all => home.where((s) => !m.archived.contains(s.id)).toList(),
      ChatFilter.pinned => home.where((s) => m.pinned.contains(s.id)).toList(),
      ChatFilter.favorites => home.where((s) => m.favorites.contains(s.id)).toList(),
      ChatFilter.archived => home.where((s) => m.archived.contains(s.id)).toList(),
    };
    list.sort((a, b) {
      final pa = m.pinned.contains(a.id), pb = m.pinned.contains(b.id);
      if (pa != pb) return pa ? -1 : 1;
      return (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0));
    });
    return list;
  }

  Future<void> _pickFilter() async {
    final f = await showFilterSheet(context, _filter);
    if (f != null) setState(() => _filter = f);
  }

  String get _filterLabel => switch (_filter) {
        ChatFilter.all => 'Chats',
        ChatFilter.pinned => 'Pinned',
        ChatFilter.favorites => 'Favorites',
        ChatFilter.archived => 'Archived',
      };

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([agent.store, ChatMeta.instance, agent.server]),
      builder: (context, _) {
        final sessions = searchChats(_visible(agent.store.rootSessions), _q);
        final searching = _q.trim().isNotEmpty;
        return Stack(children: [
          RefreshIndicator(
          color: AppColors.textPrimary,
          backgroundColor: AppColors.surfaceHigh,
          onRefresh: () => agent.refreshSessions(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
                0, 8 + MediaQuery.paddingOf(context).top, 0, 96 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (sessions.isEmpty && searching)
                Padding(
                  padding: const EdgeInsets.only(top: 120),
                  child: Center(
                    child: Text('No chats found', style: TextStyle(color: AppColors.textTertiary, fontSize: 17)),
                  ),
                )
              else if (sessions.isEmpty)
                ChatListStatusLine(
                  // "No chats yet" only once the server really answered with none.
                  !agent.server.isRunning
                      ? 'Starting the engine…'
                      : !agent.store.sessionsLoaded
                          ? 'Loading chats…'
                          : (_filter == ChatFilter.all ? 'No chats yet. Tap + to start one.' : 'Nothing here yet'),
                )
              else if (!agent.server.isRunning && !searching)
                // The saved list from last time; it opens and loads once the engine is up.
                const ChatListStatusLine('Starting the engine…', small: true),
              for (var i = 0; i < sessions.length; i++)
                BigTitleRow(
                  title: sessions[i].title,
                  bright: i == 0,
                  busy: agent.store.isBusy(sessions[i].id),
                  pinned: ChatMeta.instance.pinned.contains(sessions[i].id),
                  onTap: () => widget.onOpen(sessions[i].id),
                  onLongPress: () => showChatOptionsSheet(context, sessions[i].id, onOpenSession: widget.onOpen),
                ),
            ],
          ),
          ),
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

/// Bottom sheet for the chat filter; Pinned is listed first.
Future<ChatFilter?> showFilterSheet(BuildContext context, ChatFilter current) => showMuiSheet<ChatFilter>(
      context,
      maxHeightFactor: 0.5,
      builder: (ctx) {
        Widget row(ChatFilter f, IconData icon, String label) => SheetRow(
              leading: Icon(icon, size: 22, color: AppColors.textPrimary),
              title: label,
              selected: current == f,
              trailing: current == f ? Icon(Icons.check_rounded, color: AppColors.textPrimary) : null,
              onTap: () => Navigator.pop(ctx, f),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SheetLabel('Show'),
              SheetCard(children: [
                row(ChatFilter.pinned, Icons.push_pin_outlined, 'Pinned'),
                row(ChatFilter.favorites, Icons.star_outline_rounded, 'Favorites'),
                row(ChatFilter.archived, Icons.archive_outlined, 'Archived'),
                row(ChatFilter.all, Icons.forum_outlined, 'All chats'),
              ]),
            ]),
          ),
        );
      },
    );

/// The quiet grey line a chat list shows instead of rows ("Starting the
/// engine…", "Loading chats…", "No chats yet…"). [small] is the slim
/// version shown above a saved list while the engine starts.
class ChatListStatusLine extends StatelessWidget {
  final String text;
  final bool small;
  const ChatListStatusLine(this.text, {super.key, this.small = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: small ? const EdgeInsets.fromLTRB(26, 4, 26, 6) : const EdgeInsets.fromLTRB(28, 28, 28, 0),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          layoutBuilder: (current, previous) =>
              Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
          child: Text(
            text,
            key: ValueKey(text),
            style: TextStyle(color: AppColors.textTertiary, fontSize: small ? 14 : 17),
          ),
        ),
      );
}

/// Small label + trailing actions above a big-title list.
class ListHeaderRow extends StatelessWidget {
  final String label;
  final List<Widget> actions;
  const ListHeaderRow({super.key, required this.label, this.actions = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 6, 10, 6),
        child: Row(children: [
          Expanded(
            child: Text(label,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textTertiary, letterSpacing: 0.2)),
          ),
          ...actions,
        ]),
      );
}

/// One Hark-style list entry: a large title, bright for the newest.
class BigTitleRow extends StatelessWidget {
  final String title;
  final bool bright;
  final bool busy;
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const BigTitleRow({
    super.key,
    required this.title,
    required this.bright,
    required this.onTap,
    this.onLongPress,
    this.busy = false,
    this.pinned = false,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 13, 22, 13),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.3,
                    letterSpacing: -0.4,
                    fontWeight: FontWeight.w500,
                    color: bright ? AppColors.textPrimary : AppColors.textPrimary.withValues(alpha: 0.48),
                  )),
            ),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(left: 12, top: 10),
                child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6)),
              )
            else if (pinned)
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 10),
                child: Icon(Icons.push_pin, size: 15, color: AppColors.textTertiary),
              ),
          ]),
        ),
      );
}
