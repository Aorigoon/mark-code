import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'glass.dart' show showSmokedSheet, SheetLook, SheetPanel;
import 'settings_ui.dart' show GlassScope, GlassCard;

// Every sheet file imports this one; it gets the shared sheet look too.
export 'glass.dart' show SheetLook, SheetPanel;

/// Opens the app's bottom sheet (rounded top, no drag handle) that never grows
/// past [maxHeightFactor] of the screen, so it sits low like the Manus sheets.
Future<T?> showMuiSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double maxHeightFactor = 0.6,
  bool isDismissible = true,
  bool fullWidth = false,
}) {
  final h = MediaQuery.sizeOf(context).height;
  return showSmokedSheet<T>(
    context,
    isDismissible: isDismissible,
    fullWidth: fullWidth,
    constraints: BoxConstraints(maxHeight: h * maxHeightFactor),
    builder: builder,
  );
}

/// Small grey section label inside a sheet ("Connectors", "Modes").
class SheetLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  const SheetLabel(this.text, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(6, 2, 6, 10)});

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
          ),
          ?trailing,
        ]),
      );
}

/// A sheet list whose title stays put while the rows scroll under it.
/// Same arguments as [ListView]; the title takes the list's top/side padding.
class SheetListView extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsets padding;
  final bool shrinkWrap;
  final ScrollController? controller;
  final List<Widget> children;
  const SheetListView({
    super.key,
    required this.title,
    this.trailing,
    this.padding = EdgeInsets.zero,
    this.shrinkWrap = true,
    this.controller,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(padding.left, padding.top, padding.right, 0),
            child: SheetLabel(title, trailing: trailing),
          ),
          Flexible(
            fit: shrinkWrap ? FlexFit.loose : FlexFit.tight,
            child: ListView(
              shrinkWrap: shrinkWrap,
              controller: controller,
              padding: padding.copyWith(top: 0),
              children: children,
            ),
          ),
        ],
      );
}

/// [SingleChildScrollView] version of [SheetListView]: fixed title, the
/// [child] (usually a Column) scrolls.
class SheetScrollView extends StatelessWidget {
  final String title;
  final EdgeInsets padding;
  final Widget child;
  const SheetScrollView({super.key, required this.title, this.padding = EdgeInsets.zero, required this.child});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(padding.left, padding.top, padding.right, 0),
            child: SheetLabel(title),
          ),
          Flexible(child: SingleChildScrollView(padding: padding.copyWith(top: 0), child: child)),
        ],
      );
}

/// Grouped sheet card ([SheetPanel]) with hairline dividers between rows.
class SheetCard extends StatelessWidget {
  final List<Widget> children;
  final double dividerIndent;
  final Color? color;
  const SheetCard({super.key, required this.children, this.dividerIndent = 0, this.color});

  @override
  Widget build(BuildContext context) {
    final glass = color == null && GlassScope.of(context);
    final column = Column(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0 && dividerIndent > 0)
          Padding(
            padding: EdgeInsets.only(left: dividerIndent),
            child: Divider(height: 0.6, color: glass ? AppColors.ink.withValues(alpha: 0.07) : SheetLook.divider()),
          ),
        children[i],
      ],
    ]);
    if (glass) return GlassCard(child: column);
    return SheetPanel(color: color, child: column);
  }
}

/// One row in a [SheetCard]: leading widget, title (+ optional subtitle), trailing.
class SheetRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? badge;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final EdgeInsetsGeometry padding;
  final int subtitleLines;

  const SheetRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.badge,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    this.subtitleLines = 1,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Flexible(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16.5,
                            color: AppColors.textPrimary,
                            fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
                  ),
                  if (badge != null) ...[const SizedBox(width: 8), badge!],
                ]),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!,
                        maxLines: subtitleLines,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ),
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          ]),
        ),
      );
}

/// Light chevron used at the end of navigation rows.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key});
  @override
  Widget build(BuildContext context) =>
      Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary);
}

/// Small outlined pill ("Beta", "Reasoning", "Fast").
class MiniPill extends StatelessWidget {
  final String text;
  final bool filled;
  const MiniPill(this.text, {super.key, this.filled = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: filled ? AppColors.surfaceHigher : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF3A3A40), width: 0.8),
        ),
        child: Text(text, style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.2)),
      );
}

/// Icon inside a rounded square tile (mode icons, settings icons).
class IconSquare extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color? background;
  final Color? color;
  const IconSquare(this.icon, {super.key, this.size = 40, this.background, this.color});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            color: background ?? (GlassScope.of(context) ? AppColors.ink.withValues(alpha: 0.08) : SheetLook.raised()),
            borderRadius: BorderRadius.circular(size * 0.3)),
        child: Icon(icon, size: size * 0.52, color: color ?? AppColors.textPrimary),
      );
}

/// Letter logo in a rounded square, used when no brand image is bundled.
class LetterLogo extends StatelessWidget {
  final String name;
  final double size;
  final String? asset;
  const LetterLogo(this.name, {super.key, this.size = 28, this.asset});

  @override
  Widget build(BuildContext context) {
    if (asset != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset(asset!, width: size, height: size, fit: BoxFit.cover,
            errorBuilder: (_, _, _) => LetterLogo(name, size: size)),
      );
    }
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surfaceHigher,
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: const Color(0xFF34343A), width: 0.6),
      ),
      child: Text(letter,
          style: TextStyle(fontSize: size * 0.46, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
    );
  }
}

/// Fill of a grouped card inside a frosted sheet (kept for older callers;
/// prefer [SheetLook.card], which also covers the smoked sheet).
Color frostedCardColor() =>
    AppColors.light ? Colors.white.withValues(alpha: 0.9) : Colors.white.withValues(alpha: 0.09);
