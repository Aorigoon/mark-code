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
import 'package:termoox/features/agent/composer/token_controller.dart';
import 'package:termoox/features/agent/widgets/pick_sheet.dart';
import 'package:termoox/features/agent/widgets/agent_sheet.dart';
import 'package:termoox/core/brand.dart';
import 'package:termoox/features/agent/widgets/message_view.dart' show UserBubble;
import 'package:termoox/features/agent/state/agent_controller.dart';
import 'package:termoox/services/opencode/models/models.dart';

const _out = '/workspace/work/shots/plus_v1425';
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



class _ComposerPage extends StatelessWidget {
  final TokenTextController c;
  const _ComposerPage(this.c);
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), children: const [
                UserBubble(text: '/customize-mark add a rule: reply in Urdu'),
                UserBubble(text: 'agent/reviewer skills/frontend-design Check the hero'),
              ]),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              decoration: BoxDecoration(color: AppColors.inputBar, borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: AppColors.border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(
                  controller: c,
                  maxLines: 3,
                  minLines: 1,
                  style: TextStyle(fontSize: 16, color: AppColors.textPrimary),
                  decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Icon(Icons.add_rounded, color: AppColors.textPrimary),
                  const Spacer(),
                  Icon(Icons.arrow_upward_rounded, color: AppColors.textPrimary),
                ]),
              ]),
            ),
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

  const cmds = [
    OcCommand(name: 'init', description: 'guided AGENTS.md setup'),
    OcCommand(name: 'review', description: 'review changes [commit|branch|pr], defaults to uncommitted'),
    OcCommand(name: 'customize-opencode', description: 'Use ONLY when the user is editing OpenCode settings, agents, commands or rules'),
  ];
  for (final light in [false, true]) {
    final mode = light ? 'light' : 'dark';
    testWidgets('$mode plus', (t) async {
      await _phone(t);
      TokenTextController.isCommand = (n) => cmds.any((c) => c.name == n || brandLog(c.name) == n);
      UiStyle.instance.sheet = SheetStyle.smoked;
      await _open(t, light, (c) => showPlusSheet(c));
      await _shot(t, '${mode}_1_plus_sheet');
      await _open(t, light, (c) => showPickSheet<OcCommand>(c,
          title: 'Customize',
          empty: 'No commands yet.',
          items: cmds,
          label: (x) => '/${brandLog(x.name)}',
          subtitle: (x) => brandProse(x.description ?? ''),
          icon: (_) => Icons.terminal_rounded));
      await _shot(t, '${mode}_2_customize');
      await _open(t, light, (c) => showAgentSheet(c));
      await _shot(t, '${mode}_3_agents');
      AppColors.light = light;
      final c = TokenTextController(text: '/customize-mark agent/reviewer skills/frontend-design Build a bakery page');
      await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: _ComposerPage(c)));
      await _frames(t, 4);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$_out/${mode}_4_tokens.png')));
      await t.pumpWidget(const SizedBox());
      await _open(t, light, (c) => showContextSheet(c, used: 34300, limit: 1048576));
      await _shot(t, '${mode}_5_context');
    });
  }
}
