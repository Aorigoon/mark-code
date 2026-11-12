import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/brand.dart';
import 'package:termoox/features/agent/widgets/power_cards.dart' show automationFromInput;
import 'package:termoox/features/automations/automation_delivery.dart';
import 'package:termoox/features/automations/automation_engine.dart';
import 'package:termoox/features/automations/automation_store.dart';
import 'package:termoox/features/schedule/schedule_store.dart';
import 'package:termoox/services/schedule/schedule_runner.dart';

class _Fake extends ScheduleEngine {
  final List<String> log;
  final Map<String, String> systems;
  const _Fake(this.log, this.systems);
  @override
  Future<ScheduleRun> run(ScheduledTask task, ScheduleRun running) async {
    final name = task.title.split(' · ').last;
    log.add('start $name');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    log.add('end $name');
    return running.copyWith(status: 'done', finishedAt: DateTime.now(), reply: 'reply of $name\n${task.prompt}');
  }
}

Automation _team({Set<String> deliver = const {'notify', 'webhook'}, String topic = 'mark-test'}) => Automation(
      id: 'm1',
      title: 'Digest',
      trigger: AutoTrigger(kind: AutoTriggerKind.webhook, at: DateTime(2026), source: topic),
      created: DateTime(2026),
      nodes: [
        const AutoNode(id: 'A', name: 'Tech', instruction: 'tech news', x: 0, y: 0),
        const AutoNode(id: 'B', name: 'Pakistan', instruction: 'pk news', x: 0, y: 0, knowledge: 'https://example.com'),
        AutoNode(id: 'M', name: 'Boss', instruction: 'combine', x: 0, y: 0, role: 'manager', deliver: deliver),
      ],
      edges: const [AutoEdge(kTriggerId, 'A'), AutoEdge(kTriggerId, 'B')],
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('manager waits for every agent and gets all results; it is the final answer', () async {
    final log = <String>[];
    final systems = <String, String>{};
    AutomationEngine.debugEngine = (s) {
      systems[s.contains('manager') ? 'M' : 'x${systems.length}'] = s;
      return _Fake(log, systems);
    };
    final a = _team();
    expect(a.inputsOf('M'), containsAll(['A', 'B']));
    expect(a.finalNodes.single.id, 'M');
    final r = await AutomationEngine.run(a, input: 'hello');
    expect(log.indexOf('start Boss'), greaterThan(log.indexOf('end Tech')));
    expect(log.indexOf('start Boss'), greaterThan(log.indexOf('end Pakistan')));
    expect(r.nodes['M']!.reply, contains('reply of Tech'));
    expect(r.nodes['M']!.reply, contains('reply of Pakistan'));
    expect(r.nodes['A']!.reply, contains('hello'));
    expect(systems['M'], contains('manager'));
    expect(AutomationEngine.systemFor(a, a.node('B')!), contains('https://example.com'));
    expect(AutomationDelivery.finalAnswer(a, r), startsWith('reply of Boss'));
  });

  test('delivery notifies, replies to the webhook and lists followers', () async {
    final posted = <String, String>{};
    AutomationDelivery.debugClient = () => MockClient((req) async {
          posted[req.url.toString()] = utf8.decode(req.bodyBytes);
          return http.Response('{}', 200);
        });
    final notes = <String>[];
    AutomationDelivery.notifier = (t, text, _, _) async => notes.add('$t|$text');
    AutomationEngine.debugEngine = (_) => _Fake([], {});
    final a = _team();
    final follower = Automation(
        id: 'f1',
        title: 'Follow',
        trigger: AutoTrigger(kind: AutoTriggerKind.after, at: DateTime(2026), source: 'm1'),
        created: DateTime(2026));
    final r = await AutomationEngine.run(a);
    final next = await AutomationDelivery.deliver(a, r, all: [a, follower]);
    expect(next, ['f1']);
    expect(notes.single, startsWith('Digest · Boss|reply of Boss'));
    expect(posted.keys.single, 'https://ntfy.sh/mark-test-reply');
    expect(posted.values.single, startsWith('reply of Boss'));
  });

  test('webhook poll skips old messages, then returns new ones once', () async {
    var calls = 0;
    AutomationDelivery.debugClient = () => MockClient((req) async {
          calls++;
          expect(req.url.toString(), startsWith('https://ntfy.sh/mark-test/json?poll=1&since='));
          return http.Response(
              '${jsonEncode({'id': 'x1', 'event': 'open'})}\n'
              '${jsonEncode({'id': 'x2', 'event': 'message', 'message': 'What are your hours?'})}\n',
              200);
        });
    final a = _team();
    expect(await AutomationWebhooks.poll(a), isEmpty); // first check only marks the start
    expect(calls, 0);
    expect(await AutomationWebhooks.poll(a), ['What are your hours?']);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('mui.auto.hook.m1'), 'x2');
  });

  test('create_automation input: manager, knowledge, deliver, webhook topic', () {
    final a = automationFromInput({
      'name': 'Support bot',
      'trigger': 'webhook',
      'agents': [
        {'name': 'Answerer', 'instruction': 'answer', 'knowledge': 'https://shop.pk/faq', 'deliver': ['webhook']},
        {'name': 'Boss', 'instruction': 'check', 'role': 'manager', 'deliver': ['notify', 'bogus']},
      ],
    });
    expect(a.trigger.kind, AutoTriggerKind.webhook);
    expect(a.trigger.webhookUrl, startsWith('https://ntfy.sh/mark-'));
    final boss = a.nodes.firstWhere((n) => n.name == 'Boss');
    expect(boss.isManager, true);
    expect(boss.deliver, {'notify'});
    expect(a.edges.any((e) => e.from == kTriggerId && e.to == boss.id), false);
    expect(boss.x, greaterThan(a.nodes.first.x));
    expect(a.nodes.first.knowledge, 'https://shop.pk/faq');
    final back = Automation.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, Object?>);
    expect(back.nodes.firstWhere((n) => n.name == 'Boss').isManager, true);
    expect(back.trigger.source, a.trigger.source);
  });

  test('user-chosen agent names stick; .mui paths read as .mark', () {
    const auto = AutoNode(id: 'a', name: 'New agent', instruction: '', x: 0, y: 0);
    expect(AgentLook.autoNamed(auto), true);
    expect(AgentLook.autoNamed(auto.copyWith(name: 'My helper', instruction: 'find news')), false);
    expect(brandStep('Ran cat ~/.mui/device.json'), 'Ran cat ~/.mark/device.json');
  });

  test('webhook trigger re-checks every 15 minutes; after has no alarm', () {
    final now = DateTime(2026, 1, 1, 10);
    expect(AutoTrigger(kind: AutoTriggerKind.webhook, at: now, source: 't').nextFire(now), now.add(const Duration(minutes: 15)));
    expect(AutoTrigger(kind: AutoTriggerKind.after, at: now, source: 'x').nextFire(now), isNull);
  });
}
