import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/loop/agent_loop.dart';
import 'package:termoox/engine/providers/model_listing.dart';
import 'package:termoox/engine/providers/provider.dart';
import 'package:termoox/engine/tools/builtin_tools.dart';
import 'package:termoox/engine/tools/command_runner.dart';
import 'package:termoox/engine/tools/tool.dart';

class _Provider extends ChatProvider {
  final Stream<ChatDelta> Function(int call, String model) script;
  final models = <String>[];
  var _calls = 0;
  _Provider(this.script);
  @override
  String get id => 'openrouter';
  @override
  String get label => 'OpenRouter';
  @override
  Stream<ChatDelta> chatStream({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  }) {
    models.add(model);
    return script(++_calls, model);
  }
}

void main() {
  ToolContext ctx(String dir) =>
      ToolContext(workspaceDir: dir, runner: NativeCommandRunner());

  group('free model fallback', () {
    test('404 par khud free router par jata hai, error nahi', () async {
      final p = _Provider((call, model) async* {
        if (call == 1) {
          throw const ProviderException('model not found', 404);
        }
        yield const ChatDelta(text: 'jawab aa gaya');
      });
      final loop = AgentLoop(
        provider: p,
        model: 'google/gemma-4-26b-a4b-it:free',
        fallbackModels: openRouterFreeFallbacks,
        tools: const [],
        toolContext: ctx('/tmp'),
        retryDelayFor: (_, _) => Duration.zero,
      );
      final r = await loop.run(systemPrompt: 'sys', history: const []);
      expect(r.finishReason, 'done');
      expect(r.text, contains('jawab aa gaya'));
      expect(p.models.last, 'openrouter/free');
    });

    test('rate limit par khud agla free model, sawal nahi', () async {
      final p = _Provider((call, model) async* {
        if (call == 1) throw const ProviderRateLimitException('429');
        yield const ChatDelta(text: 'theek hai');
      });
      final loop = AgentLoop(
        provider: p,
        model: 'openrouter/free',
        fallbackModels: openRouterFreeFallbacks,
        tools: const [],
        toolContext: ctx('/tmp'),
        retryDelayFor: (_, _) => Duration.zero,
      );
      final r = await loop.run(systemPrompt: 'sys', history: const []);
      expect(r.finishReason, 'done');
      expect(p.models.last, endsWith(':free'));
    });

    test('fallback chain me paid model nahi', () {
      for (final id in openRouterFreeFallbacks) {
        expect(isFreeOpenRouterModel(id), isTrue, reason: id);
      }
      expect(openRouterFreeFallbacks.first, 'openrouter/free');
    });
  });

  group('ask_user guard', () {
    test('paid model / rate limit sawal ruk jata hai', () async {
      final res = await AskUserTool().execute({
        'question': 'Rate limit aa gaya, konsa model choose karun?',
        'options': ['gpt-3.5-turbo', 'gpt-4', 'llama-3-8b'],
      }, ctx('/tmp'));
      expect(res.ok, isFalse);
      expect(res.asMessage, contains('paid model kabhi suggest mat karo'));
    });
    test('aam sawal chalta hai', () async {
      final res = await AskUserTool().execute({
        'question': 'Theme kaisa ho?',
        'options': ['dark', 'light'],
      }, ctx('/tmp'));
      expect(res.ok, isTrue);
    });
  });

  group('workspace path', () {
    test('file na mile to asal listing + hidayat milti hai', () async {
      final dir = await Directory.systemTemp.createTemp('mark_ws_');
      try {
        await File('${dir.path}/script.js').writeAsString('// hi');
        final res = await ReadFileTool().execute({
          'path': '/root/projects/meal-tracker/script.js',
        }, ctx(dir.path));
        // Workspace se bahar ka farzi path: saaf error + asal listing.
        expect(res.ok, isFalse);
        expect(res.asMessage, contains(dir.path));
        expect(res.asMessage, contains('script.js'));
        expect(res.asMessage, contains('list_files'));
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('fail hui wohi call dobara nahi chalti (doom loop)', () async {
      final dir = await Directory.systemTemp.createTemp('mark_ws_');
      try {
        await File('${dir.path}/a.txt').writeAsString('x');
        var step = 0;
        final p = _Provider((call, model) async* {
          step++;
          if (step <= 2) {
            yield const ChatDelta(
              toolCall: ToolCall(
                id: 'c1',
                name: 'read_file',
                argumentsJson: '{"path":"nahi-hai.js"}',
              ),
            );
          } else {
            yield const ChatDelta(text: 'ruk gaya');
          }
        });
        final loop = AgentLoop(
          provider: p,
          model: 'openrouter/free',
          tools: [ReadFileTool()],
          toolContext: ctx(dir.path),
          retryDelayFor: (_, _) => Duration.zero,
        );
        final events = <AgentEvent>[];
        final r = await loop.run(
          systemPrompt: 'sys',
          history: const [],
          onEvent: events.add,
        );
        expect(r.finishReason, 'done');
        final toolResults = events.whereType<AgentToolResultEvent>().toList();
        expect(toolResults.length, 2);
        expect(toolResults.last.output, contains('DOOM LOOP'));
        expect(toolResults.first.output, contains('a.txt'));
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
