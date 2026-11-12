import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/features/agent/widgets/plan_card.dart';

void main() {
  testWidgets('plan page', (t) async {
    final loader = FontLoader(kAppFontFamily);
    for (final p in Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted'))) {
      loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    }
    await loader.load();
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    const text = '''<!-- card: Research -->
# Free cloud: kya kya hamare saath connect ho sakta hai (2026)

## Sabse pehle: 2 "hamesha free" real VPS
Ye do hi sach mein **always-free** hain:

| Service | Kya milta hai | Card? | Connect |
|---|---|---|---|
| Oracle Cloud | 4 ARM core, 24 GB RAM | Haan | SSH |
| Google e2-micro | 1 GB RAM | Haan | SSH |

- Oracle sab se taqatwar hai
- Google chhota hai''';
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: const PlanPage(text: text)));
    await t.pump(const Duration(milliseconds: 500));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('/tmp/shot/plan_page.png')));
  });
}
