import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/provider_errors.dart';
export '../../../services/opencode/provider_errors.dart';

/// A quiet status line at the end of an assistant reply, inside the chat:
/// "Stopped" when the user ended the run, or a muted card for a real error.
/// Never red and never floating above the composer.
class ChatNotice extends StatelessWidget {
  final String? text;
  final bool aborted;
  const ChatNotice({super.key, this.text, this.aborted = false});

  /// The user pressed stop.
  const ChatNotice.stopped({super.key})
      : text = null,
        aborted = true;

  @override
  Widget build(BuildContext context) {
    if (aborted) {
      return Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.stop_circle_outlined, size: 15, color: AppColors.textTertiary),
          const SizedBox(width: 6),
          Text('Stopped', style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary)),
        ]),
      );
    }
    final msg = (text ?? '').trim().isEmpty ? 'Something went wrong' : friendlyProviderError(text!);
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 2),
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.ink.withValues(alpha: 0.07), width: 0.8),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(Icons.info_outline_rounded, size: 16, color: AppColors.textTertiary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(msg,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary)),
        ),
      ]),
    );
  }
}
