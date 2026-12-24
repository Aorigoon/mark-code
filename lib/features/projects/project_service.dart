import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/opencode/models/models.dart';

import '../../services/bootstrap_service.dart';
import '../../services/proot_runner.dart';
import '../../services/workspace_service.dart';

class Project {
  final String name;
  final String guestPath;
  final DateTime? modified;
  const Project(this.name, this.guestPath, this.modified);
}

/// Projects are folders under /root/projects inside the rootfs.
class ProjectService {
  ProjectService._();

  /// Fixed list for screenshot tests (skips the filesystem).
  @visibleForTesting
  static List<Project>? debugProjects;

  /// Latest project list, shared by the sidebar and the Projects tab.
  static final projects = ValueNotifier<List<Project>?>(null);

  /// Reloads [projects] from disk; errors leave the old list in place.
  static Future<List<Project>> refresh() async {
    final list = await ProjectService.list();
    projects.value = list;
    return list;
  }

  static final untitledRule = RegExp(r'^project-\d{8}-\d{6}$');

  /// A new project with no name yet; it is named from its first chat.
  static Future<Project> createUntitled() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return create('project-${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}${two(n.second)}');
  }

  static final nameRule = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._-]{0,47}$');

  static Future<Directory> _root() async {
    final env = await BootstrapService.bootstrap();
    final d = Directory(ProotRunner.hostPath(env, WorkspaceService.projectsRoot));
    await d.create(recursive: true);
    return d;
  }

  static Future<List<Project>> list() async {
    if (debugProjects != null) return debugProjects!;
    final root = await _root();
    final out = <Project>[];
    await for (final e in root.list(followLinks: false)) {
      if (e is! Directory) continue;
      final name = e.path.split('/').last;
      if (name.startsWith('.')) continue;
      out.add(Project(name, '${WorkspaceService.projectsRoot}/$name', (await e.stat()).modified));
    }
    out.sort((a, b) => (b.modified ?? DateTime(0)).compareTo(a.modified ?? DateTime(0)));
    return out;
  }

  static Future<Project> create(String name) async {
    final clean = name.trim();
    if (!nameRule.hasMatch(clean)) {
      throw const FormatException('Use letters, numbers, spaces, ".", "_" or "-" (max 48).');
    }
    final root = await _root();
    final dir = Directory('${root.path}/$clean');
    if (await dir.exists()) throw FormatException('A project named "$clean" already exists.');
    await dir.create(recursive: true);
    refresh().ignore();
    return Project(clean, '${WorkspaceService.projectsRoot}/$clean', DateTime.now());
  }

  /// Folders skipped when counting or browsing a project's files.
  static const ignoredDirs = {'node_modules', '.git', 'build', '.dart_tool', '__pycache__', '.venv', 'dist'};

  /// Host folder used instead of the rootfs in screenshot tests.
  @visibleForTesting
  static String? debugHostDir;

  /// Host (Android) path of a project folder.
  static Future<String> hostDir(Project p) async => debugHostDir ?? await WorkspaceService.hostPath(p.guestPath);

  /// File count and total bytes, skipping [ignoredDirs] (except `dist`,
  /// which counts as project output).
  static Future<({int files, int bytes})> stats(Project p) async {
    final root = await hostDir(p);
    return Isolate.run(() => _walkStats(root));
  }

  static ({int files, int bytes}) _walkStats(String root) {
    const skip = {'node_modules', '.git', 'build', '.dart_tool', '__pycache__', '.venv'};
    var files = 0, bytes = 0;
    final stack = [Directory(root)];
    while (stack.isNotEmpty) {
      final d = stack.removeLast();
      List<FileSystemEntity> kids;
      try {
        kids = d.listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final e in kids) {
        if (e is Directory) {
          if (!skip.contains(e.path.split('/').last)) stack.add(e);
        } else if (e is File) {
          files++;
          try {
            bytes += e.lengthSync();
          } catch (_) {}
        }
      }
    }
    return (files: files, bytes: bytes);
  }

  /// Deletes the project folder and its saved display name.
  static Future<void> delete(Project p) async {
    final dir = Directory(await hostDir(p));
    if (await dir.exists()) await dir.delete(recursive: true);
    await ProjectNames.instance.remove(p);
    await refresh();
  }

  /// Creates a project folder named after [preferred], adding -2, -3 … if taken.
  static Future<Project> createUnique(String preferred) async {
    var base = preferred.trim().replaceAll(RegExp(r'[^A-Za-z0-9 ._-]'), '-');
    base = base.replaceFirst(RegExp(r'^[^A-Za-z0-9]+'), '');
    if (base.isEmpty) base = 'repo';
    if (base.length > 40) base = base.substring(0, 40);
    final root = await _root();
    var name = base;
    for (var i = 2; await Directory('${root.path}/$name').exists(); i++) {
      name = '$base-$i';
    }
    return create(name);
  }
}

/// Human file size: 812 B, 14.2 KB, 3.1 MB.
String formatBytes(int b) {
  if (b < 1024) return '$b B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var v = b / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ${units[i]}';
}

/// Display names for projects. Projects made with "+" get a folder like
/// `project-20261012-230501` and take their name from the first chat's title.
class ProjectNames extends ChangeNotifier {
  ProjectNames._();
  static final instance = ProjectNames._();
  static const _key = 'project_display_names';
  final Map<String, String> _names = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw != null) {
      try {
        _names.addAll(Map<String, String>.from(jsonDecode(raw) as Map));
      } catch (_) {}
    }
    notifyListeners();
  }

  bool isUntitled(Project p) => ProjectService.untitledRule.hasMatch(p.name) && !_names.containsKey(p.name);

  String display(Project p) => _names[p.name] ?? (ProjectService.untitledRule.hasMatch(p.name) ? 'New project' : p.name);

  Future<void> set(Project p, String name) async {
    _names[p.name] = name;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_names));
  }

  Future<void> remove(Project p) async {
    if (_names.remove(p.name) == null) return;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_names));
  }

  /// Names untitled projects after their first titled chat.
  void sync(List<Project> projects, List<OcSession> sessions) {
    for (final p in projects) {
      if (!isUntitled(p)) continue;
      final mine = sessions.where((s) => s.directory == p.guestPath && s.title.trim().isNotEmpty && s.title != 'Untitled' && !s.title.startsWith('New session')).toList()
        ..sort((a, b) => (a.created ?? DateTime(0)).compareTo(b.created ?? DateTime(0)));
      if (mine.isEmpty) continue;
      var t = mine.first.title.trim();
      t = t.replaceFirst(RegExp(r'^(mode|agent|skills)/\S+\s*'), '');
      if (t.length > 40) t = '${t.substring(0, 40).trimRight()}…';
      if (t.isNotEmpty) Future.microtask(() => set(p, t[0].toUpperCase() + t.substring(1)));
    }
  }
}
