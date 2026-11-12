// Renders the main Mui screens headlessly at phone size (1080x2400) and
// writes PNGs to test/goldens/. Run with:
//   flutter test --update-goldens test/screenshots_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  testWidgets('01 chat home (empty state)', (tester) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(const HomeShell(autoInit: false)));
    await _precache(tester);
    await _shot(tester, '01_chat_home');
    await _finish(tester);
  });

  testWidgets('02 plus sheet', (tester) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(const HomeShell(autoInit: false)));
    await _precache(tester);
    await tester.tap(find.byTooltip('Add'));
    await tester.pump(const Duration(milliseconds: 400));
    await _shot(tester, '02_plus_sheet');
    await _finish(tester);
  });

  testWidgets('03 connector sheet', (tester) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(const HomeShell(autoInit: false)));
    await _precache(tester);
    final ctx = tester.element(find.byType(ChatView));
    showModalBottomSheet<void>(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const ConnectorSheet(
        initialStates: {
          'github': ConnectorState.connected,
          'cloudflare': ConnectorState.disconnected,
          'tavily': ConnectorState.connected,
          'supabase': ConnectorState.disconnected,
        },
        initialMcp: [
          McpEntry('context7', {'type': 'remote', 'url': 'https://mcp.context7.com/mcp', 'enabled': true}, null),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _shot(tester, '03_connector_sheet');
    await _finish(tester);
  });

  testWidgets('04 settings', (tester) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(const HomeShell(autoInit: false)));
    await _precache(tester);
    await tester.tap(find.byTooltip('Profile and settings'));
    await tester.pump(const Duration(milliseconds: 500));
    await _shot(tester, '04_settings');
    await _finish(tester);
  });

  testWidgets('05 chat with messages', (tester) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(const HomeShell(autoInit: false, initialSessionId: 's1')));
    await _precache(tester);
    await _shot(tester, '05_chat_messages');
    await _finish(tester);
  });

  testWidgets('06 projects tab', (tester) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(const HomeShell(autoInit: false, initialTab: 1)));
    await _precache(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, '06_projects');
    await _finish(tester);
  });

  testWidgets('07 engine setup card', (tester) async {
    await _setPhone(tester);
    await tester.pumpWidget(_app(const HomeShell(autoInit: false)));
    await _precache(tester);
    await tester.enterText(find.byType(TextField), 'Make a landing page for my bakery');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    // The real start() fails fast here (no Linux in tests); then fake progress.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    OpenCodeServerManager.instance.debugSet(ServerStatus.downloading, done: 26 * 1024 * 1024, total: 62 * 1024 * 1024);
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, '07_engine_setup');
    OpenCodeServerManager.instance.debugSet(ServerStatus.stopped);
    await _finish(tester);
  });
}
