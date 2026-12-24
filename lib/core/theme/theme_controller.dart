import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_colors.dart';

/// System / Light / Dark, persisted. The app root listens and rebuilds.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController._() : super(ThemeMode.system);
  static final instance = ThemeController._();
  static const _key = 'theme_mode';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    value = switch (p.getString(_key)) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system };
  }

  Future<void> set(ThemeMode m) async {
    value = m;
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, m.name);
  }

  /// Resolves [value] against the platform and flips [AppColors.light].
  bool resolveLight(Brightness platform) {
    final l = value == ThemeMode.light || (value == ThemeMode.system && platform == Brightness.light);
    AppColors.light = l;
    return l;
  }
}

/// Hark-style background tint, picked at random once per launch.
class BackgroundTint {
  BackgroundTint._();
  // Random tint per launch (as before); the same hue in light and dark.
  static final double hue = const [228.0, 236.0, 248.0, 262.0, 212.0, 200.0, 278.0, 222.0][Random().nextInt(8)];

  // Ek hi kaala rang nahi: upar neela-baigni, beech me halka gulabi/
  // sabz jhalak, neeche gehra — Hark jaisi halki rangat, text phir bhi
  // saaf parha jata hai (dark lightness 0.10–0.24 se oopar nahi).
  static List<Color> colors(bool light) => light
      ? [
          HSLColor.fromAHSL(1, hue, 0.72, 0.91).toColor(),
          HSLColor.fromAHSL(1, (hue + 55) % 360, 0.62, 0.88).toColor(),
          HSLColor.fromAHSL(1, (hue + 130) % 360, 0.50, 0.85).toColor(),
          HSLColor.fromAHSL(1, hue, 0.55, 0.82).toColor(),
        ]
      : [
          HSLColor.fromAHSL(1, hue, 0.58, 0.11).toColor(),
          HSLColor.fromAHSL(1, (hue + 55) % 360, 0.45, 0.16).toColor(),
          HSLColor.fromAHSL(1, (hue + 130) % 360, 0.34, 0.15).toColor(),
          HSLColor.fromAHSL(1, hue, 0.30, 0.20).toColor(),
        ];

  static Color cloud(bool light) =>
      light ? Colors.white.withValues(alpha: 0.55) : HSLColor.fromAHSL(0.20, hue, 0.45, 0.60).toColor();

  /// Doosri jhalak ka rang (pehli se alag hue) — panels par rangat aati hai.
  static Color cloud2(bool light) => light
      ? HSLColor.fromAHSL(0.35, (hue + 130) % 360, 0.60, 0.80).toColor()
      : HSLColor.fromAHSL(0.16, (hue + 130) % 360, 0.45, 0.55).toColor();
}
