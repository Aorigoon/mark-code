import 'package:termoox/features/agent/widgets/plan_card.dart';
import 'package:termoox/features/settings/pages/agent_editor_screen.dart';
import 'package:termoox/features/connectors/connectors_screen.dart';
// Renders the main Mui screens headlessly at phone size (1080x2400) and
// writes PNGs to test/goldens/. Run with:
//   flutter test --update-goldens test/screenshots_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_colors.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/features/agent/chat_view.dart';
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/features/connectors/connector_registry.dart';
import 'package:termoox/features/connectors/connector_sheet.dart';
import 'package:termoox/features/mcp/mcp_service.dart';
import 'package:termoox/features/projects/project_service.dart';
import 'package:termoox/features/shell/home_shell.dart';
import 'package:termoox/services/opencode/models/models.dart';
import 'package:termoox/services/opencode/opencode_server_manager.dart';

const _flutterRoot = '/workspace/work/sdk/flutter';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    final bytes = File(p).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  const dir = '$_flutterRoot/bin/cache/artifacts/material_fonts';
  await _loadFont('Roboto', [
    '$dir/Roboto-Regular.ttf',
    '$dir/Roboto-Medium.ttf',
    '$dir/Roboto-Bold.ttf',
    '$dir/Roboto-Light.ttf',
  ]);
  await _loadFont('Geist', ['assets/fonts/Geist-Regular.ttf', 'assets/fonts/Geist-Medium.ttf', 'assets/fonts/Geist-SemiBold.ttf', 'assets/fonts/Geist-Bold.ttf']);
  await _loadFont('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
  await _loadFont('monospace', ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf']);
}

Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: home);

Future<void> _setPhone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

Future<void> _precache(WidgetTester tester) async {
  final ctx = tester.element(find.byType(Scaffold).first);
  await tester.runAsync(() async {
    await precacheImage(const AssetImage('assets/mascot/mui.png'), ctx);
  });
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 600));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
}

/// Unmounts and lets the mascot's blink timers run out.
Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

OcMessageEntry _user(String id, String text) => OcMessageEntry(
      OcMessage(id: id, sessionId: 's1', role: 'user'),
      [OcTextPart('${id}p', 's1', id, text: text)],
    );

OcMessageEntry _assistant(String id, List<OcPart> parts) =>
    OcMessageEntry(OcMessage(id: id, sessionId: 's1', role: 'assistant'), parts);

void _seedStore() {
  final agent = AgentController.instance;
  final now = DateTime.now();
  agent.store.setSessions([
    OcSession(id: 's1', title: 'Todo app with dark mode', directory: '/root', updated: now),
    OcSession(id: 's2', title: 'Weather website', directory: '/root', updated: now.subtract(const Duration(hours: 3))),
    OcSession(id: 'p1', title: 'Fix login bug', directory: '/root/projects/flowlance', updated: now),
  ]);
  agent.store.setMessages('s1', [
    _user('m1', 'Build me a simple todo app with a dark theme'),
    _assistant('m2', [
      OcTextPart('t1', 's1', 'm2', text: "Sure! Here's the plan:\n\n1. Scaffold a **Vite + React** app\n2. Add a todo list with local storage\n3. Start the dev server and open a preview"),
      OcToolPart('k0', 's1', 'm2',
          callId: 'c0',
          tool: 'todowrite',
          status: ToolStatus.completed,
          input: const {'todos': [
            {'content': 'Scaffold the app', 'status': 'completed'},
            {'content': 'Add the todo list', 'status': 'completed'},
            {'content': 'Start the preview', 'status': 'in_progress'},
            {'content': 'Polish the dark theme', 'status': 'pending'},
          ]}),
      OcToolPart('k1', 's1', 'm2',
          callId: 'c1',
          tool: 'bash',
          status: ToolStatus.completed,
          input: const {'command': 'npm create vite@latest todo -- --template react'}),
      OcToolPart('k2', 's1', 'm2',
          callId: 'c2',
          tool: 'write',
          status: ToolStatus.completed,
          input: const {'filePath': '/root/workspace/todo/src/App.jsx'}),
      OcToolPart('k3', 's1', 'm2',
          callId: 'c3',
          tool: 'task',
          status: ToolStatus.running,
          input: const {'description': 'Write styles'}),
      OcTextPart('t2', 's1', 'm2',
          text: 'The core component:\n\n```jsx\nexport default function App() {\n  const [todos, setTodos] = useState([]);\n  return <TodoList items={todos} />;\n}\n```\n\nThe preview is starting on `127.0.0.1:5173`.'),
    ]),
  ]);
  agent.providers = const OcProviderCatalog(providers: [
    OcProvider(id: 'anthropic', name: 'Anthropic', models: [
      OcModel(id: 'claude-sonnet-4-5', providerId: 'anthropic', name: 'Claude Sonnet 4.5'),
    ]),
  ]);
  agent.selectedModelRef = 'anthropic/claude-sonnet-4-5';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
    _seedStore();
    ProjectService.debugProjects = [
      Project('flowlance', '/root/projects/flowlance', DateTime.now().subtract(const Duration(hours: 2))),
      Project('portfolio-site', '/root/projects/portfolio-site', DateTime.now().subtract(const Duration(days: 1))),
      Project('steplike', '/root/projects/steplike', DateTime.now().subtract(const Duration(days: 4))),
    ];
  });


  Future<void> shotOf(WidgetTester tester, Widget home, String name, {Future<void> Function()? act}) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(home));
    await _precache(tester);
    await tester.pump(const Duration(milliseconds: 300));
    if (act != null) await act();
    await _shot(tester, name);
    await _finish(tester);
  }

  testWidgets('v17 home', (t) => shotOf(t, const HomeShell(autoInit: false), 'v17_01_home'));
  testWidgets('v17 chat list', (t) => shotOf(t, const HomeShell(autoInit: false, initialTab: 0), 'v17_02_chats'));
  testWidgets('v17 chat open', (t) => shotOf(t, const HomeShell(autoInit: false, initialSessionId: 's1'), 'v17_04_chat'));
  testWidgets('v17 projects', (t) => shotOf(t, const HomeShell(autoInit: false, initialTab: 1), 'v17_05_projects'));
  testWidgets('v17 project inside', (t) => shotOf(t, const HomeShell(autoInit: false, initialTab: 1), 'v17_06_project',
      act: () async {
        await t.tap(find.text('flowlance'));
        await t.pump(const Duration(milliseconds: 600));
      }));
  testWidgets('v17 settings', (t) => shotOf(t, const HomeShell(autoInit: false), 'v17_07_settings', act: () async {
        await t.tap(find.byTooltip('Profile and settings'));
        await t.pump(const Duration(milliseconds: 600));
      }));
  testWidgets('v17 long press', (t) => shotOf(t, const HomeShell(autoInit: false, initialTab: 0), 'v17_09_longpress',
      act: () async {
        await t.longPress(find.text('Todo app with dark mode'));
        await t.pump(const Duration(milliseconds: 600));
      }));
  testWidgets('v18 connectors', (t) => shotOf(t, const ConnectorsScreen(), 'v18_connectors'));
  testWidgets('v19 connect sheet', (t) => shotOf(t, const ConnectorsScreen(), 'v19_connect', act: () async {
        await t.tap(find.text('Connect').first);
        await t.pump(const Duration(milliseconds: 600));
      }));
  testWidgets('v20 plan card', (t) => shotOf(
      t,
      const Scaffold(
          body: Padding(
              padding: EdgeInsets.fromLTRB(16, 80, 16, 0),
              child: PlanCard(
                  text: '# Flowlance landing page\n\n**Accounts**\n- Hero with a big headline and a sign up button\n- Three feature cards\n- Pricing table with monthly and yearly\n- Footer with links\n\nThen deploy to Cloudflare Pages.'))),
      'v20_plan'));
  testWidgets('v19 new agent', (t) => shotOf(t, const AgentEditorScreen(), 'v19_agent'));
  testWidgets('v17 proj', (t) => shotOf(t, const HomeShell(autoInit: false, initialTab: 1), 'v17_10_proj'));
  testWidgets('v17 light home', (t) async {
    AppColors.light = true;
    await shotOf(t, const HomeShell(autoInit: false, initialTab: 0), 'v17_08_light_chats');
    AppColors.light = false;
  });
}
