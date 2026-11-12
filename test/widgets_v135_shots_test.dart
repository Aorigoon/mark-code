// Widget studio screenshots (gallery, a character's looks, editor, sheets).
// Writes PNGs into /workspace/work/shots/widgets_v135/:
//   flutter test --update-goldens test/widgets_v135_shots_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/widgets/pet_characters.dart';
import 'package:termoox/features/home_widgets/widget_editor.dart';
import 'package:termoox/features/home_widgets/widget_prefs.dart';
import 'package:termoox/features/home_widgets/widgets_screen.dart';

const _out = '/workspace/work/shots/widgets_v135';
const _flutter = '/workspace/work/tools/flutter';

Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
  }
  await loader.load();
}

Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

Future<void> _frames(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  await _frames(t);
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/$name.png')));
}

Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: home);

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _font(kAppFontFamily,
        Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted')).toList());
    await _font('MaterialIcons', ['$_flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    const dv = '/usr/share/fonts/truetype/dejavu';
    await _font('monospace', ['$dv/DejaVuSansMono.ttf', '$dv/DejaVuSansMono-Bold.ttf']);
    // Stand-ins for Android's serif / condensed / casual families.
    await _font('serif', ['$dv/DejaVuSerif.ttf', '$dv/DejaVuSerif-Bold.ttf']);
    await _font('sans-serif-condensed', ['$dv/DejaVuSans.ttf', '$dv/DejaVuSans-Bold.ttf']);
    await _font('casual', ['$dv/DejaVuSansMono-Oblique.ttf', '$dv/DejaVuSansMono-BoldOblique.ttf']);
    await _font('Roboto', ['$dv/DejaVuSans.ttf', '$dv/DejaVuSans-Bold.ttf']);
  });

  testWidgets('1 gallery', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(const WidgetsScreen()));
    await _shot(t, '1_gallery');
    await t.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await _shot(t, '1b_gallery_scrolled');
  });

  testWidgets('2 character looks', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(const CharacterTemplatesPage(kind: PetKind.dog)));
    await _shot(t, '2_dog_templates');
  });

  testWidgets('2b ship looks', (t) async {
    await _phone(t);
    await t.pumpWidget(_app(const CharacterTemplatesPage(kind: PetKind.ship, layout: WidgetLayout.mini)));
    await _shot(t, '2b_ship_templates_mini');
  });

  testWidgets('3 editor + sheets', (t) async {
    await _phone(t);
    final d = templatesFor(PetKind.cow)[4].design;
    await t.pumpWidget(_app(WidgetEditorPage(initial: d, name: templatesFor(PetKind.cow)[4].name)));
    await _shot(t, '3_editor');
    final st = t.state<WidgetEditorPageState>(find.byType(WidgetEditorPage));
    st.openTab(StudioTab.background);
    await _shot(t, '4_background_sheet');
    Navigator.of(t.element(find.byType(BackgroundSheet))).pop();
    await _frames(t, 6);
    st.openTab(StudioTab.text);
    await _shot(t, '5_text_sheet');
    Navigator.of(t.element(find.byType(TextSheet))).pop();
    await _frames(t, 6);
    st.openTab(StudioTab.character);
    await _shot(t, '6_character_sheet');
    Navigator.of(t.element(find.byType(CharacterSheet))).pop();
    await _frames(t, 6);
    st.openTab(StudioTab.style);
    await _shot(t, '7_style_sheet');
  });
}
