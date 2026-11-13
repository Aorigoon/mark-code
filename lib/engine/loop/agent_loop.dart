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
/// - Ghalat tool call execute nahi hoti — repair hint ke saath wapas.
/// - Context budget bharne par compaction hoti hai (summary + constitution),
///   history chup-chaap kaati nahi jati.
library;

import 'dart:async';
import 'dart:io';

import '../providers/provider.dart';
import '../tools/tool.dart';
import 'state_machine.dart';
import 'strict_rules.dart';
import 'tool_call_validator.dart';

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
  const AgentToolResultEvent(this.toolName, this.ok, this.output);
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
  static const maxLengthContinuations = 2;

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
  final List<Tool> tools;
  final ToolContext toolContext;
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

  AgentLoop({
    required this.provider,
    required this.model,
    required this.tools,
    required this.toolContext,
    PhaseController? phases,
    this.maxSteps = 25,
    this.contextBudgetTokens = 100000,
    this.toolTimeout = const Duration(seconds: 120),
    this.onCompact,
    this.isCancelled,
    this.maxOutputTokens,
    this.retryDelayFor,
  }) : phases = phases ?? PhaseController();

  /// Default retry delay: exponential 2s, 4s, 8s, 16s, 30s cap.
  /// Rate-limit ka retry-after bhi 30s tak mana jata hai.
  static Duration defaultRetryDelay(int attempt, Duration? wait) {
    if (wait != null) {
      return wait > const Duration(seconds: 30)
          ? const Duration(seconds: 30)
          : wait;
    }
    final d = Duration(seconds: 2 << attempt.clamp(0, 4));
    return d > const Duration(seconds: 30)
        ? const Duration(seconds: 30)
        : d;
  }

  Future<AgentResult> run({
    required String systemPrompt,
    required List<ChatMessage> history,
    void Function(AgentEvent event)? onEvent,
  }) async {
    final toolDefs = {for (final t in tools) t.name: t.definition};
    final toolByName = {for (final t in tools) t.name: t};
    final messages = <ChatMessage>[
      ChatMessage.system(systemPrompt),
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
      Duration? wait,
    ) async {
      if (stallRecoveries >= maxStallRecoveries) return false;
      final attempt = stallRecoveries;
      stallRecoveries++;
      emit(AgentTextRollbackEvent(partialText.length, partialReasoning.length));
      final delay = retryDelayFor != null
          ? retryDelayFor!(attempt, wait)
          : defaultRetryDelay(attempt, wait);
      if (delay > Duration.zero) await Future.delayed(delay);
      messages.add(const ChatMessage(role: 'user', content: continueNote));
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
    // karo aur model ko path de do (OpenCode jaisa).
    Future<String> truncateWithFile(String text, String toolName) async {
      if (text.length <= 8000) return text;
      try {
        final dir = Directory('${toolContext.workspaceDir}/.mark/tool-output');
        await dir.create(recursive: true);
        final file = File(
          '${dir.path}/$toolName-${DateTime.now().millisecondsSinceEpoch}.txt',
        );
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

    while (steps < maxSteps) {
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
        ChatMessage.system(systemPrompt),
        ...messages.where((m) => m.role != 'system'),
      ];

      String text = '';
      var reasoningText = '';
      String? finishReason;
      final calls = <ToolCall>[];
      var recovered = false;
      try {
        await for (final d in provider.chatStream(
          model: model,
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
        // 429 — thora ruk kar dobara koshish karo.
        recovered = await recoverFromStall(text, reasoningText, e.retryAfter);
        if (!recovered) {
          emit(AgentErrorEvent('Rate limit: ${e.message}'));
          return AgentResult(
            text: lastText,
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
          recovered = await recoverFromStall(text, reasoningText, null);
          if (!recovered) {
            emit(
              AgentErrorEvent(
                'Stream stall — $maxStallRecoveries dobara koshish ke baad bhi jawab nahi aaya.',
              ),
            );
            return AgentResult(
              text: lastText,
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
        } else if (isTransientProviderError(e)) {
          recovered = await recoverFromStall(text, reasoningText, null);
        }
        if (!recovered) {
          emit(AgentErrorEvent(e.toString()));
          return AgentResult(
            text: lastText,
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
        recovered = await recoverFromStall(text, reasoningText, null);
        if (!recovered) {
          emit(AgentErrorEvent(e.toString()));
          return AgentResult(
            text: lastText,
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
            const ChatMessage(role: 'user', content: lengthContinueNote),
          );
          continue;
        }
        const hint =
            '\n\n(Jawab output limit par kat gaya — "continue" likh kar baaqi hissa mangwa sakte hain.)';
        emit(AgentTextEvent(hint));
        text += hint;
        lastText = text;
      }

      // Koi tool call nahi — model ka jawab aa gaya, kaam khatam.
      if (calls.isEmpty) {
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

      for (final call in calls) {
        callsMade++;
        emit(AgentToolCallEvent(call));
        final validation = ToolCallValidator.validate(call, toolDefs);
        if (!validation.valid) {
          // Ghalat call — execute nahi, repair hint wapas.
          messages.add(
            ChatMessage(
              role: 'tool',
              content: validation.repairHint,
              toolCallId: call.id,
            ),
          );
          emit(AgentToolResultEvent(call.name, false, 'Invalid call.'));
          continue;
        }
        final tool = toolByName[call.name]!;
        final perm = toolContext.permissionFor(call.name);
        if (perm == ToolPermission.denied) {
          messages.add(
            ChatMessage(
              role: 'tool',
              content: 'Tool "${call.name}" denied hai (policy).',
              toolCallId: call.id,
            ),
          );
          continue;
        }
        if (perm == ToolPermission.ask) {
          final ask = toolContext.onAskPermission;
          final allowed = ask != null
              ? await ask(tool, validation.args!)
              : false;
          if (!allowed) {
            messages.add(
              ChatMessage(
                role: 'tool',
                content: 'User ne "${call.name}" allow nahi kiya.',
                toolCallId: call.id,
              ),
            );
            emit(AgentToolResultEvent(call.name, false, 'Denied by user.'));
            continue;
          }
        }
        ToolResult result;
        try {
          result = await runCancellable(
            tool.execute(validation.args!, toolContext),
          ).timeout(toolTimeout);
        } on _ToolCancelled {
          // User ne beech me roka — baaqi calls chhoro, loop agle step
          // par cancel check karke bahar nikal jayega.
          break;
        } on TimeoutException {
          result = const ToolResult.fail('Tool timeout (120s).');
        } catch (e) {
          result = ToolResult.fail(e.toString());
        }
        final shown = await truncateWithFile(result.asMessage, call.name);
        messages.add(
          ChatMessage(
            role: 'tool',
            content: shown,
            toolCallId: call.id,
          ),
        );
        emit(AgentToolResultEvent(call.name, result.ok, shown));
      }
    }

    // Max steps khatam — hard error ki bajaye model ko aakhri no-tools
    // turn do taake wo summary de sake (OpenCode ka MAX_STEPS_PROMPT).
    var summaryText = lastText;
    try {
      final summary = await provider.chat(
        model: model,
        messages: [
          ChatMessage.system(systemPrompt),
          ...messages.where((m) => m.role != 'system'),
          const ChatMessage(
            role: 'user',
            content: 'Tools are now disabled. You MUST provide a text '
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
