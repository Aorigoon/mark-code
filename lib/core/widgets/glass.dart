import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/ui_style.dart';

/// Frosted glass surface: blur + soft white gradient + hairline border.
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final double tint;
  const Glass({super.key, required this.child, this.radius = 24, this.padding, this.blur = 18, this.tint = 0.08});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.ink.withValues(alpha: tint + 0.03), AppColors.ink.withValues(alpha: tint * 0.35)],
              ),
              border: Border.all(color: AppColors.ink.withValues(alpha: 0.13), width: 0.8),
            ),
            child: child,
          ),
        ),
      );
}

/// Round glass icon button (sheet headers: collapse, close, more).
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final double size;
  const GlassIconButton({super.key, required this.icon, required this.onTap, this.tooltip, this.size = 40});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip ?? '',
        child: Material(
          color: AppColors.ink.withValues(alpha: 0.08),
          shape: CircleBorder(side: BorderSide(color: AppColors.ink.withValues(alpha: 0.10))),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Icon(icon, size: 20, color: AppColors.textPrimary)),
          ),
        ),
      );
}

class GlassMenuItem<T> {
  final T value;
  final IconData icon;
  final String label;
  final bool danger;
  const GlassMenuItem(this.value, this.icon, this.label, {this.danger = false});
}

/// Small frosted popup menu anchored under [anchor] (Reply · Copy · Share).
Future<T?> showGlassMenu<T>(BuildContext anchor, List<GlassMenuItem<T>> items) {
  final box = anchor.findRenderObject() as RenderBox?;
  final overlay = Navigator.of(anchor).overlay!.context.findRenderObject() as RenderBox;
  final origin = box == null ? Offset.zero : box.localToGlobal(Offset(box.size.width, box.size.height), ancestor: overlay);
  return Navigator.of(anchor).push<T>(PageRouteBuilder(
    opaque: false,
    barrierDismissible: true,
    barrierColor: Colors.black26,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, anim, _) => Stack(children: [
      Positioned.fill(child: GestureDetector(onTap: () => Navigator.pop(ctx))),
      Positioned(
        top: origin.dy + 6,
        right: (overlay.size.width - origin.dx).clamp(8.0, overlay.size.width),
        child: FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            alignment: Alignment.topRight,
            scale: Tween(begin: 0.85, end: 1.0).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
            child: Material(
              type: MaterialType.transparency,
              child: Glass(
                radius: 20,
                tint: 0.12,
                blur: 24,
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: IntrinsicWidth(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    for (final it in items)
                      InkWell(
                        onTap: () => Navigator.pop(ctx, it.value),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 11, 28, 11),
                          child: Row(children: [
                            Icon(it.icon, size: 19, color: it.danger ? AppColors.danger : AppColors.textPrimary),
                            const SizedBox(width: 14),
                            Text(it.label,
                                style: TextStyle(
                                    fontSize: 15, color: it.danger ? AppColors.danger : AppColors.textPrimary)),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    ]),
  ));
}

/// Tall sheet that opens at [initial] and drags up to full screen, with a
/// header (collapse icon · title · trailing). Used by the plan and preview.
Future<T?> showGlassPageSheet<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext context, ScrollController scroll, bool full) builder,
  List<Widget> Function(BuildContext context)? actions,
  double initial = 0.62,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      elevation: 0,
      showDragHandle: false,
      builder: (ctx) => _GlassPageSheet(title: title, builder: builder, actions: actions, initial: initial),
    );

class _GlassPageSheet extends StatefulWidget {
  final String title;
  final Widget Function(BuildContext, ScrollController, bool) builder;
  final List<Widget> Function(BuildContext)? actions;
  final double initial;
  const _GlassPageSheet({required this.title, required this.builder, this.actions, required this.initial});

  @override
  State<_GlassPageSheet> createState() => _GlassPageSheetState();
}

class _GlassPageSheetState extends State<_GlassPageSheet> {
  final _ctrl = DraggableScrollableController();
  bool _full = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() {
      final f = _ctrl.isAttached && _ctrl.size > 0.97;
      if (f != _full) setState(() => _full = f);
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toggle() {
    if (!_ctrl.isAttached) return;
    _ctrl.animateTo(_full ? widget.initial : 1.0,
        duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        controller: _ctrl,
        expand: false,
        initialChildSize: widget.initial,
        minChildSize: 0.3,
        maxChildSize: 1.0,
        snap: true,
        snapSizes: [widget.initial],
        // Hosts WebViews (live preview): nearly opaque and no backdrop blur,
        // since a BackdropFilter around a platform view misbehaves on Android.
        builder: (ctx, scroll) => SmokedSheetFrame(
          expand: true,
          opacity: 0.95,
          blur: 0,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Row(children: [
                GlassIconButton(
                  icon: _full ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
                  tooltip: _full ? 'Collapse' : 'Full screen',
                  onTap: _toggle,
                ),
                Expanded(
                  child: Text(widget.title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                ),
                ...?widget.actions?.call(ctx),
              ]),
            ),
            Expanded(child: widget.builder(ctx, scroll, _full)),
          ]),
        ),
      );
}


/// Card like a Hark summary: a frosted glass frame with a big serif title on
/// top and a solid inner panel (white in light mode, near-black in dark).
class GlassTitledCard extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  final double titleSize;
  final EdgeInsets innerPadding;
  const GlassTitledCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.titleSize = 26,
    this.innerPadding = const EdgeInsets.fromLTRB(18, 16, 18, 14),
  });

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    return Glass(
      radius: 30,
      tint: 0.07,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 18, 10, 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.3,
                        fontSize: titleSize,
                        height: 1.15,
                        color: AppColors.textPrimary)),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ]),
          ),
          Container(
            padding: innerPadding,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: light ? Colors.white.withValues(alpha: 0.94) : const Color(0xFF1C1C1F),
              borderRadius: BorderRadius.circular(24),
            ),
            child: child,
          ),
        ]),
      ),
    );
  }
}

/// Bottom sheet made of frosted glass: the page shows through, blurred.
/// Same smoked surface as every other sheet ([showSmokedSheet]).
Future<T?> showGlassSheet<T>(BuildContext context, {required WidgetBuilder builder}) =>
    showSmokedSheet<T>(context, builder: builder);

/// Kept for older callers: the app's sheet surface.
class GlassSheetFrame extends StatelessWidget {
  final Widget child;
  const GlassSheetFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) => SmokedSheetFrame(child: child);
}

/// The one way the app opens a modal bottom sheet: a "smoked glass" panel
/// (dark: near-black, ~86% opaque; light: cool grey with a lifted shadow),
/// light backdrop blur, rounded top and a grab bar. Grouped content inside
/// sits in [SheetPanel] cards, which are the raised layer in both modes.
///
/// [handle] false when the sheet draws its own top. Sheets that host a live
/// WebView pass [blur] 0 and [opacity] 1 (no BackdropFilter around a platform
/// view). [expand] fills the height it is given instead of sizing to content.
Future<T?> showSmokedSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  bool isDismissible = true,
  bool enableDrag = true,
  BoxConstraints? constraints,
  bool handle = true,
  double opacity = SmokedSheetFrame.defaultOpacity,
  bool fullWidth = false,
  double blur = 20,
  bool expand = false,
}) {
  // [fullWidth]: edge to edge on any screen (Material caps sheets at 640 wide).
  final w = MediaQuery.sizeOf(context).width;
  final c = fullWidth
      ? BoxConstraints(minWidth: w, maxWidth: w, maxHeight: constraints?.maxHeight ?? double.infinity)
      : constraints;
  return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      useRootNavigator: useRootNavigator,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      constraints: c,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      elevation: 0,
      showDragHandle: false,
      clipBehavior: Clip.none,
      builder: (ctx) =>
          SmokedSheetFrame(handle: handle, opacity: opacity, blur: blur, expand: expand, child: builder(ctx)),
    );
}

/// Smoked glass sheet surface. Sizes to its child (up to the sheet's max
/// height); with [expand] it fills the space it is given instead.
class SmokedSheetFrame extends StatelessWidget {
  static const double defaultOpacity = 0.86;
  static const double radius = 28;

  final Widget child;
  final bool handle;
  final double opacity;
  final double blur;
  final bool expand;
  const SmokedSheetFrame({
    super.key,
    required this.child,
    this.handle = true,
    this.opacity = defaultOpacity,
    this.blur = 20,
    this.expand = false,
  });

  /// Surface color for the given opacity. Dark: near-black, with lighter grey
  /// cards on it. Light: the same layering flipped, a cool grey sheet with
  /// pure white cards on it (see [SheetLook]).
  static Color surface(double opacity) => AppColors.light
      ? SheetLook.lightSurface.withValues(alpha: (opacity + 0.08).clamp(0.0, 1.0))
      : const Color(0xFF26262C).withValues(alpha: opacity);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: UiStyle.instance,
        builder: (context, _) =>
            // Sheets over a live WebView (blur 0) always stay smoked.
            UiStyle.instance.glassSheet && blur > 0 ? _frosted(context) : _smoked(context),
      );

  Widget _body() => Column(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (handle) const SheetHandle(),
          if (expand) Expanded(child: child) else Flexible(child: child),
        ],
      );

  /// Every sheet shows the grab bar; sheets with their own top get it laid over.
  Widget _withBar(Widget body) => handle ? body : withSheetGrabber(body);

  /// Frosted glass: strong backdrop blur, a translucent tint, a soft border
  /// and a shadow that lifts it off the page. In light mode the tint is a cool
  /// grey so the white cards inside stand out, like the grey cards do in dark.
  Widget _frosted(BuildContext context) {
    const r = BorderRadius.vertical(top: Radius.circular(radius));
    final light = AppColors.light;
    // No drop shadow: it showed as a dark band above the sheet's top edge.
    return ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 42, sigmaY: 42),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              // A faint base under the tint keeps text readable on any page.
              color: light ? SheetLook.lightSurface.withValues(alpha: 0.62) : const Color(0xFF2A2A31).withValues(alpha: 0.55),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: r,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: light
                      ? [Colors.white.withValues(alpha: 0.42), SheetLook.lightSurface.withValues(alpha: 0.30)]
                      : [Colors.white.withValues(alpha: 0.24), Colors.white.withValues(alpha: 0.14)],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: light ? 0.85 : 0.16), width: 0.8),
              ),
              child: Stack(children: [
                GlassSheetScope(child: Material(type: MaterialType.transparency, child: _withBar(_body()))),
              ]),
            ),
          ),
        ),
      );
  }

  Widget _smoked(BuildContext context) {
    const r = BorderRadius.vertical(top: Radius.circular(radius));
    final light = AppColors.light;
    final body = _withBar(_body());
    Widget panel = DecoratedBox(
      // Muse jaisi grey sheet: upar halki grey, neeche gehri grey,
      // kinare par bareek hairline — kaala dabba nahi.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: light
              ? [const Color(0xFFF6F6F9), SheetLook.lightSurface]
              : [
                  const Color(0xFF2E2E35).withValues(alpha: opacity),
                  const Color(0xFF212127).withValues(alpha: opacity),
                ],
        ),
        borderRadius: r,
        border: Border.all(
          color: light ? Colors.white.withValues(alpha: 0.9) : Colors.white.withValues(alpha: 0.10),
          width: 0.8,
        ),
      ),
      child: Stack(children: [
        Material(type: MaterialType.transparency, child: body),
      ]),
    );
    if (blur > 0) {
      panel = BackdropFilter(filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: panel);
    }
    // No drop shadow: it showed as a dark band above the sheet's top edge.
    return ClipRRect(borderRadius: r, child: panel);
  }
}

/// Top of a sheet: the small rounded grab bar (drag down to close).
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(height: 18, child: SheetGrabber());
}

/// The grab bar itself, centred near the top of whatever it sits in.
class SheetGrabber extends StatelessWidget {
  const SheetGrabber({super.key});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.only(top: 7),
          width: 38,
          height: 4.5,
          decoration: BoxDecoration(
            color: AppColors.ink.withValues(alpha: AppColors.light ? 0.22 : 0.26),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      );
}

/// Lays the grab bar over a sheet that draws its own top (no extra space).
Widget withSheetGrabber(Widget child) => Stack(children: [
      child,
      const Positioned(top: 0, left: 0, right: 0, child: IgnorePointer(child: SheetGrabber())),
    ]);

/// Marks content inside a light frosted [SmokedSheetFrame], so grouped cards
/// can use a translucent fill instead of the solid grey.
class GlassSheetScope extends InheritedWidget {
  const GlassSheetScope({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GlassSheetScope>() != null;

  @override
  bool updateShouldNotify(GlassSheetScope oldWidget) => false;
}

/// A row group inside a sheet: the shared sheet card with hairline dividers.
class GlassGroup extends StatelessWidget {
  final List<Widget> children;
  const GlassGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SheetPanel(
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 18, endIndent: 18, color: SheetLook.divider()),
              children[i],
            ],
          ]),
        ),
      );
}

/// The one look every bottom sheet shares, in both modes:
/// a sheet surface, inner cards that sit clearly above it, hairline edges.
///
/// Dark: near-black sheet, lighter grey cards. Light: cool grey sheet, pure
/// white cards with a hairline border and a soft shadow, so the layers read
/// the same way (cards are the "raised" layer in both).
abstract final class SheetLook {
  /// Light sheet surface (iOS grouped background).
  static const Color lightSurface = Color(0xFFF0F0F5);

  /// Fill of an inner card. Inside a frosted sheet ([GlassSheetScope]) the
  /// card is a touch translucent so the glass still shows.
  static Color card(BuildContext context) {
    final glass = GlassSheetScope.of(context);
    if (AppColors.light) return glass ? Colors.white.withValues(alpha: 0.9) : Colors.white;
    return glass ? Colors.white.withValues(alpha: 0.09) : AppColors.surfaceHigh;
  }

  /// Raised fill for a control inside a card (icon squares, chips).
  static Color raised() => AppColors.light ? const Color(0xFFF0F0F5) : AppColors.surfaceHigher;

  /// Hairline around a card.
  static Color hairline() =>
      AppColors.light ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.045);

  /// Divider between rows in a card.
  static Color divider() =>
      AppColors.light ? Colors.black.withValues(alpha: 0.075) : Colors.white.withValues(alpha: 0.065);

  /// Soft lift under a card (none in dark, where the lighter fill does it).
  static List<BoxShadow> cardShadow() => AppColors.light
      ? [
          BoxShadow(color: Colors.black.withValues(alpha: 0.045), blurRadius: 14, offset: const Offset(0, 3)),
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 2, offset: const Offset(0, 1)),
        ]
      : const [];

  /// Decoration for a plain container card on a sheet (fields, logs).
  static BoxDecoration cardDecoration(BuildContext context, {double radius = 20}) => BoxDecoration(
        color: card(context),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: hairline(), width: 0.7),
        boxShadow: cardShadow(),
      );

  /// Shadow above the sheet itself.
  static List<BoxShadow> sheetShadow() => [
        BoxShadow(
          color: Colors.black.withValues(alpha: AppColors.light ? 0.20 : 0.28),
          blurRadius: 40,
          offset: const Offset(0, -6),
        ),
      ];
}

/// An inner card on a sheet ([SheetLook]): fill, hairline, soft shadow, ink
/// splashes clipped to its shape. [edgeToEdge] runs it full width with only
/// top and bottom hairlines.
class SheetPanel extends StatelessWidget {
  final Widget child;
  final double radius;
  final bool edgeToEdge;
  final Color? color;
  const SheetPanel({super.key, required this.child, this.radius = 20, this.edgeToEdge = false, this.color});

  @override
  Widget build(BuildContext context) {
    final side = BorderSide(color: SheetLook.hairline(), width: 0.7);
    final ShapeBorder shape = edgeToEdge
        ? Border(top: side, bottom: side)
        : RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: side);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: edgeToEdge ? null : BorderRadius.circular(radius),
        boxShadow: SheetLook.cardShadow(),
      ),
      child: Material(
        color: color ?? SheetLook.card(context),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
