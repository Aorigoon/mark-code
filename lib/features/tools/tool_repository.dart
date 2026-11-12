import 'dart:convert';
import 'dart:io';

import '../../services/bootstrap_service.dart';
import '../../services/workspace_service.dart';

/// The YouTube pack shipped with Mark (Settings > Tools > Built-in).
const kBuiltInYoutubeTools = {
  'yt-audit',
  'yt-banner',
  'yt-channel',
  'yt-chapters',
  'yt-comment',
  'yt-edit',
  'yt-package',
  'yt-plan',
  'yt-policy',
  'yt-retention',
  'yt-script',
  'yt-seo',
  'yt-shorts',
  'yt-upload',
  'yt-viral',
};

/// The Video making pack (map, article cards, real photos, memes, plan).
const kBuiltInVideoTools = {'article-card', 'kaggle-render', 'map', 'meme-fx', 'meme-maker', 'real-photo', 'script-plan', 'transitions'};

/// A reusable tool: `~/.config/opencode/mark-tools/<group>/<name>/TOOL.md`
/// plus its scripts. Skills manage tools; the AI makes new ones with the
/// `mark_tools` engine tool (tool-maker skill).
class ToolDoc {
  final String name;
  final String group;
  final String description;
  final String path;
  final String body;
  final bool builtIn;
  final String? skill;
  final String? madeBy;
  final List<String> files;
  const ToolDoc({
    required this.name,
    required this.group,
    required this.description,
    required this.path,
    this.body = '',
    this.builtIn = false,
    this.skill,
    this.madeBy,
    this.files = const [],
  });

  /// "YouTube", "My tools", "Pdf"…
  String get groupLabel => ToolRepository.groupLabel(group);
}

class ToolRepository {
  ToolRepository._();

  static const rootDir = '.config/opencode/mark-tools';

  /// Fixed list for screenshot tests (skips the filesystem).
  static List<ToolDoc>? debugTools;

  static Future<String> _home() async {
    final debug = WorkspaceService.debugHostRoot;
    if (debug != null) return '$debug/root';
    return (await BootstrapService.bootstrap()).homePath;
  }

  static String groupLabel(String g) => switch (g) {
    'youtube' => 'YouTube',
    'video' => 'Video making',
    'my-tools' => 'My tools',
    _ => g.isEmpty ? 'Tools' : g.split('-').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' '),
  };

  static Future<Set<String>> _builtIn(String root) async {
    final out = {...kBuiltInYoutubeTools, ...kBuiltInVideoTools};
    try {
      final j = jsonDecode(await File('$root/.builtin.json').readAsString()) as Map<String, dynamic>;
      for (final v in j.values) {
        if (v is List) out.addAll(v.whereType<String>());
      }
    } catch (_) {}
    return out;
  }

  /// Every tool, built-in first, read fresh from disk.
  static Future<List<ToolDoc>> list() async {
    final debug = debugTools;
    if (debug != null) return debug;
    final root = '${await _home()}/$rootDir';
    final dir = Directory(root);
    if (!await dir.exists()) return const [];
    final builtIn = await _builtIn(root);
    final out = <ToolDoc>[];
    await for (final g in dir.list()) {
      final group = g.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (g is! Directory || group.startsWith('.')) continue;
      await for (final t in g.list()) {
        if (t is! Directory) continue;
        final f = File('${t.path}/TOOL.md');
        if (!await f.exists()) continue;
        final folder = t.uri.pathSegments.where((s) => s.isNotEmpty).last;
        final text = await f.readAsString();
        final fm = parseFrontmatter(text);
        final files = <String>[];
        await for (final e in t.list()) {
          final n = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
          if (e is File && n != 'TOOL.md' && !n.startsWith('.')) files.add(n);
        }
        files.sort();
        out.add(
          ToolDoc(
            name: fm['name']?.isNotEmpty == true ? fm['name']! : folder,
            group: group,
            description: fm['description'] ?? '',
            path: t.path,
            body: stripFrontmatter(text),
            builtIn: builtIn.contains(folder),
            skill: fm['skill'],
            madeBy: fm['made_by'],
            files: files,
          ),
        );
      }
    }
    out.sort((a, b) {
      if (a.builtIn != b.builtIn) return a.builtIn ? -1 : 1;
      final g = a.group.compareTo(b.group);
      return g != 0 ? g : a.name.compareTo(b.name);
    });
    return out;
  }

  /// Folder-safe name: lowercase words joined by hyphens.
  static String slug(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

  /// Families that already exist (built-in ones too), for the editor picker.
  static Future<List<String>> families() async {
    final groups = <String>{'my-tools'};
    try {
      for (final t in await list()) {
        groups.add(t.group);
      }
    } catch (_) {}
    return groups.toList()..sort();
  }

  /// Writes a tool the user made (Settings > Tools > Add, or editing one).
  /// Built-in names are refused; an existing custom tool is overwritten.
  static Future<String> save({
    required String group,
    required String name,
    required String description,
    required String instructions,
    String? skill,
    String madeBy = 'user',
    String? existingPath,
  }) async {
    final g = slug(group).isEmpty ? 'my-tools' : slug(group);
    final n = slug(name);
    if (n.isEmpty) throw 'Give the tool a name.';
    final root = '${await _home()}/$rootDir';
    if (existingPath == null && (await _builtIn(root)).contains(n)) throw 'That is a built-in tool\'s name. Pick another.';
    final dir = Directory('$root/$g/$n');
    if (existingPath == null && await File('${dir.path}/TOOL.md').exists()) throw 'A tool called $n already exists in this family.';
    String yaml(String v) => '"${v.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', ' ')}"';
    final sk = skill == null ? '' : slug(skill);
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final text = '---\nname: $n\ndescription: ${yaml(description.trim())}\nmade_by: $madeBy\n'
        '${sk.isEmpty ? '' : 'skill: $sk\n'}created: $today\n---\n# $n\n\n${instructions.trim()}\n';
    // Moving an edited tool to another family keeps its scripts.
    if (existingPath != null && existingPath != dir.path && await Directory(existingPath).exists()) {
      await dir.parent.create(recursive: true);
      await Directory(existingPath).rename(dir.path);
    }
    await dir.create(recursive: true);
    await File('${dir.path}/TOOL.md').writeAsString(text);
    return dir.path;
  }

  static Future<void> delete(ToolDoc t) async {
    if (t.builtIn) return;
    await Directory(t.path).delete(recursive: true);
  }

  /// Top-level `key: value` lines, plus folded `key: >-` blocks.
  static Map<String, String> parseFrontmatter(String text) {
    final m = RegExp(r'^---\s*\n([\s\S]*?)\n---').firstMatch(text);
    if (m == null) return {};
    final map = <String, String>{};
    String? key;
    for (final line in m.group(1)!.split('\n')) {
      final kv = RegExp(r'^([A-Za-z_][\w-]*):\s*(.*)$').firstMatch(line);
      if (kv != null) {
        key = kv.group(1)!;
        var v = kv.group(2)!.trim();
        if (v == '>-' || v == '>' || v == '|') v = '';
        if (v.length >= 2 && (v.startsWith('"') && v.endsWith('"') || v.startsWith("'") && v.endsWith("'"))) {
          v = v.substring(1, v.length - 1);
        }
        map[key] = v;
      } else if (key != null && line.startsWith(' ')) {
        map[key] = '${map[key]} ${line.trim()}'.trim();
      }
    }
    return map;
  }

  static String stripFrontmatter(String text) {
    final m = RegExp(r'^---\s*\n[\s\S]*?\n---\s*\n?').firstMatch(text);
    return (m == null ? text : text.substring(m.end)).trim();
  }
}
