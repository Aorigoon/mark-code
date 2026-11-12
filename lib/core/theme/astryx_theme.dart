/// Astryx tokens se Flutter ThemeData.
///
/// Halka hai: sirf tokens ka data ThemeData me badalta hai, koi nayi
/// dependency nahi. App ka maujooda theme (AppColors) abhi bhi chalta
/// hai — ye builder naye screens aur agent ke banaye hue apps ke liye hai.
library;

import 'package:flutter/material.dart';

import '../../engine/design/design_tokens.dart';

ThemeData buildAstryxTheme(MarkDesignTokens tokens, {bool dark = false}) {
  final p = tokens.palette;
  Color pick(ColorPair pair) => Color(dark ? pair.dark : pair.light);
  final type = tokens.typeScale;

  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: pick(p.primary),
    onPrimary: pick(p.onPrimary),
    secondary: pick(p.primary),
    onSecondary: pick(p.onPrimary),
    surface: pick(p.surface),
    onSurface: pick(p.text),
    error: pick(p.danger),
    onError: const Color(0xFFFFFFFF),
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: pick(p.surface),
    dividerColor: pick(p.border),
    appBarTheme: AppBarTheme(
      backgroundColor: pick(p.surface),
      foregroundColor: pick(p.text),
      elevation: 0,
      titleTextStyle: TextStyle(
        fontSize: type['headline'],
        fontWeight: FontWeight.w600,
        color: pick(p.text),
      ),
    ),
    cardTheme: CardThemeData(
      color: pick(p.surfaceVariant),
      elevation: tokens.elevation[1],
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radii[2].toDouble()),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: pick(p.primary),
        foregroundColor: pick(p.onPrimary),
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii[1].toDouble()),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: pick(p.surfaceVariant),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radii[1].toDouble()),
        borderSide: BorderSide(color: pick(p.border)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radii[1].toDouble()),
        borderSide: BorderSide(color: pick(p.border)),
      ),
    ),
    textTheme: TextTheme(
      displayLarge: TextStyle(
        fontSize: type['display'],
        fontWeight: FontWeight.w700,
        color: pick(p.text),
      ),
      titleLarge: TextStyle(
        fontSize: type['title'],
        fontWeight: FontWeight.w600,
        color: pick(p.text),
      ),
      titleMedium: TextStyle(
        fontSize: type['headline'],
        fontWeight: FontWeight.w600,
        color: pick(p.text),
      ),
      bodyMedium: TextStyle(fontSize: type['body'], color: pick(p.text)),
      bodySmall: TextStyle(
        fontSize: type['caption'],
        color: pick(p.mutedText),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: pick(p.text),
      contentTextStyle: TextStyle(color: pick(p.surface)),
    ),
  );
}
