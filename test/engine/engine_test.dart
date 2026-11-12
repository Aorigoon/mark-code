import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/design/design_tokens.dart';
import 'package:termoox/engine/loop/state_machine.dart' as sm;
import 'package:termoox/engine/loop/tool_call_validator.dart';
import 'package:termoox/engine/providers/openai_compatible.dart';
import 'package:termoox/engine/providers/provider.dart';

void main() {
  group('ToolCallValidator', () {
    final tools = {
      'read_file': const ToolDefinition(
        name: 'read_file',
        description: 'Read a file.',
        parameters: {
          'type': 'object',
          'properties': {
            'path': {'type': 'string'},
          },
          'required': ['path'],
        },
      ),
    };

    test('valid call pass hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(
          id: '1',
          name: 'read_file',
          argumentsJson: '{"path": "lib/main.dart"}',
        ),
        tools,
      );
      expect(r.valid, isTrue);
      expect(r.args!['path'], 'lib/main.dart');
    });

    test('unknown tool reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(id: '1', name: 'nope', argumentsJson: '{}'),
        tools,
      );
      expect(r.valid, isFalse);
      expect(r.repairHint, contains('Unknown tool'));
    });

    test('ghalat JSON reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(id: '1', name: 'read_file', argumentsJson: '{oops'),
        tools,
      );
      expect(r.valid, isFalse);
    });

    test('missing required param reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(id: '1', name: 'read_file', argumentsJson: '{}'),
        tools,
      );
      expect(r.valid, isFalse);
      expect(r.errors.first, contains('path'));
    });

    test('ghalat type reject hota hai', () {
      final r = ToolCallValidator.validate(
        const ToolCall(
          id: '1',
          name: 'read_file',
          argumentsJson: '{"path": 42}',
        ),
        tools,
      );
      expect(r.valid, isFalse);
    });
  });

  group('Path safety', () {
    test('workspace ke andar theek hai', () {
      expect(
        ToolCallValidator.isPathInsideWorkspace(
          '/data/projects/demo',
          'lib/main.dart',
        ),
        isTrue,
      );
    });

    test('.. traversal block hota hai', () {
      expect(
        ToolCallValidator.isPathInsideWorkspace(
          '/data/projects/demo',
          '../../etc/passwd',
        ),
        isFalse,
      );
    });
  });

  group('PhaseController', () {
    test('sahi tartib chalti hai', () {
      final c = sm.PhaseController();
      expect(c.phase, sm.EnginePhase.idle);
      c.transitionTo(sm.EnginePhase.plan);
      c.transitionTo(sm.EnginePhase.execute);
      c.transitionTo(sm.EnginePhase.verify);
      c.transitionTo(sm.EnginePhase.done);
      expect(c.phase, sm.EnginePhase.done);
      c.dispose();
    });

    test('verify fail ho to wapas execute ja sakta hai', () {
      final c = sm.PhaseController();
      c.transitionTo(sm.EnginePhase.plan);
      c.transitionTo(sm.EnginePhase.execute);
      c.transitionTo(sm.EnginePhase.verify);
      c.transitionTo(sm.EnginePhase.execute);
      expect(c.phase, sm.EnginePhase.execute);
      c.dispose();
    });

    test('ghalat transition throw karta hai', () {
      final c = sm.PhaseController();
      expect(
        () => c.transitionTo(sm.EnginePhase.execute),
        throwsStateError,
      );
      c.dispose();
    });
  });

  group('SSE parsing', () {
    test('data line parse hoti hai', () {
      final m = parseSseDataLine(
        'data: {"choices":[{"delta":{"content":"hi"}}]}',
      );
      expect(m, isNotNull);
      expect((m!['choices'] as List).length, 1);
    });

    test('[DONE] null deta hai', () {
      expect(parseSseDataLine('data: [DONE]'), isNull);
    });

    test('non-data line null deti hai', () {
      expect(parseSseDataLine(': heartbeat'), isNull);
    });
  });

  group('Design tokens', () {
    test('8 themes hain', () {
      expect(MarkDesignTokens.themeNames.length, 8);
      for (final name in MarkDesignTokens.themeNames) {
        final t = MarkDesignTokens.forTheme(name);
        expect(t.themeName, name);
      }
    });

    test('prompt block me theme aur tokens hain', () {
      final t = MarkDesignTokens.forTheme('butter');
      expect(t.promptBlock, contains('butter'));
      expect(t.promptBlock, contains('primary'));
      expect(t.promptBlock, contains('Spacing'));
    });
  });
}
