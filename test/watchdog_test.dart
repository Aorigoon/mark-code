import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/features/agent/state/run_watchdog.dart';
import 'package:termoox/features/agent/widgets/run_status.dart';
import 'package:termoox/services/opencode/models/models.dart';

void main() {
  test('watchdog note names the command, the silence and the processes', () {
    final tool = OcToolPart('p1', 's1', 'm1',
        callId: 'c1', tool: 'bash', status: ToolStatus.running, input: {'command': 'git push -u origin main'});
    final note = RunWatchdog.watchdogNote(StallInfo(
      sessionId: 's1',
      level: StallLevel.stuck,
      quiet: const Duration(seconds: 100),
      tool: tool,
      toolRunning: const Duration(seconds: 130),
      processes: '123 1 S 130 pipe_read git push',
    ));
    expect(note, startsWith(RunWatchdog.watchdogTag));
    expect(note, contains('Command: git push -u origin main'));
    expect(note, contains('100 s'));
    expect(note, contains('pipe_read'));
    expect(WatchdogNoteLine.matches(note), isTrue);
    expect(WatchdogNoteLine.matches('hello'), isFalse);
  });
}
