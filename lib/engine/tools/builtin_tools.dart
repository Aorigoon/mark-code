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
    description: 'File parho. Edit karne se pehle hamesha pehle parho.',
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
          'description': 'Kitni lines parhni hain. Default 200.',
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
      final limit = (args['limit'] as num?)?.toInt() ?? 200;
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
        'File likho (nayi banao ya poori overwrite karo). Chhoti tabdeeli ke liye edit_file use karo.',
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
        'File me exact text badlo. old_text bilkul same hona chahiye (whitespace samet). Pehli occurrence badalti hai.',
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
      final index = content.indexOf(oldText);
      if (index < 0) {
        return const ToolResult.fail(
          'old_text file me nahi mila. Pehle read_file se exact text dekho.',
        );
      }
      final updated = content.replaceFirst(oldText, args['new_text'] as String);
      await file.writeAsString(updated);
      return ToolResult.ok('Edit ho gaya: ${args['path']}');
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}

/// Directory ki listing.
class ListFilesTool extends Tool {
  @override
  ToolDefinition get definition => ToolDefinition(
    name: 'list_files',
    description: 'Directory me files/folders dikhao (2 levels tak).',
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
    description: 'Workspace ki files me text dhoondo. Pehle search, phir edit.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': _strProp('Dhoondhne wala text.'),
        'max_results': {'type': 'integer', 'description': 'Default 30.'},
      },
      'required': ['query'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final query = args['query'] as String;
      final maxResults = (args['max_results'] as num?)?.toInt() ?? 30;
      final hits = <String>[];
      final root = Directory(ctx.workspaceDir);
      await for (final e in root.list(recursive: true, followLinks: false)) {
        if (hits.length >= maxResults) break;
        if (e is! File) continue;
        if (e.path.split('/').any(_skipDirs.contains)) continue;
        if (e.lengthSync() > 1024 * 1024) continue;
        try {
          final lines = await e.readAsLines();
          for (var i = 0; i < lines.length; i++) {
            if (lines[i].contains(query)) {
              final rel = e.path.replaceFirst('${ctx.workspaceDir}/', '');
              hits.add('$rel:${i + 1}: ${lines[i].trim()}');
              if (hits.length >= maxResults) break;
            }
          }
        } catch (_) {
          // Binary file — skip.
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
        'Shell command chalao (test, build, analyze...) — proot Ubuntu ke andar chalta hai, koi terminal nahi. Interactive command (vim, nano, ssh, prompt maangne wala) kabhi mat chalao. Koi tool (python/node/git) istemal karne se pehle `which` se check karo, na ho to apt-get install -y se install karo. Output cut ho sakta hai. Destructive commands (rm -rf, format) mat chalao.',
    parameters: {
      'type': 'object',
      'properties': {
        'command': _strProp('Chalane wala command.'),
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
    final res = await ctx.runner.run(
      command,
      cwd: ctx.workspaceDir,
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

/// Saare built-in tools ek jagah.
List<Tool> defaultTools() => [
  ReadFileTool(),
  WriteFileTool(),
  EditFileTool(),
  ListFilesTool(),
  SearchTextTool(),
  RunCommandTool(),
];
