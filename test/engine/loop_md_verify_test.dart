import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/loop/agent_loop.dart';
import 'package:termoox/engine/providers/provider.dart';
import 'package:termoox/engine/tools/builtin_tools.dart';
import 'package:termoox/engine/tools/command_runner.dart';
import 'package:termoox/engine/tools/tool.dart';
import 'package:termoox/engine/verify/verify_loop.dart';

/// Loop / AGENTS.md / VerifyLoop tehqeeq (2026-12-24) ke regression
/// tests: MD hidayat engine lazmi lagata hai (har request, chunk,
/// subagent), aur done se pehle verify engine khud chalata hai.
void main() {
  ToolContext ctx() =>
      ToolContext(workspaceDir: '/tmp', runner: NativeCommandRunner());

  group('AGENTS.md hidayat engine lagata hai', () {
    test(
      'caller system prompt me na de tab bhi har request par jati hai',
      () async {
        final seen = <int, List<ChatMessage>>{};
        final provider = _Scripted((call) async* {
          if (call == 1) {
            yield const ChatDelta(
              toolCall: ToolCall(
                id: 'c1',
                name: 'echo_tool',
                argumentsJson: '{}',
              ),
            );
          } else {
            yield const ChatDelta(text: 'done');
          }
        }, onCall: (call, messages) => seen[call] = List.of(messages));
        final loop = AgentLoop(
          provider: provider,
          model: 'm',
          tools: [_FakeTool('echo_tool')],
          toolContext: ctx(),
          projectInstructions: 'CODEWORD-MD-42: hamesha Roman Urdu.',
        );
        final result = await loop.run(systemPrompt: 'sys', history: const []);
        expect(result.finishReason, 'done');
        for (final call in [1, 2]) {
          final system = seen[call]!.first.content!;
          expect(system, contains('[PROJECT INSTRUCTIONS'));
          expect(system, contains('CODEWORD-MD-42'));
        }
      },
    );

    test(
      'chunk auto-continue par reminder aata hai, MD dobara nahi bharta',
      () async {
        final seen = <int, List<ChatMessage>>{};
        final provider = _Scripted((call) async* {
          if (call == 1) {
            yield const ChatDelta(
              toolCall: ToolCall(
                id: 'c1',
                name: 'echo_tool',
                argumentsJson: '{}',
              ),
            );
          } else {
            yield const ChatDelta(text: 'SUMMARY');
          }
        }, onCall: (call, messages) => seen[call] = List.of(messages));
        final loop = AgentLoop(
          provider: provider,
          model: 'm',
          tools: [_FakeTool('echo_tool')],
          toolContext: ctx(),
          maxSteps: 1,
          projectInstructions: 'CODEWORD-MD-42',
        );
        final result = await loop.run(systemPrompt: 'sys', history: const []);
        expect(result.finishReason, 'done');
        final chunkMessages = seen[2]!;
        expect(
          chunkMessages.where(
            (m) => (m.content ?? '').contains('AGENTS.md) ab bhi laagu'),
          ),
          hasLength(1),
        );
        // System prompt me MD ek hi dafa — chunk par duplicate nahi.
        expect(
          'CODEWORD-MD-42'.allMatches(chunkMessages.first.content!).length,
          1,
        );
      },
    );

    test('subagent ko constitution + AGENTS.md dono milte hain', () async {
      final seen = <int, List<ChatMessage>>{};
      // Ek hi scripted provider main + subagent dono ke liye:
      // call 1 main task tool, call 2 subagent jawab, call 3 main done.
      final provider = _Scripted((call) async* {
        if (call == 1) {
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 't1',
              name: 'task',
              argumentsJson: '{"description":"d","prompt":"p"}',
            ),
          );
        } else {
          yield ChatDelta(text: call == 2 ? 'sub jawab' : 'done');
        }
      }, onCall: (call, messages) => seen[call] = List.of(messages));
      final loop = AgentLoop(
        provider: provider,
        model: 'm',
        tools: [TaskTool()],
        toolContext: ctx(),
        providerFactory: () => provider,
        projectInstructions: 'CODEWORD-MD-42',
      );
      final result = await loop.run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'done');
      final subSystem = seen[2]!.first.content!;
      expect(subSystem, contains('[CONSTITUTION'));
      expect(subSystem, contains('CODEWORD-MD-42'));
    });
  });

  group('Engine verify gate (done se pehle)', () {
    AgentLoop loopWith(
      _Scripted provider,
      Future<List<VerifyCheck>> Function() checks, {
      int maxVerifyAttempts = 3,
    }) => AgentLoop(
      provider: provider,
      model: 'm',
      tools: [_FakeTool('write_file')],
      toolContext: ctx(),
      verifyChecksProvider: checks,
      maxVerifyAttempts: maxVerifyAttempts,
    );

    test('fail par fix round, pass par hi done', () async {
      final check = _ScriptedCheck([false, true]);
      final seen = <int, List<ChatMessage>>{};
      final provider = _Scripted((call) async* {
        if (call == 1 || call == 3) {
          yield ChatDelta(
            toolCall: ToolCall(
              id: 'c$call',
              name: 'write_file',
              argumentsJson: '{}',
            ),
          );
        } else {
          yield const ChatDelta(text: 'ho gaya');
        }
      }, onCall: (call, messages) => seen[call] = List.of(messages));
      final result = await loopWith(
        provider,
        () async => [check],
      ).run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'done');
      expect(check.runs, 2, reason: 'engine ne verify do dafa chalaya');
      // Fix round me failure report model ko mili.
      expect(
        seen[3]!.where(
          (m) => (m.content ?? '').contains('Engine verify fail hui'),
        ),
        hasLength(1),
      );
      expect(result.text, contains('[Engine verify pass:'));
    });

    test('attempts khatam hon to verify_failed, jhoota done nahi', () async {
      final check = _ScriptedCheck([false, false, false]);
      final provider = _Scripted((call) async* {
        if (call == 1) {
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 'c1',
              name: 'write_file',
              argumentsJson: '{}',
            ),
          );
        } else {
          yield const ChatDelta(text: 'ho gaya, yakeen karo');
        }
      });
      final result = await loopWith(
        provider,
        () async => [check],
        maxVerifyAttempts: 2,
      ).run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'verify_failed');
      expect(check.runs, 2);
      expect(result.text, contains('Engine verify FAIL'));
    });

    test('chat-only jawab par verify nahi chalta', () async {
      var providerCalled = false;
      final provider = _Scripted((call) async* {
        yield const ChatDelta(text: 'sirf jawab');
      });
      final result = await loopWith(provider, () async {
        providerCalled = true;
        return [
          _ScriptedCheck([true]),
        ];
      }).run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'done');
      expect(providerCalled, isFalse);
    });

    test('toolchain na mile to saaf note, pass ka jhoot nahi', () async {
      final provider = _Scripted((call) async* {
        if (call == 1) {
          yield const ChatDelta(
            toolCall: ToolCall(
              id: 'c1',
              name: 'write_file',
              argumentsJson: '{}',
            ),
          );
        } else {
          yield const ChatDelta(text: 'ho gaya');
        }
      });
      final result = await loopWith(
        provider,
        () async => const [],
      ).run(systemPrompt: 'sys', history: const []);
      expect(result.finishReason, 'done');
      expect(result.text, contains('verify ke baghair'));
      expect(result.text, isNot(contains('verify pass')));
    });
  });

  group('VerifyLoop', () {
    test('khaali checks pass nahi hote', () async {
      final report = await const VerifyLoop(checks: []).runOnce(ctx());
      expect(report.passed, isFalse);
    });

    test('check throw kare to fail outcome, crash nahi', () async {
      final report = await VerifyLoop(
        checks: [_ThrowingCheck()],
      ).runOnce(ctx());
      expect(report.passed, isFalse);
      expect(report.failureReport, contains('chal hi nahi saka'));
    });

    test(
      'detectVerifyChecks: khaali dir aur script-less package.json',
      () async {
        final dir = await Directory.systemTemp.createTemp('verify-detect-');
        try {
          final c = ToolContext(
            workspaceDir: dir.path,
            runner: NativeCommandRunner(),
          );
          expect(await detectVerifyChecks(c), isEmpty);
          await File(
            '${dir.path}/package.json',
          ).writeAsString('{"name":"x","scripts":{}}');
          expect(await detectVerifyChecks(c), isEmpty);
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  });
}

class _Scripted extends ChatProvider {
  final Stream<ChatDelta> Function(int call) _script;
  final void Function(int call, List<ChatMessage> messages)? onCall;
  var _calls = 0;
  _Scripted(this._script, {this.onCall});

  @override
  String get id => 'scripted';
  @override
  String get label => 'Scripted';

  @override
  Stream<ChatDelta> chatStream({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  }) {
    _calls++;
    onCall?.call(_calls, messages);
    return _script(_calls);
  }
}

class _FakeTool extends Tool {
  final String toolName;
  _FakeTool(this.toolName);

  @override
  ToolDefinition get definition => ToolDefinition(
    name: toolName,
    description: 'fake',
    parameters: const {'type': 'object', 'properties': <String, Object?>{}},
  );

  @override
  Future<ToolResult> execute(
    Map<String, Object?> args,
    ToolContext ctx,
  ) async => const ToolResult.ok('ok');
}

class _ScriptedCheck implements VerifyCheck {
  final List<bool> results;
  var runs = 0;
  _ScriptedCheck(this.results);

  @override
  String get name => 'analyze';

  @override
  Future<VerifyOutcome> run(ToolContext ctx) async {
    final ok = results[runs.clamp(0, results.length - 1)];
    runs++;
    return VerifyOutcome(
      passed: ok,
      summary: ok ? 'analyze pass' : 'analyze FAIL (exit 1)',
      details: ok ? '' : 'error: kuch toota hai',
    );
  }
}

class _ThrowingCheck implements VerifyCheck {
  @override
  String get name => 'boom';

  @override
  Future<VerifyOutcome> run(ToolContext ctx) async =>
      throw StateError('runner mar gaya');
}
