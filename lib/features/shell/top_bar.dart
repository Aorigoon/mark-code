import 'package:termoox/core/widgets/back_icon.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/widgets/animated_mascot/companion.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/engine_selector.dart';
import '../../services/profile_store.dart';
import '../settings/pages/server_screen.dart';
import '../settings/settings_screen.dart';

enum LeadingKind { plus, sidebar, back }

/// Hark-style top bar: round button (+ or sidebar) · glass Chat | Projects
/// capsule · profile avatar. Inside a project a sidebar button sits before +
/// (opens the project's files page). The capsule stretches to fill the room
/// between the round buttons and the avatar. Project settings open from a
/// long press on a project in the Projects list.
class MuiTopBar extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onTab;

  /// Long press on a tab (inside an open chat: that chat's options).
  final ValueChanged<int>? onTabLongPress;
  final LeadingKind leading;
  final VoidCallback onLeading;

  /// Inside a project: opens or closes the files page.
  final VoidCallback? onSidebar;

  /// True while the files page is showing (the sidebar button is filled).
  final bool sidebarActive;

  /// The sidebar button shows a back arrow (a sub agent page is open).
  final bool sidebarBack;

  /// Tooltip for the back arrow when [sidebarBack] is set (default 'Back').
  final String? sidebarTooltip;

  const MuiTopBar({
    super.key,
    required this.tab,
    required this.onTab,
    this.onTabLongPress,
    required this.leading,
    required this.onLeading,
    this.onSidebar,
    this.sidebarActive = false,
    this.sidebarBack = false,
    this.sidebarTooltip,
  });

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final activeFill = light ? const Color(0xFF141416) : const Color(0xFFF4F4F6);
    final activeInk = light ? Colors.white : const Color(0xFF111114);
    return SizedBox(
      height: 60,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: onSidebar == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: sidebarActive && !sidebarBack
                            ? Tooltip(
                                key: const ValueKey('on'),
                                message: 'Close files',
                                child: Material(
                                  color: activeFill,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: onSidebar,
                                    child: SizedBox(
                                      width: 42,
                                      height: 42,
                                      child: Center(child: HamburgerIcon(color: activeInk)),
                                    ),
                                  ),
                                ),
                              )
                            : GlassDisc(
                                key: const ValueKey('off'),
                                size: 42,
                                tooltip: sidebarBack ? (sidebarTooltip ?? 'Back') : 'Project files',
                                onTap: onSidebar,
                                child: IconSwap(
                                  child: sidebarBack
                                      ? MarkBackIcon(
                                          key: const ValueKey('back'),
                                          size: 23,
                                          color: AppColors.textPrimary,
                                        )
                                      : HamburgerIcon(key: const ValueKey('side'), color: AppColors.textPrimary),
                                ),
                              ),
                      ),
                    ),
            ),
            _LeadingButton(kind: leading, onTap: onLeading),
            const SizedBox(width: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) => SegmentSwitch(
                  index: tab,
                  labels: const ['Chat', 'Projects'],
                  onChanged: onTab,
                  onLongPress: onTabLongPress,
                  maxWidth: c.maxWidth,
                  expand: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const _AvatarButton(),
          ],
        ),
      ),
    );
  }
}

/// Dark glass disc used for the round top-bar buttons.
class GlassDisc extends StatelessWidget {
  final double size;
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;
  const GlassDisc({super.key, this.size = 44, required this.child, this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final disc = GlassBlur(
      radius: size / 2,
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(child: child),
          ),
        ),
      ),
    );
    return tooltip == null ? disc : Tooltip(message: tooltip!, child: disc);
  }
}

class _LeadingButton extends StatelessWidget {
  final LeadingKind kind;
  final VoidCallback onTap;
  const _LeadingButton({required this.kind, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GlassDisc(
      size: 42,
      tooltip: switch (kind) {
        LeadingKind.plus => 'New',
        LeadingKind.sidebar => 'Back to list',
        LeadingKind.back => 'Back',
      },
      onTap: onTap,
      child: IconSwap(
        child: switch (kind) {
          LeadingKind.plus => CrispPlus(key: const ValueKey('plus'), size: 21, color: AppColors.textPrimary),
          LeadingKind.sidebar => HamburgerIcon(key: const ValueKey('side'), color: AppColors.textPrimary),
          LeadingKind.back => MarkBackIcon(
            key: const ValueKey('back'),
            size: 23,
            color: AppColors.textPrimary,
          ),
        },
      ),
    );
  }
}

/// Animated swap between round-button glyphs (turn, scale and fade).
/// Give each glyph its own key.
class IconSwap extends StatelessWidget {
  final Widget child;
  const IconSwap({super.key, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 380),
    switchInCurve: Curves.easeOutBack,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, anim) => RotationTransition(
      turns: Tween(begin: 0.5, end: 1.0).animate(anim),
      child: ScaleTransition(
        scale: anim,
        child: FadeTransition(opacity: anim, child: child),
      ),
    ),
    child: child,
  );
}

/// A plus with square (not rounded) line ends, like Hark's.
class CrispPlus extends StatelessWidget {
  final double size;
  final double stroke;
  final Color? color;
  const CrispPlus({super.key, this.size = 24, this.stroke = 2.2, this.color});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _PlusPainter(color ?? IconTheme.of(context).color ?? AppColors.textPrimary, stroke),
  );
}

class _PlusPainter extends CustomPainter {
  final Color color;
  final double stroke;
  _PlusPainter(this.color, this.stroke);

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    final c = s.center(Offset.zero);
    final r = s.width * 0.42;
    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), p);
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), p);
  }

  @override
  bool shouldRepaint(_PlusPainter o) => o.color != color || o.stroke != stroke;
}

/// Three lines of decreasing length (Hark-style sidebar glyph).
class HamburgerIcon extends StatelessWidget {
  final Color? color;
  const HamburgerIcon({super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textPrimary;
    Widget line(double w) => Container(width: w, height: 2.2, color: c);
    return SizedBox(
      width: 24,
      height: 24,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [line(22), const SizedBox(height: 5.5), line(16), const SizedBox(height: 5.5), line(10)],
      ),
    );
  }
}

class _AvatarButton extends StatelessWidget {
  const _AvatarButton();

  @override
  Widget build(BuildContext context) {
    final server = EngineSupervisor.instance;
    return Tooltip(
      message: 'Profile and settings',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The companion character sits here when Theme settings says so.
            ListenableBuilder(
              listenable: CompanionPrefs.instance,
              builder: (_, _) => CompanionPrefs.instance.onProfile
                  ? const ProfileCompanion(size: 38)
                  : ValueListenableBuilder<String>(
                      valueListenable: ProfileStore.instance,
                      builder: (_, name, _) => ProfileAvatar(size: 38, name: name),
                    ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: ListenableBuilder(
                listenable: server,
                builder: (_, _) => Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(color: AppColors.background, shape: BoxShape.circle),
                  child: StatusDot(color: serverColor(server), size: 7),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hark tabs: transparent track, the active tab is a solid pill that slides
/// between labels. Labels keep their own width, or with [expand] the capsule
/// fills [maxWidth] and the labels share it equally.
class SegmentSwitch extends StatefulWidget {
  final int index;
  final List<String> labels;
  final ValueChanged<int> onChanged;
  final ValueChanged<int>? onLongPress;
  final double maxWidth;
  final bool expand;
  const SegmentSwitch({
    super.key,
    required this.index,
    required this.labels,
    required this.onChanged,
    this.onLongPress,
    this.maxWidth = double.infinity,
    this.expand = false,
  });

  @override
  State<SegmentSwitch> createState() => _SegmentSwitchState();
}

class _SegmentSwitchState extends State<SegmentSwitch> {
  static const _pad = 20.0;
  static const _gap = 0.0;
  static const _inset = 4.0;

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final base = DefaultTextStyle.of(context).style.copyWith(fontSize: 14.5, fontWeight: FontWeight.w500);
    final scaler = MediaQuery.textScalerOf(context);
    final natural = [
      for (final l in widget.labels)
        (TextPainter(
          text: TextSpan(text: l, style: base),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout()).width,
    ];
    // Shrink the side padding so every label fits the space we were given.
    final room = widget.maxWidth - _inset * 2 - 2;
    final sum = natural.fold<double>(0, (a, b) => a + b);
    final pad = ((room - sum) / (natural.length * 2)).clamp(8.0, _pad);
    final fill = widget.expand && widget.maxWidth.isFinite && room > sum + natural.length * 16;
    final widths = fill
        ? List.filled(natural.length, (widget.maxWidth - _inset * 2) / natural.length)
        : [for (final w in natural) w + pad * 2];
    double left(int i) {
      var x = 0.0;
      for (var k = 0; k < i; k++) {
        x += widths[k] + _gap;
      }
      return x;
    }

    final total = left(widths.length - 1) + widths.last;
    final capsule = GlassBlur(
      radius: 23,
      child: Padding(
        padding: const EdgeInsets.all(_inset),
        child: SizedBox(
          height: 38,
          width: total,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                left: left(widget.index),
                top: 0,
                bottom: 0,
                width: widths[widget.index],
                child: Container(
                  decoration: BoxDecoration(
                    color: light ? const Color(0xFF141416) : const Color(0xFFF4F4F6),
                    borderRadius: BorderRadius.circular(19),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < widget.labels.length; i++) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onChanged(i),
                      onLongPress: widget.onLongPress == null ? null : () => widget.onLongPress!(i),
                      child: SizedBox(
                        width: widths[i],
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 220),
                            style: base.copyWith(
                              color: i == widget.index
                                  ? (light ? Colors.white : const Color(0xFF111114))
                                  : AppColors.textSecondary,
                            ),
                            child: Text(widget.labels[i], maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return FittedBox(fit: BoxFit.scaleDown, child: capsule);
  }
}

/// Frosted glass: blurs what is behind, a faint fill and a hairline edge.
class GlassBlur extends StatelessWidget {
  final double radius;
  final Widget child;
  const GlassBlur({super.key, required this.radius, required this.child});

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
            border: Border.all(
              color: light ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.10),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Hark-style top: a light blur under the status bar that fades out, and a
/// tint that fades from the background colour to clear. No hard band.
class TopFade extends StatelessWidget {
  final double statusBar;
  const TopFade({super.key, required this.statusBar});

  @override
  Widget build(BuildContext context) {
    final bg = AppColors.background;
    return Stack(
      children: [
        // Blur only the status bar strip so the time stays readable.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: statusBar,
          child: ClipRect(
            child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8), child: const SizedBox.expand()),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bg.withValues(alpha: 0.85), bg.withValues(alpha: 0.45), bg.withValues(alpha: 0)],
                stops: const [0, 0.45, 1],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Small title that floats under the top bar while a chat is scrolled.
class FloatingTitle {
  FloatingTitle._();
  static final text = ValueNotifier<String?>(null);
}

class FloatingTitlePill extends StatelessWidget {
  const FloatingTitlePill({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: FloatingTitle.text,
    builder: (context, t, _) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (c, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -0.3), end: Offset.zero).animate(a),
          child: c,
        ),
      ),
      child: t == null || t.trim().isEmpty
          ? const SizedBox.shrink()
          : Center(
              key: ValueKey(t),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.5),
                child: Opacity(
                  opacity: 0.85,
                  child: GlassBlur(
                    radius: 11,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      child: Text(
                        t,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    ),
  );
}
