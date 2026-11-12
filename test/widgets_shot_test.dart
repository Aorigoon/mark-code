import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/widgets/mui_background.dart';
import 'package:termoox/features/home_widgets/widgets_screen.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final loader = FontLoader(kAppFontFamily);
    for (final p in Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted'))) {
      loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    }
    await loader.load();
  });
  testWidgets('widgets page', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildMuiTheme(),
      home: const MuiBackground(child: WidgetsScreen()),
    ));
    await t.pump(const Duration(milliseconds: 700));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('/tmp/shot/widgets_page.png')));
  });
}
