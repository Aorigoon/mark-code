import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import 'message_hold_menu.dart';
import 'message_view.dart' show CollapsibleBubbleText;

/// OpenCode's compaction: when the context window fills up, the whole chat is
/// squeezed into one summary that is sent on to the model like a message.
///
/// Instead of a screen-long "Mark" answer, it is drawn as a folded message
/// box on the right with a small "Chat compacted" label: a few lines with a
/// soft fade, a tap opens the whole summary, a double tap folds it again.
class CompactionCard extends StatelessWidget {
  /// The summary text (empty while it is still being written).
  final String summary;

  /// Started on its own because the context was full (vs. the user's /compact).
  final bool auto;

  /// The summary is still streaming.
  final bool active;

  const CompactionCard({super.key, required this.summary, this.auto = false, this.active = false});

  /// Builds the card for a compaction summary reply.
  factory CompactionCard.of(OcMessageEntry e, {bool auto = false, bool active = false, Key? key}) =>
      CompactionCard(key: key, summary: e.plainText.trim(), auto: auto, active: active && e.info.completed == null);

  /// The summary without markdown marks (headings, bold), for the folded box.
  static String plain(String md) => md
      .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
      .replaceAll('**', '')
      .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ');

  @override
  Widget build(BuildContext context) {
    final sec = AppColors.textSecondary;
    final writing = summary.isEmpty;
    final label = Row(mainAxisSize: MainAxisSize.min, children: [
      if (writing && active)
        SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: sec))
      else
        Icon(Icons.compress_rounded, size: 15, color: sec),
      const SizedBox(width: 6),
      Text(
        writing ? (active ? 'Compacting chat…' : 'Chat compacted') : 'Chat compacted',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: sec),
      ),
      if (auto) ...[
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
          decoration: BoxDecoration(
            color: AppColors.textPrimary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text('context full', style: TextStyle(fontSize: 11.5, color: sec)),
        ),
      ],
    ]);
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 10, left: 48),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.only(bottom: 6, right: 4), child: label),
          if (!writing)
            MessageHoldMenu(
              text: summary,
              child: CollapsibleBubbleText(text: plain(summary), selectable: false, bubble: true, maxLines: 5),
            ),
        ]),
      ),
    );
  }
}
