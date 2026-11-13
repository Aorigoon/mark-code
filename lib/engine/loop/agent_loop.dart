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
  static const maxStallRecoveries = 3;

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
  }) : phases = phases ?? PhaseController();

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

    void emit(AgentEvent e) => onEvent?.call(e);

    // Stream stall ya transient API error ke baad run dobara shuru karo:
    // aadha text UI se rollback karo + "dobara shuru se likho" kaho,
    // agla step dobara request karega. Max 3 baar — us ke baad error.
    // Delay max 10s (user stop ka asar zyada der tak ruka nahi rehta).
    // Aadha text history me NAHI jata — wo UI se hata diya gaya hai,
    // history me hota to model usi se aage likhta aur user ko aadha
    // jawab nazar aata.
    Future<bool> recoverFromStall(
      String partialText,
      String partialReasoning,
      Duration? wait,
    ) async {
      if (stallRecoveries >= maxStallRecoveries) return false;
      stallRecoveries++;
      emit(AgentTextRollbackEvent(partialText.length, partialReasoning.length));
      var delay = wait ?? const Duration(seconds: 2);
      if (delay > const Duration(seconds: 10)) {
        delay = const Duration(seconds: 10);
      }
      if (delay > Duration.zero) await Future.delayed(delay);
      messages.add(const ChatMessage(role: 'user', content: continueNote));
      return true;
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
      final used = messages.fold<int>(
        0,
        (sum, m) => sum + estimateTokens(m.content ?? ''),
      );
      if (used > contextBudgetTokens) {
        final summary = onCompact != null
            ? await onCompact!(messages)
            : 'Pichli baat ka nichor maujood nahi (compaction handler nahi laga).';
        messages
          ..clear()
          ..add(
            ChatMessage.system(Constitution.compactedPrompt(summary: summary)),
          );
      }

      // Har request par constitution dobara — model bhool nahi sakta.
      final requestMessages = <ChatMessage>[
        ChatMessage.system(systemPrompt),
        ...messages.where((m) => m.role != 'system'),
      ];

      String text = '';
      var reasoningText = '';
      final calls = <ToolCall>[];
      var recovered = false;
      try {
        await for (final d in provider.chatStream(
          model: model,
          messages: requestMessages,
          tools: toolDefs.values.toList(),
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
        if (isTransientProviderError(e)) {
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
      // Stall se recover hue — agla step dobara request karega (watchdog
      // ka 150s intezar nahi).
      if (recovered) continue;

      inTokens += estimateTokens(
        requestMessages.map((m) => m.content ?? '').join(),
      );
      outTokens += estimateTokens(text);
      lastText = text;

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
        messages.add(
          ChatMessage(
            role: 'tool',
            content: truncateOutput(result.asMessage),
            toolCallId: call.id,
          ),
        );
        emit(AgentToolResultEvent(call.name, result.ok, result.asMessage));
      }
    }

    emit(AgentErrorEvent('Max steps ($maxSteps) khatam — kaam adhoora hai.'));
    return AgentResult(
      text: lastText,
      stepsUsed: steps,
      toolCallsMade: callsMade,
      finishReason: 'max_steps',
      estimatedInputTokens: inTokens,
      estimatedOutputTokens: outTokens,
    );
  }
}
