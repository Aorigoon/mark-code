/// Plugin format — ek folder, ek manifest, maujooda systems se jurra.
///
/// ZCode se seekha tareeqa (code apna hai): plugin apna code engine
/// me nahi ghusata; wo unhi cheezon ka bundle hai jo engine pehle
/// se samajhta hai — skills (SKILL.md), shell hooks (hooks.json)
/// aur MCP server config. Dart me runtime par naya code load karna
/// mumkin nahi (AOT), is liye plugin ki taqat yahi teen raaste hain.
///
/// Shakal:
/// ```
/// <pluginsDir>/<name>/
///   plugin.json   {"name":"...","version":"1.0.0",
///                  "description":"...","skills":"skills",
///                  "hooks":"hooks.json",
///                  "mcp":{"server-name":{...opencode mcp config...}}}
///   skills/<skill>/SKILL.md
///   hooks.json
/// ```
/// `skills`/`hooks`/`mcp` teeno optional hain. Manifest kharab ho
/// to wo plugin chhor diya jata hai, baaqi chalte hain.
library;

import 'dart:convert';
import 'dart:io';

import '../loop/tool_hooks.dart';
import '../skills/skill_loader.dart';
import '../tools/command_runner.dart';

class PluginInfo {
  final String name;
  final String version;
  final String description;
  final String dir;

  /// Plugin ke skills folder ka path (null = skills nahi).
  final String? skillsDir;

  /// Plugin ke hooks.json ka path (null = hooks nahi).
  final String? hooksFile;

  /// MCP server configs (opencode.json wali shakal) — caller inhe
  /// apni MCP config me merge karta hai.
  final Map<String, Object?> mcpServers;

  const PluginInfo({
    required this.name,
    required this.version,
    required this.description,
    required this.dir,
    this.skillsDir,
    this.hooksFile,
    this.mcpServers = const {},
  });
}

/// Plugins dir se saare valid plugins parho (naam ke hisaab se).
Future<List<PluginInfo>> loadPlugins(String pluginsDir) async {
  final out = <PluginInfo>[];
  final root = Directory(pluginsDir);
  try {
    if (!await root.exists()) return out;
    await for (final e in root.list()) {
      if (e is! Directory) continue;
      final plugin = await _readPlugin(e);
      if (plugin != null) out.add(plugin);
    }
  } catch (_) {}
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}

Future<PluginInfo?> _readPlugin(Directory dir) async {
  try {
    final manifest = File('${dir.path}/plugin.json');
    if (!await manifest.exists()) return null;
    final j = jsonDecode(await manifest.readAsString());
    if (j is! Map) return null;
    final name = j['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;

    // Manifest ke relative paths plugin folder ke andar hi rahen —
    // `../` se bahar ki file hook/skill nahi ban sakti.
    String? inside(String? rel) {
      if (rel == null || rel.isEmpty) return null;
      final norm = rel.replaceAll('\\', '/');
      if (norm.startsWith('/') || norm.split('/').contains('..')) return null;
      return '${dir.path}/$norm';
    }

    final skillsDir = inside(j['skills']?.toString() ?? 'skills');
    final hooksFile = inside(j['hooks']?.toString() ?? 'hooks.json');
    final mcp = j['mcp'];
    return PluginInfo(
      name: name,
      version: j['version']?.toString() ?? '0.0.0',
      description: j['description']?.toString() ?? '',
      dir: dir.path,
      skillsDir: skillsDir != null && await Directory(skillsDir).exists()
          ? skillsDir
          : null,
      hooksFile: hooksFile != null && await File(hooksFile).exists()
          ? hooksFile
          : null,
      mcpServers: mcp is Map ? mcp.cast<String, Object?>() : const {},
    );
  } catch (_) {
    return null;
  }
}

/// Saare plugins ke skills ek list me (naam takraye to pehla jeetta
/// hai — user ki apni skill caller pehle rakh kar jeet sakti hai).
Future<List<SkillInfo>> pluginSkills(List<PluginInfo> plugins) async {
  final out = <SkillInfo>[];
  final seen = <String>{};
  for (final plugin in plugins) {
    if (plugin.skillsDir == null) continue;
    for (final skill in await loadSkills(plugin.skillsDir!)) {
      if (seen.add(skill.name.toLowerCase())) out.add(skill);
    }
  }
  return out;
}

/// Saare plugins ke shell hooks ek [ToolHooks] me.
Future<ToolHooks> pluginHooks(
  List<PluginInfo> plugins,
  CommandRunner runner,
) async {
  var all = ToolHooks.none;
  for (final plugin in plugins) {
    if (plugin.hooksFile == null) continue;
    all = all + await loadShellHooks(plugin.hooksFile!, runner);
  }
  return all;
}
