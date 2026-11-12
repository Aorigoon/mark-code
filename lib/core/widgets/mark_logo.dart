import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Mark's logo: a rounded lowercase "m" whose last leg ends in a dot, the
/// "mark". One colour (white on dark, ink on light), drawn as vector so it
/// is sharp at any size. The glyph is centred in a square of [size].
class MarkLogo extends StatelessWidget {
  final double size;
  final Color? color;
  const MarkLogo({super.key, this.size = 24, this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: MarkLogoPainter(color ?? AppColors.textPrimary)),
  );
}

/// The logo inside a rounded square (app icon, avatars, about screen).
class MarkAppIcon extends StatelessWidget {
  final double size;
  const MarkAppIcon({super.key, this.size = 56});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: const Color(0xFF0B0B0C), borderRadius: BorderRadius.circular(size * 0.3)),
    child: MarkLogo(size: size * 0.62, color: Colors.white),
  );
}

class MarkLogoPainter extends CustomPainter {
  final Color color;
  const MarkLogoPainter(this.color);

  /// The glyph in a 100×100 box (same geometry as assets/brand/mark-logo.svg).
  static Path glyph() => Path()
    ..moveTo(20, 74.5)
    ..lineTo(20, 40.5)
    ..arcToPoint(const Offset(50, 40.5), radius: const Radius.circular(15))
    ..lineTo(50, 74.5)
    ..moveTo(50, 40.5)
    ..arcToPoint(const Offset(80, 40.5), radius: const Radius.circular(15))
    ..lineTo(80, 50.5);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 15
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(glyph(), stroke);
    canvas.drawCircle(const Offset(80, 74.5), 7.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(MarkLogoPainter old) => old.color != color;
}
