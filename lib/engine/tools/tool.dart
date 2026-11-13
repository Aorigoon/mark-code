/// Tool system — agent ke haath.
///
/// Har tool ek [ToolDefinition] (model ko dikhane ke liye) aur [execute]
/// rakhta hai. Tools workspace ke andar hi kaam karte hain; bahar ka
/// path reject hota hai. Khatarnak tools (likhna, command chalana) par
/// permission gate lagta hai.
library;

import '../providers/provider.dart';
import 'command_runner.dart';

enum ToolPermission {
  /// Bina poochhe chalao.
  allowed,

  /// Pehle user se poochho ([ToolContext.onAskPermission]).
  ask,

  /// Kabhi mat chalao.
  denied,
}

class ToolContext {
  /// Kaam ki directory — saare file paths isi ke andar hone chahiye.
  ///
  /// Mobile par ye HOST path hota hai (rootfs ki asal location), jab ke
  /// model ko guest path nazar aata hai — farq [guestWorkspaceDir] se
  /// tay hota hai.
  final String workspaceDir;

  /// Guest (proot) me workspace ka path, jaise '/root/projects'. Mobile
  /// par set hota hai; null ho to guest mapping band hai.
  final String? guestWorkspaceDir;

  final CommandRunner runner;

  /// Har tool ki permission. Jo tool list me nahi, wo [allowed] hai.
  final Map<String, ToolPermission> permissions;

  /// `ask` wale tools ke liye — true = user ne allow kiya.
  /// Null ho to `ask` ko deny samjha jata hai (safe default).
  final Future<bool> Function(Tool tool, Map<String, Object?> args)?
  onAskPermission;

  const ToolContext({
    required this.workspaceDir,
    this.guestWorkspaceDir,
    required this.runner,
    this.permissions = const {},
    this.onAskPermission,
  });

  ToolPermission permissionFor(String toolName) =>
      permissions[toolName] ?? ToolPermission.allowed;
}

class ToolResult {
  final bool ok;
  final String output;
  final String? error;

  const ToolResult.ok(this.output) : ok = true, error = null;
  const ToolResult.fail(this.error) : ok = false, output = '';

  /// Model ko wapas bhejne wala text.
  String get asMessage => ok ? output : 'ERROR: $error';
}

abstract class Tool {
  ToolDefinition get definition;
  String get name => definition.name;

  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx);
}

/// Tool ka output kitna bada ho sakta hai (context bachane ke liye).
String truncateOutput(String text, [int maxChars = 8000]) {
  if (text.length <= maxChars) return text;
  return '${text.substring(0, maxChars)}\n… [output cut, ${text.length - maxChars} chars baaqi]';
}
