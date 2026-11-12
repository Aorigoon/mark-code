import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/opencode/models/models.dart';
import '../skills/skill_repository.dart';
import 'modes.dart';
import 'state/agent_controller.dart';

/// One agent the user can pick with "Use agent".
class AgentEntry {
  /// OpenCode agent name (null = default build agent).
  final String? name;
  final String label;
  final String description;
  final IconData icon;
  final String? emoji;

  /// false = sub-agent: invoked through the task tool instead of directly.
  final bool primary;
  final bool builtIn;

  const AgentEntry({
    required this.name,
    required this.label,
    required this.description,
    this.icon = Icons.smart_toy_outlined,
    this.emoji,
    this.primary = true,
    this.builtIn = false,
  });
}

/// Built-in agents (the engine's + the Mark modes) and the user's custom agents.
class AgentsCatalog {
  AgentsCatalog._();

  /// Fixed custom agents for screenshot tests (skips the filesystem).
  static List<AgentEntry>? debugCustom;

  static const _emojiKey = 'agent.emoji.';

  static List<AgentEntry> get builtIns {
    final seen = <String?>{};
    return [
      for (final a in _builtIns)
        if (seen.add(a.name)) a
    ];
  }

  /// Built-in agents shown under + > Agents, separate from the modes.
  static List<AgentEntry> get _builtIns => const [
        AgentEntry(
            name: 'wikipedia',
            label: 'Wikipedia researcher',
            description: 'Researches any topic on Wikipedia, in Urdu or English',
            icon: Icons.menu_book_rounded),
        AgentEntry(
            name: 'reviewer',
            label: 'Code reviewer',
            description: 'Finds bugs and risky code, never edits',
            icon: Icons.rate_review_outlined),
        AgentEntry(
            name: 'debugger',
            label: 'Debugger',
            description: 'Finds the real cause of an error and fixes it',
            icon: Icons.bug_report_outlined),
        AgentEntry(
            name: 'tester',
            label: 'Tester',
            description: 'Writes and runs tests until they pass',
            icon: Icons.fact_check_outlined),
        AgentEntry(
            name: 'designer',
            label: 'Designer',
            description: 'Improves layout, colours and spacing of apps and sites',
            icon: Icons.palette_outlined),
        AgentEntry(
            name: 'writer',
            label: 'Writer',
            description: 'Writes READMEs, docs, emails and posts',
            icon: Icons.edit_note_rounded),
        AgentEntry(
            name: 'translator',
            label: 'Translator',
            description: 'Translates Urdu, English and more',
            icon: Icons.translate_rounded),
        AgentEntry(
            name: 'teacher',
            label: 'Teacher',
            description: 'Teaches a topic step by step with examples',
            icon: Icons.school_outlined),
        AgentEntry(
            name: 'security',
            label: 'Security auditor',
            description: 'Checks for leaked keys and unsafe code, never edits',
            icon: Icons.shield_outlined),
        AgentEntry(
            name: 'general',
            label: 'General',
            description: 'Researches and runs multi-step side tasks',
            icon: Icons.hub_outlined,
            primary: false),
        AgentEntry(
            name: 'explore',
            label: 'Explore',
            description: 'Quickly finds files and answers questions about code',
            icon: Icons.manage_search_rounded,
            primary: false),
      ].map((a) => AgentEntry(
            name: a.name,
            label: a.label,
            description: a.description,
            icon: a.icon,
            primary: a.primary,
            builtIn: true)).toList();

  static final _builtInNames = {
    for (final m in ChatMode.values) m.agent ?? 'build',
    'build', 'plan', 'general', 'explore', 'title', 'summary', 'compaction',
    'wikipedia', 'reviewer', 'debugger', 'tester', 'designer', 'writer', 'translator', 'teacher', 'security',
  };

  static bool isBuiltIn(String name) => _builtInNames.contains(name);

  static Future<String?> emojiFor(String name) async =>
      (await SharedPreferences.getInstance()).getString('$_emojiKey$name');

  static Future<void> setEmoji(String name, String? emoji) async {
    final p = await SharedPreferences.getInstance();
    emoji == null || emoji.isEmpty ? await p.remove('$_emojiKey$name') : await p.setString('$_emojiKey$name', emoji);
  }

  /// Custom agents: markdown files on disk plus any extra agents the server reports.
  static Future<List<AgentEntry>> custom() async {
    if (debugCustom != null) return debugCustom!;
    final out = <String, AgentEntry>{};
    final prefs = await SharedPreferences.getInstance();
    try {
      for (final d in (await SkillRepository.list()).where((d) => d.kind == SkillKind.agent)) {
        if (isBuiltIn(d.name)) continue;
        out[d.name] = AgentEntry(
          name: d.name,
          label: d.name,
          description: d.description,
          emoji: prefs.getString('$_emojiKey${d.name}'),
          primary: d.mode != 'subagent',
        );
      }
    } catch (_) {
      // Linux not ready yet: fall back to what the server reports.
    }
    for (final OcAgent a in AgentController.instance.agents) {
      if (isBuiltIn(a.name) || out.containsKey(a.name)) continue;
      out[a.name] = AgentEntry(
        name: a.name,
        label: a.name,
        description: a.description ?? '',
        emoji: prefs.getString('$_emojiKey${a.name}'),
        primary: a.isPrimary,
      );
    }
    return out.values.toList()..sort((a, b) => a.label.compareTo(b.label));
  }

  static Future<List<AgentEntry>> all() async => [...builtIns, ...await custom()];
}
