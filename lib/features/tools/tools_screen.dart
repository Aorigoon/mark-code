import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/sheet_ui.dart';
import '../shell/glass_search_bar.dart';
import 'tool_editor_screen.dart';
import 'tool_repository.dart';

/// Settings > Tools. Built-in tools (the YouTube pack, managed by the
/// `youtube` skill) first, then the tools the user or the AI made later
/// (`mark_tools` create), each grouped by family.
class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key});

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> with WidgetsBindingObserver {
  late Future<List<ToolDoc>> _future = ToolRepository.list();
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _reload();
  }

  void _reload() => setState(() => _future = ToolRepository.list());

  bool _match(ToolDoc t) {
    final q = _query.trim().toLowerCase();
    return q.isEmpty || t.name.toLowerCase().contains(q) || t.description.toLowerCase().contains(q);
  }

  Future<void> _open(ToolDoc t) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => ToolDetailScreen(tool: t)));
    if (changed == true) _reload();
  }

  Future<void> _add() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const ToolEditorScreen()));
    if (saved == true) _reload();
  }

  Map<String, List<ToolDoc>> _byGroup(Iterable<ToolDoc> tools) {
    final out = <String, List<ToolDoc>>{};
    for (final t in tools) {
      out.putIfAbsent(t.group, () => []).add(t);
    }
    return out;
  }

  Widget _row(ToolDoc t) => SheetRow(
    leading: IconSquare(_iconFor(t), size: 40),
    title: t.name,
    subtitle: t.description.isEmpty ? null : t.description,
    trailing: const RowChevron(),
    onTap: () => _open(t),
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ToolDoc>>(
      future: _future,
      builder: (context, snap) {
        Widget? empty;
        var tools = const <ToolDoc>[];
        if (snap.hasError) {
          empty = _Message(
            text: 'Linux is still starting. Open this page again in a moment.',
            action: 'Retry',
            onAction: _reload,
          );
        } else if (!snap.hasData) {
          empty = const Center(child: CircularProgressIndicator(strokeWidth: 2));
        } else {
          tools = snap.data!.where(_match).toList();
          if (snap.data!.isEmpty) {
            empty = _Message(text: 'Tools appear once the engine has started.', action: 'Refresh', onAction: _reload);
          } else if (tools.isEmpty) {
            empty = Center(
              child: Text('No tools found', style: TextStyle(color: AppColors.textSecondary, fontSize: 15)),
            );
          }
        }
        final builtIn = _byGroup(tools.where((t) => t.builtIn));
        final mine = _byGroup(tools.where((t) => !t.builtIn));
        return MuiPage(
          title: 'Tools',
          bottomBar: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: GlassSearchBar(
                  controller: _search,
                  hint: 'Search tools',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              SafeArea(
                top: false,
                left: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
                  child: Tooltip(
                    message: 'Make a tool',
                    child: GlassPillButton(icon: Icons.add_rounded, label: 'Add', compact: true, onTap: _add),
                  ),
                ),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          onRefresh: () async {
            _reload();
            await _future.catchError((_) => const <ToolDoc>[]);
          },
          empty: empty,
          children: !snap.hasData
              ? const []
              : [
                  if (builtIn.isNotEmpty) ...[
                    const SheetLabel('Built-in'),
                    for (final e in builtIn.entries) ...[
                      _GroupHeader(group: e.key, count: e.value.length),
                      SheetCard(children: [for (final t in e.value) _row(t)]),
                      const SizedBox(height: 14),
                    ],
                  ],
                  const SizedBox(height: 4),
                  const SheetLabel('Made by you or AI'),
                  if (mine.isEmpty)
                    SheetCard(
                      children: [
                        SheetRow(
                          leading: const IconSquare(Icons.handyman_outlined, size: 40),
                          title: 'No tools yet',
                          subtitle: 'Mark makes a tool when a job will come up again. Tap Add to ask for one.',
                          subtitleLines: 2,
                          onTap: _add,
                        ),
                      ],
                    )
                  else
                    for (final e in mine.entries) ...[
                      _GroupHeader(group: e.key, count: e.value.length),
                      SheetCard(children: [for (final t in e.value) _row(t)]),
                      const SizedBox(height: 14),
                    ],
                ],
        );
      },
    );
  }
}

IconData _iconFor(ToolDoc t) {
  if (t.group == 'youtube') {
    return switch (t.name) {
      'yt-upload' => Icons.upload_rounded,
      'yt-policy' => Icons.verified_user_outlined,
      'yt-banner' => Icons.image_outlined,
      'yt-script' => Icons.edit_note_rounded,
      'yt-package' => Icons.title_rounded,
      'yt-seo' => Icons.travel_explore_rounded,
      'yt-chapters' => Icons.format_list_numbered_rounded,
      'yt-shorts' => Icons.smartphone_rounded,
      'yt-edit' => Icons.content_cut_rounded,
      'yt-retention' => Icons.show_chart_rounded,
      'yt-comment' => Icons.chat_bubble_outline_rounded,
      'yt-channel' => Icons.bar_chart_rounded,
      'yt-viral' => Icons.local_fire_department_outlined,
      'yt-plan' => Icons.calendar_month_outlined,
      'yt-audit' => Icons.fact_check_outlined,
      _ => Icons.smart_display_outlined,
    };
  }
  if (t.group == 'video') {
    return switch (t.name) {
      'map' => Icons.public_rounded,
      'article-card' => Icons.article_outlined,
      'real-photo' => Icons.portrait_outlined,
      'meme-maker' => Icons.emoji_emotions_outlined,
      'meme-fx' => Icons.auto_fix_high_rounded,
      'script-plan' => Icons.checklist_rounded,
      'transitions' => Icons.animation_rounded,
      _ => Icons.movie_outlined,
    };
  }
  return Icons.handyman_outlined;
}

/// "YouTube · 15 tools · managed by the youtube skill".
class _GroupHeader extends StatelessWidget {
  final String group;
  final int count;
  const _GroupHeader({required this.group, required this.count});

  @override
  Widget build(BuildContext context) {
    final label = ToolRepository.groupLabel(group);
    final extra = group == 'youtube'
        ? ' · managed by the youtube skill'
        : group == 'video'
        ? ' · used by Media mode'
        : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Text(
        '$label · $count ${count == 1 ? 'tool' : 'tools'}$extra',
        style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final String action;
  final VoidCallback onAction;
  const _Message({required this.text, required this.action, required this.onAction});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.handyman_outlined, size: 40, color: AppColors.textTertiary),
          const SizedBox(height: 14),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
          const SizedBox(height: 18),
          FilledButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    ),
  );
}

/// One tool: what it does, its files, and its instructions (read-only).
/// Tools made by the user or AI can be deleted.
class ToolDetailScreen extends StatelessWidget {
  final ToolDoc tool;
  const ToolDetailScreen({super.key, required this.tool});

  Future<void> _delete(BuildContext context) async {
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${tool.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await ToolRepository.delete(tool);
    nav.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final info = <(String, String)>[
      ('Family', tool.groupLabel),
      ('Made by', tool.builtIn ? 'Built into Mark' : (tool.madeBy == 'user' ? 'You' : 'AI')),
      if (tool.group == 'youtube' && tool.builtIn) ('Managed by', 'youtube skill'),
      if (tool.group == 'video' && tool.builtIn) ('Used by', 'Media mode'),
      if (tool.skill != null && tool.skill!.isNotEmpty) ('Managed by', '${tool.skill} skill'),
      if (tool.files.isNotEmpty) ('Files', tool.files.join(', ')),
    ];
    return MuiPage(
      title: tool.name,
      actions: [
        if (!tool.builtIn)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GlassCircleButton(
              tooltip: 'Edit',
              onTap: () async {
                final nav = Navigator.of(context);
                final saved = await nav.push<bool>(MaterialPageRoute(builder: (_) => ToolEditorScreen(tool: tool)));
                if (saved == true) nav.pop(true);
              },
              child: Icon(Icons.edit_outlined, size: 21, color: AppColors.textPrimary),
            ),
          ),
        if (!tool.builtIn)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GlassCircleButton(
              tooltip: 'Delete',
              onTap: () => _delete(context),
              child: Icon(Icons.delete_outline_rounded, size: 21, color: AppColors.textPrimary),
            ),
          ),
      ],
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        if (tool.description.isNotEmpty)
          SolidCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Text(tool.description, style: TextStyle(fontSize: 15, height: 1.35, color: AppColors.textPrimary)),
            ),
          ),
        const SizedBox(height: 12),
        SheetCard(
          children: [
            for (final (k, v) in info)
              SheetRow(
                title: k,
                trailing: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.5),
                  child: Text(
                    v,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        const SheetLabel('How Mark uses it'),
        SolidCard(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: SelectableText(
              tool.body.isEmpty ? 'No instructions.' : tool.body,
              style: TextStyle(fontSize: 13.5, height: 1.45, color: AppColors.textSecondary),
            ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
