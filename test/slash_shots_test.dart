// Inline "/" popup above the composer, filtering, a picked skill token, and
// sent bubbles that show only what the user typed. Also checks what reaches
// the engine when a skill is picked (via a fake OpenCode HTTP server).
// Writes PNGs into /workspace/work/mark-shots/:
//   flutter test --update-goldens test/slash_shots_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/features/agent/composer/composer.dart';
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/features/agent/state/command_echoes.dart';
import 'package:termoox/features/shell/home_shell.dart';
import 'package:termoox/services/opencode/models/models.dart';
import 'package:termoox/services/opencode/opencode_server_manager.dart';
import 'package:termoox/services/workspace_service.dart';

const _flutterRoot = '/workspace/work/sdk/flutter';
const _out = '/workspace/work/mark-shots';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
  }
  await loader.load();
}

Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: home);

Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

Future<void> _shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 600));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/$name.png')));
}

Future<void> _io(WidgetTester t, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 16));
  }
}

void _writeSkill(String dir, String name, String description, [String body = 'Instructions.']) {
  File('$dir/$name/SKILL.md')
    ..createSync(recursive: true)
    ..writeAsStringSync('---\nname: $name\ndescription: $description\n---\n$body\n');
}

const _initTemplate = 'Please analyze this codebase and create an AGENTS.md file containing:\n'
    '1. Build/lint/test commands - especially for running a single test\n'
    '2. Code style guidelines including imports, formatting, types, naming conventions, error handling, etc.\n\n'
    'The file you create will be given to agentic coding agents (such as yourself) that operate in this repository. '
    'Make it about 20 lines long.\n'
    'If there are Cursor rules (in .cursor/rules/ or .cursorrules) or Copilot rules (in .github/copilot-instructions.md), '
    'make sure to include them.\n\n'
    'If there\'s already an AGENTS.md, improve it if it\'s located in /root\n\n\$ARGUMENTS';

const _cmds = [
  OcCommand(name: 'init', description: 'create/update AGENTS.md', template: _initTemplate),
  OcCommand(name: 'review', description: 'review changes [commit|branch|pr], defaults to uncommitted',
      template: 'You are a code reviewer. Your job is to review code changes and provide actionable feedback.\n\$ARGUMENTS'),
  OcCommand(name: 'summary', description: 'Summarize this session so far', template: 'Summarize the work so far.'),
];

OcMessageEntry _u(String sid, String id, List<OcPart> parts) =>
    OcMessageEntry(OcMessage(id: id, sessionId: sid, role: 'user', created: DateTime.now()), parts);

OcMessageEntry _a(String sid, String id, String text) => OcMessageEntry(
    OcMessage(id: id, sessionId: sid, role: 'assistant', created: DateTime.now(), completed: DateTime.now()),
    [OcTextPart('${id}t', sid, id, text: text)]);

Finder get _field => find.descendant(of: find.byType(Composer), matching: find.byType(TextField));

Future<void> _openChat(WidgetTester t, String sid) async {
  await t.runAsync(() async {
    await t.pumpWidget(_app(HomeShell(autoInit: false, initialSessionId: sid)));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _type(WidgetTester t, String text) async {
  await t.showKeyboard(_field);
  // Inside runAsync so the popup's file reads (skills) run on the real loop.
  await t.runAsync(() async {
    t.testTextInput.updateEditingValue(
        TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length)));
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await t.pump();
  await _io(t, 10);
}

/// Presses Send with the request work on the real event loop (real sockets).
Future<void> _send(WidgetTester t, [int ms = 600]) async {
  final c = t.widget<Composer>(find.byType(Composer));
  await t.runAsync(() async {
    c.onSend();
    await Future<void>.delayed(Duration(milliseconds: ms));
  });
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Real sockets for the fake engine below (the client is made once).
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    const dir = '$_flutterRoot/bin/cache/artifacts/material_fonts';
    await _loadFont('Geist', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Geist-$w.ttf']);
    await _loadFont('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
    final root = Directory('${Directory.systemTemp.path}/mark_slash_rootfs');
    if (root.existsSync()) root.deleteSync(recursive: true);
    root.createSync(recursive: true);
    WorkspaceService.debugHostRoot = root.path;
    final global = '${root.path}/root/.config/opencode/skills';
    _writeSkill(global, 'developer-kit', 'Developer kit: build, lint and release tooling for Flutter apps',
        '## Steps\n1. Run `flutter analyze` first.\n2. Fix gradle errors before touching Dart code.');
    _writeSkill(global, 'code-review', 'Review a diff for bugs, style and missing tests');
    _writeSkill(global, 'landing-page', 'Build a fast, responsive landing page');
    _writeSkill(global, 'seo-audit', 'Audit a site for search ranking problems');

    final ctrl = AgentController.instance;
    ctrl.commands = _cmds;
    final now = DateTime.now();
    ctrl.store.setSessions([
      OcSession(id: 's1', title: 'Repo setup', directory: '/root', updated: now),
      OcSession(id: 's2', title: 'New chat', directory: '/root', updated: now),
    ]);
    await CommandEchoes.load();
    await CommandEchoes.add('s1', 'init', 'focus on lib/');
    ctrl.store.setMessages('s1', [
      _u('s1', 'm1', [OcTextPart('m1t', 's1', 'm1', text: _initTemplate.replaceAll('\$ARGUMENTS', 'focus on lib/'))]),
      _a('s1', 'm2', 'Created AGENTS.md with the build, lint and test commands and the code style rules.'),
      _u('s1', 'm3', [
        OcTextPart('m3t', 's1', 'm3',
            text: 'Use the "developer-kit" skill (load it with the skill tool) for this.\n\nfix the gradle build'),
        OcTextPart('m3s', 's1', 'm3',
            text: '<mark-skill name="developer-kit">\n## Steps\n1. Run flutter analyze\n</mark-skill>', synthetic: true),
      ]),
      _a('s1', 'm4', 'Loaded the developer-kit skill. Running `flutter analyze` first, then the gradle build.'),
    ]);
    ctrl.store.setMessages('s2', []);
  });

  testWidgets('slash popup, filter, token', (t) async {
    await _phone(t);
    await _openChat(t, 's2');
    await _type(t, '/');
    expect(find.text('/init'), findsOneWidget);
    await _shot(t, 'slash_popup');

    await _type(t, '/s');
    expect(find.text('seo-audit'), findsOneWidget, reason: '"/s" must list skills');

    await _type(t, '/dev');
    expect(find.text('developer-kit'), findsOneWidget);
    expect(find.text('/init'), findsNothing);
    await _shot(t, 'slash_filter_dev');

    await _type(t, '/d');
    expect(find.text('developer-kit'), findsOneWidget);

    await _type(t, '/dev');
    await t.tap(find.text('developer-kit'));
    await t.pump();
    final ctl = t.widget<TextField>(_field).controller!;
    expect(ctl.text, 'skills/developer-kit ');
    expect(find.text('seo-audit'), findsNothing, reason: 'popup closes after a pick');
    await _type(t, 'skills/developer-kit fix the gradle build');
    expect(find.text('developer-kit'), findsNothing);
    await _shot(t, 'slash_token');

    // Space after no match closes it; Esc closes it.
    await _type(t, '/zzz ');
    expect(find.text('No matching commands or skills'), findsNothing);
    await _type(t, '/zz');
    expect(find.text('No matching commands or skills'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.text('No matching commands or skills'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('sent bubbles show only what was typed', (t) async {
    await _phone(t);
    await _openChat(t, 's1');
    expect(find.textContaining('Please analyze this codebase'), findsNothing);
    expect(find.textContaining('mark-skill'), findsNothing);
    await _shot(t, 'slash_sent');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a picked skill reaches the engine; a command goes to /command', (t) async {
    await _phone(t);
    HttpOverrides.global = null;
    final bodies = <String, Map<String, dynamic>>{};
    late HttpServer server;
    await t.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        if (req.method == 'POST') bodies[req.uri.path] = body.isEmpty ? {} : jsonDecode(body) as Map<String, dynamic>;
        req.response.headers.contentType = ContentType.json;
        if (req.uri.path == '/event') {
          // Stays open (no reconnect timers left behind by the test).
          req.response.headers.contentType = ContentType('text', 'event-stream');
          req.response.write(': ok\n\n');
          await req.response.flush();
          return;
        } else if (req.uri.path == '/session') {
          req.response.write(jsonEncode([
            {'id': 's2', 'title': 'New chat', 'directory': '/root', 'time': {'created': 1, 'updated': 1}},
          ]));
        } else if (req.uri.path == '/command') {
          req.response.write(jsonEncode([
            for (final c in AgentController.instance.commands.isEmpty ? _cmds : AgentController.instance.commands)
              {'name': c.name, 'description': c.description, 'template': c.template},
          ]));
        } else if (req.uri.path.endsWith('/prompt_async')) {
          req.response.statusCode = 204;
        } else if (req.uri.path.endsWith('/command')) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          req.response.write('{}');
        } else {
          req.response.write(req.uri.path.contains('status') ? '{}' : '[]');
        }
        await req.response.close();
      });
    });
    final ctrl = AgentController.instance;
    ctrl.client.baseUrl = 'http://127.0.0.1:${server.port}';
    ctrl.server.debugSet(ServerStatus.running);
    await _openChat(t, 's2');
    await _type(t, 'skills/developer-kit fix the gradle build');
    await _send(t);
    await _io(t, 30);
    final prompt = bodies['/session/s2/prompt_async'];
    expect(prompt, isNotNull);
    final parts = (prompt!['parts'] as List).cast<Map<String, dynamic>>();
    // ignore: avoid_print
    print('PROMPT PARTS: ${const JsonEncoder.withIndent('  ').convert(parts)}');
    expect(parts.first['text'], contains('Use the "developer-kit" skill'));
    expect(parts.any((p) => p['synthetic'] == true && (p['text'] as String).contains('Fix gradle errors')), isTrue);

    await _type(t, '/review src/');
    await _send(t, 100);
    await _io(t, 2);
    await _shot(t, 'slash_sent_pending_command');
    await _io(t, 20);
    final cmd = bodies['/session/s2/command'];
    // ignore: avoid_print
    print('COMMAND BODY: $cmd');
    expect(cmd?['command'], 'review');
    expect(cmd?['arguments'], 'src/');
    ctrl.server.debugSet(ServerStatus.stopped);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 31));
  });
}
