/// Input-box modes aur built-in agents (MuiAgents jaisa).
///
/// Client prompt ke saath `agent` bhejta hai (mode ka agent naam, ya
/// null = auto). Server is se mode ki hidayat + tool filter + AppBuilder
/// platform lagata hai. MuiAgents ki permission lists (OpenCode tool
/// names) Mark engine ke tool names me badli hui hain:
///
/// read→read_file, edit→edit_file, write→write_file, bash→run_command,
/// grep→search_text, webfetch→browser, websearch→browser,
/// todowrite→todo.
library;

import 'agent_loader.dart';

class ModeConfig {
  /// Mode ki hidayat — system prompt me jorti hai.
  final String prompt;

  /// Allowed tools (null = sab). Mode ke bahar ke tools model ko
  /// dikhte hi nahi.
  final Set<String>? allowedTools;

  /// AppBuilder platform override ('flutter' | 'react-web' | null).
  final String? appBuilderPlatform;

  /// Build requests AppBuilder se guzrein ya normal loop se. Read-only
  /// aur talk-only modes me AppBuilder band hai (wo files banata hai).
  final bool allowsBuilding;

  const ModeConfig({
    required this.prompt,
    this.allowedTools,
    this.appBuilderPlatform,
    this.allowsBuilding = true,
  });

  /// Built-in modes/agents (GET /agent ke liye): naam, description, mode.
  static const builtInAgents = [
    (
      'chat',
      'Chat mode. Talks with the user only and never runs tools.',
      'primary',
    ),
    (
      'search',
      'Deep search mode. Researches the web deeply and answers with cited sources.',
      'primary',
    ),
    (
      'app-dev',
      'Develop apps mode. Plans, builds, runs and fixes apps.',
      'primary',
    ),
    (
      'media',
      'Media generation mode. Makes short videos, explainers, voiceovers and images, rendered on the phone.',
      'primary',
    ),
    (
      'website',
      'Build website mode. Plans, builds and previews websites.',
      'primary',
    ),
    ('plan', 'Plan mode. Writes a plan first, changes nothing.', 'primary'),
    (
      'wikipedia',
      'Researches any topic on Wikipedia and answers with links.',
      'all',
    ),
    (
      'reviewer',
      'Reviews code for bugs, bad patterns and risky changes. Reads only, never edits.',
      'all',
    ),
    (
      'debugger',
      'Finds the root cause of an error or crash and fixes it.',
      'all',
    ),
    ('tester', 'Writes and runs automated tests until they pass.', 'all'),
    (
      'designer',
      'Improves the look and feel of apps and websites: layout, colours, spacing and type.',
      'all',
    ),
    (
      'writer',
      'Writes READMEs, docs, emails, posts and other text in a clear voice.',
      'all',
    ),
    (
      'translator',
      'Translates between Urdu, English and other languages, keeping meaning and tone.',
      'all',
    ),
    (
      'teacher',
      'Teaches a topic step by step with simple examples and small quizzes.',
      'all',
    ),
    (
      'security',
      'Audits a project for leaked keys, unsafe code and vulnerable packages. Reads only.',
      'all',
    ),
    (
      'loop',
      'Loop mode. Works on a goal, has a separate checker test it, fixes what failed and repeats until every check passes.',
      'all',
    ),
    (
      'checker',
      'Strict checker for Loop mode. Tests a result against checks and answers PASS or FAIL for each, with evidence.',
      'subagent',
    ),
  ];

  /// Naam built-in hai ya custom agent ho sakta hai.
  static bool isBuiltIn(String name) => builtInAgents.any((a) => a.$1 == name);

  static const _readOnly = {
    'read_file',
    'list_files',
    'search_text',
    'glob',
    'todo',
    'wikipedia',
    'use_skill',
  };

  static const _noWrite = {
    'read_file',
    'list_files',
    'search_text',
    'glob',
    'todo',
    'run_command',
    'wikipedia',
    'browser',
    'ask_user',
    'start_server',
    'use_skill',
    'mark_tools',
    'task',
  };

  static ModeConfig forAgent(String? agent) {
    switch (agent) {
      case 'chat':
        return const ModeConfig(
          prompt:
              'Chat mode: sirf baat karo — koi tool mat chalao (ask_user ke ilawa). Sawal ka jawab do, samjhao, likho. Kaam karne ke liye user ko Agent mode me bhejo.',
          allowedTools: {'ask_user'},
          allowsBuilding: false,
        );
      case 'search':
        return const ModeConfig(
          prompt:
              'Deep search mode: web par gehraai se research karo aur har jawab ke saath sources (links) do. Kai sources parho, un ka mawazna karo, phir jawab do. Koi file mat badlo.',
          allowedTools: {'browser', 'wikipedia', 'ask_user', 'todo'},
          allowsBuilding: false,
        );
      case 'app-dev':
        return const ModeConfig(
          prompt:
              'Develop apps mode: app plan karo, banao, chalao aur fix karo. Pehle plan, phir build, phir verify (analyze/test/build).',
          appBuilderPlatform: 'flutter',
        );
      case 'website':
        return const ModeConfig(
          prompt:
              'Build website mode: website plan karo, banao aur preview do. React + Astryx components use karo. Bananay ke baad start_server se preview link do.',
          appBuilderPlatform: 'react-web',
        );
      case 'media':
        return const ModeConfig(
          prompt:
              'Media generation mode: chhoti videos, explainers, voiceovers aur images banao — phone par render hoti hain. Pehle use_skill se mutaliqa skill parho (youtube skill video workflow ke liye; mark_tools se video tools dekho). Images ke liye generate_image, videos ke liye generate_video use karo. Video editing/ffmpeg ke liye pehle apt se python3 + ffmpeg install karne par sakte ho (rootfs me pehle se nahi hain). Bani hui file send_file se user ko do.',
          appBuilderPlatform: null,
        );
      case 'plan':
        return const ModeConfig(
          prompt:
              'Plan mode: pehle plan likho, kuch mat badlo. Code parho, samjho, phir tafseeli plan do (steps, files, risks). User ke approve karne par hi Agent mode me implement hoga.',
          allowedTools: _readOnly,
          allowsBuilding: false,
        );
      case 'wikipedia':
        return const ModeConfig(
          prompt:
              'Wikipedia research: kisi bhi topic par Wikipedia (English, Urdu, doosri zabaanein) se research karo aur links ke saath jawab do.',
          allowedTools: {'wikipedia', 'browser', 'ask_user'},
          allowsBuilding: false,
        );
      case 'reviewer':
        return const ModeConfig(
          prompt:
              'Code reviewer: code me bugs, ghalat patterns aur risky changes dhoondho. Sirf parho — kuch mat badlo. Har masle ke saath file, line aur fix ki tajweez do.',
          allowedTools: _noWrite,
          allowsBuilding: false,
        );
      case 'debugger':
        return const ModeConfig(
          prompt:
              'Debugger: error ya crash ki root cause dhoondho aur fix karo. Pehle reproduce karo, phir cause, phir chhota fix, phir verify.',
        );
      case 'tester':
        return const ModeConfig(
          prompt:
              'Tester: automated tests likho aur chalao — jab tak pass na hon, fix karte raho.',
        );
      case 'designer':
        return const ModeConfig(
          prompt:
              'Designer: apps aur websites ki look behtar karo — layout, rang, spacing, type. Design tokens use karo; Lucide icons only.',
        );
      case 'writer':
        return const ModeConfig(
          prompt:
              'Writer: README, docs, email, post ya koi bhi text saaf aur achhi zaban me likho.',
        );
      case 'translator':
        return const ModeConfig(
          prompt:
              'Translator: Urdu, English aur doosri zabanon ke beech tarjuma karo — matlab aur lehja barkarar rakho. Sirf tarjuma do, koi tool mat chalao.',
          allowedTools: {'ask_user'},
          allowsBuilding: false,
        );
      case 'teacher':
        return const ModeConfig(
          prompt:
              'Teacher: topic step by step sikhao — simple misalein aur chhote quizzes ke saath.',
          allowedTools: {'wikipedia', 'browser', 'ask_user'},
          allowsBuilding: false,
        );
      case 'security':
        return const ModeConfig(
          prompt:
              'Security audit: project me leaked keys, unsafe code aur vulnerable packages dhoondho. Sirf parho — kuch mat badlo. Har finding ke saath severity aur fix do.',
          allowedTools: _noWrite,
          allowsBuilding: false,
        );
      case 'loop':
        return const ModeConfig(
          prompt:
              'Loop mode: goal par kaam karo, phir task tool se ek checker subagent banwao jo result ko checks ke khilaf test kare (PASS/FAIL, evidence ke saath), fail hone par fix karo aur dobara check karwao — 5 rounds tak, jab tak sab checks pass na ho jayein.',
        );
      case 'checker':
        return const ModeConfig(
          prompt:
              'Strict checker: result ko di hui checks ke khilaf test karo aur har check ka PASS ya FAIL jawab do — evidence ke saath. Kuch mat badlo.',
          allowedTools: {
            'read_file',
            'search_text',
            'glob',
            'run_command',
            'browser',
          },
          allowsBuilding: false,
        );
      default:
        // Custom agent (user/AI ne .md file se banaya ho)?
        if (agent != null) {
          final custom = CustomAgents.byId(agent);
          if (custom != null) return custom.toModeConfig();
        }
        // auto (null) ya unknown agent — poora agent.
        return const ModeConfig(
          prompt: 'Agent mode: kaam end-to-end karo — plan, implement, verify.',
        );
    }
  }

  /// Tools ko mode ke mutabiq filter karo.
  List<T> filter<T>(List<T> tools, String Function(T) nameOf) {
    final allowed = allowedTools;
    if (allowed == null) return tools;
    return tools.where((t) => allowed.contains(nameOf(t))).toList();
  }
}
