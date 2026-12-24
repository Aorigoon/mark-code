/// Tool system — agent ke haath.
///
/// Har tool ek [ToolDefinition] (model ko dikhane ke liye) aur [execute]
/// rakhta hai. Tools workspace ke andar hi kaam karte hain; bahar ka
/// path reject hota hai. Khatarnak tools (likhna, command chalana) par
/// permission gate lagta hai.
library;

import 'dart:io';

import '../providers/provider.dart';
import 'command_runner.dart';

/// Lamba chalne wala process shuru karo (LSP server jaisa) — argv,
/// guest cwd aur env ke saath. Mobile par app layer proot ke andar
/// chalati hai; null ho to tool seedha OS process chalata hai
/// (desktop/tests).
typedef ToolProcessStarter =
    Future<Process> Function(
      List<String> command, {
      String? cwd,
      Map<String, String>? env,
    });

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

  /// ChatBridge directory (host path) — interactive cards (jaise
  /// connect_provider) ke jawab yahan file me aate hain. Null ho to
  /// aise tools ka wait nahi ho sakta.
  final String? bridgeDir;

  /// Provider pehle se connected hai ya nahi (key maujood hai).
  final Future<bool> Function(String providerId)? isProviderConnected;

  /// Is run ki chat session id — browser tool is se bridge ko batata
  /// hai ke browser kis chat ka hai (ownership).
  final String? sessionId;

  /// Secret save karo (SecretStore, encrypted) — add_provider tool
  /// is se naye provider ki key save karta hai.
  final Future<void> Function(String name, String value)? saveSecret;

  /// Subagent chalao — task tool is se nested loop chalata hai. Null
  /// ho to subagents band hain (nested loop me hamesha null).
  final Future<String> Function({
    required String description,
    required String prompt,
  })?
  subagentRunner;

  /// Secret ki value parho (SecretStore) — media tools is se
  /// GEMINI_API_KEY lete hain. Value kabhi tool output me nahi aati.
  final Future<String?> Function(String name)? getSecret;

  /// LSP jaisay lambi umar wale process ke liye starter — mobile par
  /// proot ke andar chalata hai. Null = seedha OS process.
  final ToolProcessStarter? processStarter;

  const ToolContext({
    required this.workspaceDir,
    this.guestWorkspaceDir,
    required this.runner,
    this.permissions = const {},
    this.onAskPermission,
    this.bridgeDir,
    this.isProviderConnected,
    this.sessionId,
    this.saveSecret,
    this.subagentRunner,
    this.getSecret,
    this.processStarter,
  });

  ToolContext copyWith({
    String? workspaceDir,
    String? guestWorkspaceDir,
    CommandRunner? runner,
    Map<String, ToolPermission>? permissions,
    Future<bool> Function(Tool tool, Map<String, Object?> args)?
    onAskPermission,
    String? bridgeDir,
    Future<bool> Function(String providerId)? isProviderConnected,
    String? sessionId,
    Future<void> Function(String name, String value)? saveSecret,
    Future<String> Function({
      required String description,
      required String prompt,
    })?
    subagentRunner,
    Future<String?> Function(String name)? getSecret,
    ToolProcessStarter? processStarter,
  }) {
    return ToolContext(
      workspaceDir: workspaceDir ?? this.workspaceDir,
      guestWorkspaceDir: guestWorkspaceDir ?? this.guestWorkspaceDir,
      runner: runner ?? this.runner,
      permissions: permissions ?? this.permissions,
      onAskPermission: onAskPermission ?? this.onAskPermission,
      bridgeDir: bridgeDir ?? this.bridgeDir,
      isProviderConnected: isProviderConnected ?? this.isProviderConnected,
      sessionId: sessionId ?? this.sessionId,
      saveSecret: saveSecret ?? this.saveSecret,
      subagentRunner: subagentRunner ?? this.subagentRunner,
      getSecret: getSecret ?? this.getSecret,
      processStarter: processStarter ?? this.processStarter,
    );
  }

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

  /// Tool metadata — parallel scheduler isi se faisla karta hai
  /// (ZCode wala tareeqa: naam ki hardcoded list nahi, har tool
  /// khud batata hai). Default sab se mehfooz hai: likhne wala,
  /// sequential. Naya tool metadata na de to wo parallel kabhi
  /// nahi chalega — galti mehfooz taraf hoti hai.

  /// Sirf parhta hai, kuch badalta nahi.
  bool get isReadOnly => false;

  /// Doosre concurrency-safe tools ke saath ek hi waqt chal sakta
  /// hai. Aam tor par read-only = safe; task (subagent) jaisa tool
  /// likhta bhi hai lekin apne alag context me, is liye safe hai.
  bool get isConcurrencySafe => isReadOnly;

  /// Workspace badalta hai — done se pehle verify gate aur pehle
  /// checkpoint snapshot isi par lagta hai.
  bool get mutatesWorkspace => false;

  /// Is tool ke liye timeout override — null ho to loop ka default
  /// (120s) chalta hai. User ke jawab ka intezar karne wale tools
  /// (jaise connect_provider) lamba timeout dete hain.
  Duration? get timeoutOverride => null;

  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx);
}

/// Tool ka output kitna bada ho sakta hai (context bachane ke liye).
String truncateOutput(String text, [int maxChars = 8000]) {
  if (text.length <= maxChars) return text;
  return '${text.substring(0, maxChars)}\n… [output cut, ${text.length - maxChars} chars baaqi]';
}
