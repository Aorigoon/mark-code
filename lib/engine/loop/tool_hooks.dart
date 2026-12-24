/// Tool hooks — tool se pehle/baad user ke apne checks.
///
/// ZCode se seekha tareeqa (code apna hai): hook tool call ko rok
/// sakta hai, us ke args badal sakta hai, aur result ke baad output
/// par note laga sakta hai. Do shaklein hain:
/// - Programmatic: Dart callbacks (engine/app layer lagata hai).
/// - Shell hooks: user ki config file (`hooks.json`, workspace se
///   BAHAR — model workspace me file likh kar apna hook nahi laga
///   sakta, ye trust boundary hai) se shell commands.
///
/// Shell hook ko env me milta hai: MARK_HOOK_EVENT (pre_tool/
/// post_tool), MARK_TOOL_NAME, MARK_TOOL_ARGS (JSON), aur post par
/// MARK_TOOL_OK / MARK_TOOL_OUTPUT. Pre-hook ka non-zero exit =
/// deny (wajah stderr/stdout). Pre-hook stdout par JSON de to
/// `{"args": {...}}` args badalta hai, `{"decision":"deny",
/// "reason":"..."}` rokta hai. Post-hook stdout (JSON `{"output":
/// "..."}` ho to output replace, warna text note ke tor par jud
/// jata hai). Hook fail/timeout ho to pre-hook deny karta hai
/// (safe taraf), post-hook sirf note chhorta hai.
library;

import 'dart:convert';
import 'dart:io';

import '../tools/command_runner.dart';

enum HookEvent { preTool, postTool }

class HookContext {
  final String toolName;
  final Map<String, Object?> args;

  /// Post-hook ke liye: tool kamyab hua ya nahi + us ka output.
  final bool? ok;
  final String? output;

  const HookContext({
    required this.toolName,
    required this.args,
    this.ok,
    this.output,
  });
}

class HookDecision {
  final bool allowed;
  final String? reason;

  /// Badle hue args (null = asal args).
  final Map<String, Object?>? args;

  const HookDecision.allow({this.args}) : allowed = true, reason = null;
  const HookDecision.deny(this.reason) : allowed = false, args = null;
}

typedef PreToolHook = Future<HookDecision?> Function(HookContext ctx);
typedef PostToolHook = Future<String?> Function(HookContext ctx);

class ToolHook {
  /// Tool naam ka pattern: exact, `*` (sab), ya `mcp_*` jaisa glob.
  final String matcher;
  final HookEvent event;
  final PreToolHook? pre;
  final PostToolHook? post;

  const ToolHook.pre(this.matcher, this.pre)
    : event = HookEvent.preTool,
      post = null;
  const ToolHook.post(this.matcher, this.post)
    : event = HookEvent.postTool,
      pre = null;

  bool matches(String toolName) {
    if (matcher == '*') return true;
    if (!matcher.contains('*')) return matcher == toolName;
    final re = RegExp('^${matcher.split('*').map(RegExp.escape).join('.*')}\$');
    return re.hasMatch(toolName);
  }
}

class ToolHooks {
  final List<ToolHook> hooks;
  const ToolHooks(this.hooks);
  static const none = ToolHooks([]);

  bool get isEmpty => hooks.isEmpty;

  /// Saare matching pre-hooks tartib se. Pehla deny jeetta hai;
  /// args badle hon to agla hook badle hue args dekhta hai.
  Future<HookDecision> runPre(
    String toolName,
    Map<String, Object?> args,
  ) async {
    var current = args;
    for (final hook in hooks) {
      if (hook.event != HookEvent.preTool || !hook.matches(toolName)) {
        continue;
      }
      final decision = await hook.pre!(
        HookContext(toolName: toolName, args: current),
      );
      if (decision == null) continue;
      if (!decision.allowed) return decision;
      if (decision.args != null) current = decision.args!;
    }
    return HookDecision.allow(args: current);
  }

  /// Saare matching post-hooks; har ek output badal sakta hai.
  Future<String> runPost(
    String toolName,
    Map<String, Object?> args, {
    required bool ok,
    required String output,
  }) async {
    var current = output;
    for (final hook in hooks) {
      if (hook.event != HookEvent.postTool || !hook.matches(toolName)) {
        continue;
      }
      final next = await hook.post!(
        HookContext(toolName: toolName, args: args, ok: ok, output: current),
      );
      if (next != null) current = next;
    }
    return current;
  }

  ToolHooks operator +(ToolHooks other) =>
      ToolHooks([...hooks, ...other.hooks]);
}

/// `hooks.json` se shell hooks parho. Shakal:
/// ```json
/// {"hooks": [
///   {"event": "pre_tool", "matcher": "run_command", "command": "..."},
///   {"event": "post_tool", "matcher": "*", "command": "..."}
/// ]}
/// ```
/// File na ho/kharab ho to khaali hooks (engine phir bhi chalta hai).
Future<ToolHooks> loadShellHooks(String path, CommandRunner runner) async {
  try {
    final file = File(path);
    if (!await file.exists()) return ToolHooks.none;
    final decoded = jsonDecode(await file.readAsString());
    final list = decoded is Map ? decoded['hooks'] : decoded;
    if (list is! List) return ToolHooks.none;
    final hooks = <ToolHook>[];
    for (final entry in list.whereType<Map>()) {
      final command = entry['command']?.toString() ?? '';
      if (command.trim().isEmpty) continue;
      final matcher = entry['matcher']?.toString() ?? '*';
      final event = entry['event']?.toString() ?? 'pre_tool';
      if (event == 'post_tool') {
        hooks.add(
          ToolHook.post(matcher, (ctx) => _runShellPost(command, runner, ctx)),
        );
      } else {
        hooks.add(
          ToolHook.pre(matcher, (ctx) => _runShellPre(command, runner, ctx)),
        );
      }
    }
    return ToolHooks(hooks);
  } catch (_) {
    return ToolHooks.none;
  }
}

Map<String, String> _hookEnv(String event, HookContext ctx) => {
  'MARK_HOOK_EVENT': event,
  'MARK_TOOL_NAME': ctx.toolName,
  'MARK_TOOL_ARGS': jsonEncode(ctx.args),
  if (ctx.ok != null) 'MARK_TOOL_OK': ctx.ok! ? '1' : '0',
  if (ctx.output != null)
    'MARK_TOOL_OUTPUT': ctx.output!.length > 4000
        ? ctx.output!.substring(0, 4000)
        : ctx.output!,
};

Future<HookDecision?> _runShellPre(
  String command,
  CommandRunner runner,
  HookContext ctx,
) async {
  final res = await runner.run(
    command,
    timeout: const Duration(seconds: 10),
    env: _hookEnv('pre_tool', ctx),
  );
  final out = res.stdout.trim();
  // JSON faisla pehle — exit code se zyada wazeh hai.
  if (out.startsWith('{')) {
    try {
      final j = jsonDecode(out);
      if (j is Map) {
        if (j['decision'] == 'deny') {
          return HookDecision.deny(j['reason']?.toString() ?? 'hook ne roka');
        }
        final args = j['args'];
        if (args is Map) {
          return HookDecision.allow(args: args.cast<String, Object?>());
        }
        return null;
      }
    } catch (_) {}
  }
  if (!res.ok) {
    final why = res.stderr.trim().isNotEmpty
        ? res.stderr.trim()
        : (out.isNotEmpty ? out : 'hook fail (exit ${res.exitCode})');
    return HookDecision.deny(why);
  }
  return null;
}

Future<String?> _runShellPost(
  String command,
  CommandRunner runner,
  HookContext ctx,
) async {
  final res = await runner.run(
    command,
    timeout: const Duration(seconds: 10),
    env: _hookEnv('post_tool', ctx),
  );
  final out = res.stdout.trim();
  if (out.isEmpty) return null;
  if (out.startsWith('{')) {
    try {
      final j = jsonDecode(out);
      if (j is Map && j['output'] is String) return j['output'] as String;
    } catch (_) {}
  }
  return '${ctx.output ?? ''}\n[hook] $out';
}
