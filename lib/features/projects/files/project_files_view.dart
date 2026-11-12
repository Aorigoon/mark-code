import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../shell/glass_search_bar.dart';
import '../project_service.dart';
import 'file_code_view.dart';

/// The project page the top bar's sidebar button opens, in place under the
/// bar: a "Chats" row, then the project's files as a plain text tree.
/// Folders end in "/" and expand downward with an animation; a file opens
/// its code in the same place; the top bar's back arrow returns to the tree.
class ProjectFilesView extends StatefulWidget {
  final Project project;

  /// Opens the list of this project's chats.
  final VoidCallback onChats;

  /// Called with the open file's path, or null when the tree shows again.
  /// The shell turns its top-left button into a back arrow while a file shows.
  final ValueChanged<String?>? onFileChanged;

  /// A file (absolute host path) to show straight away.
  final String? initialFile;

  const ProjectFilesView({
    super.key,
    required this.project,
    required this.onChats,
    this.onFileChanged,
    this.initialFile,
  });

  @override
  State<ProjectFilesView> createState() => ProjectFilesViewState();
}

class _Node {
  final String path;
  final String name;
  final bool isDir;
  _Node(this.path, this.isDir) : name = path.split('/').last;
}

class ProjectFilesViewState extends State<ProjectFilesView> with SingleTickerProviderStateMixin {
  String? _root;
  String? _error;
  final Map<String, List<_Node>> _children = {};
  final Set<String> _open = {};
  late String? _file = widget.initialFile;
  final _scroll = ScrollController();

  // Name search (bottom bar): a flat index of every file and folder, built
  // once on the first query.
  final _searchCtrl = TextEditingController();
  String _q = '';
  List<_Node>? _index;
  bool _indexing = false;

  /// Staggered reveal of the first rows when the page opens.
  late final AnimationController _reveal =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  /// True while a file is open (the shell's back closes it first).
  bool get showingFile => _file != null;

  void closeFile() {
    setState(() => _file = null);
    widget.onFileChanged?.call(null);
  }

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _reveal.dispose();
    _scroll.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final root = await ProjectService.hostDir(widget.project);
      if (!await Directory(root).exists()) throw 'The project folder is missing.';
      await _loadDir(root);
      if (!mounted) return;
      setState(() => _root = root);
      _reveal.forward();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _loadDir(String dir) async {
    final out = <_Node>[];
    try {
      await for (final e in Directory(dir).list(followLinks: false)) {
        final name = e.path.split('/').last;
        final isDir = e is Directory;
        if (isDir && ProjectService.ignoredDirs.contains(name)) continue;
        out.add(_Node(e.path, isDir));
      }
    } catch (_) {}
    out.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    _children[dir] = out;
  }

  Future<void> _toggle(_Node n) async {
    if (_open.contains(n.path)) {
      setState(() => _open.remove(n.path));
      return;
    }
    if (!_children.containsKey(n.path)) await _loadDir(n.path);
    if (mounted) setState(() => _open.add(n.path));
  }

  /// Opens folders by path relative to the project (tests use this).
  @visibleForTesting
  Future<void> expandPaths(List<String> rels) async {
    final root = _root;
    if (root == null) return;
    for (final r in rels) {
      final p = '$root/$r';
      if (!_children.containsKey(p)) await _loadDir(p);
      _open.add(p);
    }
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    final root = _root;
    if (root == null) return _init();
    _children.clear();
    await _loadDir(root);
    for (final p in _open.toList()) {
      if (await Directory(p).exists()) {
        await _loadDir(p);
      } else {
        _open.remove(p);
      }
    }
    if (mounted) setState(() {});
  }

  static const _indexCap = 20000;

  Future<void> _buildIndex() async {
    final root = _root;
    if (root == null || _indexing) return;
    _indexing = true;
    final out = <_Node>[];
    final stack = <String>[root];
    while (stack.isNotEmpty && out.length < _indexCap) {
      final dir = stack.removeLast();
      try {
        await for (final e in Directory(dir).list(followLinks: false)) {
          final name = e.path.split('/').last;
          final isDir = e is Directory;
          if (isDir && ProjectService.ignoredDirs.contains(name)) continue;
          out.add(_Node(e.path, isDir));
          if (isDir) stack.add(e.path);
          if (out.length >= _indexCap) break;
        }
      } catch (_) {}
    }
    out.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    _indexing = false;
    if (mounted) setState(() => _index = out);
  }

  void _onSearch(String q) {
    setState(() => _q = q);
    if (q.trim().isNotEmpty && _index == null) _buildIndex();
  }

  String _rel(String path) {
    final root = _root ?? '';
    return root.isNotEmpty && path.startsWith('$root/') ? path.substring(root.length + 1) : path;
  }

  /// A folder picked from the search: clear the search and open it (and its
  /// parents) in the tree.
  Future<void> _revealFolder(String path) async {
    final parts = _rel(path).split('/');
    final rels = [for (var i = 1; i <= parts.length; i++) parts.take(i).join('/')];
    _searchCtrl.clear();
    setState(() => _q = '');
    FocusScope.of(context).unfocus();
    await expandPaths(rels);
  }

  void _openFile(String path) {
    FocusScope.of(context).unfocus();
    setState(() => _file = path);
    widget.onFileChanged?.call(path);
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    final root = _root ?? '';
    return Stack(children: [
      // The tree stays mounted (keeps its scroll and open folders) while a
      // file is shown on top of it.
      AnimatedOpacity(
        opacity: file == null ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: IgnorePointer(ignoring: file != null, child: _tree(context)),
      ),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        reverseDuration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a),
            child: child,
          ),
        ),
        child: file == null
            ? const SizedBox.shrink()
            : FileCodeView(
                key: ValueKey(file),
                path: file,
                relative: file.startsWith(root) && root.isNotEmpty ? file.substring(root.length + 1) : null,
                onBack: closeFile,
              ),
      ),
      // Name search; hidden while a file is open.
      if (file == null && _root != null)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: GlassSearchBar(
            controller: _searchCtrl,
            compact: true,
            hint: 'Search files',
            onChanged: _onSearch,
          ),
        ),
    ]);
  }

  Widget _tree(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final root = _root;
    final rows = <Widget>[];
    if (_error != null) {
      rows.add(_Note(text: _error!));
    } else if (root == null) {
      rows.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(strokeWidth: 2))));
    } else if (_q.trim().isNotEmpty) {
      rows.addAll(_results());
    } else if ((_children[root] ?? const []).isEmpty) {
      rows.add(const _Note(text: 'This project has no files yet.'));
    } else {
      final kids = _children[root]!;
      for (var i = 0; i < kids.length; i++) {
        rows.add(_staggered(i, _entry(kids[i], 0)));
      }
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      color: AppColors.textPrimary,
      backgroundColor: AppColors.surfaceHigh,
      child: ListView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(0, top, 0, 96 + MediaQuery.paddingOf(context).bottom),
        children: rows,
      ),
    );
  }

  /// Flat list of files and folders whose name contains the query.
  List<Widget> _results() {
    final index = _index;
    if (index == null) {
      return [const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))];
    }
    final q = _q.trim().toLowerCase();
    final matched = index.where((n) => n.name.toLowerCase().contains(q));
    final hits = [...matched.where((n) => n.isDir), ...matched.where((n) => !n.isDir)].take(300).toList();
    if (hits.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 120),
          child: Center(child: Text('No files found', style: TextStyle(color: AppColors.textTertiary, fontSize: 17))),
        ),
      ];
    }
    return [
      for (final n in hits)
        _ResultRow(
          name: n.name,
          folder: n.isDir,
          path: _rel(n.path),
          onTap: () => n.isDir ? _revealFolder(n.path) : _openFile(n.path),
        ),
    ];
  }

  Widget _staggered(int i, Widget child) {
    final start = (i * 0.06).clamp(0.0, 0.6);
    final a = CurvedAnimation(parent: _reveal, curve: Interval(start, (start + 0.4).clamp(0.0, 1.0), curve: Curves.easeOutCubic));
    return FadeTransition(
      opacity: a,
      child: SlideTransition(position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a), child: child),
    );
  }

  /// One entry; an open folder shows its children below it.
  Widget _entry(_Node n, int depth) {
    if (!n.isDir) {
      return FileNameRow(name: n.name, depth: depth, folder: false, onTap: () => _openFile(n.path));
    }
    final open = _open.contains(n.path);
    final kids = _children[n.path] ?? const <_Node>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FileNameRow(name: n.name, depth: depth, folder: true, open: open, onTap: () => _toggle(n)),
      AnimatedSize(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: !open
            ? const SizedBox(width: double.infinity)
            : kids.isEmpty
                ? FileNameRow(name: 'Empty folder', depth: depth + 1, folder: false, muted: true, onTap: null)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final k in kids) _entry(k, depth + 1)],
                  ),
      ),
    ]);
  }
}

/// A plain text row in the list typography: folders bright with a trailing
/// "/", files a little softer. Nested rows are indented.
class FileNameRow extends StatelessWidget {
  final String name;
  final int depth;
  final bool folder;
  final bool open;
  final bool muted;
  final VoidCallback? onTap;
  const FileNameRow({
    super.key,
    required this.name,
    required this.depth,
    required this.folder,
    required this.onTap,
    this.open = false,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    final dim = muted || name.startsWith('.');
    final alpha = muted ? 0.32 : (folder ? (dim ? 0.6 : 1.0) : (dim ? 0.4 : 0.62));
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(24.0 + depth * 18, 9, 22, 9),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: name),
            if (folder)
              TextSpan(text: '/', style: TextStyle(color: AppColors.textPrimary.withValues(alpha: open ? 0.7 : 0.35))),
          ]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 18,
            height: 1.3,
            letterSpacing: -0.3,
            fontWeight: FontWeight.w500,
            color: AppColors.textPrimary.withValues(alpha: alpha),
          ),
        ),
      ),
    );
  }
}

/// A search hit: the name in the list typography, its relative path muted.
class _ResultRow extends StatelessWidget {
  final String name;
  final String path;
  final bool folder;
  final VoidCallback onTap;
  const _ResultRow({required this.name, required this.path, required this.folder, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 9, 22, 9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: name),
                if (folder) TextSpan(text: '/', style: TextStyle(color: AppColors.textPrimary.withValues(alpha: 0.35))),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                height: 1.3,
                letterSpacing: -0.3,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary.withValues(alpha: folder ? 1.0 : 0.8),
              ),
            ),
            const SizedBox(height: 2),
            Text(path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
          ]),
        ),
      );
}

class _Note extends StatelessWidget {
  final String text;
  const _Note({required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Text(text, style: TextStyle(fontSize: 16, color: AppColors.textTertiary, height: 1.4)),
      );
}
