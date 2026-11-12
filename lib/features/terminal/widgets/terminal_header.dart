import 'package:termoox/core/widgets/back_icon.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart' show GlassCircleButton, FrostedBox;

/// Floating top bar over the terminal: a see-through back button on the left
/// and a centred session chip (tap: sessions sheet) and ⋮ in its own chip on the right.
class TerminalHeader extends StatelessWidget {
  final String sessionName;
  final int sessionCount;
  final VoidCallback onSessions;
  final VoidCallback onMore;
  final VoidCallback? onBack;

  const TerminalHeader({
    super.key,
    this.onBack,
    required this.sessionName,
    this.sessionCount = 1,
    required this.onSessions,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Stack(alignment: Alignment.center, children: [
        if (onBack != null)
          Positioned(
            left: 12,
            child: GlassCircleButton(
              tooltip: 'Back',
              onTap: onBack,
              child: MarkBackIcon(size: 21, color: AppColors.textPrimary),
            ),
          ),
        FrostedBox(
          radius: 21,
          child: Material(
            type: MaterialType.transparency,
            child: SizedBox(
              height: 42,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: onSessions,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16, right: 12),
                    child: SizedBox(
                      height: 42,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.terminal_rounded, size: 17, color: AppColors.textSecondary),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            sessionName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        if (sessionCount > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.ink.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text('$sessionCount',
                                style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                          ),
                        ],
                        const SizedBox(width: 2),
                        Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppColors.textTertiary),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Positioned(
          right: 12,
          child: GlassCircleButton(
            tooltip: 'More',
            onTap: onMore,
            child: Icon(Icons.more_vert_rounded, size: 20, color: AppColors.textPrimary),
          ),
        ),
      ]),
    );
  }
}
