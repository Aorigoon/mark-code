/// Skills — SKILL.md files (`<root>/.config/opencode/skills/<name>/`).
///
/// Har skill ka frontmatter (name, description) list me aata hai; poora
/// SKILL.md `use_skill` tool se parha jata hai. Built-in skills
/// (mark-clean, tool-maker, youtube) app assets se aati hain; user ki
/// apni skills isi folder me banti hain.
library;

import 'dart:io';

class SkillInfo {
  final String name;
  final String description;
  final String path;
  const SkillInfo({
    required this.name,
    required this.description,
    required this.path,
  });
}

/// Frontmatter (`---\nkey: value\n---`) se ek key nikalo.
String? frontmatterValue(String text, String key) {
  final m = RegExp(
    r'^---\s*\n([\s\S]*?)\n---',
  ).firstMatch(text);
  if (m == null) return null;
  for (final line in m.group(1)!.split('\n')) {
    final kv = RegExp(r'^([A-Za-z_][\w-]*):\s*(.*)$').firstMatch(line);
    if (kv != null && kv.group(1) == key) {
      var v = kv.group(2)!.trim();
      if ((v.startsWith('"') && v.endsWith('"')) ||
          (v.startsWith("'") && v.endsWith("'"))) {
        v = v.substring(1, v.length - 1);
      }
      return v;
    }
  }
  return null;
}

/// Skills dir se saari skills (name + description) parho.
Future<List<SkillInfo>> loadSkills(String skillsDir) async {
  final dir = Directory(skillsDir);
  if (!await dir.exists()) return const [];
  final out = <SkillInfo>[];
  await for (final e in dir.list()) {
    if (e is! Directory) continue;
    final file = File('${e.path}/SKILL.md');
    if (!await file.exists()) continue;
    try {
      final text = await file.readAsString();
      final name =
          frontmatterValue(text, 'name') ??
          e.path.split('/').last;
      final description = frontmatterValue(text, 'description') ?? '';
      out.add(
        SkillInfo(name: name, description: description, path: file.path),
      );
    } catch (_) {}
  }
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}

/// Ek skill ka poora SKILL.md parho. Null = skill nahi mili.
Future<String?> readSkill(String skillsDir, String name) async {
  final kebab = name.trim().toLowerCase();
  final file = File('$skillsDir/$kebab/SKILL.md');
  try {
    if (await file.exists()) return await file.readAsString();
  } catch (_) {}
  // Naam frontmatter se mukhtalif ho sakta hai — saari scan karo.
  for (final s in await loadSkills(skillsDir)) {
    if (s.name.toLowerCase() == kebab) {
      try {
        return await File(s.path).readAsString();
      } catch (_) {
        return null;
      }
    }
  }
  return null;
}

/// System prompt ke liye skills ki list (ek line har skill).
String skillsPromptSection(List<SkillInfo> skills) {
  if (skills.isEmpty) return '';
  final lines = skills.map(
    (s) => '- `${s.name}`: ${s.description}',
  );
  return 'Available skills (use_skill tool se poori hidayat parho, phir us par amal karo):\n${lines.join('\n')}';
}
