// Bottom sheet screenshots, light + dark, smoked + glass.
// Writes PNGs into /workspace/work/shots/sheets_v1351/:
//   flutter test --update-goldens test/sheets_v1351_shots_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:termoox/core/theme/app_colors.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/core/theme/ui_style.dart';
import 'package:termoox/features/agent/composer/plus_sheet.dart';
import 'package:termoox/features/agent/widgets/message_actions_sheet.dart';
import 'package:termoox/features/chats/chat_options_sheet.dart';
import 'package:termoox/features/settings/settings_screen.dart' show showAppearanceSheet;
import 'package:termoox/features/settings/providers/providers_screen.dart' show showProviderConnectSheet;
import 'package:termoox/features/agent/widgets/context_sheet.dart';
import 'package:termoox/features/agent/widgets/compaction_card.dart';
import 'package:termoox/features/agent/widgets/message_view.dart' show UserBubble;
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/services/opencode/models/models.dart';

const _out = '/workspace/work/shots/ctx_v1421';
const _flutter = '/workspace/work/flutter-sdk';

Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
  }
  await loader.load();
}

Future<void> _phone(WidgetTester t) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

Future<void> _frames(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

/// A chat-like page behind the sheet (bubbles + composer), in the active palette.
class _ChatBackdrop extends StatelessWidget {
  const _ChatBackdrop();
  @override
  Widget build(BuildContext context) {
    Widget bubble(String t, bool me) => Align(
          alignment: me ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            constraints: const BoxConstraints(maxWidth: 300),
            decoration: me
                ? BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(22))
                : null,
            child: Text(t, style: TextStyle(fontSize: 16, color: AppColors.textPrimary, height: 1.4)),
          ),
        );
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Build a landing page for my bakery',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
              bubble('Make me a landing page for my bakery with a menu and an order button.', true),
              bubble('Sure. I made a one-page site with a hero photo, the menu in three columns, and a sticky "Order now" button. Want me to add opening hours?', false),
              bubble('Yes, and a map too please', true),
              bubble('Done. The hours sit under the menu and the map is embedded at the bottom.', false),
              bubble('Can you make the colors warmer?', true),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            height: 96,
            decoration: BoxDecoration(color: AppColors.inputBar, borderRadius: BorderRadius.circular(28),
                border: Border.all(color: AppColors.border)),
          ),
        ]),
      ),
    );
  }
}

Future<void> _open(WidgetTester t, bool light, Future<void> Function(BuildContext) open) async {
  AppColors.light = light;
  await t.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildMuiTheme(),
    home: const _ChatBackdrop(),
  ));
  await _frames(t, 2);
  final ctx = t.element(find.byType(_ChatBackdrop));
  unawaited(open(ctx));
  await _frames(t, 10);
}

Future<void> _shot(WidgetTester t, String name) async {
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/$name.png')));
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}


const _summary = r'''## Goal
Build a landing page for the user's bakery (menu, order button, hours, map) and keep colors warm.

## Done so far
- One-page site in /root/projects/bakery with hero photo, three-column menu and sticky "Order now" button.
- Opening hours added under the menu; Google map embedded at the bottom.
- Palette changed to warm browns and cream (#7A4B2A, #F6EBDD).

## Files
- index.html, styles.css, assets/hero.jpg

## Next steps
- User asked for warmer colors: done, waiting for feedback.
- Offer deploy to Netlify once the user is happy.''';

class _CompactPage extends StatelessWidget {
  const _CompactPage();
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), children: [
            const UserBubble(text: 'Can you make the colors warmer?'),
            Text('Done. The palette is now warm browns and cream.',
                style: TextStyle(fontSize: 16, color: AppColors.textPrimary, height: 1.45)),
            const CompactionCard(summary: _summary, auto: true),
            const UserBubble(text: 'Now deploy it please'),
          ]),
        ),
      );
}

void main() {
  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    await _font(kAppFontFamily,
        Directory('assets/fonts').listSync().map((e) => e.path).where((p) => p.contains('Schibsted')).toList());
    await _font('MaterialIcons', ['$_flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    const dv = '/usr/share/fonts/truetype/dejavu';
    await _font('Roboto', ['$dv/DejaVuSans.ttf', '$dv/DejaVuSans-Bold.ttf']);
    contextSheetDebugCounts = (system: 24, mcp: 0, skills: 11, agents: 6);
  });

  for (final light in [false, true]) {
    final mode = light ? 'light' : 'dark';
    testWidgets('$mode context', (t) async {
      await _phone(t);
      UiStyle.instance.sheet = SheetStyle.smoked;
      await _open(t, light, (c) => showContextSheet(c, used: 0, limit: 262144));
      await _shot(t, '${mode}_context_new_chat');
      await _open(t, light, (c) => showContextSheet(c, used: 34300, limit: 1048576));
      await _shot(t, '${mode}_context_34k');
      await _open(t, light, (c) => showContextSheet(c, used: 214000, limit: 262144));
      await _shot(t, '${mode}_context_full');

      AppColors.light = light;
      await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: const _CompactPage()));
      await _frames(t, 4);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/${mode}_compact_folded.png')));
      await t.tap(find.textContaining('Show more'));
      await _frames(t, 4);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/${mode}_compact_open.png')));
      await t.pumpWidget(const SizedBox());
    });
  }
}
