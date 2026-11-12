import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/settings_ui.dart' show glassCardDecoration;
import 'message_hold_menu.dart';

/// Text the user will copy or send as their own (a description, an email, a
/// bio, a post), written by the AI as a fenced block:
///
/// ```copy GitHub app description
/// Mark is an AI that builds…
/// ```
///
/// Drawn as a titled glass card; long press opens the message menu.
class TextCard extends StatelessWidget {
  final String? title;
  final String body;
  final ValueChanged<String>? onReply;
  const TextCard({super.key, this.title, required this.body, this.onReply});

  static final fence = RegExp(r'```copy[ \t]*([^\n]*)\n([\s\S]*?)\n?```');

  static bool hasFence(String text) => text.contains('```copy');

  /// Text and card pieces in order.
  static List<({String text, TextCard? card})> split(String text) {
    final out = <({String text, TextCard? card})>[];
    var last = 0;
    for (final m in fence.allMatches(text)) {
      out.add((text: text.substring(last, m.start), card: null));
      final t = m.group(1)!.trim();
      out.add((text: '', card: TextCard(title: t.isEmpty ? null : t, body: m.group(2)!.trimRight())));
      last = m.end;
    }
    out.add((text: text.substring(last), card: null));
    return out.where((s) => s.card != null || s.text.trim().isNotEmpty).toList();
  }

  /// The message as plain words: each card becomes its body.
  static String flatten(String text) =>
      text.replaceAllMapped(fence, (m) => m.group(2)!.trimRight());

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    final card = Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
      decoration: glassCardDecoration(radius: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!,
                style: TextStyle(fontFamily: kAppFontFamily, fontSize: 18, fontWeight: FontWeight.w500, color: fg)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Divider(height: 1, color: fg.withValues(alpha: 0.12)),
            ),
          ],
          Text(body, style: TextStyle(fontFamily: kAppFontFamily, fontSize: 16.5, height: 1.45, color: fg)),
        ],
      ),
    );
    return MessageHoldMenu(text: body, onReply: onReply, child: card);
  }
}
