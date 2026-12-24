import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lucide-style stroke icons (24 viewBox, stroke 2, round caps) drawn with
/// CustomPaint, the same pattern as the app's other custom icons. Only the
/// glyphs the desktop sidebar needs.
enum LucideGlyph {
  messageCirclePlus,
  calendarClock,
  blocks,
  folder,
  folderOpen,
  search,
  ellipsis,
  chevronDown,
  chevronRight,
  plus,
  terminal,
  settings,
  pin,
  listTree,
}

class LucideIcon extends StatelessWidget {
  final LucideGlyph glyph;
  final double size;
  final Color? color;
  const LucideIcon(this.glyph, {super.key, this.size = 16, this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _LucidePainter(glyph, color ?? IconTheme.of(context).color ?? Colors.black),
        ),
      );
}

class _LucidePainter extends CustomPainter {
  final LucideGlyph glyph;
  final Color color;
  _LucidePainter(this.glyph, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.scale(s);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    void line(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), p);
    void circle(double cx, double cy, double r) => canvas.drawCircle(Offset(cx, cy), r, p);
    void rrect(double l, double t, double r, double b, double rad) => canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(l, t, r, b), Radius.circular(rad)), p);
    void path(List<Offset> pts, {bool close = false}) {
      final pa = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        pa.lineTo(o.dx, o.dy);
      }
      if (close) pa.close();
      canvas.drawPath(pa, p);
    }

    switch (glyph) {
      case LucideGlyph.messageCirclePlus:
        // Speech bubble outline with a plus inside.
        canvas.drawArc(const Rect.fromLTRB(3, 3, 21, 21), math.pi * 0.75, math.pi * 1.65, false, p);
        path(const [Offset(6.5, 18.5), Offset(4, 21), Offset(8, 20)]);
        line(12, 8, 12, 16);
        line(8, 12, 16, 12);
      case LucideGlyph.calendarClock:
        rrect(3, 4, 21, 20, 2);
        line(16, 2, 16, 6);
        line(8, 2, 8, 6);
        line(3, 10, 21, 10);
        circle(16.5, 16.5, 3.5);
        line(16.5, 14.8, 16.5, 16.5);
        line(16.5, 16.5, 17.8, 17.3);
      case LucideGlyph.blocks:
        rrect(3, 3, 10, 10, 1.5);
        rrect(14, 3, 21, 10, 1.5);
        rrect(3, 14, 10, 21, 1.5);
        rrect(14, 14, 21, 21, 1.5);
      case LucideGlyph.folder:
        path(const [
          Offset(3, 20), Offset(3, 6), Offset(4.5, 4.5), Offset(9, 4.5),
          Offset(11, 7), Offset(19.5, 7), Offset(21, 8.5), Offset(21, 20),
        ], close: true);
      case LucideGlyph.folderOpen:
        path(const [
          Offset(3, 18), Offset(3, 6), Offset(4.5, 4.5), Offset(9, 4.5),
          Offset(11, 7), Offset(19.5, 7), Offset(21, 8.5),
        ]);
        path(const [Offset(5.5, 20), Offset(8, 11), Offset(21.5, 11), Offset(19, 20)], close: true);
      case LucideGlyph.search:
        circle(11, 11, 7);
        line(21, 21, 16.5, 16.5);
      case LucideGlyph.ellipsis:
        for (final x in [5.0, 12.0, 19.0]) {
          canvas.drawCircle(Offset(x, 12), 1.4, fill);
        }
      case LucideGlyph.chevronDown:
        path(const [Offset(6, 9), Offset(12, 15), Offset(18, 9)]);
      case LucideGlyph.chevronRight:
        path(const [Offset(9, 6), Offset(15, 12), Offset(9, 18)]);
      case LucideGlyph.plus:
        line(12, 5, 12, 19);
        line(5, 12, 19, 12);
      case LucideGlyph.terminal:
        rrect(3, 4, 21, 20, 2);
        path(const [Offset(7, 9), Offset(10, 12), Offset(7, 15)]);
        line(13, 15, 17, 15);
      case LucideGlyph.settings:
        // Sliders-horizontal, Lucide's settings-adjacent glyph.
        line(4, 6, 11, 6);
        line(15, 6, 20, 6);
        circle(13, 6, 2);
        line(4, 12, 7, 12);
        line(11, 12, 20, 12);
        circle(9, 12, 2);
        line(4, 18, 13, 18);
        line(17, 18, 20, 18);
        circle(15, 18, 2);
      case LucideGlyph.pin:
        path(const [
          Offset(12, 17), Offset(12, 22),
        ]);
        path(const [
          Offset(9, 3), Offset(15, 3), Offset(14, 9), Offset(17, 12),
          Offset(17, 14), Offset(7, 14), Offset(7, 12), Offset(10, 9),
        ], close: true);
      case LucideGlyph.listTree:
        line(8, 6, 21, 6);
        line(8, 12, 21, 12);
        line(8, 18, 21, 18);
        path(const [Offset(3, 5), Offset(4, 6), Offset(3, 7)]);
        path(const [Offset(3, 11), Offset(4, 12), Offset(3, 13)]);
        path(const [Offset(3, 17), Offset(4, 18), Offset(3, 19)]);
    }
  }

  @override
  bool shouldRepaint(_LucidePainter old) => old.glyph != glyph || old.color != color;
}
