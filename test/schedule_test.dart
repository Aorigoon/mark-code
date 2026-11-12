// Schedules redesign: store → runner (fake engine) → history → the
// schedule's chat page, plus screenshots of the four screens:
//   flutter test --update-goldens test/schedule_test.dart
// Writes test/goldens/schedule_*.png.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/features/agent/chat_view.dart';
import 'package:termoox/features/agent/composer/composer.dart';
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/services/opencode/models/models.dart';
import 'package:termoox/features/schedule/background_permissions.dart';
import 'package:termoox/features/schedule/schedule_screen.dart';
import 'package:termoox/features/schedule/schedule_store.dart';
import 'package:termoox/services/schedule/schedule_runner.dart';

const _flutterRoot = '/workspace/work/sdk/flutter';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
  }
  await loader.load();
}

Widget _app() => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: buildMuiTheme(),
  home: const Scaffold(body: SizedBox()),
);

Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

/// Opens [page] on top of a blank root so it has a back button, like in the app.
Future<void> _push(WidgetTester t, Widget page) async {
  await t.pumpWidget(_app());
  t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute(builder: (_) => page));
  await _settle(t);
}

/// Lets SharedPreferences futures and the route animation finish.
Future<void> _settle(WidgetTester t, [int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 400));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
}

/// Stands in for Linux + opencode: answers at once, in a stable session.
class _FakeEngine extends ScheduleEngine {
  final seen = <ScheduleRun>[];
  @override
  Future<ScheduleRun> run(ScheduledTask task, ScheduleRun running) async {
    seen.add(running);
    final n = seen.length;
    return running.copyWith(
      status: 'done',
      finishedAt: running.startedAt!.add(const Duration(seconds: 42)),
      sessionId: running.sessionId ?? 'ses_digest',
      summary: 'Digest #$n saved to news.md',
      reply: 'Run $n: saved the 5 top tech stories to news.md.',
    );
  }
}

DateTime _today(int h, int m, [int dayOffset = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + dayOffset, h, m);
}

Future<void> _reset() async {
  SharedPreferences.setMockInitialValues({});
  final p = await SharedPreferences.getInstance();
  await p.clear();
  await ScheduleStore.instance.reload();
}

/// Three schedules with runs, for the list and chat screenshots.
Future<void> _seed() async {
  final store = ScheduleStore.instance;
  final digest = ScheduledTask(
    id: 'digest',
    title: 'Morning tech digest',
    prompt: 'Summarize the top 5 tech news stories of today and save them to news.md',
    kind: ScheduleKind.daily,
    at: _today(8, 0),
    created: _today(21, 10, -3),
  );
  final backup = ScheduledTask(
    id: 'backup',
    title: 'Back up the Flowlance repo',
    prompt: 'Commit and push any changes in flowlance with a dated message.',
    projectDir: '/root/projects/flowlance',
    kind: ScheduleKind.weekly,
    weekdays: {1, 4},
    at: _today(22, 30),
    created: _today(10, 0, -9),
  );
  final price = ScheduledTask(
    id: 'price',
    title: 'Check the Pixel 9 price',
    prompt: 'Check the Pixel 9 price on the store and tell me if it dropped under 600.',
    kind: ScheduleKind.daily,
    at: _today(18, 0),
    enabled: false,
    created: _today(9, 0, -12),
  );
  for (final t in [price, backup, digest]) {
    await store.upsert(t);
  }
  Future<void> run(String id, DateTime at, String status, String reply, {String sid = 'ses_x', int secs = 95}) =>
      ScheduleStore.writeRun(
        id,
        ScheduleRun(
          status: status,
          startedAt: at,
          finishedAt: at.add(Duration(seconds: secs)),
          sessionId: sid,
          prompt: 'p',
          summary: reply,
          reply: reply,
        ),
      );
  await run(
    'digest',
    _today(8, 0, -2),
    'done',
    '1. Apple opens its AI server program to outside developers.\n2. Rust 1.92 lands with async closures.\n'
        '3. EU fines a cloud provider over data transfers.\nSaved all five to news.md.',
    sid: 'ses_digest',
  );
  await run('digest', _today(8, 0, -1), 'error', 'The search tool timed out. Nothing was saved.', sid: 'ses_digest');
  await store.addNote('digest', 'Also add one line on the weather in Islamabad at the top.', at: _today(7, 30));
  await run(
    'digest',
    _today(8, 0),
    'done',
    'Weather: 24°C, clear.\n1. Google ships Gemini on-device for Pixel.\n2. Flutter 3.40 is out.\n'
        'Saved the digest to news.md.',
    sid: 'ses_digest',
  );
  await run('backup', _today(22, 30, -3), 'done', 'Pushed 3 commits to origin/main.', sid: 'ses_backup');
  await run('price', _today(18, 0, -4), 'timeout', 'Stopped after 30 minutes.', sid: 'ses_price');
  await store.reload();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    const dir = '$_flutterRoot/bin/cache/artifacts/material_fonts';
    await _loadFont('Geist', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Geist-$w.ttf',
    ]);
    await _loadFont('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
  });

  tearDown(() => BackgroundStatus.debugOverride = null);

  testWidgets('a fired run is recorded, shares the schedule chat and shows on its page', (t) async {
    await _phone(t);
    BackgroundStatus.debugOverride = const BackgroundStatus(true, true, true, false);
    final engine = _FakeEngine();
    late ScheduledTask task;
    await t.runAsync(() async {
      await _reset();
      task = ScheduledTask(
        id: ScheduleStore.newId(),
        title: 'Morning tech digest',
        prompt: 'Summarize the top 5 tech news stories',
        kind: ScheduleKind.daily,
        at: _today(8, 0),
        created: DateTime.now(),
      );
      await ScheduleStore.instance.upsert(task);
      // What the alarm → MuiTaskService → muiScheduledRunMain path calls per task.
      final r1 = await ScheduleRunner.runTask(task.id, engine: engine);
      final r2 = await ScheduleRunner.runTask(task.id, engine: engine);
      expect(r1!.status, 'done');
      expect(r2!.status, 'done');
    });

    // Recorded: latest run + full history, both runs in one chat session.
    final history = (await t.runAsync(() => ScheduleStore.loadHistory(task.id)))!;
    expect(history, hasLength(2));
    expect(history.every((r) => r.status == 'done'), isTrue);
    expect(history.map((r) => r.sessionId).toSet(), {'ses_digest'});
    expect(engine.seen[0].sessionId, isNull, reason: 'first run starts a chat');
    expect(engine.seen[1].sessionId, 'ses_digest', reason: 'later runs reuse the schedule chat');
    expect(engine.seen[1].prompt, task.prompt);
    final last = await t.runAsync(() => ScheduleStore.loadRun(task.id));
    expect(last!.summary, 'Digest #2 saved to news.md');

    // The list shows it, tapping opens its chat page with both runs.
    await t.runAsync(() async {
      await t.pumpWidget(_app());
      t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute(builder: (_) => const ScheduleScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _settle(t);
    expect(find.text('Morning tech digest'), findsOneWidget);
    expect(find.textContaining('Daily · 08:00'), findsOneWidget);
    await t.tap(find.text('Morning tech digest'));
    await _settle(t);
    expect(find.byType(ScheduleChatScreen), findsOneWidget);
    // v1.19: the page is the schedule's own agent chat (ChatView) with the
    // full composer; the timing chip edits when it runs.
    expect(find.byKey(const ValueKey('schedule-timing-chip')), findsOneWidget);
    expect(find.text('Instructions'), findsOneWidget);
    expect(find.byType(ChatView), findsOneWidget);
    expect(find.byType(Composer), findsOneWidget);
    // Schedule chats stay out of the main chat lists.
    expect(ScheduleStore.instance.sessionIds, contains('ses_digest'));
    await _close(t);
  });

  testWidgets('schedule_1 permissions first', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await _reset();
      await _seed();
    });
    BackgroundStatus.debugOverride = const BackgroundStatus(false, true, false, true);
    await _push(t, const ScheduleScreen());
    await _settle(t);
    expect(find.text('Allow Mark to run in the background'), findsOneWidget);
    expect(find.text('Morning tech digest'), findsNothing, reason: 'only the card until everything is allowed');
    await _shot(t, 'schedule_1_permissions');
    await _close(t);
  });

  testWidgets('schedule_2 list once allowed', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await _reset();
      await _seed();
    });
    BackgroundStatus.debugOverride = const BackgroundStatus(true, true, true, true, true);
    await _push(t, const ScheduleScreen());
    await _settle(t);
    expect(find.text('Allow Mark to run in the background'), findsNothing);
    expect(find.text('Back up the Flowlance repo'), findsOneWidget);
    await _shot(t, 'schedule_2_list');
    await _close(t);
  });

  testWidgets('schedule_3 new schedule', (t) async {
    await _phone(t);
    await t.runAsync(() => _reset());
    await _push(t, const ScheduleEditorScreen());
    await t.enterText(find.byType(TextField).at(0), 'Morning tech digest');
    await t.enterText(
      find.byType(TextField).at(1),
      'Summarize the top 5 tech news stories of today and save them to news.md',
    );
    await t.tap(find.text('Weekly'));
    await t.pump(const Duration(milliseconds: 300));
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump(const Duration(milliseconds: 300));
    await _shot(t, 'schedule_3_new');
    await _close(t);
  });

  testWidgets('schedule_4 schedule chat', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await _reset();
      await _seed();
    });
    AgentController.instance.store.setMessages('ses_digest', [
      OcMessageEntry(OcMessage(id: 'u1', sessionId: 'ses_digest', role: 'user'),
          [OcTextPart('u1p', 'ses_digest', 'u1', text: 'Summarize the top 5 tech news stories of today')]),
      OcMessageEntry(OcMessage(id: 'a1', sessionId: 'ses_digest', role: 'assistant'), [
        OcTextPart('a1p', 'ses_digest', 'a1', text: '**Weather:** 24°C, clear.\n\n- Google ships Gemini on-device for Pixel.\n- Flutter 3.40 is out.'),
      ]),
    ]);
    await _push(t, const ScheduleChatScreen(taskId: 'digest'));
    await _settle(t);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Google ships Gemini', findRichText: true), findsWidgets);
    await _shot(t, 'schedule_4_chat');
    // Scrolled to the top: the instructions it was created with.
    await t.drag(find.byType(ListView), const Offset(0, 3000));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, 'schedule_4b_chat_top');
    await _close(t);
  });
}
