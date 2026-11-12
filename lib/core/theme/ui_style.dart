import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Composer surface: the solid dark card or frosted glass.
enum ComposerStyle { dark, glass }

/// Bottom sheet surface: the dark smoked glass or a light frosted glass.
enum SheetStyle { smoked, glass }

/// Settings > Theme settings, persisted in shared_preferences. Widgets that
/// draw a composer or a sheet listen to it, so a change shows at once.
class UiStyle extends ChangeNotifier {
  UiStyle._();
  static final instance = UiStyle._();

  static const _kComposer = 'mui.ui.composerStyle';
  static const _kSheet = 'mui.ui.sheetStyle';

  ComposerStyle composer = ComposerStyle.dark;
  SheetStyle sheet = SheetStyle.smoked;

  bool get glassComposer => composer == ComposerStyle.glass;
  bool get glassSheet => sheet == SheetStyle.glass;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      composer = ComposerStyle.values.firstWhere((s) => s.name == p.getString(_kComposer), orElse: () => ComposerStyle.dark);
      sheet = SheetStyle.values.firstWhere((s) => s.name == p.getString(_kSheet), orElse: () => SheetStyle.smoked);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setComposer(ComposerStyle s) async {
    if (composer == s) return;
    composer = s;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kComposer, s.name);
  }

  Future<void> setSheet(SheetStyle s) async {
    if (sheet == s) return;
    sheet = s;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSheet, s.name);
  }
}
