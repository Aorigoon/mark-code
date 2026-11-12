import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../modes.dart';

/// `mode/develop`, `agent/reviewer`, `skills/frontend-design`.
final composerToken = RegExp(r'(?<![\w/])(mode|agent|skills|tools)/[A-Za-z0-9._-]+');

/// A server slash command at the very start of the text: `/init`, `/review`.
final leadingCommand = RegExp(r'^\s*/([A-Za-z0-9._-]+)');

/// Skill colour, the same as the Skills part of the context window.
const kSkillColor = Color(0xFFFF375F);

/// Tool colour (`tools/yt-seo`).
const kToolColor = Color(0xFF30B0C7);

/// Agent colour (agents and the modes picked from the Agents sheet), the same
/// as Agents in the context window. Darker gold on the light theme.
Color get kAgentColor => AppColors.light ? const Color(0xFFB38600) : const Color(0xFFFFD60A);

/// Colour of a picked Customize command (`/init`, `/review`, …).
const kCommandColor = Color(0xFFFF9F0A);

/// Style of a token: brighter, semibold text only (no background box).
TextStyle tokenStyle() => TextStyle(
      color: AppColors.light ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
      fontWeight: FontWeight.w700,
    );

/// [text] as spans with mode / agent / skill tokens and a leading known
/// `/command` painted as highlighted text. Shared by the composer and the
/// user's chat bubble so both look the same.
TextSpan tokenSpan(String text, {TextStyle? style}) {
  final ranges = <(int, int)>[];
  var cmdEnd = -1;
  final cmd = leadingCommand.firstMatch(text);
  if (cmd != null && TokenTextController.isCommand(cmd.group(1)!)) {
    ranges.add((cmd.end - cmd.group(1)!.length - 1, cmd.end));
    cmdEnd = cmd.end;
  }
  for (final m in composerToken.allMatches(text)) {
    ranges.add((m.start, m.end));
  }
  if (ranges.isEmpty) return TextSpan(text: text, style: style);
  ranges.sort((a, b) => a.$1.compareTo(b.$1));
  final spans = <InlineSpan>[];
  var i = 0;
  final hi = tokenStyle();
  for (final (s, e) in ranges) {
    if (s < i) continue;
    if (s > i) spans.add(TextSpan(text: text.substring(i, s)));
    final t = text.substring(s, e);
    final color = e == cmdEnd
        ? kCommandColor
        : t.startsWith('skills/')
            ? kSkillColor
            : t.startsWith('tools/')
            ? kToolColor
            : t.startsWith('mode/')
                ? (ChatMode.forSlug(t.substring(5))?.color ?? kAgentColor) // each mode its own colour
                : kAgentColor; // every agent/… the same gold
    spans.add(TextSpan(text: t, style: hi.copyWith(color: color)));
    i = e;
  }
  if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
  return TextSpan(style: style, children: spans);
}

/// Text controller that paints mode / agent / skill tokens (and a leading
/// known slash command) as highlighted text.
class TokenTextController extends TextEditingController {
  TokenTextController({super.text});

  /// Whether `name` is a server slash command (set by the chat view).
  static bool Function(String name) isCommand = (_) => false;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final span = tokenSpan(text, style: style);
    if (span.children == null) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    return span;
  }

  /// Puts [token] at the start, replacing an existing token of the same kind.
  void setToken(String token) {
    final kind = token.split('/').first;
    var rest = text.replaceAll(RegExp('(?<![\\w/])$kind/[A-Za-z0-9._-]+\\s?'), '');
    if (kind != 'mode') {
      // Agents and skills stack after the mode token.
      final mode = RegExp(r'^mode/[A-Za-z0-9._-]+\s?').firstMatch(rest);
      final head = mode == null ? '' : rest.substring(0, mode.end);
      rest = rest.substring(head.length);
      text = '$head$token $rest';
    } else {
      text = '$token $rest';
    }
    selection = TextSelection.collapsed(offset: text.length);
  }

  /// Puts a leading `/command` at the start, replacing one already there.
  void setCommand(String name) {
    final cmd = leadingCommand.firstMatch(text);
    final rest = (cmd != null && isCommand(cmd.group(1)!) ? text.substring(cmd.end) : text).trimLeft();
    text = rest.isEmpty ? '/$name ' : '/$name $rest';
    selection = TextSelection.collapsed(offset: text.length);
  }

  /// Splits the text into its tokens and the plain message.
  ({List<String> modes, List<String> agents, List<String> skills, List<String> tools, String message}) parse() {
    final modes = <String>[], agents = <String>[], skills = <String>[], tools = <String>[];
    for (final m in composerToken.allMatches(text)) {
      final parts = m.group(0)!.split('/');
      (switch (parts[0]) { 'mode' => modes, 'agent' => agents, 'tools' => tools, _ => skills }).add(parts[1]);
    }
    final message = text.replaceAll(composerToken, '').replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
    return (modes: modes, agents: agents, skills: skills, tools: tools, message: message);
  }
}
