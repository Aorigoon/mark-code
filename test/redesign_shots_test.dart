// Screens from the projects redesign (splash, projects list, inside a
// project, project settings from a long press, the instructions sheet, the
// memories viewer, the files page, a folder opened inline, a file opened in
// place). Writes test/goldens/r*.png:
//   flutter test --update-goldens test/redesign_shots_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/features/projects/project_service.dart';
import 'package:termoox/features/shell/home_shell.dart';
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/features/splash/splash_screen.dart';
import 'package:termoox/features/connectors/connectors_screen.dart';
import 'package:termoox/features/projects/clone_repo_screen.dart';
import 'package:termoox/services/opencode/models/models.dart';
import 'package:termoox/services/workspace_service.dart';
import 'package:termoox/features/agent/chat_view.dart';
import 'package:termoox/features/agent/composer/attachment.dart';
import 'package:termoox/features/agent/composer/attachment_preview.dart';
import 'package:termoox/features/agent/widgets/message_view.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:termoox/features/agent/widgets/slash_command_sheet.dart';
import 'package:termoox/features/connectors/custom_accounts.dart';
import 'package:termoox/features/secrets/secret_card.dart';
import 'package:termoox/features/skills/skills_screen.dart';
import 'package:termoox/services/secrets/secret_store.dart';

const _flutterRoot = '/workspace/work/sdk/flutter';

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
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
}

/// Lets real file IO started inside the test finish.
Future<void> _io(WidgetTester t, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 16));
  }
}

Future<void> _precache(WidgetTester t) async {
  final ctx = t.element(find.byType(MaterialApp));
  await t.runAsync(() => precacheImage(const AssetImage('assets/mascot/mui.png'), ctx));
}

final _project = Project('flowlance', '/root/projects/flowlance', DateTime.now());

/// A small Flutter-like project on disk for the files page.
String _makeDemoProject() {
  final root = Directory('${Directory.systemTemp.path}/mui_demo_flowlance');
  if (root.existsSync()) root.deleteSync(recursive: true);
  void put(String rel, String body) => File('${root.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(body);
  put('lib/main.dart', _mainDart);
  put('lib/src/components/button.dart', 'class Button {}\n');
  put('lib/src/components/card.dart', 'class Card {}\n');
  put('lib/src/app.dart', 'class App {}\n');
  put('assets/logo.txt', 'logo\n');
  put('test/widget_test.dart', 'void main() {}\n');
  put('pubspec.yaml', 'name: flowlance\n');
  put('README.md', '# Flowlance\n');
  put('AGENTS.md', '# Flowlance\n');
  put('.gitignore', 'build/\n');
  put('.mui/memories.md', _memories);
  return root.path;
}

const _memories = '''## About
Flowlance: a Flutter invoicing app for freelancers. Stack: Flutter, Riverpod, Supabase.

## File layout
- `lib/main.dart`: entry point
- `lib/src/components/`: shared widgets (button, card)

## Decisions
- Riverpod over Provider: simpler testing.

## Progress log
- 2026-10-12: Fixed the login bug (token refresh on resume).
- 2026-10-13: Started the invoices page: list and empty state.

## Next steps
- Invoice detail screen with PDF export.
''';

const _mainDart = '''import 'package:flutter/material.dart';

/// Entry point of the demo app.
void main() {
  runApp(const DemoApp()); // start
}

class DemoApp extends StatelessWidget {
  const DemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final greeting = 'Hello from Mui, this line is long enough to scroll sideways on a phone screen';
    return MaterialApp(home: Text(greeting, textScaleFactor: 1.5));
  }
}
''';

OcMessageEntry _u(String sid, String id, String text) =>
    OcMessageEntry(OcMessage(id: id, sessionId: sid, role: 'user'), [OcTextPart('${id}p', sid, id, text: text)]);

OcMessageEntry _a(String sid, String id, List<OcPart> parts, {String? error, String? errorName, bool done = true}) {
  final now = DateTime.now();
  return OcMessageEntry(
    OcMessage(
      id: id,
      sessionId: sid,
      role: 'assistant',
      created: now.subtract(const Duration(seconds: 74)),
      completed: done ? now : null,
      error: error,
      errorName: errorName,
    ),
    parts,
  );
}

OcToolPart _tool(String sid, String mid, String id, String tool, Map<String, Object?> input,
        {ToolStatus status = ToolStatus.completed, Map<String, Object?> metadata = const {}}) =>
    OcToolPart(id, sid, mid, callId: 'call-$id', tool: tool, status: status, input: input, metadata: metadata);

const _subPrompt = 'Find every place the invoice total is computed in lib/ and list the files, '
    'with one line on what each does. Do not edit anything.';

/// Chats for the stop/error notices and the sub agent page.
void _seedChats() {
  final store = AgentController.instance.store;
  // c1: a stopped reply, then a reply that failed.
  store.setMessages('c1', [
    _u('c1', 'm1', 'Add a dark mode toggle to the settings page'),
    _a('c1', 'm2', [
      _tool('c1', 'm2', 'k1', 'read', {'filePath': '/root/projects/flowlance/lib/settings.dart'}),
      _tool('c1', 'm2', 'k2', 'edit', {'filePath': '/root/projects/flowlance/lib/settings.dart'}),
      OcTextPart('t1', 'c1', 'm2', text: 'I added the toggle and started wiring it to the theme'),
    ], error: 'The operation was aborted.', errorName: 'MessageAbortedError'),
    _u('c1', 'm3', 'Keep going'),
    _a('c1', 'm4', [], error: 'Rate limit reached for this model. Try again in a minute.', errorName: 'APIError'),
  ]);
  // c2 and p1: the main agent runs a sub agent.
  for (final sid in ['c2', 'p1']) {
    store.setMessages(sid, [
      _u(sid, '${sid}m1', 'Where do we compute invoice totals?'),
      _a(sid, '${sid}m2', [
        _tool(sid, '${sid}m2', '${sid}k1', 'task',
            {'description': 'Find invoice total code', 'subagent_type': 'general', 'prompt': _subPrompt},
            status: ToolStatus.running, metadata: {'sessionId': '$sid-sub'}),
      ], done: false),
    ]);
    store.setMessages('$sid-sub', [
      _u('$sid-sub', '${sid}s1', _subPrompt),
      _a('$sid-sub', '${sid}s2', [
        OcReasoningPart('${sid}r1', '$sid-sub', '${sid}s2',
            text: 'I should search lib/ for "total" and read the invoice model.', done: true),
        _tool('$sid-sub', '${sid}s2', '${sid}g1', 'grep', {'pattern': 'total', 'path': 'lib'}),
        _tool('$sid-sub', '${sid}s2', '${sid}g2', 'read', {'filePath': '/root/projects/flowlance/lib/src/invoice.dart'}),
        _tool('$sid-sub', '${sid}s2', '${sid}g3', 'read', {'filePath': '/root/projects/flowlance/lib/src/invoice_list.dart'},
            status: ToolStatus.running),
      ], done: false),
    ]);
  }
  store.setStatuses({
    'c2': OcSessionStatus.busy,
    'c2-sub': OcSessionStatus.busy,
    'p1': OcSessionStatus.busy,
    'p1-sub': OcSessionStatus.busy,
    'c4': OcSessionStatus.busy,
    'c4-sub1': OcSessionStatus.busy,
    'c4-sub2': OcSessionStatus.busy,
  });
  _seedAttachmentChats();
}


// ------------------------------------------------------------- attachments

final _fx = '${Directory.current.path}/test/fixtures';
String _dataUrl(String file) => 'data:image/jpeg;base64,${base64Encode(File('$_fx/$file').readAsBytesSync())}';

/// Host folder standing in for the rootfs: holds an uploaded workspace image.
String _makeWorkspace() {
  final root = Directory('${Directory.systemTemp.path}/mui_demo_rootfs');
  if (root.existsSync()) root.deleteSync(recursive: true);
  final up = Directory('${root.path}/root/workspace/uploads')..createSync(recursive: true);
  File('$_fx/photo_hills.jpg').copySync('${up.path}/hills.jpg');
  return root.path;
}

/// c3: user messages with an inline photo, then two photos (one inline, one a
/// workspace file), a workspace video and a PDF. c4: two sub agents + tasks.
void _seedAttachmentChats() {
  final store = AgentController.instance.store;
  store.setMessages('c3', [
    OcMessageEntry(OcMessage(id: 'u31', sessionId: 'c3', role: 'user'), [
      OcTextPart('u31t', 'c3', 'u31', text: 'Can you make this the hero image on the landing page?'),
      OcFilePart('u31f', 'c3', 'u31', mime: 'image/jpeg', url: _dataUrl('photo_sunset.jpg'), filename: 'sunset.jpg'),
    ]),
    _a('c3', 'a32', [
      OcTextPart('a32t', 'c3', 'a32', text: 'Done. The sunset photo is now the hero background, cropped to 16:9 with a soft dark overlay so the headline stays readable.'),
    ]),
    OcMessageEntry(OcMessage(id: 'u33', sessionId: 'c3', role: 'user'), [
      OcTextPart('u33t', 'c3', 'u33',
          text: 'Use these two in the gallery. The recording shows the scroll effect I want, the brief has the copy.'
              '\n\nAttached workspace files:\n- /root/workspace/uploads/screen-recording.mp4\n- /root/workspace/uploads/brief.pdf'),
      OcFilePart('u33f1', 'c3', 'u33', mime: 'image/jpeg', url: _dataUrl('photo_lake.jpg'), filename: 'lake.jpg'),
      OcFilePart('u33f2', 'c3', 'u33', mime: 'image/jpeg', url: 'file:///root/workspace/uploads/hills.jpg', filename: 'hills.jpg'),
    ]),
  ]);
  final todos = [
    {'content': 'Read the invoice model', 'status': 'completed'},
    {'content': 'Add the PDF renderer', 'status': 'completed'},
    {'content': 'Wire the Export button', 'status': 'completed'},
    {'content': 'Write the export tests', 'status': 'in_progress'},
    {'content': 'Update the README', 'status': 'pending'},
  ];
  store.setMessages('c4', [
    _u('c4', 'u41', 'Add PDF export to invoices, with tests'),
    _a('c4', 'a42', [
      _tool('c4', 'a42', 'td1', 'todowrite', {'todos': todos}),
      _tool('c4', 'a42', 'k41', 'task',
          {'description': 'Check the PDF fonts', 'subagent_type': 'explore', 'prompt': 'Find the fonts the PDF uses'},
          metadata: {'sessionId': 'c4-sub0'}),
      _tool('c4', 'a42', 'k42', 'task',
          {'description': 'Write invoice export tests', 'subagent_type': 'general', 'prompt': 'Write tests for export'},
          status: ToolStatus.running, metadata: {'sessionId': 'c4-sub1'}),
      _tool('c4', 'a42', 'k43', 'task',
          {'description': 'Update the README section', 'subagent_type': 'general', 'prompt': 'Document export'},
          status: ToolStatus.running, metadata: {'sessionId': 'c4-sub2'}),
    ], done: false),
  ]);
}

Future<void> _precacheFiles(WidgetTester t, List<ImageProvider> images) async {
  final ctx = t.element(find.byType(MaterialApp));
  await t.runAsync(() async {
    for (final i in images) {
      await precacheImage(i, ctx);
    }
  });
}

Future<void> _openChat(WidgetTester t, String sid) async {
  await t.runAsync(() async {
    await t.pumpWidget(_app(HomeShell(autoInit: false, initialSessionId: sid)));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    const dir = '$_flutterRoot/bin/cache/artifacts/material_fonts';
    await _loadFont('Geist', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Geist-$w.ttf']);
    await _loadFont('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
    await _loadFont('monospace', ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf']);
    ProjectService.debugProjects = [
      _project,
      Project('project-20261013-150000', '/root/projects/project-20261013-150000', DateTime.now()),
      Project('portfolio-site', '/root/projects/portfolio-site', DateTime.now()),
    ];
    ProjectService.debugHostDir = _makeDemoProject();
    WorkspaceService.debugHostRoot = _makeWorkspace();
    final now = DateTime.now();
    AgentController.instance.store.setSessions([
      OcSession(id: 'p1', title: 'Fix the login bug', directory: '/root/projects/flowlance', updated: now),
      OcSession(id: 'p2', title: 'Add invoices page', directory: '/root/projects/flowlance',
          updated: now.subtract(const Duration(hours: 5))),
      OcSession(id: 'c1', title: 'Dark mode toggle', directory: '/root', updated: now),
      OcSession(id: 'c2', title: 'Invoice totals', directory: '/root', updated: now),
      OcSession(id: 'c3', title: 'Landing page photos', directory: '/root', updated: now),
      OcSession(id: 'c4', title: 'Invoice export', directory: '/root', updated: now),
    ]);
    _seedChats();
  });

  testWidgets('r1 splash', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(const SplashGate(child: SizedBox())));
    await _precache(t);
    await t.pump(const Duration(milliseconds: 2400));
    await _shot(t, 'r1_splash');
    await t.pump(const Duration(seconds: 8));
  });

  testWidgets('r2 projects list', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(const HomeShell(autoInit: false, initialTab: 1)));
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, 'r2_projects_list');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('r3 inside project, settings, instructions, memories', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false, initialTab: 1)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump(const Duration(milliseconds: 300));
    await _shot(t, 'r2b_projects_list');
    await t.longPress(find.text('flowlance'));
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, 'r4_project_settings');
    await t.tap(find.text('Instructions'));
    await _io(t);
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, 'r4b_instructions');
    await t.tapAt(const Offset(200, 60));
    await t.pump(const Duration(milliseconds: 500));
    await t.longPress(find.text('flowlance'));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Memories'));
    await _io(t);
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, 'r4c_memories');
    await t.tap(find.byTooltip('Back'));
    await t.pump(const Duration(milliseconds: 500));
    final mem = File('${ProjectService.debugHostDir}/.mui/memories.md');
    final keep = mem.readAsStringSync();
    mem.deleteSync();
    await t.longPress(find.text('flowlance'));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Memories'));
    await _io(t);
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, 'r4d_memories_empty');
    mem.writeAsStringSync(keep);
    await t.tap(find.byTooltip('Back'));
    await t.pump(const Duration(milliseconds: 500));
    HomeShellState.current!.openProject(_project);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, 'r3_project_inside');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('r5 files page, folder, file', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false, initialTab: 1)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump(const Duration(milliseconds: 300));
    HomeShellState.current!.openProject(_project);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.byTooltip('Project files'));
    // Let the folder listing (real IO) finish.
    await _io(t);
    await _shot(t, 'r5_files_opening');
    await t.pump(const Duration(milliseconds: 900));
    await _shot(t, 'r6_files_page');
    await t.tap(find.text('lib/', findRichText: true));
    await _io(t, 6);
    await t.tap(find.text('src/', findRichText: true));
    await _io(t, 6);
    await t.tap(find.text('components/', findRichText: true));
    await _io(t, 6);
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, 'r7_folder_open');
    await t.tap(find.text('main.dart', findRichText: true));
    await _io(t);
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, 'r8_file_view');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('r9 stopped and error notices in the chat', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false, initialSessionId: 'c1')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, 'r9_chat_stopped_error');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('r10 sub agent page from the Chat tab', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false, initialSessionId: 'c2')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, 'r10a_chat_with_sub_agent');
    await t.tap(find.textContaining('Sub agent is working'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 150));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/r10b_sub_agent_opening.png'));
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, 'r10c_sub_agent_page');
    expect(find.byTooltip('Back'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byTooltip('Back to chats'), findsOneWidget);
    await _shot(t, 'r10d_sub_agent_closed');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('r11 sub agent page in a project chat', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false, initialTab: 1)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump(const Duration(milliseconds: 300));
    HomeShellState.current!.openProject(_project, sessionId: 'p1');
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.textContaining('Sub agent is working'));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, 'r11_sub_agent_project');
    // Android back closes the page.
    await t.binding.handlePopRoute();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byTooltip('Back to project'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('r12 accounts page, All tab', (t) async {
    await _phone(t);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const ConnectorsScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await _io(t);
    await _shot(t, 'r12_accounts_all');
    await t.tap(find.text('MCP servers').first);
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, 'r12b_accounts_mcp');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('a1 composer attachments uploading, then ready', (t) async {
    await _phone(t);
    final photo = Attachment.pending(name: 'IMG_2041.jpg', size: 3400000)
      ..hostPath = '$_fx/photo_sunset.jpg'
      ..debugSet(AttachmentStatus.loading, progress: 0.37);
    final video = Attachment.pending(name: 'screen-recording.mp4', size: 48000000)
      ..duration = const Duration(seconds: 42)
      ..debugSet(AttachmentStatus.loading, progress: 0.62);
    final pdf = Attachment.pending(name: 'invoice-q3.pdf', size: 2400000)..debugSet(AttachmentStatus.loading, progress: 0.18);
    final done = Attachment.inline(
        name: 'hills.jpg', mime: 'image/jpeg', bytes: File('$_fx/photo_hills.jpg').readAsBytesSync());
    final failed = Attachment.pending(name: 'design-notes.md');
    await t.runAsync(() => failed.run((_) async => throw const FileSystemException('Permission denied')));
    ChatView.pendingAttachments.addAll([photo, video, failed, done, pdf]);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _precacheFiles(t, [FileImage(File('$_fx/photo_sunset.jpg')), MemoryImage(done.bytes!)]);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('37%'), findsOneWidget);
    expect(find.text('Failed · Retry'), findsOneWidget);
    await _shot(t, 'a1_composer_uploading');
    // Everything finishes: the rings go away and Send turns on.
    photo
      ..bytes = File('$_fx/photo_sunset.jpg').readAsBytesSync()
      ..debugSet(AttachmentStatus.ready, progress: 1);
    video
      ..guestPath = '/root/workspace/uploads/screen-recording.mp4'
      ..debugSet(AttachmentStatus.ready, progress: 1);
    pdf.debugSet(AttachmentStatus.ready, progress: 1);
    failed.debugSet(AttachmentStatus.ready);
    await _precacheFiles(t, [MemoryImage(photo.bytes!)]);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('37%'), findsNothing);
    await _shot(t, 'a2_composer_ready');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('a3 sent messages show their photos, video and files', (t) async {
    await _phone(t);
    // Decode the photos first (image decoding needs real async).
    await t.pumpWidget(_app(const SizedBox()));
    await _precacheFiles(t, [
      MemoryImage(decodeDataUrl(_dataUrl('photo_sunset.jpg'), key: 'u31f')!),
      MemoryImage(decodeDataUrl(_dataUrl('photo_lake.jpg'), key: 'u33f1')!),
      FileImage(File('${WorkspaceService.debugHostRoot}/root/workspace/uploads/hills.jpg')),
    ]);
    await _openChat(t, 'c3');
    await _io(t);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Attached workspace files'), findsNothing);
    expect(find.text('brief.pdf'), findsOneWidget);
    await _shot(t, 'a3_chat_sent_images');
    // Tap the first photo: full-screen viewer.
    await t.tap(find.byType(Hero).first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await _shot(t, 'a4_image_viewer');
    await t.tap(find.byTooltip('Close'));
    await t.pump(const Duration(milliseconds: 400));
    await t.drag(find.descendant(of: find.byType(ChatView), matching: find.byType(ListView)).first, const Offset(0, -3000));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, 'a3c_chat_sent_files');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('a3b pending message: sending, then failed', (t) async {
    await _phone(t);
    final sunset = File('$_fx/photo_sunset.jpg').readAsBytesSync();
    final lake = File('$_fx/photo_lake.jpg').readAsBytesSync();
    final a1 = Attachment.inline(name: 'sunset.jpg', mime: 'image/jpeg', bytes: sunset);
    final a2 = Attachment.inline(name: 'lake.jpg', mime: 'image/jpeg', bytes: lake);
    final v = Attachment.workspace(name: 'clip.mp4', guestPath: '/root/workspace/uploads/clip.mp4');
    final f = Attachment.inline(name: 'notes.txt', mime: 'text/plain', bytes: utf8.encode('hi'));
    await t.pumpWidget(_app(const SizedBox()));
    await _precacheFiles(t, [MemoryImage(sunset), MemoryImage(lake)]);
    await t.pumpWidget(_app(Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12), children: [
          UserBubble(text: 'Sending: two photos', files: [BubbleFile.of(a1), BubbleFile.of(a2)], sendState: SendState.sending),
          UserBubble(text: 'Sending: a video and a file', files: [BubbleFile.of(v), BubbleFile.of(f)], sendState: SendState.sending),
          UserBubble(text: 'This one could not be sent', files: [BubbleFile.of(a1)], sendState: SendState.failed, onRetry: () {}),
        ]),
      ),
    )));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Retry'), findsOneWidget);
    await _shot(t, 'a3b_sent_states');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a5 one chip for agents and tasks, and its popup', (t) async {
    await _phone(t);
    await _openChat(t, 'c4');
    expect(find.text('2 agents'), findsOneWidget);
    expect(find.text(' · 3/5'), findsOneWidget);
    await _shot(t, 'a5_activity_chip');
    await t.tap(find.text('2 agents'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Agents'), findsOneWidget);
    expect(find.text('Tasks'), findsOneWidget);
    await _shot(t, 'a5b_activity_popup');
    // A row opens the sub agent's page.
    await t.tap(find.text('Write invoice export tests').last);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('Agents'), findsNothing);
    await _shot(t, 'a5c_agent_page_from_chip');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  // ------------------------------------------------------------ skills

  testWidgets('s1 slash popup: project skills, and a new skill shows on reopen', (t) async {
    await _phone(t);
    _seedSkills();
    Future<void> open() async {
      List<SlashItem> items = const [];
      await t.runAsync(() async {
        items = await loadSlashItems(directory: '/root/projects/flowlance');
      });
      await t.pumpWidget(_app(Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SlashPopup(items: filterSlashItems(items, ''), onPick: (_) {}),
          ),
        ),
      )));
      await t.pump(const Duration(milliseconds: 400));
    }

    await open();
    expect(find.text('invoice-style'), findsOneWidget);
    expect(find.text('Project'), findsOneWidget);
    expect(find.text('release-notes'), findsNothing);
    await _shot(t, 's1_slash_project_skills');
    // The AI writes a new global skill while the app runs.
    _writeSkill('${WorkspaceService.debugHostRoot}/root/.config/opencode/skills', 'release-notes',
        'Write release notes from the git log since the last tag');
    await open();
    await t.drag(find.byType(ListView).first, const Offset(0, -2000));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('release-notes'), findsOneWidget);
    await _shot(t, 's1b_slash_new_skill');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('s2 skills screen groups project skills', (t) async {
    await _phone(t);
    _seedSkills();
    await t.runAsync(() async {
      await t.pumpWidget(_app(const SkillsScreen(directory: '/root/projects/flowlance')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await _io(t, 20);
    expect(find.text('flowlance · this project'), findsOneWidget);
    expect(find.text('portfolio-site'), findsOneWidget);
    await t.drag(find.byType(ListView).first, const Offset(0, -700));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, 's2_skills_grouped');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  // ------------------------------------------------------ custom accounts

  testWidgets('b1 secret box with app registers a custom account', (t) async {
    await _phone(t);
    final part = _tool('b1', 'mb1', 'sec1', 'request_secret', {
      'name': 'YOUTUBE_API_KEY',
      'label': 'YouTube API key',
      'help': 'console.cloud.google.com > APIs & Services > Credentials',
      'app': 'YouTube',
      'domain': 'youtube.com',
    });
    await t.runAsync(() => SecretStore.instance.load());
    await t.pumpWidget(_app(Scaffold(
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 80, 20, 20), children: [SecretRequestCard(part: part)]),
    )));
    await t.tap(find.text('Add secret'));
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byType(TextField), 'AIzaSyDemoKey-1234567890');
    await _shot(t, 'b1_secret_box_app');
    await t.tap(find.text('Save'));
    await _io(t, 30);
    final acct = CustomAccountStore.instance.byName('YouTube');
    expect(acct, isNotNull);
    expect(acct!.domain, 'youtube.com');
    expect(acct.envVars, ['YOUTUBE_API_KEY']);
    final env = File('${WorkspaceService.debugHostRoot}/root/.mui/secrets.env').readAsStringSync();
    expect(env.contains('export YOUTUBE_API_KEY='), isTrue);
    expect(find.textContaining('YouTube is in Accounts'), findsOneWidget);
    await _shot(t, 'b1b_secret_box_saved');
    // A built-in connector name never becomes a custom account.
    expect(await t.runAsync(() => CustomAccountStore.instance.register(name: 'Stripe', envVars: ['STRIPE_KEY'])), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('b2 accounts page shows custom apps, sheet, update key, remove', (t) async {
    await _phone(t);
    final logo = File('${Directory.systemTemp.path}/mui_logo_youtube.com.png');
    File('$_fx/yt_google.png').copySync(logo.path);
    await t.runAsync(() => SecretStore.instance.save('NOTION_API_KEY', 'secret_demo_notion_123456'));
    final now = DateTime.now();
    CustomAccountStore.instance.debugSet([
      CustomAccount(name: 'YouTube', domain: 'youtube.com', envVars: ['YOUTUBE_API_KEY'], added: now, logoPath: logo.path),
      CustomAccount(
          name: 'Notion API', domain: 'notion.so', envVars: ['NOTION_API_KEY'], added: now.subtract(const Duration(hours: 1))),
      // Shadowed by the built-in Stripe connector: never listed.
      CustomAccount(name: 'Stripe', domain: 'stripe.com', envVars: ['STRIPE_KEY'], added: now),
    ]);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const ConnectorsScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await _precacheFiles(t, [FileImage(logo)]);
    await _io(t);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('Notion API'), findsOneWidget);
    await _shot(t, 'b2_accounts_custom_all');
    await t.tap(find.text('Apps').first);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('YouTube'), findsOneWidget);
    await _shot(t, 'b2b_accounts_custom_apps');
    await t.tap(find.text('MCP servers').first);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('YouTube'), findsNothing);
    await t.tap(find.text('All').first);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('YouTube'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text(r'$YOUTUBE_API_KEY'), findsOneWidget);
    expect(find.textContaining('AIzaSy'), findsNothing);
    await _shot(t, 'b3_custom_account_sheet');
    await t.tap(find.text('Update key'));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('YouTube key'), findsOneWidget);
    await _shot(t, 'b3b_update_key');
    Navigator.of(t.element(find.text('YouTube key'))).pop();
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('YouTube key'), findsNothing);
    await t.tap(find.text('YouTube'));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.runAsync(() async {
      await t.tap(find.text('Remove'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await _io(t, 10);
    expect(CustomAccountStore.instance.byName('YouTube'), isNull);
    expect(SecretStore.instance.has('YOUTUBE_API_KEY'), isFalse);
    final env = File('${WorkspaceService.debugHostRoot}/root/.mui/secrets.env').readAsStringSync();
    expect(env.contains('YOUTUBE_API_KEY'), isFalse);
    expect(find.text('YouTube'), findsNothing);
    await _shot(t, 'b3c_after_remove');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  // ------------------------------------------------------------ composer

  testWidgets('a6 composer with 7 attachments stays inside the box', (t) async {
    await _phone(t);
    Attachment img(String f, String n) =>
        Attachment.inline(name: n, mime: 'image/jpeg', bytes: File('$_fx/$f').readAsBytesSync());
    final imgs = [
      img('photo_sunset.jpg', 'sunset.jpg'),
      img('photo_hills.jpg', 'hills.jpg'),
      img('photo_lake.jpg', 'lake.jpg'),
      img('photo_sunset.jpg', 'sunset-2.jpg'),
    ];
    final video = Attachment.workspace(
        name: 'demo.mp4', guestPath: '/root/workspace/uploads/demo.mp4', mime: 'video/mp4', size: 9000000)
      ..duration = const Duration(seconds: 18);
    final pdf = Attachment.workspace(
        name: 'brief.pdf', guestPath: '/root/workspace/uploads/brief.pdf', mime: 'application/pdf', size: 240000);
    final md = Attachment.workspace(
        name: 'notes.md', guestPath: '/root/workspace/uploads/notes.md', mime: 'text/markdown', size: 4000);
    ChatView.pendingAttachments.addAll([...imgs.take(2), video, imgs[2], pdf, imgs[3], md]);
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _precacheFiles(t, [for (final i in imgs) MemoryImage(i.bytes!)]);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final list = find.byKey(const ValueKey('composer-attachments'));
    expect(list, findsOneWidget);
    // The row never reaches past the inner box.
    final box = t.getRect(list);
    final screenW = t.view.physicalSize.width / t.view.devicePixelRatio;
    expect(box.left, greaterThanOrEqualTo(16 + 12));
    expect(box.right, lessThanOrEqualTo(screenW - 16 - 12));
    await _shot(t, 'a6_composer_many');
    await t.drag(list, const Offset(-900, 0));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, 'a6b_composer_many_scrolled');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  // ------------------------------------------------------- v1.16 navigation

  testWidgets('n1 clone page in place, search and progress', (t) async {
    await _phone(t);
    CloneRepoScreen.debugRepos = const [
      CloneRepo('aorigoon/flowlance', 'flowlance', 'https://github.com/aorigoon/flowlance.git', true, 'Freelance app', null),
      CloneRepo('aorigoon/prombify', 'prombify', 'https://github.com/aorigoon/prombify.git', false, 'Prompt tools', null),
    ];
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false, initialTab: 1)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump(const Duration(milliseconds: 300));
    HomeShellState.current!.openClone();
    await _io(t, 6);
    await _shot(t, 'n1_clone_page');
    await t.enterText(find.byType(TextField).last, 'vercel/next.js');
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, 'n2_clone_url');
    await t.pumpWidget(const SizedBox());
    CloneRepoScreen.debugProgress = 0.42;
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false, initialTab: 1)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump(const Duration(milliseconds: 300));
    HomeShellState.current!.openClone();
    await _io(t, 6);
    await _shot(t, 'n2b_clone_progress');
    CloneRepoScreen.debugProgress = null;
    CloneRepoScreen.debugRepos = null;
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('n3 chat list search filters in place', (t) async {
    await _phone(t);
    ChatView.pendingAttachments.clear();
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, 'n3_chat_list_search');
    await t.enterText(find.byType(TextField).last, 'dark');
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, 'n3b_chat_list_filtered');
    await t.enterText(find.byType(TextField).last, 'zzzz');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('No chats found'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('a7 the app opens on the chat list', (t) async {
    await _phone(t);
    ChatView.pendingAttachments.clear();
    await t.runAsync(() async {
      await t.pumpWidget(_app(const HomeShell(autoInit: false)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _precache(t);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ChatView), findsNothing);
    expect(find.text('Dark mode toggle'), findsOneWidget);
    await _shot(t, 'a7_launch_chat_list');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  // ------------------------------------------------------- activity chip

  testWidgets('c1 activity chip: Hide, comes back for new work, empty todowrite hides tasks', (t) async {
    await _phone(t);
    final store = AgentController.instance.store;
    final base = store.messages('c4');
    await _openChat(t, 'c4');
    expect(find.text('2 agents'), findsOneWidget);
    await t.tap(find.text('2 agents'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Hide'), findsOneWidget);
    await _shot(t, 'c1_activity_popup_hide');
    await t.tap(find.text('Hide'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('2 agents'), findsNothing);
    await _shot(t, 'c1b_chip_hidden');
    // A status update of the same work keeps it hidden...
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('2 agents'), findsNothing);
    // ...a new agent brings it back.
    store.setMessages('c4', [
      ...base,
      _a('c4', 'a43', [
        _tool('c4', 'a43', 'k44', 'task', {'description': 'Check the README', 'subagent_type': 'general', 'prompt': 'x'},
            status: ToolStatus.running, metadata: {'sessionId': 'c4-sub3'}),
      ], done: false),
    ]);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('3 agents'), findsOneWidget);
    // An empty todowrite clears the tasks: with no agent running the chip goes.
    store.setMessages('c5', [
      _u('c5', 'u51', 'Plan the docs'),
      _a('c5', 'a52', [
        _tool('c5', 'a52', 'td51', 'todowrite', {
          'todos': [
            {'content': 'Outline', 'status': 'in_progress'},
            {'content': 'Write', 'status': 'pending'},
          ]
        }),
      ]),
      _u('c5', 'u53', 'Hide the tasks'),
      _a('c5', 'a54', [_tool('c5', 'a54', 'td52', 'todowrite', {'todos': <Object>[]})]),
    ]);
    store.setStatuses({...{'c5': OcSessionStatus.busy}});
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
    // Control: with only the first list, the Tasks chip shows.
    final full = store.messages('c5');
    store.setMessages('c5', full.take(2).toList());
    await _openChat(t, 'c5');
    expect(find.text('Tasks'), findsOneWidget);
    store.setMessages('c5', full);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Hide the tasks'), findsOneWidget);
    expect(find.text('Tasks'), findsNothing);
    expect(find.textContaining('0/2'), findsNothing);
    await _shot(t, 'c1c_empty_todowrite');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}

void _writeSkill(String dir, String name, String description) {
  File('$dir/$name/SKILL.md')
    ..createSync(recursive: true)
    ..writeAsStringSync('---\nname: $name\ndescription: $description\n---\nInstructions.\n');
}

/// Global skills in the fake home, and project-local ones in two projects.
void _seedSkills() {
  final root = WorkspaceService.debugHostRoot!;
  final global = '$root/root/.config/opencode/skills';
  final rel = Directory('$global/release-notes');
  if (rel.existsSync()) rel.deleteSync(recursive: true);
  _writeSkill(global, 'code-review', 'Review a diff for bugs, style and missing tests');
  _writeSkill(global, 'landing-page', 'Build a fast, responsive landing page');
  _writeSkill('$root/root/projects/flowlance/.opencode/skills', 'invoice-style',
      'Flowlance invoice layout, colors and PDF rules');
  _writeSkill('$root/root/projects/portfolio-site/.opencode/skills', 'deploy-pages',
      'Deploy the portfolio to Cloudflare Pages');
}
