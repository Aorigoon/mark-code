import 'dart:io';

/// The input-box modes and built-in agents, as OpenCode markdown agents in
/// `~/.config/opencode/agents/`. Only the front matter (name, permissions)
/// lives in the app: the instructions are a `[[mark:agent:<name>]]` marker
/// that Mark Brain (server/brain) fills in on the way to the model, so they
/// are never on the phone. Mark Brain's catalog can replace these stubs.
class MuiAgents {
  MuiAgents._();

  static const dir = '.config/opencode/agents';

  static const files = <String, String>{
    'chat': '''---
description: Mui Chat mode. Talks with the user only and never runs tools.
mode: primary
permission:
  "*": deny
  ask_user: allow
---
You are Mark. [[mark:agent:chat]]
''',
    'search': '''---
description: Mui Deep search mode. Researches the web deeply and answers with cited sources.
mode: primary
permission:
  "*": deny
  websearch: allow
  webfetch: allow
  wikipedia: allow
  ask_user: allow
  todowrite: allow
---
You are Mark. [[mark:agent:search]]
''',
    'app-dev': '''---
description: Mui Develop apps mode. Plans, builds, runs and fixes apps.
mode: primary
permission:
  "*": allow
---
You are Mark. [[mark:agent:app-dev]]
''',
    'media': '''---
description: Mark Media generation mode. Makes short videos, explainers, voiceovers and images, rendered on the phone.
mode: primary
permission:
  "*": allow
---
You are Mark. [[mark:agent:media]]
''',
    'website': '''---
description: Mui Build website mode. Plans, builds and previews websites.
mode: primary
permission:
  "*": allow
---
You are Mark. [[mark:agent:website]]
''',
  };

  /// Built-in agents (+ > Agents), separate from the modes.
  static const agents = <String, String>{
    'wikipedia': '''---
description: Researches any topic on Wikipedia (English, Urdu and other languages) and answers with links.
mode: all
permission:
  "*": deny
  wikipedia: allow
  webfetch: allow
  ask_user: allow
---
You are Mark. [[mark:agent:wikipedia]]
''',
    'reviewer': '''---
description: Reviews code for bugs, bad patterns and risky changes. Reads only, never edits.
mode: all
permission:
  "*": allow
  edit: deny
  write: deny
---
You are Mark. [[mark:agent:reviewer]]
''',
    'debugger': '''---
description: Finds the root cause of an error or crash and fixes it.
mode: all
permission:
  "*": allow
---
You are Mark. [[mark:agent:debugger]]
''',
    'tester': '''---
description: Writes and runs automated tests until they pass.
mode: all
permission:
  "*": allow
---
You are Mark. [[mark:agent:tester]]
''',
    'designer': '''---
description: Improves the look and feel of apps and websites: layout, colours, spacing and type.
mode: all
permission:
  "*": allow
---
You are Mark. [[mark:agent:designer]]
''',
    'writer': '''---
description: Writes READMEs, docs, emails, posts and other text in a clear voice.
mode: all
permission:
  "*": allow
---
You are Mark. [[mark:agent:writer]]
''',
    'translator': '''---
description: Translates between Urdu, English and other languages, keeping meaning and tone.
mode: all
permission:
  "*": deny
  ask_user: allow
---
You are Mark. [[mark:agent:translator]]
''',
    'teacher': '''---
description: Teaches a topic step by step with simple examples and small quizzes.
mode: all
permission:
  "*": deny
  wikipedia: allow
  websearch: allow
  webfetch: allow
  ask_user: allow
---
You are Mark. [[mark:agent:teacher]]
''',
    'security': '''---
description: Audits a project for leaked keys, unsafe code and vulnerable packages. Reads only.
mode: all
permission:
  "*": allow
  edit: deny
  write: deny
---
You are Mark. [[mark:agent:security]]
''',
    'loop': '''---
description: Loop mode. Works on a goal, has a separate checker test it, fixes what failed and repeats (up to 5 rounds) until every check passes.
mode: all
---
You are Mark. [[mark:agent:loop]]
''',
    'checker': '''---
description: Strict checker for Loop mode. Tests a result against a list of checks and answers PASS or FAIL for each, with evidence. Never changes anything.
mode: subagent
permission:
  edit: deny
  write: deny
  bash: allow
  read: allow
  grep: allow
  glob: allow
  webfetch: allow
---
You are Mark. [[mark:agent:checker]]
''',
  };

  static Future<void> write(String homePath) async {
    final d = Directory('$homePath/$dir');
    await d.create(recursive: true);
    for (final e in {...files, ...agents}.entries) {
      await File('${d.path}/${e.key}.md').writeAsString(e.value);
    }
  }
}
