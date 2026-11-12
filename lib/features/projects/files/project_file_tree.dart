import 'dart:io';

import 'package:flutter/material.dart';

import '../project_service.dart';
import 'project_files_view.dart' show FileNameRow;

/// Read-only tree of a project's files as plain names (the project's empty
/// state shows it under "Start the first chat"). Folders end in "/" and
/// expand in place; tapping a file calls [onOpenFile] with its host path.
class ProjectFileTree extends StatefulWidget {
  final Project project;
  final ValueChanged<String> onOpenFile;
  const ProjectFileTree({super.key, required this.project, required this.onOpenFile});

  @override
  State<ProjectFileTree> createState() => _ProjectFileTreeState();
}

class _Entry {
  final String path;
  final bool isDir;
  _Entry(this.path, this.isDir);
  String get name => path.split('/').last;
}

class _ProjectFileTreeState extends State<ProjectFileTree> {
  String? _root;
  bool _failed = false;
  final Map<String, List<_Entry>> _kids = {};
  final Set<String> _open = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final root = await ProjectService.hostDir(widget.project);
      if (await Directory(root).exists()) await _load(root);
      if (mounted) setState(() => _root = root);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _load(String dir) async {
    final out = <_Entry>[];
    try {
      await for (final e in Directory(dir).list(followLinks: false)) {
        final isDir = e is Directory;
        final name = e.path.split('/').last;
        if (isDir && ProjectService.ignoredDirs.contains(name)) continue;
        out.add(_Entry(e.path, isDir));
      }
    } catch (_) {}
    out.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    _kids[dir] = out;
  }

  Future<void> _toggle(_Entry e) async {
    if (_open.remove(e.path)) return setState(() {});
    if (!_kids.containsKey(e.path)) await _load(e.path);
    if (mounted) setState(() => _open.add(e.path));
  }

  Widget _entry(_Entry e, int depth) {
    if (!e.isDir) {
      return FileNameRow(name: e.name, depth: depth, folder: false, onTap: () => widget.onOpenFile(e.path));
    }
    final open = _open.contains(e.path);
    final kids = _kids[e.path] ?? const <_Entry>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FileNameRow(name: e.name, depth: depth, folder: true, open: open, onTap: () => _toggle(e)),
      AnimatedSize(
        duration: const Duration(milliseconds: 260),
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

  @override
  Widget build(BuildContext context) {
    final root = _root;
    if (root == null && !_failed) return const SizedBox(height: 40);
    final kids = root == null ? const <_Entry>[] : (_kids[root] ?? const <_Entry>[]);
    if (kids.isEmpty) {
      return const FileNameRow(name: 'No files yet', depth: 0, folder: false, muted: true, onTap: null);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final k in kids) _entry(k, 0)],
    );
  }
}
