// Smoked glass sheets + the Skills page bottom bar. Writes PNGs into
// /workspace/work/mark-shots/:
//   flutter test --update-goldens test/mark_sheet_shots_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/widgets/simple_sheet.dart';
import 'package:termoox/features/skills/skills_screen.dart';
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

void _writeSkill(String dir, String name, String description) {
  File('$dir/$name/SKILL.md')
    ..createSync(recursive: true)
    ..writeAsStringSync('---\nname: $name\ndescription: $description\n---\nInstructions.\n');
}

Future<void> _openSkills(WidgetTester t) async {
  await t.runAsync(() async {
    await t.pumpWidget(_app(const SkillsScreen(directory: '/root/projects/flowlance')));
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await _io(t, 20);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    const dir = '$_flutterRoot/bin/cache/artifacts/material_fonts';
    await _loadFont('Geist', [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Geist-$w.ttf']);
    await _loadFont('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
    final root = Directory('${Directory.systemTemp.path}/mark_sheet_rootfs');
    if (root.existsSync()) root.deleteSync(recursive: true);
    root.createSync(recursive: true);
    WorkspaceService.debugHostRoot = root.path;
    final global = '${root.path}/root/.config/opencode/skills';
    _writeSkill(global, 'code-review', 'Review a diff for bugs, style and missing tests');
    _writeSkill(global, 'landing-page', 'Build a fast, responsive landing page');
    _writeSkill('${root.path}/root/projects/flowlance/.opencode/skills', 'invoice-style',
        'Flowlance invoice layout, colors and PDF rules');
    _writeSkill('${root.path}/root/projects/portfolio-site/.opencode/skills', 'deploy-pages',
        'Deploy the portfolio to Cloudflare Pages');
  });

  testWidgets('skills page with search + add bar', (t) async {
    await _phone(t);
    await _openSkills(t);
    expect(find.text('Search skills'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    await _shot(t, 'k1_skills_page');

    await t.enterText(find.byType(TextField), 'deploy');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('cloudflare-deploy'), findsOneWidget);
    expect(find.text('code-review'), findsNothing);
    await _shot(t, 'k2_skills_filtered');

    await t.enterText(find.byType(TextField), 'zzzz');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('No skills found'), findsOneWidget);
    await _shot(t, 'k3_skills_none');

    await t.enterText(find.byType(TextField), '');
    await t.pump(const Duration(milliseconds: 300));
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Add'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Write a skill'), findsOneWidget);
    expect(find.text('Import from GitHub'), findsOneWidget);
    await _shot(t, 'k4_add_sheet');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('simple sheet over the skills page', (t) async {
    await _phone(t);
    await _openSkills(t);
    final ctx = t.element(find.text('Search skills'));
    showSimpleSheet(ctx, title: 'code-review', rows: ['Rename', 'Duplicate', 'Share', 'Delete'], danger: {'Delete'});
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, 'k5_simple_sheet');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
