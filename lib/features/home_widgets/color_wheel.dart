import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass.dart' show SheetLook;

/// Card fill inside sheets (same as the app's grouped sheet cards).
Color studioCardColor(BuildContext context) => SheetLook.card(context);

/// Hue / saturation colour wheel with a brightness bar, under a row of four
/// quick swatches, all in one rounded card (like Hark's profile colour picker).
/// Calls [onChanged] while dragging and [onDone] when a drag ends or a swatch
/// is tapped (to remember the colour).
class ColorWheelCard extends StatefulWidget {
  final Color value;
  final ValueChanged<Color> onChanged;
  final ValueChanged<Color>? onDone;
  final List<Color> swatches;
  final double wheelSize;
  const ColorWheelCard({
    super.key,
    required this.value,
    required this.onChanged,
    this.onDone,
    this.swatches = const [],
    this.wheelSize = 220,
  });

  @override
  State<ColorWheelCard> createState() => _ColorWheelCardState();
}

class _ColorWheelCardState extends State<ColorWheelCard> {
  late HSVColor _hsv = HSVColor.fromColor(widget.value.withAlpha(255));

  @override
  void didUpdateWidget(ColorWheelCard old) {
    super.didUpdateWidget(old);
    if (widget.value.toARGB32() != _hsv.toColor().toARGB32() && widget.value != old.value) {
      _hsv = HSVColor.fromColor(widget.value.withAlpha(255));
    }
  }

  void _set(HSVColor h) {
    setState(() => _hsv = h);
    widget.onChanged(h.toColor());
  }

  void _wheel(Offset local, double size) {
    final c = Offset(size / 2, size / 2);
    final d = local - c;
    final r = size / 2;
    final sat = (d.distance / r).clamp(0.0, 1.0);
    final hue = (math.atan2(d.dy, d.dx) * 180 / math.pi + 360) % 360;
    // Picking on the wheel brings a near-black colour back to full brightness.
    _set(HSVColor.fromAHSV(1, hue, sat, _hsv.value < 0.25 ? 1 : _hsv.value));
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.wheelSize;
    final sw = widget.swatches.take(4).toList();
    final hex = '#${(_hsv.toColor().toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: studioCardColor(context),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.ink.withValues(alpha: 0.06)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          for (final c in sw)
            Expanded(
              child: Center(
                child: _Swatch(
                  color: c,
                  selected: c.toARGB32() == _hsv.toColor().toARGB32(),
                  onTap: () {
                    _set(HSVColor.fromColor(c));
                    widget.onDone?.call(c);
                  },
                ),
              ),
            ),
          // The colour being made, with its hex code.
          Expanded(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _hsv.toColor(),
                    border: Border.all(color: AppColors.ink, width: 2.4),
                  ),
                ),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 18),
        SizedBox(
          width: size,
          height: size,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (e) => _wheel(e.localPosition, size),
            onPanUpdate: (e) => _wheel(e.localPosition, size),
            onPanEnd: (_) => widget.onDone?.call(_hsv.toColor()),
            onTapUp: (_) => widget.onDone?.call(_hsv.toColor()),
            child: RepaintBoundary(child: CustomPaint(painter: _WheelPainter(_hsv))),
          ),
        ),
        const SizedBox(height: 18),
        Row(children: [
          Icon(Icons.brightness_6_rounded, size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: _ValueBar(
              hsv: _hsv,
              onChanged: (v) => _set(_hsv.withValue(v)),
              onDone: () => widget.onDone?.call(_hsv.toColor()),
            ),
          ),
          const SizedBox(width: 12),
          Text(hex,
              style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary)),
        ]),
      ]),
    );
  }
}

class _Swatch extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _Swatch({required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 40,
          height: 40,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: selected ? AppColors.ink : Colors.transparent, width: 2),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(color: AppColors.ink.withValues(alpha: 0.12)),
            ),
          ),
        ),
      );
}

class _WheelPainter extends CustomPainter {
  final HSVColor hsv;
  _WheelPainter(this.hsv);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const SweepGradient(colors: [
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ]).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()..shader = const RadialGradient(colors: [Color(0xFFFFFFFF), Color(0x00FFFFFF)]).createShader(rect),
    );
    // The wheel always shows full brightness (the bar below sets it), only
    // dimmed a little so a dark pick still reads as dark.
    if (hsv.value < 1) {
      canvas.drawCircle(c, r, Paint()..color = Colors.black.withValues(alpha: (1 - hsv.value) * 0.35));
    }
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.black.withValues(alpha: 0.12));
    // Thumb.
    final a = hsv.hue * math.pi / 180;
    final p = c + Offset(math.cos(a), math.sin(a)) * (hsv.saturation * r);
    canvas.drawCircle(p, 14, Paint()..color = Colors.black.withValues(alpha: 0.25)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawCircle(p, 13, Paint()..color = Colors.white);
    canvas.drawCircle(p, 10, Paint()..color = hsv.toColor());
  }

  @override
  bool shouldRepaint(_WheelPainter o) => o.hsv != hsv;
}

/// Brightness bar: black to the full colour.
class _ValueBar extends StatelessWidget {
  final HSVColor hsv;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;
  const _ValueBar({required this.hsv, required this.onChanged, required this.onDone});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        void at(double x) => onChanged((x / w).clamp(0.02, 1.0));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanDown: (e) => at(e.localPosition.dx),
          onPanUpdate: (e) => at(e.localPosition.dx),
          onPanEnd: (_) => onDone(),
          child: SizedBox(
            height: 30,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
              Container(
                height: 14,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  gradient: LinearGradient(colors: [Colors.black, hsv.withValue(1).toColor()]),
                  border: Border.all(color: AppColors.ink.withValues(alpha: 0.12)),
                ),
              ),
              Positioned(
                left: (hsv.value * w - 13).clamp(-4.0, w - 22),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hsv.toColor(),
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 6)],
                  ),
                ),
              ),
            ]),
          ),
        );
      });
}
