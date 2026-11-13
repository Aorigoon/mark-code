/// Built-in tools — file parhna/likhna, search, command.
///
/// Yehi wo auzaar hain jin se agent code likhta, parhta aur chalata hai.
/// Sab tools workspace ke andar hi kaam karte hain.
library;

import 'dart:io';

import '../loop/tool_call_validator.dart';
import '../providers/provider.dart';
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
  throw ArgumentError('Path workspace ke bahar hai: $path');
}

Map<String, Object?> _strProp(String desc) => {
  'type': 'string',
  'description': desc,
};

/// File parho (poori ya lines ki range).
class ReadFileTool extends Tool {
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
        return ToolResult.fail('File nahi mili: ${args['path']}');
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
        return ToolResult.fail('File nahi mili: ${args['path']}');
      }
      final content = await file.readAsString();
      final oldText = args['old_text'] as String;
      final newText = args['new_text'] as String;
      if (oldText.isEmpty) {
        return const ToolResult.fail('old_text khaali hai — kuch badalna hai to wo text do.');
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
        return ToolResult.fail('Directory nahi mili: $rel');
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
            return ToolResult.fail('Directory nahi mili: $scope');
          }
          await for (final e in root.list(recursive: true, followLinks: false)) {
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
  ToolDefinition get definition => ToolDefinition(
    name: 'run_command',
    description:
        'Run a shell command inside the proot Ubuntu environment (no terminal, no TTY). Prefer the dedicated tools over shell commands: read/write/edit files with the file tools, find files with glob, search with search_text — do not use cat/sed/awk/echo to edit files. Never run interactive commands (vim, nano, ssh, anything that asks for input). Always use non-interactive flags (apt-get -y, npm --yes). Do NOT chain commands with echo "====" separators, and do NOT poll for completion — run the command and wait for its result. Before using a tool (python3, node, git, curl) check with `which`; if missing, install with apt-get update && apt-get install -y <package>. Destructive commands (rm -rf, format) are blocked.',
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
    const blocked = ['rm -rf /', 'rm -rf ~', 'mkfs', 'dd if='];
    for (final b in blocked) {
      if (command.contains(b)) {
        return ToolResult.fail('Ye command allowed nahi: $b');
      }
    }
    final timeout = Duration(
      seconds: (args['timeout_seconds'] as num?)?.toInt() ?? 120,
    );
    final workdir = args['workdir'] as String?;
    final cwd = workdir == null || workdir.isEmpty
        ? ctx.workspaceDir
        : _resolve(ctx, workdir);
    final res = await ctx.runner.run(
      command,
      cwd: cwd,
      timeout: timeout,
    );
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
  ToolDefinition get definition => ToolDefinition(
    name: 'glob',
    description:
        'Find files by glob pattern, e.g. "lib/**/*.dart" or "**/pubspec.yaml". Use this (not the shell) to discover files. ** matches any number of directories, * matches within one directory, ? matches one character. Returns at most 100 paths.',
    parameters: {
      'type': 'object',
      'properties': {
        'pattern': _strProp('Glob pattern, jaise "**/*.dart".'),
      },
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
    final items = (args['items'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    _items = items;
    if (_items.isEmpty) return ToolResult.ok('Plan khaali hai.');
    return ToolResult.ok('Plan:\n${_items.map((i) => '- $i').join('\n')}');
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
  RunCommandTool(),
];
