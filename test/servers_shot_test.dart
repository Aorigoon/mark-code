import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:termoox/core/theme/app_theme.dart';
import 'package:termoox/features/servers/servers_screen.dart';
import 'package:termoox/features/servers/server_sheets.dart';
import 'package:termoox/features/servers/server_store.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
  }
  await loader.load();
}

Future<void> _shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 600));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('/tmp/shot/$name.png')));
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

  testWidgets('servers', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: const ServersScreen()));
    await t.pump(const Duration(milliseconds: 300));
    await _shot(t, 'servers_empty');
    final st = ServerStore.instance;
    // ignore: invalid_use_of_protected_member
    await t.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('mark_servers_v1', '[{"id":"contabo","name":"Contabo build box","host":"185.20.1.5","user":"root","os":"Ubuntu 24.04 LTS","cpu":"6 cores","ram":"12Gi","disk":"160G free of 200G","connected":true,"added":"2026-10-15T10:00:00"},{"id":"hetzner","name":"Hetzner CX22","host":"95.217.3.40","user":"root","os":"Debian 12","ram":"4Gi","connected":false,"added":"2026-10-15T10:00:00"}]');
    });
    // reload
    st.debugReset();
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildMuiTheme(), home: const ServersScreen()));
    await t.pump(const Duration(milliseconds: 300));
    await _shot(t, 'servers_list');
    final ctx = t.element(find.byType(ServersScreen));
    showAddServerSheet(ctx);
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, 'servers_add');
  });
}
