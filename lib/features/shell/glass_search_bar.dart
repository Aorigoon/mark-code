import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'top_bar.dart' show GlassBlur;

/// Hark glass search bar that sits at the bottom of a list page, where the
/// composer sits in a chat: frosted capsule, search glyph, hint, a clear
/// button while there is text, and an optional trailing action (Clone).
class GlassSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final TextInputType keyboardType;

  /// Leading glyph (search by default).
  final IconData icon;

  /// Shown at the right end (inside the capsule), e.g. a "Clone" pill.
  final Widget? trailing;

  /// Smaller capsule for the chat list.
  final bool compact;

  /// Drawn over the whole capsule (e.g. [GlassBarProgress]). While set, the
  /// search field underneath fades out and stops taking input.
  final Widget? overlay;

  const GlassSearchBar({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.trailing,
    this.compact = false,
    this.overlay,
    this.keyboardType = TextInputType.text,
    this.icon = Icons.search_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final h = compact ? 46.0 : 54.0;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: GlassBlur(
          radius: h / 2,
          child: SizedBox(
            height: h,
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: overlay != null,
                    child: AnimatedOpacity(
                      opacity: overlay != null ? 0 : 1,
                      duration: const Duration(milliseconds: 220),
                      child: _field(),
                    ),
                  ),
                ),
                if (overlay != null) Positioned.fill(child: overlay!),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field() => Row(
    children: [
      const SizedBox(width: 16),
      Icon(icon, size: compact ? 20 : 22, color: AppColors.textSecondary),
      const SizedBox(width: 10),
      Expanded(
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          keyboardType: keyboardType,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          style: TextStyle(fontSize: compact ? 15.5 : 16.5, color: AppColors.textPrimary),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: compact ? 15.5 : 16.5, color: AppColors.textTertiary),
            filled: false,
            isDense: true,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) => controller.text.isEmpty
            ? const SizedBox(width: 6)
            : IconButton(
                tooltip: 'Clear',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 19, color: AppColors.textSecondary),
                onPressed: () {
                  controller.clear();
                  onChanged?.call('');
                },
              ),
      ),
      if (trailing != null) ...[trailing!, const SizedBox(width: 7)] else const SizedBox(width: 6),
    ],
  );
}

/// Solid white (dark ink in light mode) pill used as the bar's action.
class GlassBarAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const GlassBarAction({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    return Material(
      color: light ? const Color(0xFF141416) : const Color(0xFFF4F4F6),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: light ? Colors.white : const Color(0xFF111114),
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin vertical divider and a round "+" (or other icon) at the bar's right
/// end, e.g. "Add MCP server" on Accounts.
class GlassBarIconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const GlassBarIconAction({super.key, this.icon = Icons.add_rounded, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 1, height: 24, color: AppColors.ink.withValues(alpha: 0.14)),
      const SizedBox(width: 6),
      Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.light ? const Color(0xFF141416) : const Color(0xFFF4F4F6),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 40,
              height: 40,
              child: Icon(
                icon,
                size: 22,
                semanticLabel: tooltip,
                color: AppColors.light ? Colors.white : const Color(0xFF111114),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

enum GlassProgressState { running, done, error }

/// The bar's action pill morphing into a progress capsule: it starts as an
/// ~80px pill on the right and grows to the full capsule width, with a soft
/// monochrome fill, a title and a status ("Cloning… 42%"). On [done] it shows
/// a check; on [error] it shrinks back into a Retry pill with a one-line
/// [message] beside it.
class GlassBarProgress extends StatefulWidget {
  final String title;
  final double progress;
  final GlassProgressState state;
  final String status;
  final String doneLabel;
  final String? message;
  final VoidCallback? onRetry;
  final VoidCallback? onDismiss;

  /// False to start fully grown (screenshots).
  final bool animateIn;

  const GlassBarProgress({
    super.key,
    required this.title,
    required this.progress,
    required this.state,
    required this.status,
    this.doneLabel = 'Done',
    this.message,
    this.onRetry,
    this.onDismiss,
    this.animateIn = true,
  });

  @override
  State<GlassBarProgress> createState() => _GlassBarProgressState();
}

class _GlassBarProgressState extends State<GlassBarProgress> {
  late bool _grown = !widget.animateIn;

  static const _pillW = 80.0;
  static const _dur = Duration(milliseconds: 460);

  @override
  void initState() {
    super.initState();
    if (!_grown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _grown = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final solid = light ? const Color(0xFF141416) : const Color(0xFFF4F4F6);
    final onSolid = light ? Colors.white : const Color(0xFF111114);
    final error = widget.state == GlassProgressState.error;
    final wide = _grown && !error;
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final fullW = c.maxWidth - 8;
        final pillH = (h - 16).clamp(30.0, 40.0);
        return Stack(
          children: [
            // One-line error beside the Retry pill.
            Positioned.fill(
              right: _pillW + 14,
              child: IgnorePointer(
                ignoring: !error,
                child: AnimatedOpacity(
                  opacity: error ? 1 : 0,
                  duration: const Duration(milliseconds: 240),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onDismiss,
                    child: Row(
                      children: [
                        const SizedBox(width: 16),
                        Icon(Icons.error_outline_rounded, size: 19, color: AppColors.textSecondary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.message ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14.5, color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: AnimatedContainer(
                duration: _dur,
                curve: Curves.easeOutCubic,
                margin: EdgeInsets.only(right: wide ? 4 : 7),
                width: wide ? fullW : _pillW,
                height: wide ? h - 8 : pillH,
                clipBehavior: Clip.antiAlias,
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: wide ? AppColors.ink.withValues(alpha: light ? 0.04 : 0.06) : solid,
                ),
                child: LayoutBuilder(
                  builder: (context, inner) {
                    if (inner.maxWidth < 170) {
                      return Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: error ? widget.onRetry : null,
                          child: Center(
                            child: Text(
                              error ? 'Retry' : 'Clone',
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              softWrap: false,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: onSolid),
                            ),
                          ),
                        ),
                      );
                    }
                    return _content(inner.maxWidth);
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _content(double w) {
    final done = widget.state == GlassProgressState.done;
    final p = done ? 1.0 : widget.progress.clamp(0.0, 1.0);
    return Stack(
      children: [
        // Soft fill.
        Positioned.fill(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: p),
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOut,
            builder: (context, v, _) => Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: v,
                heightFactor: 1,
                child: ColoredBox(color: AppColors.ink.withValues(alpha: AppColors.light ? 0.08 : 0.11)),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: done
                      ? Icon(Icons.check_rounded, key: const ValueKey('ok'), size: 19, color: AppColors.textPrimary)
                      : Icon(
                          Icons.download_rounded,
                          key: const ValueKey('dl'),
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                ),
                const SizedBox(width: 10),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    done ? widget.doneLabel : widget.status,
                    key: ValueKey(done),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: done ? AppColors.textPrimary : AppColors.textSecondary,
                      fontWeight: done ? FontWeight.w600 : FontWeight.w400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
