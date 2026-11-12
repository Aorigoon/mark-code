import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/features/automations/automation_engine.dart';
import 'package:termoox/features/automations/automation_store.dart';
import 'package:termoox/features/schedule/schedule_store.dart';
import 'package:termoox/services/schedule/schedule_runner.dart';

class _Fake extends ScheduleEngine {
  final List<String> log;
  final Set<String> fail;
  const _Fake(this.log, this.fail);
  @override
  Future<ScheduleRun> run(ScheduledTask task, ScheduleRun running) async {
    final name = task.title.split(' · ').last;
    log.add('start $name');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    log.add('end $name');
    if (fail.contains(name)) return running.copyWith(status: 'error', finishedAt: DateTime.now(), summary: 'boom');
    return running.copyWith(status: 'done', finishedAt: DateTime.now(), sessionId: 's-$name', reply: 'reply of $name\n${task.prompt}');
  }
}

Automation _graph() => Automation(
      id: 'a1',
      title: 'Test',
      trigger: AutoTrigger.manual(),
      created: DateTime(2026),
      nodes: const [
        AutoNode(id: 'A', name: 'Alpha', instruction: 'do A', x: 0, y: 0),
        AutoNode(id: 'B', name: 'Beta', instruction: 'do B', x: 0, y: 0),
        AutoNode(id: 'C', name: 'Gamma', instruction: 'do C', x: 0, y: 0),
      ],
      edges: const [AutoEdge(kTriggerId, 'A'), AutoEdge(kTriggerId, 'B'), AutoEdge('A', 'C'), AutoEdge('B', 'C')],
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('independent agents run in parallel, the joiner gets both results', () async {
    final log = <String>[];
    AutomationEngine.debugEngine = (_) => _Fake(log, const {});
    final r = await AutomationEngine.run(_graph());
    expect(log.sublist(0, 2), ['start Alpha', 'start Beta']);
    expect(log.indexOf('start Gamma'), greaterThan(log.indexOf('end Beta')));
    expect(r.status, 'done');
    expect(r.nodes['C']!.reply, contains('reply of Alpha'));
    expect(r.nodes['C']!.reply, contains('reply of Beta'));
    final saved = await AutomationStore.loadHistory('a1');
    expect(saved.single.status, 'done');
  });

  test('a failed agent skips the agents after it', () async {
    final log = <String>[];
    AutomationEngine.debugEngine = (_) => _Fake(log, const {'Alpha'});
    final r = await AutomationEngine.run(_graph());
    expect(r.nodes['A']!.status, 'error');
    expect(r.nodes['B']!.status, 'done');
    expect(r.nodes['C']!.status, 'skipped');
    expect(r.status, 'error');
  });

  test('link refuses loops; interval trigger steps from its start', () {
    final g = _graph();
    expect(identical(g.link('C', 'A'), g), isTrue);
    final t = AutoTrigger(kind: AutoTriggerKind.interval, at: DateTime(2026, 1, 1, 9), everyHours: 6);
    expect(t.nextFire(DateTime(2026, 1, 1, 10)), DateTime(2026, 1, 1, 15));
  });
}
