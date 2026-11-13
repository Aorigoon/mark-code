/// Custom agents — markdown files (`<root>/.config/opencode/agents/`).
///
/// Har agent ek .md file hai: frontmatter (description, mode,
/// permission) + body (system prompt ki hidayat). OpenCode ki shakal
/// wahi hai — agent banana = file likhna. App ke built-in agents
/// (MuiAgents) bhi isi folder me hote hain, lekin un ke bodies me
/// `[[mark:agent:...]]` marker hota hai (Mark Brain bharta hai) — is
/// liye built-in modes ki hidayat ModeConfig me hardcoded hai aur
/// loader sirf user/AI ke banaye agents ke liye hai.
///
/// Permission format (OpenCode jaisa):
/// ```yaml
/// permission:
///   "*": deny
///   ask_user: allow
/// ```
/// OpenCode tool names Mark ke names me badalte hain (read→read_file,
/// edit→edit_file, write→write_file, bash→run_command, grep→
/// search_text, webfetch/websearch→browser, todowrite→todo,
/// skill→use_skill, question→ask_user).
library;

import 'dart:io';

import 'mode_config.dart';

class AgentDef {
  final String name;
  final String description;
  final String mode; // primary | subagent | all
  final String prompt; // body (marker strip karke)
  final Set<String>? allowedTools; // null = sab
  final bool allowsBuilding;

  const AgentDef({
    required this.name,
    required this.description,
    required this.mode,
    required this.prompt,
    this.allowedTools,
    required this.allowsBuilding,
  });

  ModeConfig toModeConfig() => ModeConfig(
    prompt: prompt,
    allowedTools: allowedTools,
    allowsBuilding: allowsBuilding,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'description': description,
    'mode': mode,
    'builtIn': false,
  };
}

/// OpenCode tool naam → Mark engine tool naam (null = na-mapped).
String? _mapTool(String name) {
  switch (name) {
    case 'read':
      return 'read_file';
    case 'edit':
      return 'edit_file';
    case 'write':
      return 'write_file';
    case 'bash':
      return 'run_command';
    case 'grep':
      return 'search_text';
    case 'glob':
      return 'glob';
    case 'webfetch':
    case 'websearch':
      return 'browser';
    case 'todowrite':
    case 'todo':
      return 'todo';
    case 'ask_user':
    case 'question':
      return 'ask_user';
    case 'wikipedia':
      return 'wikipedia';
    case 'skill':
      return 'use_skill';
    case 'task':
      return 'task';
    default:
      // Mark ke apne tool names (write_file waghera) seedhe chalte hain.
      return name.contains('_') ? name : null;
  }
}

/// Permission block parse karo → allowed tools (null = sab allowed).
Set<String>? _parsePermission(String frontmatter) {
  final lines = frontmatter.split('\n');
  var inPerm = false;
  String defaultRule = 'allow';
  final allow = <String>{};
  final deny = <String>{};
  for (final line in lines) {
    if (RegExp(r'^permission:\s*$').hasMatch(line)) {
      inPerm = true;
      continue;
    }
    if (inPerm) {
      final m = RegExp(
        r'^\s+([^:\s]+):\s*(allow|deny)\s*$',
      ).firstMatch(line);
      if (m == null) {
        // Indent khatam — permission block khatam.
        if (line.trim().isNotEmpty && !line.startsWith(' ')) {
          inPerm = false;
        }
        continue;
      }
      final key = m
          .group(1)!
          .replaceAll('"', '')
          .replaceAll("'", '');
      final rule = m.group(2)!;
      if (key == '*') {
        defaultRule = rule;
      } else {
        final mapped = _mapTool(key);
        if (mapped == null) continue;
        if (rule == 'allow') {
          allow.add(mapped);
        } else {
          deny.add(mapped);
        }
      }
    }
  }
  if (defaultRule == 'deny') {
    return allow;
  }
  if (deny.isEmpty) return null;
  // allow-all-minus-deny: filter ko deny list chahiye — ModeConfig
  // ke paas sirf allow-list hai, is liye yahan null nahi de sakte.
  // Caller (server) deny ko defaultTools se kaat-ta hai? Nahi —
  // asaan tareeqa: allow-list = sab built-in tools minus deny.
  // Wo list ModeConfig ko nahi maloom, is liye is case me deny ko
  // AgentDef ke zariye ModeConfig tak pohunchane ke liye allow-list
  // banani parti hai. Ye kaam loadAgents ke caller ka nahi — yahan
  // defaultTools import karke banate hain.
  return _allMinusDeny(deny);
}

Set<String>? _allMinusDeny(Set<String> deny) {
  // builtin_tools import cycle se bachne ke liye tool names yahan
  // hardcoded hain (defaultTools ke barabar rakho).
  const all = {
    'read_file',
    'write_file',
    'edit_file',
    'list_files',
    'search_text',
    'run_command',
    'glob',
    'todo',
    'ask_user',
    'start_server',
    'connect_provider',
    'request_secret',
    'verify_prompt',
    'schedule_task',
    'send_file',
    'show_card',
    'ui_card',
    'wikipedia',
    'set_watchdog',
    'browser',
    'add_provider',
    'add_mcp',
    'restart_engine',
    'task',
    'wake_alarms',
    'use_skill',
    'mark_tools',
    'generate_image',
    'generate_video',
  };
  final out = Set<String>.of(all)..removeAll(deny);
  return out;
}

String? _fm(String frontmatter, String key) {
  for (final line in frontmatter.split('\n')) {
    final m = RegExp(r'^([A-Za-z_][\w-]*):\s*(.*)$').firstMatch(line);
    if (m != null && m.group(1) == key) {
      var v = m.group(2)!.trim();
      if ((v.startsWith('"') && v.endsWith('"')) ||
          (v.startsWith("'") && v.endsWith("'"))) {
        v = v.substring(1, v.length - 1);
      }
      return v;
    }
  }
  return null;
}

/// Ek agent file parse karo. Null = file kharab ya khaali body.
AgentDef? parseAgentFile(String fileName, String text) {
  final m = RegExp(r'^---\s*\n([\s\S]*?)\n---\s*\n?([\s\S]*)$').firstMatch(
    text,
  );
  if (m == null) return null;
  final fm = m.group(1)!;
  var body = m.group(2)!.trim();
  // Mark Brain marker — hamare engine me is ka matlab nahi.
  body = body.replaceAll(RegExp(r'\[\[mark:agent:[^\]]+\]\]'), '').trim();
  if (body.isEmpty) return null;
  final name = fileName.replaceAll(RegExp(r'\.md$'), '');
  final allowed = _parsePermission(fm);
  final allowsBuilding =
      allowed == null ||
      allowed.contains('write_file') ||
      allowed.contains('edit_file');
  return AgentDef(
    name: name,
    description: _fm(fm, 'description') ?? '',
    mode: _fm(fm, 'mode') ?? 'all',
    prompt: body,
    allowedTools: allowed,
    allowsBuilding: allowsBuilding,
  );
}

/// Agents dir se saare custom agents parho.
Future<List<AgentDef>> loadAgents(String agentsDir) async {
  final dir = Directory(agentsDir);
  if (!await dir.exists()) return const [];
  final out = <AgentDef>[];
  await for (final e in dir.list()) {
    if (e is! File || !e.path.endsWith('.md')) continue;
    try {
      final text = await e.readAsString();
      final def = parseAgentFile(e.path.split('/').last, text);
      if (def != null) out.add(def);
    } catch (_) {}
  }
  out.sort((a, b) => a.name.compareTo(b.name));
  return out;
}

/// Custom agents ka store — CustomProviders jaisa. Server start aur
/// /instance/dispose par load hota hai.
class CustomAgents {
  static final _agents = <String, AgentDef>{};

  static List<AgentDef> get all => List.unmodifiable(_agents.values);

  static AgentDef? byId(String id) => _agents[id];

  static Future<void> load(String agentsDir) async {
    _agents.clear();
    for (final a in await loadAgents(agentsDir)) {
      // Built-in names (chat, plan...) ModeConfig ke hain — custom
      // file unhe override nahi karti.
      if (ModeConfig.isBuiltIn(a.name)) continue;
      _agents[a.name] = a;
    }
  }

  static void clearForTest() => _agents.clear();
}
