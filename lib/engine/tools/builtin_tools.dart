/// Built-in tools — file parhna/likhna, search, command.
///
/// Yehi wo auzaar hain jin se agent code likhta, parhta aur chalata hai.
/// Sab tools workspace ke andar hi kaam karte hain.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../loop/tool_call_validator.dart';
import '../mcp/mcp_client.dart';
import '../providers/custom_providers.dart';
import '../providers/provider.dart';
import '../skills/skill_loader.dart';
import '../server/preview_server.dart';
import 'bash_policy.dart';
import 'checkpoint.dart';
import 'extra_tools.dart';
import 'lsp_tool.dart';
import 'tool.dart';

String _resolve(ToolContext ctx, String path) {
  var p = path;
  // Mobile: model ko guest path nazar aata hai ('/root/projects/...')
  // lekin file tools host path par kaam karte hain. Guest-absolute path
  // ko host path me badlo — warna har absolute path "workspace ke bahar"
  // keh kar fail hota tha (v8 se pehle yahi hota raha).
  final guest = ctx.guestWorkspaceDir;
  if (guest != null && guest.isNotEmpty && p.startsWith('/')) {
    final g = guest.endsWith('/')
        ? guest.substring(0, guest.length - 1)
        : guest;
    if (p == g || p.startsWith('$g/')) {
      p = ctx.workspaceDir + p.substring(g.length);
    }
  }
  final workspace = ctx.workspaceDir;
  if (ToolCallValidator.isPathInsideWorkspace(workspace, p)) {
    if (p.startsWith('/')) return p;
    return '$workspace/$p';
  }
  final guestRoot = ctx.guestWorkspaceDir ?? workspace;
  throw ArgumentError(
    'Path workspace ke bahar hai: $path.\n${workspaceListing(ctx)}\n'
    'Sirf workspace-relative paths (jaise index.html, lib/main.dart) '
    'ya workspace ka absolute path ($guestRoot/...) use karo. Farzi '
    'path mat banao — pehle list_files (path ".") se asal files dekho.',
  );
}

/// Workspace ki asal listing (top level, capped) — error ke saath jati
/// hai taake agent andaze ke path banane ke bajaye asal files dekhe.
String workspaceListing(ToolContext ctx) {
  final guest = ctx.guestWorkspaceDir ?? ctx.workspaceDir;
  try {
    final entries = Directory(ctx.workspaceDir).listSync()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (entries.isEmpty) return 'Workspace ($guest) khaali hai.';
    final names = entries
        .take(40)
        .map((e) {
          final n = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
          return e is Directory ? '$n/' : n;
        })
        .join(', ');
    final more = entries.length > 40 ? ' … (${entries.length - 40} aur)' : '';
    return 'Asal workspace: $guest\nUs ke andar hai: $names$more';
  } catch (_) {
    return 'Asal workspace: $guest';
  }
}

/// File/dir na mile to sirf "nahi mili" nahi — asal workspace + listing
/// + hidayat, taake agent sahi path khud dhoondhe, wohi ghalat path
/// dobara try na kare aur farzi /root/projects/... path na banaye.
String notFoundMessage(ToolContext ctx, String kind, Object? path) =>
    '$kind nahi mili: $path\n${workspaceListing(ctx)}\n'
    'Yehi path dobara try mat karo. Pehle list_files (path ".") ya '
    'glob se asal files dekho, phir workspace-relative path use karo '
    '(jaise script.js ya lib/main.dart). Workspace se bahar ka ya '
    'andaze ka absolute path mat banao.';

/// ChatBridge.slug jaisa rule (app se match karta hai) — bridge file
/// ke key ke liye.
String bridgeSlug(String s) {
  final t = s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final cut = t.length > 60 ? t.substring(0, 60) : t;
  return cut.isEmpty ? 'task' : cut;
}

/// Bridge file ka jawab parho — sirf [sinceMs] ke baad ka (2s grace,
/// .ts tools jaisa). Null = abhi koi jawab nahi.
Future<Map<String, Object?>?> readBridgeAnswer(
  String bridgeDir,
  String tool,
  String key,
  int sinceMs,
) async {
  final file = File('$bridgeDir/$tool-$key.json');
  try {
    if (!await file.exists()) return null;
    final j = jsonDecode(await file.readAsString());
    if (j is! Map) return null;
    final ts = j['ts'];
    if (ts is int && ts >= sinceMs - 2000) return j.cast<String, Object?>();
    return null;
  } catch (_) {
    return null;
  }
}

/// bridgeDir (`<root>/.mui/bridge`) se proot root nikalo — `.mark/` aur
/// `.mui/` ki doosri files (secrets.env, watchdog.json, schedules.json)
/// ke liye.
String prootRootFromBridge(String bridgeDir) =>
    Directory(bridgeDir).parent.parent.path;

/// Engine reload ka flag chhoo do — ChatBridge is ke baad (jab koi chat
/// busy nahi hoti) POST /instance/dispose se engine reload karwata hai.
Future<void> touchReloadFlag(String bridgeDir) async {
  final flag = File('${Directory(bridgeDir).parent.path}/reload-engine');
  await flag.parent.create(recursive: true);
  await flag.writeAsString('${DateTime.now().millisecondsSinceEpoch}');
}

Map<String, Object?> _strProp(String desc) => {
  'type': 'string',
  'description': desc,
};

/// File parho (poori ya lines ki range).
class ReadFileTool extends Tool {
  @override
  bool get isReadOnly => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'read_file',
    description:
        'Read a file. ALWAYS read before editing. The "N: " line-number prefix is for reference only — it is NOT part of the file content, never include it in old_text. Prefer one larger read (limit up to 1000) over many small slices. To find specific content in a large file, use search_text first instead of reading the whole file.',
    parameters: {
      'type': 'object',
      'properties': {
        'path': _strProp(
          'Workspace-relative path (jaise lib/main.dart), ya workspace ka absolute path.',
        ),
        'offset': {
          'type': 'integer',
          'description': 'Pehli line (1-based). Default 1.',
        },
        'limit': {
          'type': 'integer',
          'description': 'Kitni lines parhni hain. Default 1000.',
        },
      },
      'required': ['path'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final full = _resolve(ctx, args['path'] as String);
      final file = File(full);
      if (!await file.exists()) {
        return ToolResult.fail(notFoundMessage(ctx, 'File', args['path']));
      }
      final lines = await file.readAsLines();
      final offset = (args['offset'] as num?)?.toInt() ?? 1;
      final limit = (args['limit'] as num?)?.toInt() ?? 1000;
      final start = (offset - 1).clamp(0, lines.length);
      final end = (start + limit).clamp(0, lines.length);
      final out = StringBuffer();
      for (var i = start; i < end; i++) {
        out.writeln('${i + 1}: ${lines[i]}');
      }
      if (end < lines.length) {
        out.writeln('… (${lines.length - end} lines baaqi)');
      }
      return ToolResult.ok(out.toString());
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}

/// Nayi file likho ya poori file overwrite karo.
class WriteFileTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'write_file',
    description:
        'Write a file (create new or overwrite the whole file). Parent directories are created automatically. For small changes to an existing file use edit_file instead — rewriting a whole file wastes tokens and risks losing content. Write real, complete code, not a stub.',
    parameters: {
      'type': 'object',
      'properties': {
        'path': _strProp(
          'Workspace-relative path (jaise lib/main.dart), ya workspace ka absolute path.',
        ),
        'content': _strProp('Poora content.'),
      },
      'required': ['path', 'content'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final full = _resolve(ctx, args['path'] as String);
      final file = File(full);
      await file.parent.create(recursive: true);
      await file.writeAsString(args['content'] as String);
      return ToolResult.ok('Likha gaya: ${args['path']}');
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}

/// File me exact text badlo (surgical edit).
class EditFileTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'edit_file',
    description:
        'Change exact text in a file (surgical edit). old_text must match EXACTLY (including whitespace) and must identify a UNIQUE location — if it matches more than once the edit FAILS, so include surrounding lines for context. NEVER include the "N: " line-number prefix from read_file output in old_text. If old_text is not found, read the file again to see the exact text. Use new_text "" to delete.',
    parameters: {
      'type': 'object',
      'properties': {
        'path': _strProp(
          'Workspace-relative path (jaise lib/main.dart), ya workspace ka absolute path.',
        ),
        'old_text': _strProp('Badalne wala exact text.'),
        'new_text': _strProp('Naya text (khaali ho to delete).'),
      },
      'required': ['path', 'old_text', 'new_text'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final full = _resolve(ctx, args['path'] as String);
      final file = File(full);
      if (!await file.exists()) {
        return ToolResult.fail(notFoundMessage(ctx, 'File', args['path']));
      }
      final content = await file.readAsString();
      final oldText = args['old_text'] as String;
      final newText = args['new_text'] as String;
      if (oldText.isEmpty) {
        return const ToolResult.fail(
          'old_text khaali hai — kuch badalna hai to wo text do.',
        );
      }
      final count = oldText.allMatches(content).length;
      if (count == 0) {
        // Exact na mile to line-normalized match try karo (trailing
        // whitespace + smart quotes/dashes ignore karo).
        final lines = content.split('\n');
        final at = _fuzzyLineMatch(lines, oldText.split('\n'));
        if (at < 0) {
          return const ToolResult.fail(
            'old_text file me nahi mila. Pehle read_file se exact text dekho.',
          );
        }
        final replacement = newText.isEmpty ? <String>[] : newText.split('\n');
        final updated = [
          ...lines.sublist(0, at),
          ...replacement,
          ...lines.sublist(at + oldText.split('\n').length),
        ].join('\n');
        await file.writeAsString(updated);
        return ToolResult.ok('Edit ho gaya (fuzzy match): ${args['path']}');
      }
      if (count > 1) {
        return ToolResult.fail(
          'old_text file me $count jagah mila — unique nahi hai. '
          'Zyada context (aage-peeche ki lines) de kar dobara try karo.',
        );
      }
      final updated = content.replaceFirst(oldText, newText);
      await file.writeAsString(updated);
      return ToolResult.ok('Edit ho gaya: ${args['path']}');
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }

  /// Lines ko normalize karke needle dhoondo (trailing whitespace +
  /// smart quotes/dashes ignore). Mili to pehli line ka index, warna -1.
  static int _fuzzyLineMatch(List<String> lines, List<String> needle) {
    String norm(String s) => s
        .trimRight()
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('—', '-')
        .replaceAll('–', '-');
    final nNeedle = needle.map(norm).toList();
    for (var i = 0; i + nNeedle.length <= lines.length; i++) {
      var ok = true;
      for (var j = 0; j < nNeedle.length; j++) {
        if (norm(lines[i + j]) != nNeedle[j]) {
          ok = false;
          break;
        }
      }
      if (ok) return i;
    }
    return -1;
  }
}

/// Directory ki listing.
class ListFilesTool extends Tool {
  @override
  bool get isReadOnly => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'list_files',
    description:
        'List files and folders in a directory (2 levels). Use glob to find files by pattern across the whole workspace, and search_text to find content inside files. Do not use run_command (ls/find) for listing — this tool is faster and safer.',
    parameters: {
      'type': 'object',
      'properties': {
        'path': _strProp(
          'Workspace-relative path (default "."), ya workspace ka absolute path.',
        ),
      },
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final rel = (args['path'] as String?) ?? '.';
      final full = _resolve(ctx, rel);
      final dir = Directory(full);
      if (!await dir.exists()) {
        return ToolResult.fail(notFoundMessage(ctx, 'Directory', rel));
      }
      final out = StringBuffer();
      await for (final e in dir.list(recursive: false)) {
        final isDir = e is Directory;
        out.writeln('${isDir ? '[dir] ' : ''}${e.uri.pathSegments.last}');
        if (isDir) {
          await for (final sub in Directory(e.path).list(recursive: false)) {
            out.writeln('  ${sub.uri.pathSegments.last}');
          }
        }
      }
      return ToolResult.ok(out.toString());
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}

/// Workspace me text dhoondo (grep jaisa).
class SearchTextTool extends Tool {
  @override
  bool get isReadOnly => true;

  static const _skipDirs = {
    '.git',
    '.dart_tool',
    'build',
    'node_modules',
    '.idea',
  };

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'search_text',
    description:
        'Search file contents in the workspace (like grep). Search BEFORE editing when you do not know exactly where something is. Set regex=true for a regular expression, and path to limit the search to one directory. Binary files and build folders are skipped.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': _strProp('Dhoondhne wala text ya regex pattern.'),
        'regex': {
          'type': 'boolean',
          'description': 'true ho to query ko regex samjho. Default false.',
        },
        'path': _strProp(
          'Sirf is directory ke andar dhoondo (default poora workspace).',
        ),
        'max_results': {'type': 'integer', 'description': 'Default 30.'},
      },
      'required': ['query'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final query = args['query'] as String;
      final isRegex = args['regex'] == true || args['regex'] == 'true';
      final maxResults = (args['max_results'] as num?)?.toInt() ?? 30;
      RegExp? pattern;
      if (isRegex) {
        try {
          pattern = RegExp(query);
        } catch (e) {
          return ToolResult.fail('Regex ghalat hai: $e');
        }
      }
      bool matches(String line) =>
          pattern != null ? pattern.hasMatch(line) : line.contains(query);
      final hits = <String>[];
      Future<void> searchFile(File file) async {
        if (file.lengthSync() > 1024 * 1024) return;
        try {
          final lines = await file.readAsLines();
          for (var i = 0; i < lines.length; i++) {
            if (matches(lines[i])) {
              final rel = file.path.replaceFirst('${ctx.workspaceDir}/', '');
              hits.add('$rel:${i + 1}: ${lines[i].trim()}');
              if (hits.length >= maxResults) return;
            }
          }
        } catch (_) {
          // Binary file — skip.
        }
      }

      final scope = args['path'] as String?;
      if (scope != null && scope.isNotEmpty) {
        final full = _resolve(ctx, scope);
        if (await File(full).exists()) {
          await searchFile(File(full));
        } else {
          final root = Directory(full);
          if (!await root.exists()) {
            return ToolResult.fail(notFoundMessage(ctx, 'Directory', scope));
          }
          await for (final e in root.list(
            recursive: true,
            followLinks: false,
          )) {
            if (hits.length >= maxResults) break;
            if (e is! File) continue;
            if (e.path.split('/').any(_skipDirs.contains)) continue;
            await searchFile(e);
          }
        }
      } else {
        final root = Directory(ctx.workspaceDir);
        await for (final e in root.list(recursive: true, followLinks: false)) {
          if (hits.length >= maxResults) break;
          if (e is! File) continue;
          if (e.path.split('/').any(_skipDirs.contains)) continue;
          await searchFile(e);
        }
      }
      if (hits.isEmpty) return ToolResult.ok('Kuch nahi mila: "$query"');
      return ToolResult.ok(hits.join('\n'));
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}

/// Shell command chalao (workspace ke andar).
class RunCommandTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'run_command',
    description:
        'Run a shell command in the workspace environment — desktop par asal shell, phone par proot Ubuntu (no terminal, no TTY). Prefer the dedicated tools over shell commands: read/write/edit files with the file tools, find files with glob, search with search_text — do not use cat/sed/awk/echo to edit files. Never run interactive commands (vim, nano, ssh, anything that asks for input). Always use non-interactive flags (apt-get -y, npm --yes). Do NOT chain commands with echo "====" separators, and do NOT poll for completion — run the command and wait for its result. Before using a tool (python3, node, git, curl) check with `which`; if missing, install with apt-get update && apt-get install -y <package>. Destructive commands (rm -rf, format) are blocked.',
    parameters: {
      'type': 'object',
      'properties': {
        'command': _strProp('Chalane wala command.'),
        'workdir': _strProp(
          'Command kis directory me chale (workspace-relative). Default workspace root.',
        ),
        'timeout_seconds': {'type': 'integer', 'description': 'Default 120.'},
      },
      'required': ['command'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final command = args['command'] as String;
    // Bash policy ki deny list yahan bhi hai (tool seedha bhi chal
    // sakta hai, sirf loop se nahi). Ask wala hissa loop me hai —
    // approval wahan user se hoti hai.
    final verdict = classifyCommand(command);
    if (verdict.isDenied) {
      return ToolResult.fail(
        'Ye command blocked hai (${verdict.reason}). '
        'Mehfooz tareeqa use karo.',
      );
    }
    final timeout = Duration(
      seconds: (args['timeout_seconds'] as num?)?.toInt() ?? 120,
    );
    final workdir = args['workdir'] as String?;
    final cwd = workdir == null || workdir.isEmpty
        ? ctx.workspaceDir
        : _resolve(ctx, workdir);
    final res = await ctx.runner.run(command, cwd: cwd, timeout: timeout);
    final out = StringBuffer();
    if (res.stdout.isNotEmpty) out.writeln(res.stdout);
    if (res.stderr.isNotEmpty) out.writeln('STDERR:\n${res.stderr}');
    if (res.timedOut) out.writeln('[timeout]');
    final text = truncateOutput(out.toString());
    if (!res.ok) {
      return ToolResult.fail('Exit ${res.exitCode}:\n$text');
    }
    return ToolResult.ok(text.isEmpty ? '(koi output nahi)' : text);
  }
}

/// Files ko pattern se dhoondo (glob).
class GlobTool extends Tool {
  @override
  bool get isReadOnly => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'glob',
    description:
        'Find files by glob pattern, e.g. "lib/**/*.dart" or "**/pubspec.yaml". Use this (not the shell) to discover files. ** matches any number of directories, * matches within one directory, ? matches one character. Returns at most 100 paths.',
    parameters: {
      'type': 'object',
      'properties': {'pattern': _strProp('Glob pattern, jaise "**/*.dart".')},
      'required': ['pattern'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final pattern = args['pattern'] as String;
      final re = _globToRegExp(pattern);
      final root = Directory(ctx.workspaceDir);
      final hits = <String>[];
      await for (final e in root.list(recursive: true, followLinks: false)) {
        if (hits.length >= 100) break;
        if (e is! File) continue;
        final rel = e.path.replaceFirst('${ctx.workspaceDir}/', '');
        if (rel.split('/').any(SearchTextTool._skipDirs.contains)) continue;
        if (re.hasMatch(rel)) hits.add(rel);
      }
      if (hits.isEmpty) return ToolResult.ok('Koi file nahi mili: "$pattern"');
      hits.sort();
      return ToolResult.ok(hits.join('\n'));
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }

  static RegExp _globToRegExp(String pattern) {
    final buf = StringBuffer('^');
    var i = 0;
    while (i < pattern.length) {
      final c = pattern[i];
      if (c == '*') {
        if (i + 1 < pattern.length && pattern[i + 1] == '*') {
          buf.write('.*');
          i += 2;
          if (i < pattern.length && pattern[i] == '/') {
            buf.write('/?');
            i++;
          }
        } else {
          buf.write('[^/]*');
          i++;
        }
      } else if (c == '?') {
        buf.write('[^/]');
        i++;
      } else {
        buf.write(RegExp.escape(c));
        i++;
      }
    }
    buf.write(r'$');
    return RegExp(buf.toString());
  }
}

/// Kaam ki list (plan) — multi-step task ka holder.
class TodoTool extends Tool {
  // Per-run state: defaultTools() har run me naye instances banata hai,
  // is liye list ek run ke andar hi rehti hai.
  var _items = <String>[];

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'todo',
    description:
        'Track the plan for a multi-step task (3 or more distinct steps). Call this with the FULL list every time — it replaces the old list. Mark items done as you finish them; the user sees this as your working plan. Format items like "[ ] Write the parser", "[x] Add tests", "[~] Fix the build (in progress)".',
    parameters: {
      'type': 'object',
      'properties': {
        'items': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'Poori list (har dafa poori bhejo).',
        },
      },
      'required': ['items'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final items =
        (args['items'] as List?)?.map((e) => e.toString()).toList() ?? [];
    _items = items;
    if (_items.isEmpty) return ToolResult.ok('Plan khaali hai.');
    return ToolResult.ok('Plan:\n${_items.map((i) => '- $i').join('\n')}');
  }
}

/// User se sawal poochho — OpenCode jaisa ask_user.
///
/// Client is tool call ko chat me interactive card ki tarah dikhata hai
/// (sawal + tappable options); user option tap karta hai ya jawab likhta
/// hai, aur wo agle turn me model ko milta hai. Call ke baad loop turn
/// khatam kar deta hai (waiting_user) — model ko jawab ka intezar karna
/// hota hai, apne sawal ka jawab khud nahi dena.
class AskUserTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'ask_user',
    description:
        'Ask the user a question when you need a decision, a preference, or a clarification to continue. The user sees the question with tappable options in the chat. Use this INSTEAD of asking in plain text. Ask ONE question per call, with 2-4 clear options (label + short description). If you recommend an option, put it first and add "(Recommended)" to its label. After calling this tool, STOP — do NOT answer your own question, do NOT continue working. The user\'s answer will come as their next message, then you continue.',
    parameters: {
      'type': 'object',
      'properties': {
        'question': _strProp('Sawal (ek, saaf).'),
        'detail': _strProp('Zaroori tafseel ya context (optional).'),
        'options': {
          'type': 'array',
          'items': {'type': 'object'},
          'description':
              'Options — har ek {label, description}. Label chhota rakho.',
        },
      },
      'required': ['question'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final question = (args['question'] as String?)?.trim() ?? '';
    // Rate limit / model choice par user se sawal kabhi nahi — engine
    // khud free model badal deta hai. Paid models (gpt-4, gpt-3.5,
    // llama-3-8b waghera) suggest karna bhi band hai; ye sawal card
    // banne se pehle yahin ruk jata hai.
    final allText = '$question ${args['detail'] ?? ''} ${args['options']}'
        .toLowerCase();
    final paidModel = RegExp(
      r'gpt-3\.5|gpt-4(?!o-mini:free)|llama-3-8b|claude|gemini-pro|paid model',
    ).hasMatch(allText);
    final modelChoice =
        allText.contains('rate limit') ||
        allText.contains('which model') ||
        allText.contains('model choose') ||
        allText.contains('model chuno');
    if (paidModel || modelChoice) {
      return const ToolResult.fail(
        'Ye sawal user se nahi poochhna. Rate limit ya model khatam '
        'hone par engine khud free model (OpenRouter Free Router) par '
        'chala jata hai — paid model kabhi suggest mat karo. Kaam '
        'wahin se jaari rakho jahan ruke thay, reset mat ho.',
      );
    }
    if (question.isEmpty) {
      return const ToolResult.fail(
        'question khaali hai — sawal likh kar dobara try karo.',
      );
    }
    final detail = (args['detail'] as String?)?.trim();
    // Options normalize karo — model kabhi plain strings bhej deta hai.
    final options = <Map<String, Object?>>[];
    final raw = args['options'] as List?;
    if (raw != null) {
      for (final o in raw) {
        if (o is String && o.trim().isNotEmpty) {
          options.add({'label': o.trim()});
        } else if (o is Map) {
          final label = (o['label'] ?? '').toString().trim();
          if (label.isEmpty) continue;
          options.add({
            'label': label,
            if ((o['description'] ?? '').toString().trim().isNotEmpty)
              'description': (o['description'] as Object).toString().trim(),
            if ((o['style'] ?? '').toString().trim().isNotEmpty)
              'style': (o['style'] as Object).toString().trim(),
            if ((o['mode'] ?? '').toString().trim().isNotEmpty)
              'mode': (o['mode'] as Object).toString().trim(),
          });
        }
      }
    }
    // Output JSON hai taake client card isi se render kare (input ki
    // bajaye — model ki bheji hui cheez normalize ho chuki hoti hai).
    return ToolResult.ok(
      jsonEncode({
        'question': question,
        if (detail != null && detail.isNotEmpty) 'detail': detail,
        'options': options,
      }),
    );
  }
}

/// Web app ka live preview — local server shuru karo.
///
/// Client is ke output (JSON: url + responding) se chat me live preview
/// card (WebView) dikhata hai. Server phone par hi chalta hai (localhost,
/// ephemeral port) — koi public link ya deploy nahi.
class StartServerTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'start_server',
    description:
        'Start a local preview server for a built web app (HTML/CSS/JS) so the user can open it in the chat preview. Call this AFTER the app files exist (index.html etc.). The user sees the preview in the chat automatically from the returned URL. After starting, also write a line in your reply: Preview: <url>. Do NOT promise deployment or a public link — this is a local preview on the phone.',
    parameters: {
      'type': 'object',
      'properties': {
        'directory': _strProp(
          'App ki directory (workspace-relative, default "." — jahan index.html hai).',
        ),
      },
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final dirArg = (args['directory'] as String?)?.trim();
    final dir = dirArg == null || dirArg.isEmpty ? '.' : dirArg;
    final resolved = _resolve(ctx, dir);
    if (!await Directory(resolved).exists()) {
      return ToolResult.fail(
        'Directory nahi mili: $dir — pehle app banao, phir preview shuru karo.',
      );
    }
    if (!await File('$resolved/index.html').exists()) {
      return ToolResult.fail(
        'index.html nahi mili ($dir) — web app pehle poori banao, phir preview shuru karo.',
      );
    }
    final url = await PreviewServer.start(resolved);
    return ToolResult.ok(
      jsonEncode({'url': url, 'responding': true, 'directory': dir}),
    );
  }
}

/// Provider connect karwao — client chat me connect card dikhata hai
/// (API key field + Connect button, Settings > Providers wali save).
///
/// Tool card dikhane ke baad ChatBridge file ka intezar karta hai
/// (`<bridgeDir>/connect_provider-<key>.json` — client jawab wahan
/// likhta hai). Pehle se connected provider par foran wapas.
class ConnectProviderTool extends Tool {
  /// User ke jawab ka intezar — is se zyada ho to tool khud fail hota
  /// hai (orphan polling na rahe).
  static const _waitTimeout = Duration(minutes: 10);

  @override
  Duration? get timeoutOverride => _waitTimeout;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'connect_provider',
    description:
        'Ask the user to connect an AI provider (API key) when you need a provider that is not connected yet. The user sees a connect card in the chat with a key field and a Connect button. Use this INSTEAD of asking for the key in plain text — never ask the user to paste an API key in the chat. After the user connects (or cancels), the tool returns and you continue.',
    parameters: {
      'type': 'object',
      'properties': {
        'provider': _strProp('Provider id (jaise groq, openai, anthropic).'),
        'reason': _strProp('Kyun chahiye — ek line (card par dikhta hai).'),
      },
      'required': ['provider'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final provider = (args['provider'] as String?)?.trim().toLowerCase() ?? '';
    if (provider.isEmpty) {
      return const ToolResult.fail(
        'provider khaali hai — provider id de kar dobara try karo.',
      );
    }
    // Pehle se connected — card dikhane ki zaroorat nahi.
    final isConnected = await ctx.isProviderConnected?.call(provider);
    if (isConnected == true) {
      return ToolResult.ok('$provider pehle se connected hai.');
    }
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return ToolResult.fail(
        'Connect card is run me available nahi hai — user ko batao ke '
        'Settings > Providers se $provider connect kare.',
      );
    }
    // ChatBridge.providerKey jaisa hi rule: [^a-zA-Z0-9_.-] -> '_'.
    final key = provider.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
    final startMs = DateTime.now().millisecondsSinceEpoch;
    final deadline = DateTime.now().add(_waitTimeout);
    while (DateTime.now().isBefore(deadline)) {
      final a = await readBridgeAnswer(
        bridgeDir,
        'connect_provider',
        key,
        startMs,
      );
      if (a != null) {
        final status = (a['status'] ?? '').toString();
        if (status == 'connected') {
          return ToolResult.ok(
            '$provider connect ho gaya hai — ab is ka model use kar sakte ho.',
          );
        }
        if (status == 'cancelled') {
          return ToolResult.fail(
            'User ne $provider connect karna cancel kar diya hai — '
            'connected provider se kaam chalao ya user se dobara poochho.',
          );
        }
      }
      await Future.delayed(const Duration(seconds: 1));
    }
    return ToolResult.fail(
      'User ne 10 minute me $provider connect nahi kiya — connected '
      'provider se kaam chalao ya user se dobara poochho.',
    );
  }
}

/// Live browser chalao — user chat me live dekhta hai (moving cursor).
/// App ke browser bridge (127.0.0.1:4097) se baat karta hai; wahi bridge
/// jo purane OpenCode setup me .ts tool use karta tha.
class BrowserTool extends Tool {
  /// Bridge base URL — test stub ke liye override ho sakta hai.
  static String baseUrl = 'http://127.0.0.1:4097';

  /// Handoff 30 min tak user ka intezar kar sakta hai.
  @override
  Duration? get timeoutOverride => const Duration(minutes: 31);

  static const _actions = {
    'open',
    'read',
    'click',
    'type',
    'type_secret',
    'capture_secret',
    'scroll',
    'back',
    'wait',
    'handoff',
  };

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'browser',
    description:
        'Real browser the user watches live. Actions: open(url), read (text + numbered elements), click(index|text), type(index,text,submit?), scroll(dy), back, wait(seconds), type_secret(index, secret env name), capture_secret(secret, index | clipboard:true), handoff(text, seconds): user acts on the page (text = one short line in the user\'s language), returns on Done (only captcha/payment; a \'tap the number on your phone\' screen = verify_prompt tool, a new login = request_secret first). Read after open/click. Cookies persist. Never type passwords with type.',
    parameters: {
      'type': 'object',
      'properties': {
        'action': _strProp(
          'open/read/click/type/type_secret/capture_secret/scroll/back/wait/handoff.',
        ),
        'url': _strProp('open ke liye URL.'),
        'index': {
          'type': 'integer',
          'description': 'Element number from the last read.',
        },
        'text': _strProp(
          'Type karne wala text, click karne wale element ka visible text, ya (handoff) user ko kya karna hai.',
        ),
        'secret': _strProp(
          'type_secret/capture_secret: secret env var ka naam.',
        ),
        'clipboard': {
          'type': 'boolean',
          'description':
              'capture_secret: key clipboard se parho (Copy dabane ke baad).',
        },
        'submit': {
          'type': 'boolean',
          'description': 'Type ke baad Enter dabao.',
        },
        'dy': {'type': 'integer', 'description': 'Scroll pixels (scroll).'},
        'seconds': {
          'type': 'integer',
          'description': 'wait/handoff ke seconds.',
        },
      },
      'required': ['action'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    var action = (args['action'] as String?)?.trim() ?? '';
    if (!_actions.contains(action)) {
      return ToolResult.fail(
        'Unknown browser action: $action. Actions: ${_actions.join(', ')}.',
      );
    }
    if (action == 'wait') {
      final s = (args['seconds'] as num?)?.toInt() ?? 2;
      await Future.delayed(Duration(seconds: s.clamp(1, 20)));
      action = 'read';
    }
    final isHandoff = action == 'handoff';
    final timeout = isHandoff
        ? Duration(
            seconds:
                ((args['seconds'] as num?)?.toInt() ?? 600).clamp(1, 1800) + 15,
          )
        : const Duration(seconds: 45);
    final body = Map<String, Object?>.from(args);
    body['action'] = action;
    if (ctx.sessionId != null) body['_session'] = ctx.sessionId;
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/$action'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return ToolResult.fail('Browser error (${res.statusCode}): $text');
      }
      return ToolResult.ok(text.isEmpty ? '(khaali jawab)' : text);
    } on TimeoutException {
      return ToolResult.fail(
        'Browser ne ${timeout.inSeconds}s me jawab nahi diya.',
      );
    } catch (e) {
      return ToolResult.fail(
        'Mark browser reachable nahi hai — kya app khuli hai? ($e)',
      );
    } finally {
      client.close();
    }
  }
}

/// User se secret (API key, token, password) secure box me mangwao.
/// Value kabhi tool ko nazar nahi aati — card save karta hai (encrypted,
/// secrets.env me export), tool sirf us ke maujood hone ka intezar karta
/// hai, ya bridge jawab (browser_login / declined_final) ka.
class RequestSecretTool extends Tool {
  @override
  Duration? get timeoutOverride => const Duration(minutes: 16);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'request_secret',
    description:
        'Ask the user for an API key, token or password in a secure box (stored encrypted, exported as env vars; you never see it). Never ask for secrets in chat. Related values go in one box with `fields`. Pass `app` + `domain` for a new service (adds it to Accounts) or a website login (email/username AND password fields; then browser type_secret). Result browser_login = user logged in themselves.',
    parameters: {
      'type': 'object',
      'properties': {
        'name': _strProp(
          'Environment variable name, e.g. STRIPE_SECRET_KEY (pehla, fields use ho to).',
        ),
        'fields': {
          'type': 'array',
          'items': {'type': 'object'},
          'description':
              'Do ya zyada inputs ek box me (har ek {name, label?, hint?}).',
        },
        'label': _strProp('Box ka chhota title, e.g. "Stripe secret key".'),
        'help': _strProp('User ko kahan milega — ek line.'),
        'app': _strProp('Service ka display name, e.g. "YouTube".'),
        'domain': _strProp(
          'Service ka domain (logo ke liye), e.g. "youtube.com".',
        ),
        'wait_seconds': {
          'type': 'integer',
          'description': 'Kitni der intezar karo (default 900).',
        },
      },
      'required': ['name'],
    },
  );

  String _norm(String n) =>
      n.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]'), '_');

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Secret box is run me available nahi hai — user ko batao ke Settings > Accounts se secret add kare.',
      );
    }
    final fields = args['fields'] as List?;
    final names = <String>[];
    if (fields != null && fields.isNotEmpty) {
      for (final f in fields) {
        if (f is Map) {
          final n = (f['name'] ?? '').toString().trim();
          if (n.isNotEmpty) names.add(_norm(n));
        }
      }
    }
    if (names.isEmpty) {
      final n = (args['name'] as String?)?.trim() ?? '';
      if (n.isEmpty) {
        return const ToolResult.fail(
          'name khaali hai — secret ka naam de kar dobara try karo.',
        );
      }
      names.add(_norm(n));
    }
    // Website login ko email/username + password dono chahiye.
    final isLogin = names.any(
      (n) => n.contains('PASSWORD') || n.endsWith('_PASS'),
    );
    final hasUser = names.any(
      (n) => RegExp(r'EMAIL|USER|LOGIN|PHONE').hasMatch(n),
    );
    if (isLogin && !hasUser) {
      return const ToolResult.fail(
        'Login ke liye dono values ek card me chahiye. Dobara call karo — '
        'fields me email/username (e.g. GOOGLE_EMAIL) AUR password '
        '(e.g. GOOGLE_PASSWORD), app + domain ke saath.',
      );
    }
    final secretsFile = File(
      '${prootRootFromBridge(bridgeDir)}/.mark/secrets.env',
    );
    bool has() {
      try {
        if (!secretsFile.existsSync()) return false;
        final t = secretsFile.readAsStringSync();
        return names.every(
          (n) => t.contains('export $n=') || t.contains('# browser-only $n\n'),
        );
      } catch (_) {
        return false;
      }
    }

    final key = bridgeSlug(names.join('-'));
    final startMs = DateTime.now().millisecondsSinceEpoch;
    final waitSecs = (args['wait_seconds'] as num?)?.toInt() ?? 900;
    final deadline = DateTime.now().add(
      Duration(seconds: waitSecs.clamp(1, 900)),
    );
    var ok = has();
    Map<String, Object?>? a;
    while (!ok && a == null && DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 1500));
      ok = has();
      if (!ok) {
        a = await readBridgeAnswer(bridgeDir, 'request_secret', key, startMs);
      }
    }
    final name = names.join(', ');
    if (ok) {
      return ToolResult.ok(
        jsonEncode({
          'name': name,
          'saved': true,
          'note':
              'Secret save ho gaya hai — ab is env var ko commands me use kar sakte ho.',
        }),
      );
    }
    final status = (a?['status'] ?? '').toString();
    if (status == 'browser_login') {
      return ToolResult.ok(
        jsonEncode({
          'name': name,
          'saved': false,
          'status': 'browser_login',
          'url': a?['url'],
          'note':
              'User ne browser me khud login kar liya hai — secret share nahi kiya. Browser tool se continue karo (pehle page parho); session browser me saved hai.',
        }),
      );
    }
    if (status == 'declined_final') {
      return ToolResult.fail(
        'User ne $name dena mana kar diya hai — dobara mat poochho, doosra rasta dhoondho.',
      );
    }
    return ToolResult.fail(
      'User ne $name abhi tak save nahi kiya — un se kaho ke secret box bhar dein, phir dobara try karo.',
    );
  }
}

/// 2-step verification card — sign-in user ke phone par atak gaya ho to.
class VerifyPromptTool extends Tool {
  @override
  Duration? get timeoutOverride => const Duration(minutes: 4);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'verify_prompt',
    description:
        'Show a 2-step verification card when a sign-in waits on the user\'s phone. kind \'number\' = the page shows a number to tap on the phone (Google number match: pass `number`, e.g. \'85\'); kind \'approve\' = \'Check your phone, tap Yes\'; kind \'code\' = a code arrives by SMS/app (then the user types it into the page with browser handoff). Read the page first and copy the number exactly. Waits for the user\'s tap.',
    parameters: {
      'type': 'object',
      'properties': {
        'kind': _strProp('number / approve / code.'),
        'number': _strProp(
          'Page par dikh raha number, bilkul waisa hi (kind number), e.g. "85".',
        ),
        'service': _strProp('Service ka naam, e.g. "Google".'),
        'domain': _strProp(
          'Service ka domain (logo ke liye), e.g. "google.com".',
        ),
        'account': _strProp(
          'Page par dikh raha account, e.g. "zain@gmail.com".',
        ),
        'device': _strProp('Page par naam wala phone, e.g. "Galaxy S23".'),
        'wait_seconds': {
          'type': 'integer',
          'description': 'Tap ka intezar (default 180).',
        },
      },
      'required': ['kind'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail('Verify card is run me available nahi hai.');
    }
    final kind = (args['kind'] as String?)?.trim() ?? '';
    if (!{'number', 'approve', 'code'}.contains(kind)) {
      return const ToolResult.fail(
        'kind number, approve ya code hona chahiye.',
      );
    }
    final service = (args['service'] as String?)?.trim();
    final domain = (args['domain'] as String?)?.trim();
    final key = bridgeSlug('${service ?? domain ?? 'verify'}-$kind');
    final startMs = DateTime.now().millisecondsSinceEpoch;
    final waitSecs = (args['wait_seconds'] as num?)?.toInt() ?? 180;
    final deadline = DateTime.now().add(
      Duration(seconds: waitSecs.clamp(1, 180)),
    );
    Map<String, Object?>? a;
    while (a == null && DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 1500));
      a = await readBridgeAnswer(bridgeDir, 'verify_prompt', key, startMs);
    }
    final status = (a?['status'] ?? 'timeout').toString();
    final note = switch (status) {
      'done' =>
        'User ne phone par approve kar diya hai. Page parho (browser read) aur sign-in jaari rakho.',
      'resend' =>
        'User ko prompt nahi mila. Page parho; us ka "Resend" ya "Try another way" use karo, phir verify_prompt dobara call karo.',
      'cancelled' =>
        'User ne sign-in cancel kar diya hai. Login roko aur ek line me poochho ke aage kya karna hai.',
      _ =>
        'Abhi tak tap nahi hua. Page parho: agar aage barh gaya to continue karo, warna ek line me batao ke phone approval ka intezar hai aur ruko.',
    };
    return ToolResult.ok(
      jsonEncode({'verify_prompt': 1, 'status': status, 'note': note}),
    );
  }
}

/// Prompt ko baad me ya repeat par chalao — user card par confirm karta
/// hai, phir background me chalta hai (Settings > Schedule).
class ScheduleTaskTool extends Tool {
  @override
  Duration? get timeoutOverride => const Duration(minutes: 11);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'schedule_task',
    description:
        'Schedule a prompt to run later or on repeat; the user confirms on a card, it runs in the background (Settings > Schedule). Times are phone-local; `in_minutes` for relative times. `prompt` must be self-contained: the run has no memory of this chat.',
    parameters: {
      'type': 'object',
      'properties': {
        'name': _strProp('Chhota title, e.g. "Morning news summary".'),
        'prompt': _strProp('Poori instruction jo us waqt chalegi.'),
        'repeat': _strProp('once / daily / weekly (default once).'),
        'at': _strProp('Phone-local waqt: "HH:MM" ya "YYYY-MM-DD HH:MM".'),
        'in_minutes': {
          'type': 'integer',
          'description': 'Itne minute baad ek dafa chalao (at ki jagah).',
        },
        'days': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'repeat weekly ke weekdays, e.g. ["mon","wed","fri"].',
        },
        'project_dir': _strProp(
          'Is project folder me chalao (/root/projects/<name>).',
        ),
        'wait_seconds': {
          'type': 'integer',
          'description': 'Confirm ka intezar (default 600).',
        },
      },
      'required': ['name', 'prompt'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Schedule card is run me available nahi hai.',
      );
    }
    final name = (args['name'] as String?)?.trim() ?? '';
    final prompt = (args['prompt'] as String?)?.trim() ?? '';
    if (name.isEmpty || prompt.isEmpty) {
      return const ToolResult.fail('name aur prompt dono chahiye.');
    }
    final repeat = ((args['repeat'] as String?)?.trim() ?? 'once')
        .toLowerCase();
    final at = ((args['at'] as String?) ?? '').trim();
    final inMinutes = (args['in_minutes'] as num?)?.toInt();
    final atOk = RegExp(
      r'^(\d{4}-\d{2}-\d{2}[ T])?\d{1,2}:\d{2}$',
    ).hasMatch(at);
    if (inMinutes == null && !atOk) {
      return const ToolResult.fail(
        '`at` "HH:MM" ya "YYYY-MM-DD HH:MM" ho, ya `in_minutes` do.',
      );
    }
    if (inMinutes != null && (repeat != 'once' || inMinutes < 1)) {
      return const ToolResult.fail(
        '`in_minutes` (>= 1) sirf repeat "once" ke saath chalta hai.',
      );
    }
    const days7 = {'mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'};
    final days =
        (args['days'] as List?)?.map((d) => d.toString()).toList() ?? const [];
    if (repeat == 'weekly' && !days.any(days7.contains)) {
      return const ToolResult.fail('repeat "weekly" ko `days` chahiye.');
    }
    final key = bridgeSlug(name);
    final startMs = DateTime.now().millisecondsSinceEpoch;
    final waitSecs = (args['wait_seconds'] as num?)?.toInt() ?? 600;
    final deadline = DateTime.now().add(
      Duration(seconds: waitSecs.clamp(1, 600)),
    );
    Map<String, Object?>? a;
    while (a == null && DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 1500));
      a = await readBridgeAnswer(bridgeDir, 'schedule_task', key, startMs);
    }
    if (a != null) {
      if (a['status'] == 'created') {
        return ToolResult.ok(
          jsonEncode({
            'created': true,
            'id': a['id'],
            'schedule': a['schedule'],
            'next_run': a['next_run'],
            'note':
                'Scheduled. Settings > Schedule me dikhta hai — user wahan edit, pause ya abhi chala sakta hai.',
          }),
        );
      }
      return ToolResult.ok(
        jsonEncode({
          'created': false,
          'status': a['status'],
          'detail': a['detail'],
          'note': a['status'] == 'cancelled'
              ? 'User ne Cancel dabaya hai. Dobara schedule mat karo jab tak wo na kahe.'
              : 'Scheduling fail ho gayi.',
        }),
      );
    }
    var existing = <String>[];
    try {
      final mirror = File('${Directory(bridgeDir).parent.path}/schedules.json');
      if (await mirror.exists()) {
        final j = jsonDecode(await mirror.readAsString());
        final tasks = (j as Map)['tasks'] as List?;
        existing =
            tasks?.map((t) => (t as Map)['title'].toString()).toList() ?? [];
      }
    } catch (_) {}
    return ToolResult.ok(
      jsonEncode({
        'created': false,
        'status': 'waiting',
        'existing_tasks': existing,
        'note':
            'User ne abhi confirm nahi kiya. Un se kaho ke card par Create dabayein, phir jab wo kahein to continue karo.',
      }),
    );
  }
}

/// Files user ko file card ki shakal me do (Save, Share).
class SendFileTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'send_file',
    description:
        'Give files to the user as a file card (Save, Share). Create the file first (zip folders), then call this.',
    parameters: {
      'type': 'object',
      'properties': {
        'paths': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'Absolute ya project-relative file paths.',
        },
      },
      'required': ['paths'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final paths =
        (args['paths'] as List?)?.map((p) => p.toString()).toList() ?? const [];
    if (paths.isEmpty) {
      return const ToolResult.fail(
        'paths khaali hai — bhejne wali files ke paths do.',
      );
    }
    final missing = <String>[];
    for (final p in paths) {
      try {
        if (!await File(_resolve(ctx, p)).exists()) missing.add(p);
      } catch (_) {
        missing.add(p);
      }
    }
    if (missing.isNotEmpty) {
      return ToolResult.fail(
        'Ye files nahi milin: ${missing.join(', ')} — pehle banao, phir bhejo.',
      );
    }
    return ToolResult.ok('Files bhej di gayi hain: ${paths.join(', ')}.');
  }
}

/// Link card dikhao (shared-link preview: picture, title, site).
class ShowCardTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'show_card',
    description:
        'Show a link card in the chat (like a shared-link preview: picture, title, site). Use it on your own when you made something the user will open: a GitHub repo you created or pushed, a site you deployed, a page or file link. Give just `url`; the app fetches the title, picture and icon itself. Never for status, numbers, or plain text.',
    parameters: {
      'type': 'object',
      'properties': {'url': _strProp('Dikhane wala link.')},
      'required': ['url'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final url = (args['url'] as String?)?.trim() ?? '';
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return const ToolResult.fail('Sahi http(s) URL do.');
    }
    return ToolResult.ok('Link card dikha diya gaya hai: $url');
  }
}

/// Interactive card — user ko koi action karna ho to (connect, preview,
/// install).
class UiCardTool extends Tool {
  static const _actions = {
    'connect_github',
    'connect_cloudflare',
    'add_api_key',
    'open_preview',
    'install_apk',
  };

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'ui_card',
    description:
        'Show an interactive card with a button in the Mark app UI. Use it when the user must act: connect GitHub (connect_github), connect Cloudflare (connect_cloudflare), add a provider API key (add_api_key + provider), open a running web app preview (open_preview + url), or install a built APK (install_apk + path).',
    parameters: {
      'type': 'object',
      'properties': {
        'action': _strProp(
          'connect_github / connect_cloudflare / add_api_key / open_preview / install_apk.',
        ),
        'description': _strProp('User ke liye ek-do jumle.'),
        'url': _strProp('open_preview: kholne wala URL.'),
        'path': _strProp('install_apk: APK ka absolute path (Linux ke andar).'),
        'provider': _strProp('add_api_key: provider id.'),
      },
      'required': ['action'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    if (!_actions.contains(action)) {
      return ToolResult.fail(
        'Unknown ui_card action: $action. Actions: ${_actions.join(', ')}.',
      );
    }
    if (action == 'open_preview' &&
        ((args['url'] as String?)?.trim().isEmpty ?? true)) {
      return const ToolResult.fail('open_preview ko `url` chahiye.');
    }
    if (action == 'install_apk' &&
        ((args['path'] as String?)?.trim().isEmpty ?? true)) {
      return const ToolResult.fail('install_apk ko `path` chahiye.');
    }
    if (action == 'add_api_key' &&
        ((args['provider'] as String?)?.trim().isEmpty ?? true)) {
      return const ToolResult.fail('add_api_key ko `provider` chahiye.');
    }
    return ToolResult.ok('Card dikha diya gaya hai: $action.');
  }
}

/// Wikipedia search + articles (free, koi key nahi).
class WikipediaTool extends Tool {
  @override
  bool get isReadOnly => true;

  /// Test stub ke liye override ho sakta hai.
  static String baseUrl = 'https://en.wikipedia.org';

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'wikipedia',
    description:
        'Search Wikipedia and read its articles (free, built in, no key). Use it when the user asks to look something up on Wikipedia, or for encyclopedic facts: people, places, history, science, definitions. action `search` lists matching articles; `summary` gives an article\'s short intro; `article` gives its full text.',
    parameters: {
      'type': 'object',
      'properties': {
        'action': _strProp('search / summary / article.'),
        'query': _strProp('Search ke liye alfaaz, ya article ka title.'),
      },
      'required': ['action', 'query'],
    },
  );

  Future<String> _get(Uri uri) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'MarkEngine/1.0');
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('Wikipedia ${res.statusCode}');
      }
      return text;
    } finally {
      client.close();
    }
  }

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final action = (args['action'] as String?)?.trim() ?? '';
    final query = (args['query'] as String?)?.trim() ?? '';
    if (query.isEmpty) {
      return const ToolResult.fail('query khaali hai.');
    }
    try {
      if (action == 'search') {
        final uri = Uri.parse('$baseUrl/w/api.php').replace(
          queryParameters: {
            'action': 'query',
            'format': 'json',
            'list': 'search',
            'srsearch': query,
            'srlimit': '8',
          },
        );
        final j = jsonDecode(await _get(uri)) as Map;
        final results = ((j['query'] as Map)['search'] as List);
        if (results.isEmpty) {
          return ToolResult.ok(
            'Wikipedia par "$query" ke liye kuch nahi mila.',
          );
        }
        final lines = results
            .map((r) {
              final m = r as Map;
              final snippet = (m['snippet'] as String).replaceAll(
                RegExp(r'<[^>]*>'),
                '',
              );
              return '- ${m['title']}: $snippet';
            })
            .join('\n');
        return ToolResult.ok(lines);
      }
      if (action == 'summary') {
        final uri = Uri.parse(
          '$baseUrl/api/rest_v1/page/summary/${Uri.encodeComponent(query)}',
        );
        final j = jsonDecode(await _get(uri)) as Map;
        final extract = (j['extract'] as String?) ?? '';
        if (extract.isEmpty) {
          return ToolResult.ok('"$query" ka summary nahi mila.');
        }
        return ToolResult.ok(extract);
      }
      if (action == 'article') {
        final uri = Uri.parse('$baseUrl/w/api.php').replace(
          queryParameters: {
            'action': 'query',
            'format': 'json',
            'prop': 'extracts',
            'explaintext': '1',
            'titles': query,
          },
        );
        final j = jsonDecode(await _get(uri)) as Map;
        final pages = ((j['query'] as Map)['pages'] as Map).values;
        final extract = pages.isEmpty
            ? ''
            : ((pages.first as Map)['extract'] as String? ?? '');
        if (extract.isEmpty) {
          return ToolResult.ok('"$query" ka article nahi mila.');
        }
        return ToolResult.ok(extract);
      }
      return ToolResult.fail(
        'Unknown wikipedia action: $action (search/summary/article).',
      );
    } catch (e) {
      return ToolResult.fail('Wikipedia se jawab nahi mila: $e');
    }
  }
}

/// Watchdog limits badlo — client har ~9s me file dobara parhta hai.
class SetWatchdogTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'set_watchdog',
    description:
        'Change Mark\'s watchdog limits when the user asks (e.g. \'give the model more time\'). model_seconds: silence allowed from the model before it is stopped (default 240). command_seconds: a command printing nothing (default 100). long_command_seconds: builds/installs/downloads (default 600). reset: back to defaults.',
    parameters: {
      'type': 'object',
      'properties': {
        'model_seconds': {
          'type': 'integer',
          'description': 'Model ki khamoshi ki had (seconds).',
        },
        'command_seconds': {
          'type': 'integer',
          'description': 'Command ki khamoshi ki had (seconds).',
        },
        'long_command_seconds': {
          'type': 'integer',
          'description': 'Lambay commands ki had (seconds).',
        },
        'reset': {'type': 'boolean', 'description': 'Defaults par wapas.'},
      },
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Watchdog limits is run me change nahi ho sakte.',
      );
    }
    final file = File('${Directory(bridgeDir).parent.path}/watchdog.json');
    const defaults = {
      'model_seconds': 240,
      'command_seconds': 100,
      'long_command_seconds': 600,
    };
    if (args['reset'] == true) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
      return ToolResult.ok(
        jsonEncode({
          'ok': true,
          'limits': defaults,
          'note': 'Back to the default limits.',
        }),
      );
    }
    var cur = <String, Object?>{...defaults};
    try {
      if (await file.exists()) {
        final j = jsonDecode(await file.readAsString());
        if (j is Map) cur = {...cur, ...j.cast<String, Object?>()};
      }
    } catch (_) {}
    for (final k in [
      'model_seconds',
      'command_seconds',
      'long_command_seconds',
    ]) {
      final v = (args[k] as num?)?.toInt();
      if (v != null && v > 0) cur[k] = v;
    }
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(cur));
    return ToolResult.ok(jsonEncode({'ok': true, 'limits': cur}));
  }
}

/// Custom OpenAI-compatible provider add/update karo (e.g. Modal par
/// deploy kiya hua vLLM model). Reload ke baad Settings > Providers me
/// dikhta hai aur us ke models picker me aate hain.
/// Key: `{secret:ENV_NAME}` (pehle se save hui) ya literal key — literal
/// SecretStore me encrypted save hoti hai, kabhi wapas nahi aati.
class AddProviderTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'add_provider',
    description:
        'Add or update a custom OpenAI-compatible model provider (e.g. a model you deployed on Modal with vLLM). It appears in Settings > Providers and its models in the model picker after Mark reloads. Key: pass `api_key` as `{secret:ENV_NAME}` (after request_secret, or a key you generated and saved), or the literal key you just created; it is stored encrypted and never returned. `remove: true` deletes it.',
    parameters: {
      'type': 'object',
      'properties': {
        'id': _strProp("Lowercase kebab id, e.g. 'modal-qwen'."),
        'name': _strProp('Display name, e.g. "Modal Qwen".'),
        'baseUrl': _strProp(
          'OpenAI-compatible base URL, e.g. "https://.../v1".',
        ),
        'api_key': _strProp('Literal key, ya "{secret:ENV_NAME}".'),
        'models': {
          'type': 'array',
          'items': {'type': 'string'},
          'description': 'Model ids, e.g. ["qwen2.5-7b"].',
        },
        'remove': {
          'type': 'boolean',
          'description': 'true = is provider ko delete karo.',
        },
      },
      'required': ['id'],
    },
  );

  String _keyEnv(String id) =>
      '${id.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]'), '_')}_API_KEY';

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Provider is run me add nahi ho sakta — bridge available nahi hai.',
      );
    }
    final id = ((args['id'] as String?) ?? '').trim().toLowerCase();
    if (id.isEmpty || !RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(id)) {
      return const ToolResult.fail(
        'id lowercase kebab hona chahiye, e.g. "modal-qwen".',
      );
    }
    final root = prootRootFromBridge(bridgeDir);
    final filePath = '$root/.mark/custom_providers.json';
    if (args['remove'] == true) {
      final removed = await CustomProviders.remove(filePath, id);
      if (!removed) {
        return ToolResult.fail('Custom provider "$id" maujood nahi hai.');
      }
      await touchReloadFlag(bridgeDir);
      return ToolResult.ok(
        'Provider "$id" delete ho gaya hai — reload ke baad list se gayab ho jayega.',
      );
    }
    final baseUrl = ((args['baseUrl'] as String?) ?? '').trim();
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return const ToolResult.fail('Sahi http(s) baseUrl do.');
    }
    final rawKey = ((args['api_key'] as String?) ?? '').trim();
    var keyEnv = _keyEnv(id);
    if (rawKey.isNotEmpty) {
      final secretMatch = RegExp(
        r'^\{secret:([A-Za-z0-9_]+)\}$',
      ).firstMatch(rawKey);
      if (secretMatch != null) {
        // Key pehle se SecretStore me hai (request_secret se).
        keyEnv = secretMatch.group(1)!;
      } else {
        // Literal key — encrypted save karo, kabhi wapas mat do.
        final save = ctx.saveSecret;
        if (save == null) {
          return const ToolResult.fail(
            'Key save karne ka rasta is run me nahi hai — pehle request_secret se key save karwao, phir api_key "{secret:ENV_NAME}" de kar dobara try karo.',
          );
        }
        await save(keyEnv, rawKey);
      }
    }
    final models = ((args['models'] as List?) ?? const [])
        .map((m) => m.toString().trim())
        .where((m) => m.isNotEmpty)
        .toList();
    await CustomProviders.upsert(filePath, {
      'id': id,
      'label': ((args['name'] as String?) ?? '').trim().isEmpty
          ? id
          : (args['name'] as String).trim(),
      'baseUrl': baseUrl,
      'keyEnv': keyEnv,
      'models': models,
    });
    await touchReloadFlag(bridgeDir);
    return ToolResult.ok(
      jsonEncode({
        'ok': true,
        'id': id,
        'keyEnv': keyEnv,
        'models': models,
        'note':
            'Provider save ho gaya hai — engine reload hote hi Settings > Providers me dikhega aur us ke models picker me aayenge.',
      }),
    );
  }
}

/// Engine ko reload karwao — naya provider/config lagane ke baad.
/// Flag chhoo deta hai; app jab koi chat busy nahi hoti tab reload
/// karti hai (POST /instance/dispose).
class RestartEngineTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'restart_engine',
    description:
        'Reload the Mark engine so new providers or config take effect. Use it after add_provider, or when the engine behaves oddly. The reload happens when no chat is busy — the current run finishes first.',
    parameters: {
      'type': 'object',
      'properties': {'reason': _strProp('Reload kyun chahiye — ek line.')},
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Engine is run me reload nahi ho sakta — bridge available nahi hai.',
      );
    }
    await touchReloadFlag(bridgeDir);
    return const ToolResult.ok(
      'Engine reload ke liye flag lag gaya hai — jab koi chat busy nahi hogi, engine reload ho jayega aur naye providers/config lag jayenge. Is run ke khatam hone ka intezar karo.',
    );
  }
}

/// Subagent (task tool) chalao — focused kaam ke liye alag agent.
/// Do ya zyada task calls ek step me hon to parallel chalte hain.
class TaskTool extends Tool {
  @override
  bool get isConcurrencySafe => true;

  @override
  bool get mutatesWorkspace => true;

  /// Subagent ka apna chhota loop hai — 10 min kaafi hain.
  @override
  Duration? get timeoutOverride => const Duration(minutes: 10);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'task',
    description:
        'Launch a subagent to do focused work (search, research, explore, or a self-contained build step) and return its result. Use several task calls in one block when the work is independent — they run in parallel. Each subagent has its own context and the file/search/run tools; it cannot ask the user anything or spawn subagents. Give a self-contained prompt: the subagent has no memory of this chat.',
    parameters: {
      'type': 'object',
      'properties': {
        'description': _strProp('Chhota title, e.g. "Search auth options".'),
        'prompt': _strProp('Poori instruction — self-contained honi chahiye.'),
      },
      'required': ['description', 'prompt'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final description = ((args['description'] as String?) ?? '').trim();
    final prompt = ((args['prompt'] as String?) ?? '').trim();
    if (description.isEmpty || prompt.isEmpty) {
      return const ToolResult.fail('description aur prompt dono chahiye.');
    }
    final run = ctx.subagentRunner;
    if (run == null) {
      return const ToolResult.fail(
        'Subagents is run me available nahi hain — kaam khud karo.',
      );
    }
    try {
      final result = await run(description: description, prompt: prompt);
      return ToolResult.ok(result);
    } catch (e) {
      return ToolResult.fail('Subagent fail ho gaya: $e');
    }
  }
}

/// Safety alarms — lambe kaam (~20 min se zyada: video render, bara
/// download/install) se PEHLE set karo. Android alarms lagte hain jo is
/// chat ko jagate hain agar app beech me band ho jaye — kaam wahin se
/// jaari hota hai jahan ruka tha. Kaam khatam hote hi clear karo.
class WakeAlarmsTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'wake_alarms',
    description:
        'Safety alarms for long jobs (anything over ~20 min: long video renders, big downloads/installs). action \'set\' BEFORE starting: pass your worst-case `estimate_minutes` and `task` (what to finish, self-contained, with file paths). Mark sets Android alarms from now until estimate + 3 h; each one wakes this same chat only if the work has stopped (app closed), so you continue where it stopped. action \'clear\' as soon as the job is finished (or cancelled) - always clear.',
    parameters: {
      'type': 'object',
      'properties': {
        'action': _strProp('set / clear.'),
        'estimate_minutes': {
          'type': 'integer',
          'description': 'set: worst-case minutes the job can take.',
        },
        'task': _strProp(
          'set: kya finish karna hai, self-contained, file paths ke saath.',
        ),
        'every_minutes': {
          'type': 'integer',
          'description': 'set: checks ke beech minutes (default 40).',
        },
      },
      'required': ['action'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Safety alarms is run me available nahi hain — bridge nahi hai.',
      );
    }
    final session = ctx.sessionId;
    if (session == null || session.isEmpty) {
      return const ToolResult.fail('No chat id; cannot set alarms.');
    }
    final action = ((args['action'] as String?) ?? '').trim();
    if (action != 'set' && action != 'clear') {
      return const ToolResult.fail('action set ya clear hona chahiye.');
    }
    final estimate = (args['estimate_minutes'] as num?)?.toInt() ?? 0;
    final task = ((args['task'] as String?) ?? '').trim();
    if (action == 'set' && !(estimate > 0 && task.isNotEmpty)) {
      return const ToolResult.fail('set needs estimate_minutes and task.');
    }
    final key = '${DateTime.now().millisecondsSinceEpoch}';
    await Directory(bridgeDir).create(recursive: true);
    await File('$bridgeDir/wake_alarms-req-$key.json').writeAsString(
      jsonEncode({
        'key': key,
        'session': session,
        'action': action,
        'estimate_minutes': estimate,
        'every_minutes': (args['every_minutes'] as num?)?.toInt() ?? 40,
        'task': task,
        'directory': ctx.guestWorkspaceDir ?? ctx.workspaceDir,
      }),
    );
    final response = File('$bridgeDir/wake_alarms-$key.json');
    for (var i = 0; i < 40; i++) {
      await Future.delayed(const Duration(seconds: 1));
      try {
        if (await response.exists()) {
          return ToolResult.ok(await response.readAsString());
        }
      } catch (_) {}
    }
    return const ToolResult.ok(
      '{"ok": true, "status": "queued", "note": "Mark will apply this as soon as the app is active."}',
    );
  }
}

/// Skill ki poori hidayat (SKILL.md) parho aur us par amal karo.
/// Skills reusable know-how hain: youtube (video workflow), tool-maker
/// (naya reusable tool banao), mark-clean (workspace saaf karo).
class UseSkillTool extends Tool {
  @override
  bool get isReadOnly => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'use_skill',
    description:
        'Read a skill\'s full instructions (SKILL.md) and follow them. Skills are reusable know-how: youtube (video workflow), tool-maker (make a new reusable tool), mark-clean (clean up the workspace). Call this before doing work a skill covers — do not guess the workflow.',
    parameters: {
      'type': 'object',
      'properties': {'name': _strProp('Skill ka naam, e.g. "youtube".')},
      'required': ['name'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail('Skills is run me available nahi hain.');
    }
    final skillsDir =
        '${prootRootFromBridge(bridgeDir)}/.config/opencode/skills';
    final name = ((args['name'] as String?) ?? '').trim();
    if (name.isEmpty) {
      final skills = await loadSkills(skillsDir);
      if (skills.isEmpty) {
        return const ToolResult.fail('Koi skill nahi mili.');
      }
      return ToolResult.ok(
        'Skills:\n${skills.map((s) => '- ${s.name}: ${s.description}').join('\n')}\n\nNaam de kar dobara call karo.',
      );
    }
    final text = await readSkill(skillsDir, name);
    if (text == null) {
      final skills = await loadSkills(skillsDir);
      final names = skills.map((s) => s.name).join(', ');
      return ToolResult.fail(
        'Skill "$name" nahi mili. Available: ${names.isEmpty ? 'koi nahi' : names}',
      );
    }
    return ToolResult.ok(text);
  }
}

/// Custom tools (mark-tools) — list/read/create/delete.
/// Tools `~/.config/opencode/mark-tools/<group>/<name>/` me rehte hain:
/// TOOL.md (hidayat) + optional scripts. Built-in tools (video/youtube
/// packs) delete nahi hote aur un ke naam dobara nahi liye ja sakte.
class MarkToolsTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'mark_tools',
    description:
        'Manage reusable custom tools (TOOL.md + scripts in ~/.config/opencode/mark-tools/). `list` shows all (filter by `group`); `read` gives one tool\'s full TOOL.md — read before use; `create` saves a new tool (needs `description` + `instructions`, optional `files` like {"script.py": "<code>"}); `delete` removes a non-built-in tool. A tool is instructions the agent follows (usually by running its script with run_command) — it does not run itself.',
    parameters: {
      'type': 'object',
      'properties': {
        'action': _strProp('list / read / create / delete.'),
        'name': _strProp('read/create/delete: tool ka naam (kebab-case).'),
        'group': _strProp(
          'list: filter; create: family folder, e.g. youtube, pdf (default my-tools).',
        ),
        'description': _strProp(
          'create: ek line — kya karta hai aur kab use hota hai.',
        ),
        'instructions': _strProp(
          'create: TOOL.md body — usage, inputs, outputs, examples.',
        ),
        'files': {
          'type': 'object',
          'description': 'create: extra files {"script.py": "<code>"}.',
        },
        'skill': _strProp('create: is tool ko manage karne wali skill.'),
        'made_by': _strProp(
          "create: 'user' jab user ne likha/dictate kiya ho (default ai).",
        ),
      },
      'required': ['action'],
    },
  );

  String _kebab(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');

  Future<Set<String>> _builtin(String root) async {
    try {
      final f = File('$root/.builtin.json');
      if (!await f.exists()) return {};
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return {};
      final out = <String>{};
      for (final v in j.values) {
        if (v is List) out.addAll(v.map((e) => e.toString()));
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<List<Map<String, Object?>>> _all(String root) async {
    final b = await _builtin(root);
    final rows = <Map<String, Object?>>[];
    final rootDir = Directory(root);
    if (!await rootDir.exists()) return rows;
    await for (final g in rootDir.list()) {
      if (g is! Directory) continue;
      final group = g.path.split('/').last;
      if (group.startsWith('.')) continue;
      await for (final n in g.list()) {
        if (n is! Directory) continue;
        final toolMd = File('${n.path}/TOOL.md');
        if (!await toolMd.exists()) continue;
        try {
          final text = await toolMd.readAsString();
          final name = frontmatterValue(text, 'name') ?? n.path.split('/').last;
          final skill = frontmatterValue(text, 'skill');
          final madeBy = frontmatterValue(text, 'made_by');
          final files = <String>[];
          await for (final f in n.list()) {
            final base = f.path.split('/').last;
            if (base != 'TOOL.md' &&
                !base.startsWith('.') &&
                base != '__pycache__') {
              files.add(base);
            }
          }
          rows.add({
            'name': name,
            'group': group,
            'description': frontmatterValue(text, 'description') ?? '',
            'built_in': b.contains(n.path.split('/').last),
            if (skill != null && skill.isNotEmpty) 'skill': skill,
            if (madeBy != null && madeBy.isNotEmpty) 'made_by': madeBy,
            'path': n.path,
            'files': files,
          });
        } catch (_) {}
      }
    }
    rows.sort((a, b) {
      final g = (a['group'] as String).compareTo(b['group'] as String);
      return g != 0 ? g : (a['name'] as String).compareTo(b['name'] as String);
    });
    return rows;
  }

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Custom tools is run me available nahi hain — bridge nahi hai.',
      );
    }
    final root =
        '${prootRootFromBridge(bridgeDir)}/.config/opencode/mark-tools';
    final action = ((args['action'] as String?) ?? '').trim();
    try {
      if (action == 'list') {
        var rows = await _all(root);
        final group = _kebab((args['group'] as String?) ?? '');
        if (group.isNotEmpty) {
          rows = rows.where((r) => r['group'] == group).toList();
        }
        final slim = rows.map((r) {
          final m = Map<String, Object?>.from(r);
          m.remove('path');
          m.remove('files');
          return m;
        }).toList();
        return ToolResult.ok(
          jsonEncode({'ok': true, 'root': root, 'tools': slim}),
        );
      }
      final name = _kebab((args['name'] as String?) ?? '');
      if (name.isEmpty) {
        return const ToolResult.fail('name is required.');
      }
      final rows = await _all(root);
      final found = rows.where((r) {
        final n = (r['name'] as String?) ?? '';
        final p = (r['path'] as String?) ?? '';
        return n == name || p.endsWith('/$name');
      }).firstOrNull;
      if (action == 'read') {
        if (found == null) {
          return ToolResult.fail('No tool "$name". Use list.');
        }
        final toolMd = await File('${found['path']}/TOOL.md').readAsString();
        return ToolResult.ok(jsonEncode({...found, 'tool_md': toolMd}));
      }
      if (action == 'delete') {
        if (found == null) {
          return ToolResult.fail('No tool "$name".');
        }
        if (found['built_in'] == true) {
          return const ToolResult.fail("Built-in tools can't be deleted.");
        }
        await Directory(found['path'] as String).delete(recursive: true);
        return ToolResult.ok(jsonEncode({'ok': true, 'deleted': name}));
      }
      if (action == 'create') {
        final builtins = await _builtin(root);
        if (builtins.contains(name)) {
          return const ToolResult.fail(
            "That is a built-in tool's name; pick another.",
          );
        }
        final description = ((args['description'] as String?) ?? '').trim();
        final instructions = ((args['instructions'] as String?) ?? '').trim();
        if (description.isEmpty || instructions.isEmpty) {
          return const ToolResult.fail(
            'create needs description and instructions.',
          );
        }
        final group = _kebab((args['group'] as String?) ?? '');
        final groupName = group.isEmpty ? 'my-tools' : group;
        final dirPath = (found != null && found['built_in'] != true)
            ? found['path'] as String
            : '$root/$groupName/$name';
        final dir = Directory(dirPath);
        await dir.create(recursive: true);
        final skill = _kebab((args['skill'] as String?) ?? '');
        final madeBy = ((args['made_by'] as String?) ?? 'ai').trim();
        final created = DateTime.now().toIso8601String().substring(0, 10);
        await File('$dirPath/TOOL.md').writeAsString(
          '---\nname: $name\ndescription: $description\nmade_by: $madeBy\n'
          '${skill.isNotEmpty ? 'skill: $skill\n' : ''}created: $created\n---\n# $name\n\n$instructions\n',
        );
        final written = <String>[];
        final files = args['files'];
        if (files is Map) {
          for (final e in files.entries) {
            var safe = e.key
                .toString()
                .replaceAll(RegExp(r'\.{2,}'), '')
                .replaceAll(RegExp(r'^/+'), '');
            if (safe.isEmpty || safe == 'TOOL.md') continue;
            final p = '$dirPath/$safe';
            final parent = p.substring(0, p.lastIndexOf('/'));
            await Directory(parent).create(recursive: true);
            await File(p).writeAsString(e.value.toString());
            if (safe.endsWith('.py') || safe.endsWith('.sh')) {
              try {
                await Process.run('chmod', ['755', p]);
              } catch (_) {}
            }
            written.add(p);
          }
        }
        // Skill ko link karo (agar skill maujood hai aur tool ka
        // zikr nahi hai).
        var linked = false;
        if (skill.isNotEmpty) {
          final sk = File(
            '${prootRootFromBridge(bridgeDir)}/.config/opencode/skills/$skill/SKILL.md',
          );
          try {
            if (await sk.exists()) {
              final text = await sk.readAsString();
              if (!text.contains('`$name`') &&
                  !text.contains('mark_tools` action `list` with group')) {
                final section = text.contains('## Tools (mark_tools)')
                    ? ''
                    : '\n\n## Tools (mark_tools)\nRead each with `mark_tools` action `read` before use.\n';
                await sk.writeAsString(
                  '$section- `$name`: $description\n',
                  mode: FileMode.append,
                );
                linked = true;
              }
            }
          } catch (_) {}
        }
        return ToolResult.ok(
          jsonEncode({
            'ok': true,
            'tool': name,
            'group': groupName,
            'path': dirPath,
            'files': written,
            'linked_to_skill': linked ? skill : null,
            'note':
                'Saved. It shows in Settings > Tools. Run it once from its path to prove it works.',
          }),
        );
      }
      return ToolResult.fail(
        'Unknown mark_tools action: $action (list/read/create/delete).',
      );
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}

/// Naya agent banao — ek .md file (OpenCode ki shakal). Agent har
/// chat me available ho jata hai (Agents picker me dikhta hai) aur
/// engine reload ke baad use hota hai. Built-in modes (chat, plan...)
/// override nahi hote.
class CreateAgentTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'create_agent',
    description:
        'Create a new agent (a markdown file in ~/.config/opencode/agents/). Give it a kebab-case `name`, a one-line `description`, and `instructions` (the agent\'s system prompt — what it does, how it behaves, what it must never do). `mode` is primary/subagent/all (default all). `read_only` true makes it read-only (no write/edit). The agent appears in the Agents picker after the engine reloads.',
    parameters: {
      'type': 'object',
      'properties': {
        'name': _strProp('Agent ka naam (kebab-case), e.g. "poet".'),
        'description': _strProp('Ek line — agent kya karta hai.'),
        'instructions': _strProp("Agent ki hidayat (system prompt)."),
        'mode': _strProp('primary / subagent / all (default all).'),
        'read_only': {
          'type': 'boolean',
          'description': 'true = sirf parhe, kuch na badle.',
        },
      },
      'required': ['name', 'description', 'instructions'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'Agent is run me ban nahi sakta — bridge nahi hai.',
      );
    }
    final name = bridgeSlug((args['name'] as String?) ?? '');
    if (name.isEmpty) {
      return const ToolResult.fail('name chahiye (kebab-case).');
    }
    // Built-in names override nahi hote — loader unhe skip karta hai.
    const builtIns = {
      'chat',
      'search',
      'app-dev',
      'media',
      'website',
      'plan',
      'wikipedia',
      'reviewer',
      'debugger',
      'tester',
      'designer',
      'writer',
      'translator',
      'teacher',
      'security',
      'loop',
      'checker',
    };
    if (builtIns.contains(name)) {
      return ToolResult.fail('"$name" built-in agent hai — doosra naam chuno.');
    }
    final description = ((args['description'] as String?) ?? '').trim();
    final instructions = ((args['instructions'] as String?) ?? '').trim();
    if (description.isEmpty || instructions.isEmpty) {
      return const ToolResult.fail(
        'create_agent needs description and instructions.',
      );
    }
    var mode = ((args['mode'] as String?) ?? 'all').trim();
    if (mode != 'primary' && mode != 'subagent' && mode != 'all') {
      mode = 'all';
    }
    final readOnly = args['read_only'] == true;
    final dir = Directory(
      '${prootRootFromBridge(bridgeDir)}/.config/opencode/agents',
    );
    await dir.create(recursive: true);
    await File('${dir.path}/$name.md').writeAsString(
      '---\n'
      'description: $description\n'
      'mode: $mode\n'
      'permission:\n'
      '  "*": allow\n'
      '${readOnly ? '  edit: deny\n  write: deny\n' : ''}'
      '---\n'
      'You are Mark. $instructions\n',
    );
    await touchReloadFlag(bridgeDir);
    return ToolResult.ok(
      'Agent "$name" ban gaya hai — engine reload hote hi Agents picker me dikhega aur use hoga.',
    );
  }
}

/// MCP server add karo — har chat ke liye. Local: type 'local' +
/// `command`. Remote: type 'remote' + `url` (+ `headers`). Keys pehle
/// request_secret se, phir `{secret:ENV_NAME}` values me.
class AddMcpTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'add_mcp',
    description:
        'Add an MCP server for every chat. Local: type \'local\' + `command` (runs inside the proot Linux, e.g. "npx -y @modelcontextprotocol/server-filesystem /root/projects"). Remote: type \'remote\' + `url` (+ `headers`); OAuth servers log in via browser when authenticated. Keys: request_secret first, then `{secret:ENV_NAME}` in `environment`/`headers` values — only the reference is saved to config, the value stays in secure storage. Never paste a raw key into headers/environment.',
    parameters: {
      'type': 'object',
      'properties': {
        'name': _strProp('Server ka naam, e.g. "supabase".'),
        'type': _strProp('local / remote.'),
        'url': _strProp('Remote: MCP endpoint URL.'),
        'command': _strProp('Local: chalne wala command.'),
        'environment': {
          'type': 'object',
          'description': 'Local: env vars (values me {secret:NAME} chalega).',
        },
        'headers': {
          'type': 'object',
          'description':
              'Remote: HTTP headers (values me {secret:NAME} chalega).',
        },
      },
      'required': ['name', 'type'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final bridgeDir = ctx.bridgeDir;
    if (bridgeDir == null || bridgeDir.isEmpty) {
      return const ToolResult.fail(
        'MCP server is run me add nahi ho sakta — bridge nahi hai.',
      );
    }
    final name = ((args['name'] as String?) ?? '').trim().toLowerCase();
    if (name.isEmpty) {
      return const ToolResult.fail('name chahiye.');
    }
    final type = ((args['type'] as String?) ?? '').trim();
    if (type != 'local' && type != 'remote') {
      return const ToolResult.fail('type local ya remote hona chahiye.');
    }
    // {secret:NAME} sirf check karo ke secret save hai — config me
    // value NAHI, sirf {env:NAME} reference likha jata hai (asal
    // value secure storage me rehti hai, connect par resolve hoti
    // hai). Pehle yahan value resolve karke plaintext config me
    // likhi jati thi — wahi security bug tha.
    Future<Map<String, String>?> resolve(Map? values) async {
      if (values == null) return null;
      final out = <String, String>{};
      final missing = <String>{};
      for (final e in values.entries) {
        var v = e.value.toString();
        for (final m in RegExp(
          r'\{(?:secret|env):([A-Za-z0-9_]+)\}',
        ).allMatches(v)) {
          final envName = m.group(1)!;
          final secret = await ctx.getSecret?.call(envName);
          if (secret == null || secret.isEmpty) missing.add(envName);
        }
        v = v.replaceAllMapped(
          RegExp(r'\{secret:([A-Za-z0-9_]+)\}'),
          (m) => '{env:${m.group(1)}}',
        );
        out[e.key.toString()] = v;
      }
      if (missing.isNotEmpty) {
        return null;
      }
      return out;
    }

    final Map<String, Object?> entry;
    if (type == 'local') {
      final command = ((args['command'] as String?) ?? '').trim();
      if (command.isEmpty) {
        return const ToolResult.fail('Local servers need `command`.');
      }
      final env = await resolve(args['environment'] as Map?);
      if (args['environment'] != null && env == null) {
        return const ToolResult.fail(
          'Missing secrets: pehle request_secret se save karwao, phir add_mcp dobara call karo.',
        );
      }
      entry = {
        'type': 'local',
        'command': command,
        if (env != null) 'environment': env,
      };
    } else {
      final url = ((args['url'] as String?) ?? '').trim();
      if (url.isEmpty) {
        return const ToolResult.fail('Remote servers need `url`.');
      }
      final headers = await resolve(args['headers'] as Map?);
      if (args['headers'] != null && headers == null) {
        return const ToolResult.fail(
          'Missing secrets: pehle request_secret se save karwao, phir add_mcp dobara call karo.',
        );
      }
      entry = {
        'type': 'remote',
        'url': url,
        if (headers != null) 'headers': headers,
      };
    }
    final configPath =
        '${prootRootFromBridge(bridgeDir)}/.config/opencode/opencode.json';
    await McpConfig.upsert(configPath, name, entry);
    await touchReloadFlag(bridgeDir);
    return ToolResult.ok(
      jsonEncode({
        'ok': true,
        'server': name,
        'type': type,
        'note': type == 'local'
            ? 'Saved — engine reload par server proot Linux ke andar start hoga (command wahan install hona chahiye, jaise node/npx/python).'
            : 'Saved — engine reload hote hi is ke tools available ho jayenge. OAuth chahiye ho to server needs_auth dikhega, phir authenticate karna hoga.',
      }),
    );
  }
}

/// Image banao (Gemini Imagen 4) — workspace me save hoti hai.
class GenerateImageTool extends Tool {
  /// Test stub ke liye override ho sakta hai.
  static String baseUrl = 'https://generativelanguage.googleapis.com';

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'generate_image',
    description:
        'Generate an image with Gemini Imagen 4 and save it to the workspace (media/images/). Give a detailed prompt. Returns the saved file path — send it to the user with send_file.',
    parameters: {
      'type': 'object',
      'properties': {
        'prompt': _strProp('Tafseeli image prompt.'),
        'aspect_ratio': _strProp(
          '1:1 / 3:4 / 4:3 / 9:16 / 16:9 (default 1:1).',
        ),
      },
      'required': ['prompt'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final prompt = ((args['prompt'] as String?) ?? '').trim();
    if (prompt.isEmpty) {
      return const ToolResult.fail('prompt khaali hai.');
    }
    final key = await ctx.getSecret?.call('GEMINI_API_KEY');
    if (key == null || key.isEmpty) {
      return const ToolResult.fail(
        'GEMINI_API_KEY nahi mili — pehle request_secret se save karwao (Google AI Studio se key milti hai).',
      );
    }
    const ratios = {'1:1', '3:4', '4:3', '9:16', '16:9'};
    var ratio = ((args['aspect_ratio'] as String?) ?? '1:1').trim();
    if (!ratios.contains(ratio)) ratio = '1:1';
    final client = HttpClient();
    try {
      final req = await client.postUrl(
        Uri.parse('$baseUrl/v1beta/models/imagen-4.0-generate-001:predict'),
      );
      req.headers.contentType = ContentType.json;
      req.headers.set('x-goog-api-key', key);
      req.write(
        jsonEncode({
          'instances': [
            {'prompt': prompt},
          ],
          'parameters': {'sampleCount': 1, 'aspectRatio': ratio},
        }),
      );
      final res = await req.close().timeout(const Duration(minutes: 3));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        return ToolResult.fail(
          'Imagen error (${res.statusCode}): ${text.length > 300 ? text.substring(0, 300) : text}',
        );
      }
      final j = jsonDecode(text) as Map;
      final preds = (j['predictions'] as List?) ?? const [];
      if (preds.isEmpty) {
        return const ToolResult.fail('Imagen ne koi image nahi di.');
      }
      final b64 = ((preds.first as Map)['bytesBase64Encoded'] as String?) ?? '';
      if (b64.isEmpty) {
        return const ToolResult.fail('Imagen ne image data nahi diya.');
      }
      final bytes = base64Decode(b64);
      final slug = bridgeSlug(prompt);
      final short = slug.length > 40 ? slug.substring(0, 40) : slug;
      final dir = Directory('${ctx.workspaceDir}/media/images');
      await dir.create(recursive: true);
      final path =
          '${dir.path}/$short-${DateTime.now().millisecondsSinceEpoch}.png';
      await File(path).writeAsBytes(bytes);
      final rel = path.replaceFirst('${ctx.workspaceDir}/', '');
      return ToolResult.ok(
        'Image save ho gayi hai: $rel (${bytes.length} bytes). send_file se user ko bhejo.',
      );
    } on TimeoutException {
      return const ToolResult.fail('Imagen ne 3 minute me jawab nahi diya.');
    } catch (e) {
      return ToolResult.fail('Image ban nahi saki: $e');
    } finally {
      client.close();
    }
  }
}

/// Video banao (Gemini Veo 3 fast) — lamba operation hai (polling).
class GenerateVideoTool extends Tool {
  /// Test stub ke liye override ho sakta hai.
  static String baseUrl = 'https://generativelanguage.googleapis.com';

  /// Poll interval — test 100ms kar deta hai.
  static Duration pollInterval = const Duration(seconds: 10);

  /// Veo operation kayi minute le sakta hai.
  @override
  Duration? get timeoutOverride => const Duration(minutes: 12);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'generate_video',
    description:
        'Generate a short video clip with Gemini Veo 3 fast and save it to the workspace (media/videos/). Takes minutes — the tool waits for the render. Returns the saved file path — send it to the user with send_file.',
    parameters: {
      'type': 'object',
      'properties': {
        'prompt': _strProp(
          'Tafseeli video prompt (kya dikhe, camera kaisa ho).',
        ),
        'aspect_ratio': _strProp('16:9 / 9:16 (default 16:9).'),
      },
      'required': ['prompt'],
    },
  );

  Future<String> _get(HttpClient client, String url, String key) async {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('x-goog-api-key', key);
    final res = await req.close().timeout(const Duration(seconds: 60));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException('Gemini ${res.statusCode}: $text');
    }
    return text;
  }

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final prompt = ((args['prompt'] as String?) ?? '').trim();
    if (prompt.isEmpty) {
      return const ToolResult.fail('prompt khaali hai.');
    }
    final key = await ctx.getSecret?.call('GEMINI_API_KEY');
    if (key == null || key.isEmpty) {
      return const ToolResult.fail(
        'GEMINI_API_KEY nahi mili — pehle request_secret se save karwao (Google AI Studio se key milti hai).',
      );
    }
    var ratio = ((args['aspect_ratio'] as String?) ?? '16:9').trim();
    if (ratio != '16:9' && ratio != '9:16') ratio = '16:9';
    final client = HttpClient();
    try {
      final req = await client.postUrl(
        Uri.parse(
          '$baseUrl/v1beta/models/veo-3.0-fast-generate-001:predictLongRunning',
        ),
      );
      req.headers.contentType = ContentType.json;
      req.headers.set('x-goog-api-key', key);
      req.write(
        jsonEncode({
          'instances': [
            {'prompt': prompt},
          ],
          'parameters': {'aspectRatio': ratio},
        }),
      );
      final res = await req.close().timeout(const Duration(minutes: 2));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        return ToolResult.fail(
          'Veo error (${res.statusCode}): ${text.length > 300 ? text.substring(0, 300) : text}',
        );
      }
      final op = (jsonDecode(text) as Map)['name'] as String? ?? '';
      if (op.isEmpty) {
        return const ToolResult.fail('Veo ne operation nahi diya.');
      }
      // Poll — 10 min tak, har 10s.
      final deadline = DateTime.now().add(const Duration(minutes: 10));
      Map<String, Object?>? done;
      while (DateTime.now().isBefore(deadline)) {
        await Future.delayed(pollInterval);
        try {
          final poll = jsonDecode(
            await _get(client, '$baseUrl/v1beta/$op', key),
          );
          if (poll is Map && poll['done'] == true) {
            done = poll.cast<String, Object?>();
            break;
          }
        } catch (_) {
          // Transient poll fail — dobara.
        }
      }
      if (done == null) {
        return const ToolResult.fail(
          'Video 10 minute me render nahi hua — baad me dobara try karo.',
        );
      }
      final error = done['error'];
      if (error is Map) {
        return ToolResult.fail(
          'Veo fail: ${(error['message'] ?? error).toString()}',
        );
      }
      final response = done['response'] as Map?;
      final samples = (response?['generatedSamples'] as List?) ?? const [];
      if (samples.isEmpty) {
        return const ToolResult.fail('Veo ne video nahi diya.');
      }
      final uri =
          ((samples.first as Map)['video'] as Map?)?['uri'] as String? ?? '';
      if (uri.isEmpty) {
        return const ToolResult.fail('Veo ne video URI nahi diya.');
      }
      final videoReq = await client.getUrl(Uri.parse('$uri&key=$key'));
      final videoRes = await videoReq.close().timeout(
        const Duration(minutes: 5),
      );
      if (videoRes.statusCode != 200) {
        return ToolResult.fail('Video download fail (${videoRes.statusCode}).');
      }
      final bytes = <int>[];
      await for (final chunk in videoRes) {
        bytes.addAll(chunk);
      }
      final slug = bridgeSlug(prompt);
      final short = slug.length > 40 ? slug.substring(0, 40) : slug;
      final dir = Directory('${ctx.workspaceDir}/media/videos');
      await dir.create(recursive: true);
      final path =
          '${dir.path}/$short-${DateTime.now().millisecondsSinceEpoch}.mp4';
      await File(path).writeAsBytes(bytes);
      final rel = path.replaceFirst('${ctx.workspaceDir}/', '');
      return ToolResult.ok(
        'Video save ho gaya hai: $rel (${bytes.length} bytes). send_file se user ko bhejo.',
      );
    } on TimeoutException {
      return const ToolResult.fail('Veo se jawab nahi aaya (timeout).');
    } catch (e) {
      return ToolResult.fail('Video ban nahi saka: $e');
    } finally {
      client.close();
    }
  }
}

/// Saare built-in tools ek jagah.
List<Tool> defaultTools() => [
  ReadFileTool(),
  WriteFileTool(),
  EditFileTool(),
  ListFilesTool(),
  SearchTextTool(),
  GlobTool(),
  TodoTool(),
  AskUserTool(),
  StartServerTool(),
  ConnectProviderTool(),
  RequestSecretTool(),
  VerifyPromptTool(),
  ScheduleTaskTool(),
  SendFileTool(),
  ShowCardTool(),
  UiCardTool(),
  WikipediaTool(),
  SetWatchdogTool(),
  BrowserTool(),
  AddProviderTool(),
  RestartEngineTool(),
  TaskTool(),
  WakeAlarmsTool(),
  UseSkillTool(),
  MarkToolsTool(),
  AddMcpTool(),
  CreateAgentTool(),
  GenerateImageTool(),
  GenerateVideoTool(),
  RunCommandTool(),
  ApplyPatchTool(),
  LspTool(),
  CodesearchTool(),
  WebFetchTool(),
  WebSearchTool(),
  SelectModelTool(),
  CheckpointTool(),
];

/// Subagents ko milne wale tools — interactive (user se poochhne wale)
/// aur khud ko badalne wale tools nahi: subagent user tak nahi pahunch
/// sakta aur engine ko badal nahi sakta.
List<Tool> subagentTools() {
  const blocked = {
    'task', // no nesting
    'ask_user',
    'connect_provider',
    'request_secret',
    'verify_prompt',
    'schedule_task',
    'wake_alarms',
    'add_provider',
    'add_mcp',
    'create_agent',
    'restart_engine',
    'select_model',
    'set_watchdog',
    'send_file',
    'show_card',
    'ui_card',
    'mark_tools',
    'generate_image',
    'generate_video',
    'checkpoint', // undo sirf main agent/user ka haq hai
  };
  return defaultTools()
      .where((t) => !blocked.contains(t.definition.name))
      .toList();
}
