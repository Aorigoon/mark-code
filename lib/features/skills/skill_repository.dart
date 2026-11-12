import 'dart:io';

import '../../services/skill_vault.dart';

import '../../services/bootstrap_service.dart';
import '../../services/workspace_service.dart';
import '../projects/project_service.dart';
import 'default_skills.dart';

enum SkillKind { skill, agent }

/// A SKILL.md (https://opencode.ai/docs/skills/) or agent markdown file
/// (https://opencode.ai/docs/agents/#markdown) inside the rootfs.
class SkillDoc {
  final SkillKind kind;
  final String name;
  final String description;
  final String path;
  final String location;

  /// Agent `mode` (primary / subagent / all); null for skills.
  final String? mode;

  /// Markdown after the frontmatter.
  final String body;

  /// Name of the project for a project-local skill
  /// (`<project>/.opencode/skills/<name>/SKILL.md`); null for global ones.
  final String? project;

  /// Guest path of that project folder (e.g. /root/projects/flowlance).
  final String? projectDir;

  bool get isProject => project != null;

  /// Shipped with Mark (default skills, youtube, tool-maker, mark-clean);
  /// everything else was made by the user or the AI.
  bool get builtIn => !isProject && kind == SkillKind.skill && SkillRepository.builtInNames.contains(name);

  const SkillDoc({
    this.mode,
    this.project,
    this.projectDir,
    this.body = '',
    required this.kind,
    required this.name,
    required this.description,
    required this.path,
    required this.location,
  });
}

/// Reads/writes skills and agents directly on the rootfs filesystem.
///
/// Searched (relative to /root, the server's working dir):
///   skills: .opencode/skills/*/SKILL.md, .config/opencode/skills/*/SKILL.md
///   agents: .opencode/agent(s)/*.md, .config/opencode/agent(s)/*.md
/// New items are written to the global `~/.config/opencode/...` folders, which
/// OpenCode loads regardless of the project directory.
class SkillRepository {
  SkillRepository._();

  static const _skillDirs = ['.opencode/skills', '.config/opencode/skills'];
  static const _agentDirs = ['.opencode/agent', '.opencode/agents', '.config/opencode/agent', '.config/opencode/agents'];
  static const globalSkillDir = '.config/opencode/skills';

  static final builtInNames = {
    for (final s in DefaultSkills.all) s.name,
    'youtube',
    'tool-maker',
    'mark-clean',
  };
  static const projectSkillDir = '.opencode/skills';
  static const globalAgentDir = '.config/opencode/agents';
  static final nameRule = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

  static Future<String> _home() async {
    final debug = WorkspaceService.debugHostRoot;
    if (debug != null) return '$debug/root';
    return (await BootstrapService.bootstrap()).homePath;
  }

  /// Global skills and agents from the home folders. With [projectDir] (the
  /// guest path of the current project) its project-local skills are added,
  /// marked with [SkillDoc.project]. Always read fresh from disk, so a skill
  /// the AI just wrote shows up the next time a list opens.
  static Future<List<SkillDoc>> list({String? projectDir}) async {
    final out = await _listHome();
    if (projectDir != null && projectDir.startsWith('${WorkspaceService.projectsRoot}/')) {
      out.addAll(await listProject(projectDir));
    }
    out.sort(_byName);
    return out;
  }

  static int _byName(SkillDoc a, SkillDoc b) => a.name.compareTo(b.name);

  static String projectNameOf(String projectDir) =>
      projectDir.split('/').where((s) => s.isNotEmpty).last;

  /// Skills in `<projectDir>/.opencode/skills/*/SKILL.md` (guest path).
  static Future<List<SkillDoc>> listProject(String projectDir) async {
    final out = <SkillDoc>[];
    try {
      final host = await WorkspaceService.hostPath('$projectDir/$projectSkillDir');
      final dir = Directory(host);
      if (!await dir.exists()) return out;
      final name = projectNameOf(projectDir);
      await for (final e in dir.list()) {
        final f = File('${e.path}/SKILL.md');
        if (e is Directory && await f.exists()) {
          out.add(await _read(f, SkillKind.skill, '$name/$projectSkillDir',
              project: name, projectDir: projectDir));
        }
      }
    } catch (_) {}
    out.sort(_byName);
    return out;
  }

  /// Project-local skills of every project, keyed by project name (only
  /// projects that have at least one), most recently changed project first.
  static Future<Map<String, List<SkillDoc>>> listAllProjects() async {
    final out = <String, List<SkillDoc>>{};
    final projects = await ProjectService.list();
    for (final p in projects) {
      final skills = await listProject(p.guestPath);
      if (skills.isNotEmpty) out[p.name] = skills;
    }
    return out;
  }

  static Future<List<SkillDoc>> _listHome() async {
    final home = await _home();
    final out = <SkillDoc>[];
    for (final rel in _skillDirs) {
      final dir = Directory('$home/$rel');
      if (!await dir.exists()) continue;
      await for (final e in dir.list()) {
        final f = File('${e.path}/SKILL.md');
        if (e is Directory && await f.exists()) out.add(await _read(f, SkillKind.skill, '~/$rel'));
      }
    }
    for (final rel in _agentDirs) {
      final dir = Directory('$home/$rel');
      if (!await dir.exists()) continue;
      await for (final e in dir.list()) {
        if (e is File && e.path.endsWith('.md')) out.add(await _read(e, SkillKind.agent, '~/$rel'));
      }
    }
    return out;
  }

  static Future<SkillDoc> _read(File f, SkillKind kind, String location,
      {String? project, String? projectDir}) async {
    final text = await f.readAsString();
    final fm = parseFrontmatter(text);
    final fallback = kind == SkillKind.skill
        ? f.parent.uri.pathSegments.where((s) => s.isNotEmpty).last
        : f.uri.pathSegments.last.replaceAll('.md', '');
    return SkillDoc(
      kind: kind,
      name: fm['name'] ?? fallback,
      description: fm['description'] ?? '',
      path: f.path,
      location: location,
      mode: fm['mode'],
      body: stripFrontmatter(text),
      project: project,
      projectDir: projectDir,
    );
  }

  /// Very small YAML-frontmatter reader (top-level `key: value` lines only).
  static Map<String, String> parseFrontmatter(String text) {
    final m = RegExp(r'^---\s*\n([\s\S]*?)\n---', multiLine: false).firstMatch(text);
    if (m == null) return {};
    final map = <String, String>{};
    for (final line in m.group(1)!.split('\n')) {
      if (line.startsWith(' ') || !line.contains(':')) continue;
      final i = line.indexOf(':');
      var v = line.substring(i + 1).trim();
      if (v.length >= 2 && (v.startsWith('"') && v.endsWith('"') || v.startsWith("'") && v.endsWith("'"))) {
        v = v.substring(1, v.length - 1);
      }
      map[line.substring(0, i).trim()] = v;
    }
    return map;
  }

  /// The markdown after the `---` frontmatter block.
  static String stripFrontmatter(String text) {
    final m = RegExp(r'^---\s*\n[\s\S]*?\n---\s*\n?').firstMatch(text);
    return (m == null ? text : text.substring(m.end)).trim();
  }

  /// Writes the curated default skills once (first run). Skills the user
  /// deletes afterwards are not brought back.
  static Future<void> installDefaults(String home) async {
    final marker = File('$home/$globalSkillDir/.mui-defaults-v1');
    if (await marker.exists()) return;
    for (final s in DefaultSkills.all) {
      final f = File('$home/$globalSkillDir/${s.name}/SKILL.md');
      if (await f.exists()) continue;
      await f.parent.create(recursive: true);
      await f.writeAsString(s.markdown);
    }
    await marker.writeAsString('installed by Mark\n');
  }

  /// Ensures the defaults exist (used by the Skills screen).
  static Future<void> ensureDefaults() async => installDefaults(await _home());

  static String buildSkill(String name, String description, String instructions) => '''---
name: $name
description: ${_yaml(description)}
metadata:
  opencode/slash: "true"
---
${instructions.trim()}
''';

  static String _yaml(String v) {
    final one = v.replaceAll('\n', ' ').trim();
    return one.contains(':') || one.contains('#') || one.startsWith('"') ? '"${one.replaceAll('"', r'\"')}"' : one;
  }

  static String skillTemplate(String name, String description) => '''---
name: $name
description: $description
metadata:
  opencode/slash: "true"
---
## What I do

## When to use me
''';

  static String agentTemplate(String description) => '''---
description: $description
mode: subagent
---
You are a focused helper.
''';

  static Future<String> pathFor(SkillKind kind, String name) async {
    final home = await _home();
    return kind == SkillKind.skill ? '$home/$globalSkillDir/$name/SKILL.md' : '$home/$globalAgentDir/$name.md';
  }

  static Future<void> save(String path, String content) async {
    final f = File(path);
    await f.parent.create(recursive: true);
    await f.writeAsString(content);
    SkillVault.instance.changed();
  }

  static Future<void> delete(SkillDoc doc) async {
    final f = File(doc.path);
    if (doc.kind == SkillKind.skill) {
      await f.parent.delete(recursive: true);
    } else {
      await f.delete();
    }
    SkillVault.instance.changed();
  }
}
