import 'package:termoox/core/widgets/back_icon.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/theme_controller.dart';
import 'mui_background.dart';

/// Settings page scaffold: the chat's gradient background, a pinned glass
/// back button, a large title that scrolls away with the content, glass cards
/// (via [GlassScope]) and an optional floating bar at the bottom.
///
/// Give the content as [children] (box widgets), [slivers], or a centered
/// [empty] state. [body] is a fallback for pages that need a fixed-height
/// body (an editor that fills the screen); the title then stays put.
class MuiPage extends StatefulWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? children;
  final List<Widget>? slivers;
  final Widget? empty;
  final Widget? body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  /// Replaces the scrolling large title with a fixed widget in the top bar
  /// between back and the actions (e.g. a name chip).
  final Widget? barCenter;

  /// Floating bar pinned to the bottom (e.g. [GlassSearchBar]).
  final Widget? bottomBar;

  /// Horizontal padding around [children].
  final EdgeInsetsGeometry padding;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;

  const MuiPage({
    super.key,
    required this.title,
    this.subtitle,
    this.children,
    this.slivers,
    this.empty,
    this.body,
    this.actions,
    this.floatingActionButton,
    this.barCenter,
    this.bottomBar,
    this.padding = EdgeInsets.zero,
    this.onRefresh,
    this.controller,
  });

  @override
  State<MuiPage> createState() => _MuiPageState();
}

class _MuiPageState extends State<MuiPage> {
  ScrollController? _own;
  ScrollController get _scroll => widget.controller ?? (_own ??= ScrollController());
  final _compact = ValueNotifier<bool>(false);

  static const _barH = 56.0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(MuiPage old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own)?.removeListener(_onScroll);
      _scroll.addListener(_onScroll);
    }
  }

  void _onScroll() {
    final c = _scroll.hasClients && _scroll.offset > 44;
    if (c != _compact.value) _compact.value = c;
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _own?.dispose();
    _compact.dispose();
    super.dispose();
  }

  Widget _titleBlock() => Padding(
        padding: const EdgeInsets.fromLTRB(22, 2, 22, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 32, height: 1.15, letterSpacing: -0.8, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          if (widget.subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(widget.subtitle!, style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.textSecondary)),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = mq.padding.top;
    final bottomPad = mq.padding.bottom + (widget.bottomBar != null ? 96 : 32);
    final theme = Theme.of(context);
    final ink = AppColors.ink;
    final fieldBorder = OutlineInputBorder(
        borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: ink.withValues(alpha: 0.10), width: 0.8));
    final pageTheme = theme.copyWith(
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        fillColor: ink.withValues(alpha: AppColors.light ? 0.04 : 0.06),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(borderSide: BorderSide(color: ink.withValues(alpha: 0.28), width: 1)),
      ),
      chipTheme: theme.chipTheme.copyWith(backgroundColor: ink.withValues(alpha: 0.06)),
      dividerTheme: theme.dividerTheme.copyWith(color: ink.withValues(alpha: 0.07)),
    );

    final Widget content;
    if (widget.body != null) {
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: top + _barH),
        _titleBlock(),
        Expanded(child: widget.body!),
      ]);
    } else {
      final scroll = CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: top + _barH)),
          if (widget.barCenter == null) SliverToBoxAdapter(child: _titleBlock()) else const SliverToBoxAdapter(child: SizedBox(height: 12)),
          if (widget.children != null)
            SliverPadding(padding: widget.padding, sliver: SliverList(delegate: SliverChildListDelegate(widget.children!))),
          ...?widget.slivers,
          if (widget.empty != null)
            SliverFillRemaining(hasScrollBody: false, child: Padding(padding: EdgeInsets.only(bottom: bottomPad), child: widget.empty!))
          else
            SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
        ],
      );
      content = widget.onRefresh == null
          ? scroll
          : RefreshIndicator(
              onRefresh: widget.onRefresh!,
              edgeOffset: top + _barH,
              color: AppColors.textPrimary,
              backgroundColor: AppColors.surface,
              child: scroll,
            );
    }

    final canPop = Navigator.canPop(context);
    final bar = Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: Stack(children: [
        // Soft fade so content scrolling under the bar stays out of the way.
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder<bool>(
              valueListenable: _compact,
              builder: (context, c, _) => AnimatedOpacity(
                opacity: c ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        BackgroundTint.colors(AppColors.light).first,
                        BackgroundTint.colors(AppColors.light).first.withValues(alpha: 0.85),
                        BackgroundTint.colors(AppColors.light).first.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.6, 1],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(12, top + 6, 12, 8),
          child: SizedBox(
            height: 42,
            child: Row(children: [
              if (canPop)
                GlassCircleButton(
                  tooltip: 'Back',
                  onTap: () => Navigator.maybePop(context),
                  child: MarkBackIcon(size: 23, color: AppColors.textPrimary),
                )
              else
                const SizedBox(width: 42),
              if (widget.barCenter != null)
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: widget.barCenter!))
              else
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _compact,
                  builder: (context, c, _) => AnimatedOpacity(
                    opacity: c ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Text(widget.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  ),
                ),
              ),
              if (widget.actions != null && widget.actions!.isNotEmpty)
                Row(mainAxisSize: MainAxisSize.min, children: widget.actions!)
              else
                const SizedBox(width: 42),
            ]),
          ),
        ),
      ]),
    );

    return Theme(
      data: pageTheme,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: widget.floatingActionButton,
        body: MuiBackground(
          child: GlassScope(
            child: Stack(children: [
              Positioned.fill(child: content),
              bar,
              if (widget.bottomBar != null) Positioned(left: 0, right: 0, bottom: 0, child: widget.bottomBar!),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Solid card fill used by Settings and Profile: white in light, black in dark.
Color get solidCardColor => AppColors.light ? Colors.white : Colors.black;

/// Solid rounded card (see [solidCardColor]) with a hairline edge.
class SolidCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double radius;
  const SolidCard({super.key, required this.child, this.onTap, this.radius = 26});

  @override
  Widget build(BuildContext context) => Material(
        color: solidCardColor,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: AppColors.ink.withValues(alpha: AppColors.light ? 0.05 : 0.10), width: 0.8),
        ),
        child: onTap == null ? child : InkWell(onTap: onTap, child: child),
      );
}

/// Marks a subtree whose cards ([SettingsGroup], [SheetCard], [SheetGroup])
/// draw as glass over the gradient background instead of solid grey.
class GlassScope extends InheritedWidget {
  const GlassScope({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GlassScope>() != null;

  @override
  bool updateShouldNotify(GlassScope oldWidget) => false;
}

/// Decoration of a glass card on the page background (no backdrop blur, so
/// long lists stay smooth; the background behind is a soft gradient anyway).
BoxDecoration glassCardDecoration({double radius = 22}) {
  final light = AppColors.light;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: light
          ? [Colors.white.withValues(alpha: 0.72), Colors.white.withValues(alpha: 0.52)]
          : [Colors.white.withValues(alpha: 0.085), Colors.white.withValues(alpha: 0.04)],
    ),
    border: Border.all(color: light ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.10), width: 0.8),
  );
}

/// A glass card: rounded, translucent, hairline edge. Children get ink splashes.
class GlassCard extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  const GlassCard({super.key, required this.child, this.radius = 22, this.padding, this.onTap});

  @override
  Widget build(BuildContext context) {
    Widget inner = padding == null ? child : Padding(padding: padding!, child: child);
    if (onTap != null) inner = InkWell(onTap: onTap, child: inner);
    return DecoratedBox(
      decoration: glassCardDecoration(radius: radius),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(type: MaterialType.transparency, child: inner),
      ),
    );
  }
}

/// Real frosted blur, for things that float over scrolling content.
class FrostedBox extends StatelessWidget {
  final double radius;
  final Widget child;
  const FrostedBox({super.key, required this.radius, required this.child});

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: light ? Colors.white.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: light ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.10)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Round frosted button (back, page actions).
class GlassCircleButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  const GlassCircleButton({super.key, required this.child, this.onTap, this.tooltip, this.size = 42});

  @override
  Widget build(BuildContext context) {
    final disc = FrostedBox(
      radius: size / 2,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: size, height: size, child: Center(child: child)),
        ),
      ),
    );
    return tooltip == null ? disc : Tooltip(message: tooltip!, child: disc);
  }
}

/// Frosted pill button ("+ New agent") that floats over the list.
class GlassPillButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final VoidCallback? onTap;
  final double height;
  final bool compact;
  const GlassPillButton(
      {super.key, this.icon, required this.label, this.onTap, this.height = 54, this.compact = false});

  @override
  Widget build(BuildContext context) => FrostedBox(
        radius: height / 2,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 15 : (icon == null ? 22 : 20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[
                    Icon(icon, size: compact ? 20 : 21, color: AppColors.textPrimary),
                    SizedBox(width: compact ? 4 : 8),
                  ],
                  Text(label,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Bottom slot for a lone floating button, centered, same height and inset
/// as [GlassSearchBar] so pages line up.
class GlassBottomAction extends StatelessWidget {
  final Widget child;
  const GlassBottomAction({super.key, required this.child});

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: Center(child: child)),
      );
}

/// Rounded card that groups rows, separated by inset dividers.
class SettingsGroup extends StatelessWidget {
  final List<Widget> children;
  final String? title;
  final EdgeInsetsGeometry margin;

  /// Solid card (white in light mode, black in dark) instead of glass.
  final bool solid;
  const SettingsGroup(
      {super.key,
      required this.children,
      this.title,
      this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 16),
      this.solid = false});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(Padding(
            padding: const EdgeInsets.only(left: 56, right: 16),
            child: Divider(height: 1, color: AppColors.ink.withValues(alpha: 0.07))));
      }
      rows.add(children[i]);
    }
    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
              child: Text(title!,
                  style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w500)),
            ),
          if (solid)
            SolidCard(child: Column(children: rows))
          else if (GlassScope.of(context))
            GlassCard(child: Column(children: rows))
          else
            Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(children: rows),
            ),
        ],
      ),
    );
  }
}

/// One row: icon, label, optional value and a chevron.
class SettingsRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? iconColor;
  final bool chevron;

  const SettingsRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.trailing,
    this.onTap,
    this.iconColor,
    this.chevron = true,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(children: [
          Icon(icon, size: 22, color: iconColor ?? AppColors.textPrimary),
          const SizedBox(width: 18),
          Expanded(
            child: Text(label,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: AppColors.textPrimary)),
          ),
          if (value != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(value!, style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
            ),
          ?trailing,
          if (chevron && trailing == null)
            Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
            ),
        ]),
      ),
    );
  }
}

/// Small colored dot used for server / connector status.
class StatusDot extends StatelessWidget {
  final Color color;
  final double size;
  const StatusDot({super.key, required this.color, this.size = 8});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6)],
        ),
      );
}

/// Centered empty-state message.
class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyHint({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 40, color: AppColors.textTertiary),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
          ]),
        ),
      );
}
