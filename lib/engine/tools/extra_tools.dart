/// Extra tools — apply_patch, web_fetch, web_search, codesearch.
///
/// OpenCode ke built-in tools se compare karke jo hamare engine me
/// nahi thay, wo yahan apne Dart code me banaye hain. Koi source copy
/// nahi — sirf behavior ka khayal liya hai.
library;

import 'dart:convert';
import 'dart:io';

import '../providers/provider.dart';
import 'tool.dart';

String _resolveExtra(ToolContext ctx, String path) {
  final workspace = ctx.workspaceDir;
  var p = path;
  final guest = ctx.guestWorkspaceDir;
  if (guest != null && guest.isNotEmpty && p.startsWith('/')) {
    final g = guest.endsWith('/')
        ? guest.substring(0, guest.length - 1)
        : guest;
    if (p == g || p.startsWith('$g/')) p = workspace + p.substring(g.length);
  }
  final full = p.startsWith('/') ? p : '$workspace/$p';
  // '..' khud hal karo — File.absolute use nahi karta.
  final parts = <String>[];
  for (final seg in full.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(seg);
    }
  }
  final norm = '/${parts.join('/')}';
  final ws = Directory(workspace).absolute.path;
  if (norm != ws && !norm.startsWith('$ws/')) {
    throw ArgumentError('Path workspace ke bahar hai: $path');
  }
  return norm;
}

/// Unified diff apply karo (ek ya zyada files, add/delete/modify).
/// Hunk context exact match hona chahiye — na mile to fail, file
/// aadhi nahi badalti (pehle sab hunks verify, phir likho).
class ApplyPatchTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => const ToolDefinition(
    name: 'apply_patch',
    description:
        'Apply a unified diff patch (--- a/path, +++ b/path, @@ hunks). '
        'Supports creating, modifying and deleting files. Context lines '
        'must match exactly. Prefer edit_file for one small change; use '
        'apply_patch for multi-file or multi-hunk changes.',
    parameters: {
      'type': 'object',
      'properties': {
        'patch': {'type': 'string', 'description': 'Unified diff text.'},
      },
      'required': ['patch'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final patch = args['patch'] as String;
      final files = _parsePatch(patch);
      if (files.isEmpty) {
        return const ToolResult.fail('Patch me koi file nahi mili.');
      }
      // Pehle sab verify + naya content banao, phir likho.
      final writes = <String, String?>{};
      for (final f in files) {
        final target = f.newPath ?? f.oldPath!;
        final full = _resolveExtra(ctx, target);
        if (f.newPath == null) {
          writes[full] = null; // delete
          continue;
        }
        var lines = <String>[];
        if (f.oldPath != null) {
          final file = File(_resolveExtra(ctx, f.oldPath!));
          if (!await file.exists()) {
            return ToolResult.fail('File nahi mili: ${f.oldPath}');
          }
          lines = (await file.readAsString()).split('\n');
        }
        for (final hunk in f.hunks) {
          lines = _applyHunk(lines, hunk);
        }
        writes[full] = lines.join('\n');
      }
      for (final e in writes.entries) {
        final file = File(e.key);
        if (e.value == null) {
          if (await file.exists()) await file.delete();
        } else {
          await file.parent.create(recursive: true);
          await file.writeAsString(e.value!);
        }
      }
      final names = files.map((f) => f.newPath ?? f.oldPath).join(', ');
      return ToolResult.ok('Patch lag gaya: $names');
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }

  static List<_PatchFile> _parsePatch(String patch) {
    final files = <_PatchFile>[];
    _PatchFile? cur;
    _Hunk? hunk;
    for (final line in patch.split('\n')) {
      if (line.startsWith('--- ')) {
        cur = _PatchFile();
        files.add(cur);
        hunk = null;
        final p = line.substring(4).trim();
        cur.oldPath = p == '/dev/null' ? null : _stripPrefix(p);
      } else if (line.startsWith('+++ ') && cur != null) {
        final p = line.substring(4).trim();
        cur.newPath = p == '/dev/null' ? null : _stripPrefix(p);
      } else if (line.startsWith('@@') && cur != null) {
        final m = RegExp(
          r'@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@',
        ).firstMatch(line);
        if (m == null) throw FormatException('Ghalat hunk header: $line');
        hunk = _Hunk(int.parse(m.group(1)!));
        cur.hunks.add(hunk);
      } else if (hunk != null &&
          (line.startsWith(' ') ||
              line.startsWith('+') ||
              line.startsWith('-'))) {
        hunk.lines.add(line);
      }
    }
    return files.where((f) => f.hunks.isNotEmpty).toList();
  }

  static String _stripPrefix(String p) =>
      (p.startsWith('a/') || p.startsWith('b/')) ? p.substring(2) : p;

  static List<String> _applyHunk(List<String> lines, _Hunk hunk) {
    final oldLines = <String>[];
    final newLines = <String>[];
    for (final l in hunk.lines) {
      final body = l.substring(1);
      if (l.startsWith(' ')) {
        oldLines.add(body);
        newLines.add(body);
      } else if (l.startsWith('-')) {
        oldLines.add(body);
      } else {
        newLines.add(body);
      }
    }
    // Hunk ki jagah dhoondo: pehle header wali line, phir poori file.
    var at = -1;
    final hint = hunk.oldStart - 1;
    bool matches(int i) {
      if (i < 0 || i + oldLines.length > lines.length) return false;
      for (var j = 0; j < oldLines.length; j++) {
        if (lines[i + j] != oldLines[j]) return false;
      }
      return true;
    }

    if (matches(hint)) {
      at = hint;
    } else {
      for (var i = 0; i + oldLines.length <= lines.length; i++) {
        if (matches(i)) {
          if (at >= 0) {
            throw const FormatException(
              'Patch context ek se zyada jagah mila — zyada context do.',
            );
          }
          at = i;
        }
      }
    }
    if (at < 0) {
      throw const FormatException(
        'Patch context file me nahi mila — pehle read_file se dekho.',
      );
    }
    return [
      ...lines.sublist(0, at),
      ...newLines,
      ...lines.sublist(at + oldLines.length),
    ];
  }
}

class _PatchFile {
  String? oldPath;
  String? newPath;
  final hunks = <_Hunk>[];
}

class _Hunk {
  final int oldStart;
  final lines = <String>[];
  _Hunk(this.oldStart);
}

/// URL fetch karke saada text do (HTML tags hata kar).
class WebFetchTool extends Tool {
  @override
  bool get isReadOnly => true;

  @override
  ToolDefinition get definition => const ToolDefinition(
    name: 'web_fetch',
    description:
        'Fetch a URL and return its text content (HTML stripped). Use for '
        'documentation and web pages. For interactive sites use browser.',
    parameters: {
      'type': 'object',
      'properties': {
        'url': {'type': 'string', 'description': 'http/https URL.'},
      },
      'required': ['url'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final url = args['url'] as String;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const ToolResult.fail('Sirf http/https URL chalega.');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(uri);
      req.headers.set('user-agent', 'MarkEngine/1.0');
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 400) {
        return ToolResult.fail('HTTP ${res.statusCode}: $url');
      }
      return ToolResult.ok(truncateOutput(htmlToText(body), 12000));
    } catch (e) {
      return ToolResult.fail('Fetch nahi hua: $e');
    } finally {
      client.close(force: true);
    }
  }

  static String htmlToText(String html) {
    var t = html
        .replaceAll(
          RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<style[\s\S]*?</style>', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    t = t.replaceAll(RegExp(r'[ \t]+'), ' ');
    t = t.replaceAll(RegExp(r'\n\s*\n+'), '\n\n');
    return t.trim();
  }
}

/// Web search (DuckDuckGo lite, koi API key nahi).
/// shortcut: DDG lite HTML parse hai — format badle to search khaali
/// aayegi, tab koi search API lagani hogi.
class WebSearchTool extends Tool {
  @override
  bool get isReadOnly => true;

  @override
  ToolDefinition get definition => const ToolDefinition(
    name: 'web_search',
    description:
        'Search the web and return result titles, URLs and snippets. '
        'Use web_fetch to read a result page.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'Search query.'},
      },
      'required': ['query'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final q = Uri.encodeQueryComponent(args['query'] as String);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(
        Uri.parse('https://lite.duckduckgo.com/lite/?q=$q'),
      );
      req.headers.set('user-agent', 'Mozilla/5.0 MarkEngine/1.0');
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res.transform(utf8.decoder).join();
      final results = parseLiteResults(body);
      if (results.isEmpty) {
        return const ToolResult.ok('Koi result nahi mila.');
      }
      return ToolResult.ok(results.take(10).join('\n\n'));
    } catch (e) {
      return ToolResult.fail('Search nahi hui: $e');
    } finally {
      client.close(force: true);
    }
  }

  static List<String> parseLiteResults(String html) {
    final out = <String>[];
    final linkRe = RegExp(
      r"""<a[^>]+href=['"]([^'"]+)['"][^>]*class=['"]result-link['"][^>]*>([\s\S]*?)</a>""",
    );
    final snipRe = RegExp(
      r"""class=['"]result-snippet['"][^>]*>([\s\S]*?)</td>""",
    );
    final links = linkRe.allMatches(html).toList();
    final snips = snipRe.allMatches(html).toList();
    for (var i = 0; i < links.length; i++) {
      var url = links[i].group(1)!;
      final uddg = RegExp(r'uddg=([^&]+)').firstMatch(url);
      if (uddg != null) url = Uri.decodeComponent(uddg.group(1)!);
      final title = WebFetchTool.htmlToText(links[i].group(2)!);
      final snip = i < snips.length
          ? WebFetchTool.htmlToText(snips[i].group(1)!)
          : '';
      out.add('$title\n$url${snip.isEmpty ? '' : '\n$snip'}');
    }
    return out;
  }
}

/// Agent khud model select kare — agle run par ye model chalega.
/// File server parh kar ek dafa use karke delete kar deta hai, taake
/// user ka picker hamesha ke liye hijack na ho.
class SelectModelTool extends Tool {
  @override
  ToolDefinition get definition => const ToolDefinition(
    name: 'select_model',
    description:
        'Select which provider/model the NEXT run uses. Use after '
        'add_provider + request_secret to switch the chat to the new '
        'model without the user touching the picker.',
    parameters: {
      'type': 'object',
      'properties': {
        'provider_id': {'type': 'string', 'description': 'Provider id.'},
        'model_id': {'type': 'string', 'description': 'Model id.'},
      },
      'required': ['provider_id', 'model_id'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final dir = Directory('${ctx.workspaceDir}/.mark');
      await dir.create(recursive: true);
      await File('${dir.path}/selected-model.json').writeAsString(
        jsonEncode({
          'providerID': args['provider_id'],
          'modelID': args['model_id'],
          'ts': DateTime.now().millisecondsSinceEpoch,
        }),
      );
      return ToolResult.ok(
        'Agle run par ${args['provider_id']}/${args['model_id']} chalega.',
      );
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}

/// Code search (Exa code context API) — library/API ke asal code
/// examples aur docs context laata hai. Key user ki apni hoti hai
/// (EXA_API_KEY secret); key na ho to saaf fail, web_search ka
/// mashwara ke saath.
class CodesearchTool extends Tool {
  @override
  bool get isReadOnly => true;

  /// Test stub ke liye override ho sakta hai.
  static String baseUrl = 'https://api.exa.ai';

  @override
  ToolDefinition get definition => const ToolDefinition(
    name: 'codesearch',
    description:
        'Search for code examples, API usage and library documentation '
        'context (Exa code search). Use when you need real usage '
        'examples for a library, framework or API. Needs the user\'s '
        'EXA_API_KEY secret; without it use web_search instead.',
    parameters: {
      'type': 'object',
      'properties': {
        'query': {
          'type': 'string',
          'description':
              'What to find code for, e.g. "Flutter Riverpod '
              'AsyncNotifier example".',
        },
        'tokens_num': {
          'type': 'integer',
          'description': 'Context size in tokens, 1000-50000. Default 5000.',
        },
      },
      'required': ['query'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final query = ((args['query'] as String?) ?? '').trim();
    if (query.isEmpty) return const ToolResult.fail('query chahiye.');
    final key = await ctx.getSecret?.call('EXA_API_KEY');
    if (key == null || key.isEmpty) {
      return const ToolResult.fail(
        'EXA_API_KEY save nahi hai — codesearch nahi chal sakta. '
        'request_secret se EXA_API_KEY save karwao (key '
        'dashboard.exa.ai se milti hai), ya web_search use karo.',
      );
    }
    var tokens = (args['tokens_num'] as num?)?.toInt() ?? 5000;
    if (tokens < 1000) tokens = 1000;
    if (tokens > 50000) tokens = 50000;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/context'));
      req.headers.contentType = ContentType.json;
      req.headers.set('x-api-key', key);
      req.write(jsonEncode({'query': query, 'tokensNum': tokens}));
      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return ToolResult.fail(
          'Exa codesearch HTTP ${res.statusCode}: '
          '${body.length > 300 ? body.substring(0, 300) : body}',
        );
      }
      final j = jsonDecode(body);
      if (j is Map && j['response'] is String) {
        final text = (j['response'] as String).trim();
        if (text.isEmpty)
          return const ToolResult.ok('Koi code context nahi mila.');
        return ToolResult.ok(truncateOutput(text, 30000));
      }
      return ToolResult.ok(truncateOutput(body, 30000));
    } catch (e) {
      return ToolResult.fail('Codesearch nahi hua: $e');
    } finally {
      client.close(force: true);
    }
  }
}
