import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/theme/app_colors.dart';
import 'package:termoox/features/agent/genui/rich_card_model.dart';
import 'package:termoox/features/agent/genui/rich_card_view.dart';
import 'package:termoox/features/agent/genui/link_preview.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final fonts = Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted') && p.endsWith('.ttf')).toList();
    await _loadFont(kAppFontFamily, fonts);
    await _loadFont('MaterialIcons', ['/workspace/work/flutter-sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  testWidgets('rich cards', (t) async {
    t.view.physicalSize = const Size(1080, 2000);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    AppColors.light = true;
    RichCardView.debugNoImages = true;
    LinkPreview.debugSeed('https://github.com/Aorigoon/mark-push-test-064133', const LinkMeta(
      title: 'Aorigoon/mark-push-test-064133', description: 'Push test from Mark app flow', siteName: 'GitHub',
      stars: 0, forks: 0, issues: 0, contributors: 1, language: 'Python'));
    LinkPreview.debugSeed('https://mark-demo.pages.dev', const LinkMeta(
      title: 'Mark Demo – Landing page', description: 'A fast landing page built and deployed from the Mark app.', siteName: 'mark-demo.pages.dev'));
    final cards = [
      {'url': 'https://github.com/Aorigoon/mark-push-test-064133'},
      {'url': 'https://mark-demo.pages.dev', 'subtitle': 'Live site'},
    ];
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildMuiTheme(),
      home: Scaffold(
        backgroundColor: const Color(0xFF9DB9DA),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          for (final c in cards) RichCardView(card: RichCardModel.fromJson(c)!),
        ]),
      ),
    ));
    await t.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('/tmp/shot/rich.png')));
  });
}
