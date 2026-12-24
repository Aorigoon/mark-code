/// Agent loop — Mark Engine ka dil.
///
/// Ek turn ka cycle:
///   model ko bhejo -> text + tool calls aayein -> calls validate karo
///   -> permission check -> execute karo -> results wapas bhejo -> repeat
///
/// Loop tab rukta hai jab: model baghair tool call ke jawab de (done),
/// [maxSteps] khatam hon, user cancel kare, ya error aaye.
///
/// Strict points:
/// - Har request par system prompt + constitution dobara bheja jata hai.
/// - AGENTS.md hidayat engine khud system prompt me lazmi lagata hai,
///   har chunk/continue par yaad dilata hai, subagents ko bhi deta hai.
/// - File badli ho to done se pehle engine khud verify chalata hai —
///   fail par fix round, model ke "ho gaya" par done nahi hota.
/// - Ghalat tool call execute nahi hoti — repair hint ke saath wapas.
/// - Context budget bharne par compaction hoti hai (summary + constitution),
///   history chup-chaap kaati nahi jati.
library;

import 'dart:async';
import 'dart:io';

import '../providers/provider.dart';
import '../tools/bash_policy.dart';
import '../tools/builtin_tools.dart';
import '../tools/checkpoint.dart';
import '../tools/tool.dart';
import '../verify/verify_loop.dart';
import 'state_machine.dart';
import 'strict_rules.dart';
import 'tool_call_validator.dart';
import 'tool_hooks.dart';

/// Loop se bahar aane wale events (UI / SSE inko dikhata hai).
abstract class AgentEvent {
  const AgentEvent();
}

class AgentTextEvent extends AgentEvent {
  final String text;
  const AgentTextEvent(this.text);
}

/// Reasoning model ki soch ka tukra — jawab nahi, UI me thinking block.
class AgentReasoningEvent extends AgentEvent {
  final String text;
  const AgentReasoningEvent(this.text);
}

class AgentToolCallEvent extends AgentEvent {
  final ToolCall call;
  const AgentToolCallEvent(this.call);
}

class AgentToolResultEvent extends AgentEvent {
  final String toolName;
  final bool ok;
  final String output;

  /// Kis call ka result hai — parallel calls (do task) me naam se
  /// pehchan nahi hoti, is liye call id chahiye.
  final String? callId;
  const AgentToolResultEvent(
    this.toolName,
    this.ok,
    this.output, {
    this.callId,
  });
}

class AgentPhaseEvent extends AgentEvent {
  final EnginePhase phase;
  const AgentPhaseEvent(this.phase);
}

class AgentDoneEvent extends AgentEvent {
  final String text;
  final int stepsUsed;
  const AgentDoneEvent(this.text, this.stepsUsed);
}

class AgentErrorEvent extends AgentEvent {
  final String message;
  const AgentErrorEvent(this.message);
}

/// Stall recovery: is step ka aadha text/reasoning UI se hata do, taake
/// dobara koshish saaf shuru se likhe — warna kamzor model wahi baat
/// dohra deta hai aur chat me duplicate paragraph ban jata hai.
class AgentTextRollbackEvent extends AgentEvent {
  /// Is step me bheje gaye text ke characters (aakhir se kaato).
  final int chars;

  /// Is step me bheji gayi reasoning ke characters.
  final int reasoningChars;

  const AgentTextRollbackEvent(this.chars, this.reasoningChars);
}

/// Tool chalte hue user ne cancel kiya — tool ka result chhoro.
class _ToolCancelled implements Exception {
  const _ToolCancelled();
}

class AgentResult {
  final String text;
  final int stepsUsed;
  final int toolCallsMade;
  final String finishReason; // done | max_steps | cancelled | error
  final int estimatedInputTokens;
  final int estimatedOutputTokens;

  const AgentResult({
    required this.text,
    required this.stepsUsed,
    required this.toolCallsMade,
    required this.finishReason,
    required this.estimatedInputTokens,
    required this.estimatedOutputTokens,
  });
}

/// History ko chhota karne ka tareeqa — caller decide karta hai
/// (chhote model se summarize, ya purani history kaatna).
typedef CompactionHandler = Future<String> Function(List<ChatMessage> messages);

class AgentLoop {
  /// Stream stall / transient API error ke baad model ko dobara
  /// koshish karne ka note. Aadha jawab UI se hata diya jata hai
  /// (rollback), is liye model jawab SHURU SE dobara likhta hai —
  /// "continue" kehte to kamzor model wahi baat dohra deta tha.
  static const continueNote =
      '[System: pichla jawab beech me ruk gaya tha (provider stall / API error) '
      'aur hata diya gaya hai — user ko wo nazar nahi aaya. Apna jawab DOBARA '
      'shuru se likho, poora. Aadha ya dohra jawab mat bhejo. Agar tool call '
      'adhoori reh gayi thi to use poora dobara bhejo.]';

  /// Kitni baar stall se recover kar sakte hain (ek run me).
  /// OpenCode 10 karta hai; 5 hamare 25 steps ke saath munasib hai.
  static const maxStallRecoveries = 5;

  /// Output limit par kati reply ko kitni baar continue karwa sakte hain.
  static const maxLengthContinuations = 4;

  /// Context overflow par kitni baar compact + retry kar sakte hain.
  static const maxOverflowCompactions = 2;

  /// Output limit par kati reply ke baad continue karne ka note
  /// (OpenCode ka CONTINUE_AFTER_OUTPUT_LIMIT).
  static const lengthContinueNote =
      '[System: Your last response hit the output token limit and was cut off. '
      'Do not apologize, recap, or repeat yourself. Continue exactly where you '
      'stopped, and break the remaining work into smaller pieces.]';

  /// 5xx transient hain (dobara koshish faida de sakti hai); 404/401/402
  /// permanent hain. 429 alag class hai (ProviderRateLimitException).
  static bool isTransientProviderError(ProviderException e) {
    final code = e.statusCode;
    return code == 500 ||
        code == 502 ||
        code == 503 ||
        code == 504 ||
        code == 529;
  }

  /// Model khatam / maujood nahi (404, unavailable) — fallback ka signal.
  static bool isModelUnavailableError(ProviderException e) {
    if (e.statusCode == 404) return true;
    final m = e.message.toLowerCase();
    return m.contains('no longer available') ||
        m.contains('model not found') ||
        m.contains('not a valid model') ||
        (m.contains('404') && m.contains('model'));
  }

  /// Context overflow: provider ne prompt too long kaha (400/413 +
  /// patterns). Is par compact + retry hota hai, error nahi.
  static bool isContextOverflowError(ProviderException e) {
    if (e.statusCode != 400 && e.statusCode != 413) return false;
    final m = e.message.toLowerCase();
    return m.contains('too long') ||
        m.contains('context length') ||
        m.contains('maximum context') ||
        m.contains('context window') ||
        m.contains('too many tokens') ||
        m.contains('prompt too long') ||
        m.contains('input too long') ||
        m.contains('exceeds the context');
  }

  final ChatProvider provider;
  final String model;

  /// Model mar jaye (404) ya rate limit (429) aaye to engine khud in
  /// models par chala jata hai — user ko error ya sawal nahi milta.
  /// OpenRouter par ye sirf free models hote hain (free router pehle).
  final List<String> fallbackModels;
  final List<Tool> tools;
  final ToolContext toolContext;

  /// Subagents ke liye naya provider banane ka tareeqa (har subagent ko
  /// apni provider instance milti hai — shared instance par ek ka cancel
  /// doosre ki request bhi maar deta). Null = subagents band (nested
  /// loop me hamesha null — depth 1 se zyada nahi).
  final ChatProvider Function()? providerFactory;
  final PhaseController phases;

  final int maxSteps;
  final int contextBudgetTokens;
  final Duration toolTimeout;
  final CompactionHandler? onCompact;
  final bool Function()? isCancelled;

  /// Model ki output limit (catalog se) — har request par maxTokens
  /// isi se fit hota hai. Null ho to provider default chalta hai.
  final int? maxOutputTokens;

  /// Retry delay (test seam — default [defaultRetryDelay]).
  final Duration Function(int attempt, Duration? wait)? retryDelayFor;

  /// Project ki AGENTS.md hidayat. Engine khud system prompt me
  /// lazmi lagata hai (caller bhool jaye tab bhi), har chunk/
  /// continue par yaad dilata hai, aur subagents ko bhi deta hai —
  /// MD ignore karna model ke ikhtiyar me nahi chhora jata.
  final String? projectInstructions;

  /// Done-gate verify: model "ho gaya" kahe aur is run me file
  /// badli ho to engine khud ye checks chalata hai (model ke kehne
  /// par nahi rukta). Null = gate band (AppBuilder apna verify
  /// chalata hai). Khaali list = toolchain nahi mila, done par
  /// saaf note lagega ke verify nahi ho saka. Gate par hi resolve
  /// hota hai, taake chat-only sawal par `which` bhi na chale.
  final Future<List<VerifyCheck>> Function()? verifyChecksProvider;

  /// Verify fail par kitne fix round (kul attempts).
  final int maxVerifyAttempts;

  /// Tool hooks (pre/post) — user ke checks, har tool call par.
  final ToolHooks hooks;

  /// Mutating file tool se pehle checkpoint snapshot (undo ke liye).
  final bool checkpoints;

  // Chunk recursion me state bacha rahe, is liye instance par hai.
  // Naya run (chunkIndex 0) inhe reset karta hai.
  var _mutatedWorkspace = false;
  var _verifyAttempts = 0;

  /// File/workspace badalne wale tools — in ke kamyab chalne ke
  /// baad hi verify gate lagta hai (sawal-jawab par analyze nahi).
  static const mutatingTools = {
    'write_file',
    'edit_file',
    'run_command',
    'create_agent',
    'add_mcp',
    'mark_tools',
    'task',
  };

  AgentLoop({
    required this.provider,
    required this.model,
    this.fallbackModels = const [],
    required this.tools,
    required this.toolContext,
    this.providerFactory,
    PhaseController? phases,
    this.maxSteps = 25,
    this.contextBudgetTokens = 100000,
    this.toolTimeout = const Duration(seconds: 120),
    this.onCompact,
    this.isCancelled,
    this.maxOutputTokens,
    this.retryDelayFor,
    this.projectInstructions,
    this.verifyChecksProvider,
    this.maxVerifyAttempts = 3,
    this.hooks = ToolHooks.none,
    this.checkpoints = true,
  }) : phases = phases ?? PhaseController();

  bool get _hasInstructions =>
      projectInstructions != null && projectInstructions!.trim().isNotEmpty;

  /// System prompt me MD lazmi — pehle se ho (buildSystemPrompt se)
  /// to dobara nahi lagta.
  String _withInstructions(String systemPrompt) {
    if (!_hasInstructions || systemPrompt.contains(projectInstructions!)) {
      return systemPrompt;
    }
    return '$systemPrompt\n${Constitution.projectInstructionsBlock(projectInstructions!)}';
  }

  String _remind(String note) =>
      _hasInstructions ? '$note${Constitution.instructionsReminder}' : note;

  /// Default retry delay: exponential 2s, 4s, 8s, 16s, 30s cap.
  /// Rate-limit ka retry-after bhi 30s tak mana jata hai.
  static Duration defaultRetryDelay(int attempt, Duration? wait) {
    if (wait != null) {
      return wait > const Duration(seconds: 30)
          ? const Duration(seconds: 30)
          : wait;
    }
    final d = Duration(seconds: 2 << attempt.clamp(0, 4));
    return d > const Duration(seconds: 30) ? const Duration(seconds: 30) : d;
  }

  /// Ek subagent chalao — apni provider instance, apna chhota loop
  /// (15 steps). TaskTool is ko ToolContext.subagentRunner se bulata
  /// hai. Nested loop ko providerFactory nahi milta — depth 1 se
  /// zyada nahi.
  Future<String> _runSubagent({
    required String description,
    required String prompt,
  }) async {
    final factory = providerFactory;
    if (factory == null) {
      throw StateError('Subagents is run me available nahi hain.');
    }
    final sub = AgentLoop(
      provider: factory(),
      model: model,
      fallbackModels: fallbackModels,
      tools: subagentTools(),
      toolContext: toolContext.copyWith(subagentRunner: null),
      maxSteps: 15,
      contextBudgetTokens: contextBudgetTokens,
      toolTimeout: toolTimeout,
      isCancelled: isCancelled,
      maxOutputTokens: maxOutputTokens,
      // MD hidayat subagent par bhi laagu — pehle subagent khaali
      // prompt par chalta tha, AGENTS.md wahan gir jati thi.
      projectInstructions: projectInstructions,
      hooks: hooks,
      checkpoints: checkpoints,
    );
    final result = await sub.run(
      systemPrompt:
          'You are a subagent of Mark, an AI coding agent. Complete '
          'the task below and return a concise result — the main agent '
          'will use it, the user never sees you directly. Work in the '
          'same workspace. Do not ask the user anything (you cannot '
          'reach them); if something is unclear, state your assumption '
          'and continue. Keep the final answer focused: what you found '
          'or did, with file paths and key facts.\n\n'
          '${Constitution.constitutionBlock}',
      history: [ChatMessage(role: 'user', content: prompt)],
    );
    final text = result.text.trim();
    return text.isEmpty
        ? '(subagent "$description" ne koi jawab nahi diya)'
        : text;
  }

  Future<AgentResult> run({
    required String systemPrompt,
    required List<ChatMessage> history,
    void Function(AgentEvent event)? onEvent,
    int chunkIndex = 0,
  }) async {
    // MD hidayat engine khud lazmi lagata hai — caller ke system
    // prompt me ho ya na ho, har request par yehi effective prompt
    // jata hai (compaction/chunk ke baad bhi).
    final effectiveSystemPrompt = _withInstructions(systemPrompt);
    if (chunkIndex == 0) {
      _mutatedWorkspace = false;
      _verifyAttempts = 0;
    }
    final toolDefs = {for (final t in tools) t.name: t.definition};
    final toolByName = {for (final t in tools) t.name: t};
    final messages = <ChatMessage>[
      ChatMessage.system(effectiveSystemPrompt),
      ...history,
    ];
    var steps = 0;
    var callsMade = 0;
    var inTokens = 0;
    var outTokens = 0;
    var lastText = '';
    var stallRecoveries = 0;
    var lengthContinuations = 0;
    var overflowCompactions = 0;
    var emptyResponses = 0;
    var stepChunks = chunkIndex;
    final callSignatures = <String, int>{};
    final failedSignatures = <String>{};
    var currentModel = model;
    final triedModels = <String>{model};

    /// Agla fallback model (jo abhi try nahi hua), warna null.
    String? nextFallback() {
      for (final m in fallbackModels) {
        if (triedModels.add(m)) return m;
      }
      return null;
    }

    void emit(AgentEvent e) => onEvent?.call(e);

    // Stream stall ya transient API error ke baad run dobara shuru karo:
    // aadha text UI se rollback karo + "dobara shuru se likho" kaho,
    // agla step dobara request karega. Max 5 baar — us ke baad error.
    // Backoff exponential hai (2s, 4s, 8s, 16s, 30s cap) — OpenCode
    // jaisa; rate-limit ka retry-after bhi 30s tak mana jata hai.
    // Aadha text history me NAHI jata — wo UI se hata diya gaya hai,
    // history me hota to model usi se aage likhta aur user ko aadha
    // jawab nazar aata.
    Future<bool> recoverFromStall(
      String partialText,
      String partialReasoning,
      Duration? wait, {
      String reason = 'provider se jawab ruk gaya',
    }) async {
      if (stallRecoveries >= maxStallRecoveries) return false;
      final attempt = stallRecoveries;
      stallRecoveries++;
      // Khamosh retry nahi — user ko wajah + koshish number dikhe.
      emit(
        AgentReasoningEvent(
          '\n[Retry ${attempt + 1}/$maxStallRecoveries: $reason — '
          'dobara koshish kar raha hun.]\n',
        ),
      );
      emit(AgentTextRollbackEvent(partialText.length, partialReasoning.length));
      final delay = retryDelayFor != null
          ? retryDelayFor!(attempt, wait)
          : defaultRetryDelay(attempt, wait);
      if (delay > Duration.zero) await Future.delayed(delay);
      // Kaam pehle ho chuka ho (tool calls / files) to reset NAHI —
      // wahin se aage barho. Pehle har stall par "jawab shuru se
      // likho" jata tha, agent wohi kaam dobara shuru kar deta tha.
      final note = callsMade > 0
          ? '[System: pichla jawab beech me ruk gaya tha (provider '
                'stall / API error / model badla gaya). Jo kaam ho chuka '
                'hai (tool calls, files) wo ho chuka hai — use dobara '
                'mat karo, reset mat ho. Pehle list_files se workspace '
                'dekho ke asal files kahan hain, phir wahin se aage '
                'barho jahan ruke thay.]'
          : continueNote;
      messages.add(ChatMessage(role: 'user', content: _remind(note)));
      return true;
    }

    // Context bhar gaya ya provider ne overflow kaha — history ka
    // summary banao + aakhri hissa verbatim rakho (user-message boundary
    // par kaato taake tool call/result jode na tootein). Summary ko
    // USER message ke tor par rakhte hain — system message hota to
    // request builder use nikaal deta (wo hamesha poora systemPrompt
    // dobara lagata hai).
    Future<void> compactNow() async {
      final nonSystem = messages.where((m) => m.role != 'system').toList();
      final summary = onCompact != null
          ? await onCompact!(messages)
          : 'Pichli baat ka nichor maujood nahi (compaction handler nahi laga).';
      final tailBudget = (contextBudgetTokens * 0.4).toInt();
      var tailTokens = 0;
      var start = nonSystem.length;
      while (start > 0) {
        final t = estimateTokens(nonSystem[start - 1].content ?? '');
        if (tailTokens + t > tailBudget) break;
        tailTokens += t;
        start--;
      }
      while (start < nonSystem.length && nonSystem[start].role != 'user') {
        start++;
      }
      final tail = nonSystem.sublist(start);
      messages
        ..clear()
        ..add(
          ChatMessage(
            role: 'user',
            content: Constitution.compactedPrompt(summary: summary),
          ),
        )
        ..addAll(tail);
    }

    // Output limit: model ke catalog limit ko bachi hui window me fit
    // karo (15% margin, kam se kam 1024 tokens).
    int? fitMaxTokens(int used) {
      final limit = maxOutputTokens;
      if (limit == null || limit <= 0) return null;
      final room = contextBudgetTokens - used;
      final fitted = (room * 0.85).toInt();
      if (fitted >= limit) return limit;
      if (fitted < 1024) return limit < 1024 ? limit : 1024;
      return fitted;
    }

    // Bara tool output kaat kar phenko mat — poora output file me save
    // karo aur model ko path de do (OpenCode jaisa). File ka naam call
    // id se banta hai taake parallel calls takraayein nahi.
    Future<String> truncateWithFile(
      String text,
      String toolName,
      String callId,
    ) async {
      if (text.length <= 8000) return text;
      try {
        final dir = Directory('${toolContext.workspaceDir}/.mark/tool-output');
        await dir.create(recursive: true);
        final safe = callId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final file = File('${dir.path}/$toolName-$safe.txt');
        await file.writeAsString(text);
        final rel = file.path.replaceFirst('${toolContext.workspaceDir}/', '');
        return '${text.substring(0, 8000)}\n… [output cut, ${text.length - 8000} '
            'chars baaqi — poora output $rel me hai, read_file se parh sakte ho]';
      } catch (_) {
        return truncateOutput(text);
      }
    }

    // Tool chalte hue bhi cancel ho sakna chahiye — warna stop dabane
    // ke baad bhi 120s ka command chalta rehta hai aur UI "ruk gaya"
    // dikhata hai jab ke engine abhi bhi kaam kar raha hota hai.
    // (Tool ka background process apni marzi se khatam hota hai — us ka
    // result yahan ignore ho jata hai.)
    Future<T> runCancellable<T>(Future<T> fut) {
      final cancelled = isCancelled;
      if (cancelled == null) return fut;
      final completer = Completer<T>();
      fut.then(
        (v) {
          if (!completer.isCompleted) completer.complete(v);
        },
        onError: (Object e, StackTrace s) {
          if (!completer.isCompleted) completer.completeError(e, s);
        },
      );
      Timer.periodic(const Duration(milliseconds: 500), (timer) {
        if (completer.isCompleted) {
          timer.cancel();
          return;
        }
        if (cancelled()) {
          timer.cancel();
          completer.completeError(const _ToolCancelled());
        }
      });
      return completer.future;
    }

    try {
      if (phases.phase == EnginePhase.idle) {
        phases.transitionTo(EnginePhase.plan);
      }
      if (phases.phase == EnginePhase.plan) {
        phases.transitionTo(EnginePhase.execute);
      }
      emit(AgentPhaseEvent(phases.phase));
    } catch (_) {
      // Pehle se execute/verify me hon to theek hai.
    }

    while (steps < maxSteps * (stepChunks + 1)) {
      if (isCancelled?.call() ?? false) {
        return AgentResult(
          text: lastText,
          stepsUsed: steps,
          toolCallsMade: callsMade,
          finishReason: 'cancelled',
          estimatedInputTokens: inTokens,
          estimatedOutputTokens: outTokens,
        );
      }
      steps++;

      // Context budget — bhar gaya to compact karo, chup-chaap kaato nahi.
      var used = messages.fold<int>(
        0,
        (sum, m) => sum + estimateTokens(m.content ?? ''),
      );
      if (used > contextBudgetTokens) {
        await compactNow();
        used = messages.fold<int>(
          0,
          (sum, m) => sum + estimateTokens(m.content ?? ''),
        );
      }

      // Har request par constitution dobara — model bhool nahi sakta.
      final requestMessages = <ChatMessage>[
        ChatMessage.system(effectiveSystemPrompt),
        ...messages.where((m) => m.role != 'system'),
      ];

      String text = '';
      var reasoningText = '';
      String? finishReason;
      final calls = <ToolCall>[];
      var recovered = false;
      try {
        await for (final d in provider.chatStream(
          model: currentModel,
          messages: requestMessages,
          tools: toolDefs.values.toList(),
          maxTokens: fitMaxTokens(used),
        )) {
          if (d.text != null) {
            text += d.text!;
            emit(AgentTextEvent(d.text!));
          }
          if (d.reasoning != null) {
            reasoningText += d.reasoning!;
            emit(AgentReasoningEvent(d.reasoning!));
          }
          if (d.toolCall != null) calls.add(d.toolCall!);
          if (d.finishReason != null) finishReason = d.finishReason;
        }
      } on ProviderRateLimitException catch (e) {
        // 429 — user se sawal nahi, paid model suggest nahi: khud
        // agle (free) model par jao. Fallback na ho to ruk kar retry.
        final next = nextFallback();
        if (next != null) {
          currentModel = next;
          recovered = await recoverFromStall(
            text,
            reasoningText,
            Duration.zero,
            reason: 'rate limit (${e.message})',
          );
        } else {
          recovered = await recoverFromStall(text, reasoningText, e.retryAfter, reason: 'rate limit (${e.message})');
        }
        if (!recovered) {
          emit(AgentErrorEvent('Rate limit: ${e.message}'));
          return AgentResult(
            text: lastText.isEmpty ? 'Rate limit: ${e.message}' : lastText,
            stepsUsed: steps,
            toolCallsMade: callsMade,
            finishReason: 'error',
            estimatedInputTokens: inTokens,
            estimatedOutputTokens: outTokens,
          );
        }
      } on TimeoutException {
        if (calls.isNotEmpty) {
          // Complete tool calls aa chuki hain — unhe execute karo,
          // stall nazar-andaaz.
        } else {
          recovered = await recoverFromStall(text, reasoningText, null, reason: 'model se waqt par jawab nahi aaya (timeout/stall)');
          if (!recovered) {
            emit(
              AgentErrorEvent(
                'Model se jawab nahi aaya — $maxStallRecoveries dobara koshish ke baad bhi stream stall raha. Doosra model chuno ya thodi dair baad phir bhejo.',
              ),
            );
            return AgentResult(
              text: lastText.isEmpty
                  ? 'Stream stall — jawab nahi aaya.'
                  : lastText,
              stepsUsed: steps,
              toolCallsMade: callsMade,
              finishReason: 'error',
              estimatedInputTokens: inTokens,
              estimatedOutputTokens: outTokens,
            );
          }
        }
      } on ProviderException catch (e) {
        if (isContextOverflowError(e) &&
            overflowCompactions < maxOverflowCompactions) {
          // Provider ne prompt too long kaha — compact karke dobara bhejo.
          overflowCompactions++;
          await compactNow();
          recovered = true;
        } else if (isModelUnavailableError(e) || e.statusCode == 429) {
          // Model khatam (404) / rate limit — khud agle free model
          // par jao, user ko raw error na dikhe.
          final next = nextFallback();
          if (next != null) {
            currentModel = next;
            recovered = await recoverFromStall(
              text,
              reasoningText,
              Duration.zero,
            );
          }
        } else if (isTransientProviderError(e)) {
          recovered = await recoverFromStall(text, reasoningText, null, reason: 'provider error: $e');
        }
        if (!recovered) {
          emit(AgentErrorEvent(e.toString()));
          return AgentResult(
            text: lastText.isEmpty ? e.toString() : lastText,
            stepsUsed: steps,
            toolCallsMade: callsMade,
            finishReason: 'error',
            estimatedInputTokens: inTokens,
            estimatedOutputTokens: outTokens,
          );
        }
      } catch (e) {
        // Unknown error — aksar transport hota hai (free tier flaky),
        // is liye foran haar mat mano, dobara koshish karo.
        recovered = await recoverFromStall(text, reasoningText, null, reason: 'error: $e');
        if (!recovered) {
          emit(AgentErrorEvent(e.toString()));
          return AgentResult(
            text: lastText.isEmpty ? e.toString() : lastText,
            stepsUsed: steps,
            toolCallsMade: callsMade,
            finishReason: 'error',
            estimatedInputTokens: inTokens,
            estimatedOutputTokens: outTokens,
          );
        }
      }
      // Stall se recover hue — agla step dobara request karega (watchdog
      // ka 150s intezar nahi).
      if (recovered) continue;

      inTokens += estimateTokens(
        requestMessages.map((m) => m.content ?? '').join(),
      );
      outTokens += estimateTokens(text);
      lastText = text;

      // Output limit par kati hui reply 'done' NAHI hai — model ko
      // continue karwao (dohrae baghair, baaqi kaam chhote tukron me).
      if (calls.isEmpty && finishReason == 'length') {
        if (lengthContinuations < maxLengthContinuations) {
          lengthContinuations++;
          messages.add(ChatMessage.assistant(text));
          messages.add(
            ChatMessage(role: 'user', content: _remind(lengthContinueNote)),
          );
          continue;
        }
        const hint =
            '\n\n(Jawab output limit par kat gaya — "continue" likh kar baaqi hissa mangwa sakte hain.)';
        emit(AgentTextEvent(hint));
        text += hint;
        lastText = text;
      }

      // Khaali jawab (na text, na tools) — turn chup-chaap khatam mat
      // karo, ek dafa dobara jawab mangwao (warna run beech me ruk
      // jata hai aur user ko khaali reply nazar aata hai).
      if (calls.isEmpty &&
          text.trim().isEmpty &&
          finishReason != 'length' &&
          emptyResponses < 1) {
        emptyResponses++;
        messages.add(
          ChatMessage(
            role: 'user',
            content: _remind(
              '[System: Tumhara jawab khaali aaya — dobara jawab do. '
              'Agar kaam baaqi hai to use jaari rakho, agar khatam hai '
              'to mukammal summary do.]',
            ),
          ),
        );
        continue;
      }

      // Koi tool call nahi — model "ho gaya" keh raha hai. Lekin
      // is run me file badli ho to done engine ke verify se guzrega,
      // model ke kehne par nahi: checks engine khud chalata hai,
      // fail ho to failure report ke saath fix round, attempts
      // khatam hon to saaf verify_failed (jhoota done nahi).
      if (calls.isEmpty) {
        final gate = verifyChecksProvider;
        if (gate != null &&
            _mutatedWorkspace &&
            !(isCancelled?.call() ?? false)) {
          final checks = await gate();
          if (checks.isEmpty) {
            // Toolchain nahi mila — verify ka jhoot nahi, saaf note.
            const note =
                '\n\n[Engine verify: is project ke liye koi check '
                '(analyze/test) nahi chal saka — toolchain nahi mila. '
                'Kaam verify ke baghair khatam ho raha hai.]';
            emit(const AgentTextEvent(note));
            text += note;
          } else {
            _verifyAttempts++;
            try {
              phases.transitionTo(EnginePhase.verify);
              emit(AgentPhaseEvent(phases.phase));
            } catch (_) {}
            final verifyCall = ToolCall(
              id: 'engine-verify-$_verifyAttempts',
              name: 'verify',
              argumentsJson:
                  '{"checks": [${checks.map((c) => '"${c.name}"').join(', ')}]}',
            );
            emit(AgentToolCallEvent(verifyCall));
            final report = await VerifyLoop(
              checks: checks,
              maxAttempts: maxVerifyAttempts,
            ).runOnce(toolContext, attempt: _verifyAttempts);
            emit(
              AgentToolResultEvent(
                'verify',
                report.passed,
                report.passed
                    ? report.lastOutcomes.map((o) => o.summary).join('\n')
                    : report.failureReport,
                callId: verifyCall.id,
              ),
            );
            if (report.passed) {
              try {
                phases.transitionTo(EnginePhase.done);
                emit(AgentPhaseEvent(phases.phase));
              } catch (_) {}
              final note =
                  '\n\n[Engine verify pass: '
                  '${report.lastOutcomes.map((o) => o.summary).join(', ')}]';
              emit(AgentTextEvent(note));
              text += note;
            } else if (_verifyAttempts < maxVerifyAttempts) {
              try {
                phases.transitionTo(EnginePhase.execute);
                emit(AgentPhaseEvent(phases.phase));
              } catch (_) {}
              messages.add(ChatMessage.assistant(text));
              messages.add(
                ChatMessage(
                  role: 'user',
                  content: _remind(
                    '[System: Engine verify fail hui — kaam abhi '
                    'khatam nahi. In ghaltiyon ko theek karo, kuch '
                    'aur mat badlo, phir summary do.]\n'
                    '${report.failureReport}',
                  ),
                ),
              );
              continue;
            } else {
              final note =
                  '\n\n[Engine verify FAIL — $maxVerifyAttempts '
                  'attempts ke baad bhi checks pass nahi hue. '
                  'Kaam adhoora hai.]\n${report.failureReport}';
              emit(AgentTextEvent(note));
              emit(
                AgentErrorEvent(
                  'Verify fail — $maxVerifyAttempts attempts ke baad '
                  'bhi checks pass nahi hue.',
                ),
              );
              return AgentResult(
                text: text + note,
                stepsUsed: steps,
                toolCallsMade: callsMade,
                finishReason: 'verify_failed',
                estimatedInputTokens: inTokens,
                estimatedOutputTokens: outTokens,
              );
            }
          }
        }
        emit(AgentDoneEvent(text, steps));
        return AgentResult(
          text: text,
          stepsUsed: steps,
          toolCallsMade: callsMade,
          finishReason: 'done',
          estimatedInputTokens: inTokens,
          estimatedOutputTokens: outTokens,
        );
      }

      messages.add(ChatMessage.assistant(text, calls));

      // Tools chalane ka context — subagent runner sirf top-level loop
      // me hota hai (nested loop me providerFactory null hai).
      final execCtx = toolContext.copyWith(
        subagentRunner: providerFactory == null ? null : _runSubagent,
      );

      // Ek call chalao: validate → permission → execute → truncate.
      // Message append caller karta hai (order barkarar rakhne ke liye).
      Future<({ChatMessage? message, bool askedUserOk, bool cancelled})>
      executeOne(ToolCall call) async {
        callsMade++;
        emit(AgentToolCallEvent(call));
        final validation = ToolCallValidator.validate(call, toolDefs);
        if (!validation.valid) {
          // Ghalat call — execute nahi, repair hint wapas.
          emit(
            AgentToolResultEvent(
              call.name,
              false,
              'Invalid call.',
              callId: call.id,
            ),
          );
          return (
            message: ChatMessage(
              role: 'tool',
              content: validation.repairHint,
              toolCallId: call.id,
            ),
            askedUserOk: false,
            cancelled: false,
          );
        }
        // Doom loop: wahi call baar baar — 3 par warning result,
        // 5 par rok do taake model tareeqa badle.
        final sig = '${call.name}:${call.argumentsJson}';
        // Jo call ek dafa fail ho chuki hai wohi dobara nahi chalegi —
        // pehle agent wohi ghalat path baar baar try karta rehta tha.
        if (failedSignatures.contains(sig)) {
          emit(AgentToolResultEvent(call.name, false,
              'DOOM LOOP: yehi call pehle fail ho chuki hai.',
              callId: call.id));
          return (
            message: ChatMessage(
              role: 'tool',
              content:
                  'DOOM LOOP: yehi call pehle fail ho chuki hai, dobara '
                  'nahi chalegi. Path ka masla hai to pehle list_files '
                  '(path ".") ya glob se asal files dekho, phir sahi '
                  'workspace-relative path use karo. Farzi absolute path '
                  'mat banao.',
              toolCallId: call.id,
            ),
            askedUserOk: false,
            cancelled: false,
          );
        }
        final seen = (callSignatures[sig] ?? 0) + 1;
        callSignatures[sig] = seen;
        if (seen >= 5) {
          emit(AgentToolResultEvent(call.name, false,
              'DOOM LOOP: yehi call $seen baar ho chuki hai.',
              callId: call.id));
          return (
            message: ChatMessage(
              role: 'tool',
              content:
                  'DOOM LOOP: yehi call $seen baar ho chuki hai. Ye call '
                  'ab band hai. Tareeqa badlo, doosra tool ya doosra '
                  'approach use karo, ya user ko batao kahan atke ho.',
              toolCallId: call.id,
            ),
            askedUserOk: false,
            cancelled: false,
          );
        }
        final tool = toolByName[call.name]!;
        final perm = execCtx.permissionFor(call.name);
        if (perm == ToolPermission.denied) {
          return (
            message: ChatMessage(
              role: 'tool',
              content: 'Tool "${call.name}" denied hai (policy).',
              toolCallId: call.id,
            ),
            askedUserOk: false,
            cancelled: false,
          );
        }
        if (perm == ToolPermission.ask) {
          final ask = execCtx.onAskPermission;
          final allowed = ask != null
              ? await ask(tool, validation.args!)
              : false;
          if (!allowed) {
            emit(
              AgentToolResultEvent(
                call.name,
                false,
                'Denied by user.',
                callId: call.id,
              ),
            );
            return (
              message: ChatMessage(
                role: 'tool',
                content: 'User ne "${call.name}" allow nahi kiya.',
                toolCallId: call.id,
              ),
              askedUserOk: false,
              cancelled: false,
            );
          }
        }
        var args = validation.args!;

        // Bash policy: khatarnak command approval ke baghair nahi,
        // tabah-kun command approval se bhi nahi.
        Future<String?> bashGate(Map<String, Object?> a) async {
          if (call.name != 'run_command') return null;
          final verdict = classifyCommand(a['command']?.toString() ?? '');
          if (verdict.isDenied) {
            return 'Ye command blocked hai (${verdict.reason}). '
                'Mehfooz tareeqa use karo.';
          }
          if (verdict.needsApproval) {
            final ask = execCtx.onAskPermission;
            final allowed = ask != null ? await ask(tool, a) : false;
            if (!allowed) {
              return 'Khatarnak command (${verdict.reason}) user ne '
                  'approve nahi ki. Mehfooz tareeqa use karo ya '
                  'ask_user se poochho.';
            }
          }
          return null;
        }

        var gateError = await bashGate(args);
        if (gateError != null) {
          emit(
            AgentToolResultEvent(call.name, false, gateError, callId: call.id),
          );
          return (
            message: ChatMessage(
              role: 'tool',
              content: 'ERROR: $gateError',
              toolCallId: call.id,
            ),
            askedUserOk: false,
            cancelled: false,
          );
        }

        // Pre-hooks: rok sakte hain, args badal sakte hain. Args
        // badle hon to bash policy dobara — hook rewrite se
        // khatarnak command approval bypass nahi kar sakti.
        if (!hooks.isEmpty) {
          final decision = await hooks.runPre(call.name, args);
          if (!decision.allowed) {
            final why = 'Hook ne roka: ${decision.reason ?? 'wajah nahi di'}';
            emit(AgentToolResultEvent(call.name, false, why, callId: call.id));
            return (
              message: ChatMessage(
                role: 'tool',
                content: 'ERROR: $why',
                toolCallId: call.id,
              ),
              askedUserOk: false,
              cancelled: false,
            );
          }
          if (decision.args != null) {
            args = decision.args!;
            gateError = await bashGate(args);
            if (gateError != null) {
              emit(
                AgentToolResultEvent(
                  call.name,
                  false,
                  gateError,
                  callId: call.id,
                ),
              );
              return (
                message: ChatMessage(
                  role: 'tool',
                  content: 'ERROR: $gateError',
                  toolCallId: call.id,
                ),
                askedUserOk: false,
                cancelled: false,
              );
            }
          }
        }

        // Checkpoint: file badalne se pehle snapshot (undo).
        if (checkpoints) {
          final targets = _checkpointTargets(call.name, args);
          if (targets.isNotEmpty) {
            try {
              await CheckpointStore(
                execCtx.workspaceDir,
              ).create(call.name, targets);
            } catch (_) {
              // Snapshot fail ho to kaam nahi rukta — undo bas
              // is tabdeeli ka nahi milega.
            }
          }
        }

        ToolResult result;
        final timeout = tool.timeoutOverride ?? toolTimeout;
        try {
          result = await runCancellable(
            tool.execute(args, execCtx),
          ).timeout(timeout);
        } on _ToolCancelled {
          return (message: null, askedUserOk: false, cancelled: true);
        } on TimeoutException {
          result = ToolResult.fail('Tool timeout (${timeout.inSeconds}s).');
        } catch (e) {
          result = ToolResult.fail(e.toString());
        }
        if (!result.ok) failedSignatures.add(sig);
        // Workspace badla — done se pehle engine verify gate lagega.
        if (result.ok &&
            (tool.mutatesWorkspace || mutatingTools.contains(call.name))) {
          _mutatedWorkspace = true;
        }
        var output = result.asMessage;
        if (!hooks.isEmpty) {
          output = await hooks.runPost(
            call.name,
            args,
            ok: result.ok,
            output: output,
          );
        }
        final shown = await truncateWithFile(output, call.name, call.id);
        emit(
          AgentToolResultEvent(call.name, result.ok, shown, callId: call.id),
        );
        return (
          message: ChatMessage(
            role: 'tool',
            content: shown,
            toolCallId: call.id,
          ),
          askedUserOk: call.name == 'ask_user' && result.ok,
          cancelled: false,
        );
      }

      var askedUser = false;
      // Parallel scheduler (tool metadata se): lagataar
      // concurrency-safe calls ek batch me parallel, baaqi har ek
      // apni barrier — pehle ya to sab parallel ya sab sequential
      // hota tha, mixed batch (read+read+write) slow tha. Results
      // hamesha asal tartib me messages me jate hain.
      bool isSafe(ToolCall c) => toolByName[c.name]?.isConcurrencySafe ?? false;
      var i = 0;
      while (i < calls.length) {
        final batch = <ToolCall>[];
        if (isSafe(calls[i])) {
          while (i < calls.length && isSafe(calls[i])) {
            batch.add(calls[i++]);
          }
        } else {
          batch.add(calls[i++]);
        }
        final results = batch.length == 1
            ? [await executeOne(batch.single)]
            : await Future.wait(batch.map(executeOne));
        var cancelled = false;
        for (final r in results) {
          if (r.cancelled) cancelled = true;
          if (r.message != null) messages.add(r.message!);
          if (r.askedUserOk) askedUser = true;
        }
        if (cancelled) break;
      }

      // ask_user kamyab — sawal user ke saamne hai, turn yahin khatam.
      // User ka jawab agle turn me aayega; model ko apne sawal ka
      // jawab khud dene ya kaam jaari rakhne ka mauqa nahi diya jata.
      if (askedUser) {
        emit(AgentDoneEvent(text, steps));
        return AgentResult(
          text: text,
          stepsUsed: steps,
          toolCallsMade: callsMade,
          finishReason: 'waiting_user',
          estimatedInputTokens: inTokens,
          estimatedOutputTokens: outTokens,
        );
      }
    }

    // Auto-continue: maxSteps khatam hon lekin kaam jaari tha to
    // ek aur chunk do (kul 4 chunk), taake agent beech me na ruke.
    // Har chunk par model ko progress note milta hai.
    if (stepChunks < 3 && !(isCancelled?.call() ?? false)) {
      stepChunks++;
      messages.add(
        ChatMessage(
          role: 'user',
          content: _remind(
            '[System: Step limit aa gaya tha lekin kaam jaari hai — '
            'tumhe aur steps mil gaye hain. Ruko mat, jahan thay '
            'wahin se jaari rakho. Agar kaam khatam hai to summary do.]',
          ),
        ),
      );
      // Loop dobara chalao naye chunk ke saath.
      return run(
        systemPrompt: effectiveSystemPrompt,
        history: messages.where((m) => m.role != 'system').toList(),
        onEvent: onEvent,
        chunkIndex: stepChunks,
      );
    }

    // Max steps khatam — hard error ki bajaye model ko aakhri no-tools
    // turn do taake wo summary de sake (OpenCode ka MAX_STEPS_PROMPT).
    var summaryText = lastText;
    try {
      final summary = await provider.chat(
        model: model,
        messages: [
          ChatMessage.system(effectiveSystemPrompt),
          ...messages.where((m) => m.role != 'system'),
          const ChatMessage(
            role: 'user',
            content:
                'Tools are now disabled. You MUST provide a text '
                'response summarizing the work done so far, what is still '
                'left, and what the user should do next. Do not call any tools.',
          ),
        ],
        temperature: 0.2,
      );
      if (summary.text.isNotEmpty) {
        summaryText = summary.text;
        emit(AgentTextEvent(summary.text));
      }
    } catch (_) {
      // Summary na mila to lastText hi hai.
    }
    emit(AgentErrorEvent('Max steps ($maxSteps) khatam — kaam adhoora hai.'));
    return AgentResult(
      text: summaryText,
      stepsUsed: steps,
      toolCallsMade: callsMade,
      finishReason: 'max_steps',
      estimatedInputTokens: inTokens,
      estimatedOutputTokens: outTokens,
    );
  }
}

/// Kis tool ke kaun se files snapshot hon — sirf file tools ke
/// maloom target. run_command ka asar pehle se maloom nahi hota.
List<String> _checkpointTargets(String toolName, Map<String, Object?> args) {
  switch (toolName) {
    case 'write_file':
    case 'edit_file':
      final path = args['path']?.toString() ?? '';
      return path.isEmpty ? const [] : [path];
    case 'apply_patch':
      final patch = args['patch']?.toString() ?? '';
      final paths = <String>{};
      for (final line in patch.split('\n')) {
        if (line.startsWith('+++ ') || line.startsWith('--- ')) {
          var p = line.substring(4).trim();
          if (p == '/dev/null') continue;
          if (p.startsWith('a/') || p.startsWith('b/')) p = p.substring(2);
          if (p.isNotEmpty) paths.add(p);
        }
      }
      return paths.toList();
    default:
      return const [];
  }
}
