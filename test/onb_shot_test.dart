import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/widgets/mui_background.dart';
import 'package:termoox/features/onboarding/age_step.dart';
import 'package:termoox/features/onboarding/choice_step.dart';
import 'package:termoox/features/onboarding/name_step.dart';
import 'package:termoox/features/onboarding/ready_step.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final loader = FontLoader(kAppFontFamily);
    for (final p in Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted'))) {
      loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    }
    await loader.load();
  });
  Future<void> shot(WidgetTester t, String name, Widget step, {double kb = 0}) async {
    t.view.physicalSize = const Size(1080, 2400);
    if (kb > 0) t.view.viewInsets = FakeViewPadding(bottom: kb);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildMuiTheme(),
      home: Scaffold(resizeToAvoidBottomInset: false, body: MuiBackground(child: SafeArea(child: Padding(padding: const EdgeInsets.only(top: 64), child: step)))),
    ));
    await t.pump(const Duration(seconds: 3));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('/tmp/shot/onb_$name.png')));
  }

  testWidgets('name', (t) => shot(t, 'name', NameStep(initial: 'Zain', steps: 4, onDone: (_) {})));
  testWidgets('name_kb', (t) => shot(t, 'name_kb', NameStep(initial: 'Zain', steps: 7, onDone: (_) {}), kb: 820));
  testWidgets('ready', (t) => shot(t, 'ready', ReadyStep(name: 'Zain', step: 6, steps: 7, onDone: () {})));
  testWidgets('age', (t) => shot(t, 'age', AgeStep(step: 1, steps: 4, onDone: (_) {})));
  testWidgets('build', (t) => shot(
      t,
      'build',
      ChoiceStep(
        title: 'Build',
        question: 'What do you want to make with Mark?',
        hint: 'Pick what excites you most',
        initial: 'Apps',
        step: 2,
        steps: 4,
        options: const [
          (label: 'Apps', icon: Icons.phone_android_rounded, message: 'Your next app, built on your phone!'),
          (label: 'Websites', icon: Icons.language_rounded, message: 'Live on the web in minutes!'),
          (label: 'Games', icon: Icons.sports_esports_rounded, message: 'Let the fun begin!'),
          (label: 'Bots', icon: Icons.smart_toy_outlined, message: 'Bots that work while you sleep!'),
        ],
        onDone: (_) {},
      )));
}
