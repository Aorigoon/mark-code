// Desktop layout screenshot: renders HomeShell at 1440x900 with the ZCode
// project-tree sidebar (projects with nested task rows) and writes
// test/goldens/desktop_home.png.
// Run: flutter test --update-goldens test/desktop_shot_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/features/projects/project_service.dart';
import 'package:termoox/features/shell/home_shell.dart';
import 'package:termoox/services/opencode/models/models.dart';

void main() {
  testWidgets('desktop home 1440x900', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // The bundled Schibsted font is not in this staging copy; load Roboto
    // under its name so the screenshot shows real text, not blocks.
    final home = Platform.environment['HOME'] ?? '';
    for (final dir in [
      '$home/workspace/tools/flutter-3.47.9/flutter/bin/cache/artifacts/material_fonts',
      '$home/flutter/bin/cache/artifacts/material_fonts',
    ]) {
      if (!File('$dir/Roboto-Regular.ttf').existsSync()) continue;
      for (final family in ['Schibsted', 'Roboto']) {
        final loader = FontLoader(family);
        for (final f in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
          final file = File('$dir/$f');
          if (file.existsSync()) {
            loader.addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
          }
        }
        await loader.load();
      }
      final icons = File('$dir/MaterialIcons-Regular.otf');
      if (icons.existsSync()) {
        final loader = FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.view(icons.readAsBytesSync().buffer)));
        await loader.load();
      }
      break;
    }

    final now = DateTime.now();
    ProjectService.debugProjects = [
      Project('mousify', '/root/projects/mousify', now),
      Project('waveless', '/root/projects/waveless', now),
      Project('saloop', '/root/projects/saloop', now),
    ];
    ProjectService.projects.value = ProjectService.debugProjects;
    AgentController.instance.store.setSessions([
      OcSession(id: 'p1', title: 'Fix stream frames on Linux', directory: '/root/projects/mousify', updated: now.subtract(const Duration(minutes: 12))),
      OcSession(id: 'p2', title: 'Add media keys to QuickTools', directory: '/root/projects/mousify', updated: now.subtract(const Duration(hours: 3))),
      OcSession(id: 'p3', title: 'Roman Urdu dictation polish', directory: '/root/projects/waveless', updated: now.subtract(const Duration(days: 1))),
      OcSession(id: 's1', title: 'Todo app with dark mode', directory: '/root', updated: now.subtract(const Duration(hours: 1))),
      OcSession(id: 's2', title: 'Weather website', directory: '/root', updated: now.subtract(const Duration(days: 2))),
    ]);

    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildMuiTheme(),
      home: const HomeShell(autoInit: false, openNewChat: true),
    ));
    await tester.pump(const Duration(milliseconds: 800));
    // Expand the first project so its nested task rows show.
    await tester.tap(find.text('mousify'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New task'), findsOneWidget);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('Fix stream frames on Linux'), findsOneWidget);
    expect(find.text('Files'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/desktop_home.png'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
