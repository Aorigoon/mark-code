import 'package:flutter/material.dart';

/// Mark's own back arrow styles.
/// - [MarkBackStyle.echo]: a bold chevron with a fainter "echo" chevron
///   trailing behind it, like motion going back.
/// - [MarkBackStyle.drop]: a filled, rounded arrow tip on a short shaft.
/// - [MarkBackStyle.swoosh]: arrow whose tail sweeps down, with a dot.
enum MarkBackStyle { echo, drop, swoosh }

/// Mark's back arrow, drawn (not a font icon) so it stays crisp.
class MarkBackIcon extends StatelessWidget {
  static MarkBackStyle defaultStyle = MarkBackStyle.swoosh;
  final double size;
  final Color? color;
  final MarkBackStyle? style;
  const MarkBackIcon({super.key, this.size = 22, this.color, this.style});

  @override
  Widget build(BuildContext context) {
    // Plain back arrow everywhere (Zain, v1.42): no drawn swoosh.
    final c = color ?? IconTheme.of(context).color ?? Colors.black;
    return Semantics(
      label: 'Back',
      child: SizedBox.square(
        dimension: size,
        child: Icon(Icons.arrow_back_rounded, size: size, color: c),
      ),
    );
  }
}

// ignore: unused_element
class _BackPainter extends CustomPainter {
  final Color color;
  final MarkBackStyle style;
  _BackPainter(this.color, this.style);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    Offset p(double x, double y) => Offset(x * w, y * w);
    Paint line(double width, [double alpha = 1]) => Paint()
      ..color = color.withValues(alpha: color.a * alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path chevron(double x, double half, double depth) => Path()
      ..moveTo(p(x + depth, 0.5 - half).dx, p(x + depth, 0.5 - half).dy)
      ..lineTo(p(x, 0.5).dx, p(x, 0.5).dy)
      ..lineTo(p(x + depth, 0.5 + half).dx, p(x + depth, 0.5 + half).dy);

    switch (style) {
      case MarkBackStyle.echo:
        // Faint echo behind, bold chevron in front.
        canvas.drawPath(chevron(0.55, 0.20, 0.20), line(0.10, 0.35));
        canvas.drawPath(chevron(0.26, 0.28, 0.27), line(0.13));
      case MarkBackStyle.drop:
        final tip = Path()
          ..moveTo(p(0.12, 0.5).dx, p(0.12, 0.5).dy)
          ..lineTo(p(0.46, 0.22).dx, p(0.46, 0.22).dy)
          ..quadraticBezierTo(p(0.52, 0.5).dx, p(0.52, 0.5).dy, p(0.46, 0.78).dx, p(0.46, 0.78).dy)
          ..close();
        canvas.drawPath(
          tip,
          Paint()
            ..color = color
            ..style = PaintingStyle.fill
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(tip, line(0.06));
        canvas.drawLine(p(0.44, 0.5), p(0.86, 0.5), line(0.12));
      case MarkBackStyle.swoosh:
        canvas.drawPath(
          Path()
            ..moveTo(p(0.42, 0.18).dx, p(0.42, 0.18).dy)
            ..lineTo(p(0.10, 0.45).dx, p(0.10, 0.45).dy)
            ..lineTo(p(0.42, 0.72).dx, p(0.42, 0.72).dy),
          line(0.11),
        );
        canvas.drawPath(
          Path()
            ..moveTo(p(0.13, 0.45).dx, p(0.13, 0.45).dy)
            ..cubicTo(p(0.50, 0.45).dx, p(0.50, 0.45).dy, p(0.76, 0.47).dx, p(0.76, 0.47).dy, p(0.80, 0.68).dx, p(0.80, 0.68).dy),
          line(0.11),
        );
        canvas.drawCircle(p(0.85, 0.88), w * 0.07, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_BackPainter old) => old.color != color || old.style != style;
}
