import 'package:flutter/material.dart';

/// Shared colors. Two palettes (dark / light); [AppColors.light] is flipped by
/// [ThemeController] and the whole tree is rebuilt, so every getter below
/// returns the active palette.
class AppColors {
  AppColors._();

  static bool light = false;
  static Color _p(int dark, int lite) => Color(light ? lite : dark);

  // Surfaces
  static Color get background => _p(0xFF0B0B0C, 0xFFF4F4F6);
  static Color get surface => _p(0xFF151517, 0xFFFFFFFF);
  static Color get surfaceHigh => _p(0xFF1E1E21, 0xFFECECEF);
  static Color get surfaceHigher => _p(0xFF28282C, 0xFFE0E0E5);
  static Color get border => _p(0xFF2A2A2E, 0xFFD9D9DE);

  /// Kept for older callers.
  static Color get navyGlow => background;

  // Text
  static Color get textPrimary => _p(0xFFF2F2F3, 0xFF141416);
  static Color get textSecondary => _p(0xFFA1A1A6, 0xFF5C5C63);
  static Color get textTertiary => _p(0xFF6B6B71, 0xFF8E8E95);

  /// Ink for translucent overlays: white on dark, black on light.
  static Color get ink => light ? Colors.black : Colors.white;

  // Accent + status
  static Color get accent => _p(0xFFFFFFFF, 0xFF141416);
  static Color get onAccent => _p(0xFF0B0B0C, 0xFFFFFFFF);
  static Color get accentSoft => _p(0x1FFFFFFF, 0x14000000);
  static const success = Color(0xFF4ADE80);
  static const warning = Color(0xFFFBBF24);
  static const danger = Color(0xFFF87171);

  // Legacy names (terminal keeps a dark palette always)
  static Color get header => background;
  static Color get drawer => _p(0xFF101012, 0xFFF0F0F3);
  static Color get sheet => surface;
  static Color get inputBar => _p(0xFF121214, 0xFFFFFFFF);
  static Color get inputField => surfaceHigh;
  static Color get keyBar => _p(0xFF18181B, 0xFFE8E8EC);
  static Color get card => surface;
  static Color get monitorBackground => background;
}
