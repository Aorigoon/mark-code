import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../../utils/url_opener.dart';
import '../genui/rich_card_model.dart';
import '../genui/rich_card_view.dart';
import '../genui/ui_card_model.dart';
import '../genui/ui_card_view.dart';
import 'text_card.dart';

/// Markdown body for assistant text. Fenced ```ui_card blocks become cards.
class MarkdownText extends StatelessWidget {
  final String text;

  /// Off in chat replies, where a long press opens the message menu instead.
  final bool selectable;
  const MarkdownText({super.key, required this.text, this.selectable = true});

  @override
  Widget build(BuildContext context) {
    if (TextCard.hasFence(text)) {
      final parts = TextCard.split(text);
      if (parts.any((p) => p.card != null)) {
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final p in parts) p.card ?? MarkdownText(text: p.text, selectable: selectable),
        ]);
      }
    }
    if (RichCardModel.hasFence(text)) {
      final parts = RichCardModel.splitFences(text);
      if (parts.any((p) => p.card != null)) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final p in parts)
            if (p.card != null) RichCardView(card: p.card!) else if (p.text.trim().isNotEmpty) MarkdownText(text: p.text, selectable: selectable),
        ]);
      }
    }
    final segments = UiCardModel.splitFences(text);
    if (segments.length == 1 && segments.first.card == null) return _md(context, text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in segments)
          if (s.card != null) UiCardView(card: s.card!) else if (s.text.trim().isNotEmpty) _md(context, s.text),
      ],
    );
  }

  Widget _md(BuildContext context, String raw) {
    final data = repairMarkdown(raw);
    final theme = Theme.of(context);
    final body = MarkdownBody(
      data: data,
      selectable: selectable,
      onTapLink: (text, href, title) {
        if (href != null) openUrl(context, href);
      },
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        code: ChatCodeStyle.text().copyWith(backgroundColor: AppColors.ink.withValues(alpha: 0.08)),
        codeblockDecoration: ChatCodeStyle.decoration(),
        codeblockPadding: ChatCodeStyle.padding,
        p: theme.textTheme.bodyLarge,
        listBullet: theme.textTheme.bodyLarge,
        // Tables: fixed-width columns that scroll sideways, so words never break mid-word.
        tableColumnWidth: const FixedColumnWidth(150),
        tableHead: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
        tableBody: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
        tableHeadAlign: TextAlign.left,
        tableCellsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        tableCellsDecoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.03)),
        tableBorder: TableBorder.symmetric(
          inside: BorderSide(color: AppColors.ink.withValues(alpha: 0.10), width: 0.6),
          outside: BorderSide(color: AppColors.ink.withValues(alpha: 0.14), width: 0.8),
        ),
      ),
    );
    return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: body);
  }
}

/// Streaming me aadha aaya markdown theek karo: band na hua `**bold`,
/// `` `code `` ya ``` fence aakhir me band kar do, warna nishaan text me
/// dikhte hain aur baaqi jawab bhi bold/code ban jata hai.
String repairMarkdown(String text) {
  var out = text;
  final fences = RegExp(r'^```', multiLine: true).allMatches(out).length;
  if (fences.isOdd) return '$out\n```';
  // Code spans ke andar ke ** ginna nahi.
  final plain = out.replaceAll(RegExp(r'`[^`]*`'), '');
  if ('**'.allMatches(plain).length.isOdd) out = '$out**';
  if ('__'.allMatches(plain).length.isOdd) out = '$out' '__';
  if ('`'.allMatches(out).length.isOdd) out = '$out`';
  return out;
}

/// How code blocks look in chat messages. The project file viewer uses the
/// same box, font and colours so code reads the same everywhere.
class ChatCodeStyle {
  ChatCodeStyle._();

  static const padding = EdgeInsets.all(12);
  static const radius = 12.0;

  static TextStyle text() => TextStyle(fontFamily: 'monospace', fontSize: 13, color: AppColors.textPrimary);

  static BoxDecoration decoration() => BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(radius),
      );
}
