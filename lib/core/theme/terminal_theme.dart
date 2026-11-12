import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import 'app_colors.dart';

/// Terminal palette that follows the app theme: the terminal sits on the app
/// background in both dark and light mode.
TerminalTheme get termooxTerminalTheme => AppColors.light ? _light : _dark;

const _dark = TerminalTheme(
  cursor: Color(0xFFFFFFFF),
  selection: Color(0x80FFFFFF),
  foreground: Color(0xFFF2F2F3),
  background: Color(0xFF0B0B0C),
  black: Color(0xFF1C1C1C),
  red: Color(0xFFFF5555),
  green: Color(0xFF50FA7B),
  yellow: Color(0xFFF1FA8C),
  blue: Color(0xFF8BE9FD),
  magenta: Color(0xFFFF79C6),
  cyan: Color(0xFF8BE9FD),
  white: Color(0xFFF8F8F2),
  brightBlack: Color(0xFF6272A4),
  brightRed: Color(0xFFFF6E6E),
  brightGreen: Color(0xFF69FF94),
  brightYellow: Color(0xFFFFFFA5),
  brightBlue: Color(0xFFD6ACFF),
  brightMagenta: Color(0xFFFF92DF),
  brightCyan: Color(0xFFA4FFFF),
  brightWhite: Color(0xFFFFFFFF),
  searchHitBackground: Color(0x80F1FA8C),
  searchHitBackgroundCurrent: Color(0x80FFB86C),
  searchHitForeground: Color(0xFF000000),
);

const _light = TerminalTheme(
  cursor: Color(0xFF141416),
  selection: Color(0x40141416),
  foreground: Color(0xFF141416),
  background: Color(0xFFF4F4F6),
  black: Color(0xFF141416),
  red: Color(0xFFD12F2F),
  green: Color(0xFF1A8F3C),
  yellow: Color(0xFF9A6A00),
  blue: Color(0xFF1F5FD1),
  magenta: Color(0xFFB0329A),
  cyan: Color(0xFF0E7C86),
  white: Color(0xFF8E8E95),
  brightBlack: Color(0xFF5C5C63),
  brightRed: Color(0xFFE5484D),
  brightGreen: Color(0xFF2DA44E),
  brightYellow: Color(0xFFB7791F),
  brightBlue: Color(0xFF3B82F6),
  brightMagenta: Color(0xFFC2409F),
  brightCyan: Color(0xFF0FA3AE),
  brightWhite: Color(0xFF3A3A40),
  searchHitBackground: Color(0x80F1FA8C),
  searchHitBackgroundCurrent: Color(0x80FFB86C),
  searchHitForeground: Color(0xFF000000),
);
