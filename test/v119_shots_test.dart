// v1.19: schedule chat as a full agent chat, Theme settings, the light glass
// sheet and an opened long message. Also checks the logic behind them.
//   flutter test --update-goldens test/v119_shots_test.dart
// Writes test/goldens/v119_*.png (copied to /workspace/work/mark-shots).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/theme/ui_style.dart';
import 'package:termoox/features/agent/chat_view.dart';
import 'package:termoox/features/agent/widgets/message_view.dart';
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/features/schedule/schedule_chat_screen.dart';
import 'package:termoox/features/schedule/schedule_store.dart';
import 'package:termoox/features/settings/pages/theme_settings_screen.dart';
import 'package:termoox/core/widgets/mui_background.dart';
import 'package:termoox/services/opencode/models/models.dart';
import 'package:termoox/services/opencode/provider_errors.dart';

const _flutterRoot = '/workspace/work/sdk/flutter';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
  }
  await loader.load();
}

Widget _app() => MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: const Scaffold(body: SizedBox()));

Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t, [int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _push(WidgetTester t, Widget page) async {
  await t.pumpWidget(_app());
  t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute(builder: (_) => page));
  await _settle(t);
}

Future<void> _shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 500));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  final out = Directory('/workspace/work/mark-shots');
  if (out.existsSync()) File('test/goldens/$name.png').copySync('${out.path}/$name.png');
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 10));
}

const _sid = 'ses_news';
const _points = ['One calm hero, one headline.', 'A single Get started button.', 'Soft gradient behind it.',
  'Three feature cards below.', 'Pricing in one simple table.'];

OcMessageEntry _u(String id, String text) =>
    OcMessageEntry(OcMessage(id: id, sessionId: _sid, role: 'user'), [OcTextPart('${id}p', _sid, id, text: text)]);

void _seedAgent() {
  final agent = AgentController.instance;
  agent.providers = const OcProviderCatalog(providers: [
    OcProvider(id: 'anthropic', name: 'Anthropic', models: [
      OcModel(
          id: 'claude-sonnet-4-5',
          providerId: 'anthropic',
          name: 'Claude Sonnet 4.5',
          reasoning: true,
          variants: ['low', 'high', 'max']),
      OcModel(id: 'claude-haiku-4-5', providerId: 'anthropic', name: 'Claude Haiku 4.5'),
    ]),
  ]);
  agent.selectedModelRef = 'anthropic/claude-haiku-4-5';
  final now = DateTime.now();
  agent.store.setSessions([
    OcSession(id: _sid, title: 'Morning tech news', directory: '/root', updated: now),
    OcSession(id: 'home1', title: 'Weather website', directory: '/root', updated: now),
  ]);
  agent.store.setMessages(_sid, [
    _u('u1', 'Find the 5 biggest tech news stories of today and summarize each in one line.'),
    OcMessageEntry(OcMessage(id: 'a1', sessionId: _sid, role: 'assistant'), [
      const OcReasoningPart('r1', _sid, 'a1', text: 'I should search the news first, then pick the five biggest.', done: true),
      const OcToolPart('k1', _sid, 'a1',
          callId: 'c1', tool: 'websearch', status: ToolStatus.completed, input: {'query': 'tech news today'}),
      const OcToolPart('k2', _sid, 'a1',
          callId: 'c2', tool: 'webfetch', status: ToolStatus.completed, input: {'url': 'https://www.theverge.com/tech'}),
      const OcTextPart('t1', _sid, 'a1',
          text: '**Top tech news today**\n\n- **Google** ships Gemini on-device for Pixel phones.\n'
              '- **Flutter 3.40** is out with faster web builds.\n- **Rust 1.92** lands async closures.\n\n'
              'Saved the digest to `news.md`.'),
    ]),
    _u('u2', 'Also add one line on the weather in Islamabad at the top.'),
    OcMessageEntry(OcMessage(id: 'a2', sessionId: _sid, role: 'assistant'), [
      const OcTextPart('t2', _sid, 'a2',
          text: 'Done. From the next run the digest starts with the **weather in Islamabad**:\n\n'
              '> Weather: 24°C, clear skies.\n\nThe rest stays the same.'),
    ]),
  ]);
}

Future<void> _seedSchedule() async {
  SharedPreferences.setMockInitialValues({});
  final p = await SharedPreferences.getInstance();
  await p.clear();
  final store = ScheduleStore.instance;
  await store.reload();
  final n = DateTime.now();
  await store.upsert(ScheduledTask(
    id: 'news',
    title: 'Morning tech news',
    prompt: 'Find the 5 biggest tech news stories of today and summarize each in one line.',
    kind: ScheduleKind.daily,
    at: DateTime(n.year, n.month, n.day, 18, 0),
    created: n.subtract(const Duration(days: 2)),
    sessionId: _sid,
    model: 'anthropic/claude-sonnet-4-5',
    variant: 'high',
  ));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    const dir = '$_flutterRoot/bin/cache/artifacts/material_fonts';
    await _loadFont('Geist', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Geist-$w.ttf']);
    await _loadFont('Roboto', ['$dir/Roboto-Regular.ttf', '$dir/Roboto-Medium.ttf', '$dir/Roboto-Bold.ttf']);
    await _loadFont('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
    await _loadFont('monospace', ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf']);
    _seedAgent();
  });

  test('provider outage errors read as a clear message', () {
    final m = friendlyProviderError('Upstream request failed: Endpoint is unavailable.');
    expect(m, contains('provider is unavailable'));
    expect(m, contains('Pick another model'));
    expect(friendlyProviderError(m), m, reason: 'idempotent');
    expect(isProviderOutage('Error from provider (Console Go): Upstream request failed: Endpoint is unavailable.'), isTrue);
    expect(friendlyProviderError('Something else'), 'Something else');
  });

  testWidgets('schedule model is saved on the task; its chat is hidden from chat lists', (t) async {
    await t.runAsync(() async {
      await _seedSchedule();
      final store = AgentController.instance.store;
      ScheduleStore.onSessionIds = store.setHidden;
      await ScheduleStore.instance.reload();
      expect(store.rootSessions.map((s) => s.id), isNot(contains(_sid)));
      expect(store.rootSessions.map((s) => s.id), contains('home1'));
      expect(store.session(_sid), isNotNull, reason: 'the schedule page still finds its chat');
      final task = (await ScheduleStore.loadTask('news'))!;
      expect(task.model, 'anthropic/claude-sonnet-4-5');
      expect(task.variant, 'high');
      expect(task.copyWith(model: 'anthropic/claude-haiku-4-5', clearVariant: true).variant, isNull);
    });
  });

  testWidgets('v119_schedule_chat', (t) async {
    await _phone(t);
    await t.runAsync(_seedSchedule);
    await _push(t, const ScheduleChatScreen(taskId: 'news'));
    await _settle(t);
    expect(find.byType(ChatView), findsOneWidget);
    expect(find.textContaining('Sonnet'), findsWidgets, reason: "the schedule's own model in the composer");
    expect(find.text('High'), findsOneWidget);
    expect(find.byKey(const ValueKey('schedule-timing-chip')), findsOneWidget);
    await _shot(t, 'v119_schedule_chat');
    // Glass composer.
    await UiStyle.instance.setComposer(ComposerStyle.glass);
    await t.pump(const Duration(milliseconds: 300));
    await _shot(t, 'v119_schedule_chat_glass');
    await UiStyle.instance.setComposer(ComposerStyle.dark);
    // Scrolled: the big title is gone, a compact one sits in the top bar.
    await t.drag(find.byType(ListView), const Offset(0, -500));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, 'v119_schedule_chat_scrolled');
    await _close(t);
  });

  testWidgets('v119_theme_settings + glass sheet', (t) async {
    await _phone(t);
    await _push(t, const ThemeSettingsScreen());
    expect(find.text('Composer style'), findsOneWidget);
    expect(find.text('Bottom sheet style'), findsOneWidget);
    await t.tap(find.text('Glass').last);
    await _settle(t, 3);
    expect(UiStyle.instance.sheet, SheetStyle.glass);
    await _shot(t, 'v119_theme_settings');
    await t.tap(find.byKey(const ValueKey('preview-sheet')));
    await _settle(t, 6);
    await _shot(t, 'v119_glass_sheet');
    await UiStyle.instance.setSheet(SheetStyle.smoked);
    await _close(t);
  });

  testWidgets('v119_long_message_expanded', (t) async {
    await _phone(t);
    const sid = 'long1';
    final long = List.generate(
        13,
        (i) => i == 0 ? 'Here is the brief for the landing page:' : '$i. ${_points[(i - 1) % _points.length]}').join('\n');
    AgentController.instance.store.setMessages(sid, [
      OcMessageEntry(OcMessage(id: 'lu', sessionId: sid, role: 'user'), [OcTextPart('lup', sid, 'lu', text: long)]),
      OcMessageEntry(OcMessage(id: 'la', sessionId: sid, role: 'assistant'),
          [const OcTextPart('lat', sid, 'la', text: 'Got it. I will build it in that order.')]),
    ]);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildMuiTheme(),
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: MuiBackground(child: ChatView(sessionId: sid, onSessionChanged: (_) {})),
      ),
    ));
    await _settle(t);
    expect(find.textContaining('Show more', findRichText: true), findsOneWidget);
    await t.tap(find.textContaining('Show more', findRichText: true));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Double-tap to collapse', findRichText: true), findsOneWidget);
    await t.drag(find.byType(ListView), const Offset(0, 2000));
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, 'v119_long_message_expanded');
    // A single tap keeps it open; a double tap folds it.
    final label = find.byType(CollapsibleBubbleText);
    await t.tap(label);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Double-tap to collapse', findRichText: true), findsOneWidget);
    await t.tap(label);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(label);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Show more', findRichText: true), findsOneWidget);
    await _close(t);
  });
}
