import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/widgets/mui_background.dart';
import 'package:termoox/features/agent/widgets/markdown_text.dart';
import 'package:termoox/features/agent/widgets/message_hold_menu.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final loader = FontLoader(kAppFontFamily);
    for (final p in Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted'))) {
      loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    }
    await loader.load();
  });
  for (final which in ['card', 'menu']) {
    testWidgets(which, (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      const msg = 'Yeh raha description. Isay GitHub par paste kar dein.\n\n```copy GitHub app description\nMark is an AI that builds, codes and deploys right on your phone. Sign in with GitHub so Mark can create repositories, push your code and run workflows for you.\n```';
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildMuiTheme(),
        home: Scaffold(
          body: MuiBackground(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 140, 20, 0),
              child: Align(alignment: Alignment.topCenter, child: MessageHoldMenu(
                id: 'x',
                text: msg,
                onReply: (_) {},
                child: const MarkdownText(text: msg, selectable: false),
              )),
            ),
          ),
        ),
      ));
      if (which == 'menu') {
        await t.longPress(find.text('Yeh raha description. Isay GitHub par paste kar dein.'));
        await t.pumpAndSettle();
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('/tmp/shot/hold_$which.png')));
    });
  }
}
