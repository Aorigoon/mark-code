import 'dart:math' as math;

import 'package:flutter/material.dart';

/// What the Mark cat is doing. Shared by the in-app preview and the
/// home-screen widget frames (see features/home_widgets).
enum CatMood {
  /// App closed / nothing running: curled up asleep, z's rising.
  sleep,

  /// The AI is working: typing on a little laptop.
  work,

  /// The AI needs the user: waving with a "!" bubble.
  ask,

  /// Run finished: jumping and dancing with confetti.
  done,
}

/// Fur colours the user can pick.
enum CatCoat {
  ginger('Ginger', Color(0xFFF4A259), Color(0xFFD9803A), Color(0xFFFFE3C4)),
  grey('Grey', Color(0xFFA7ADBA), Color(0xFF7E8494), Color(0xFFE9ECF2)),
  black('Black', Color(0xFF45454F), Color(0xFF2C2C34), Color(0xFF6A6A76)),
  white('White', Color(0xFFF6F3EE), Color(0xFFD8D2C8), Color(0xFFFFFFFF)),
  calico('Calico', Color(0xFFF7EBDD), Color(0xFFDA8A4B), Color(0xFFFFFFFF)),
  siamese('Siamese', Color(0xFFF3E6D3), Color(0xFF6B4E3D), Color(0xFFFFF8EE)),
  tuxedo('Tuxedo', Color(0xFF2E2E36), Color(0xFF1C1C22), Color(0xFFFFFFFF)),
  lilac('Lilac', Color(0xFFC9B6F2), Color(0xFF9C86D8), Color(0xFFF1EAFF));

  final String label;
  final Color fur;
  final Color shade;
  final Color belly;
  const CatCoat(this.label, this.fur, this.shade, this.belly);

  static CatCoat byName(String? n) => CatCoat.values.firstWhere((c) => c.name == n, orElse: () => CatCoat.ginger);
}

/// Arbitrary fur colours for a character (custom coat picked on a colour wheel).
/// [fur] is the main colour, [shade] stripes / spots / trim, [belly] muzzle,
/// belly and paws.
@immutable
class PetColors {
  final Color fur;
  final Color shade;
  final Color belly;
  const PetColors(this.fur, this.shade, this.belly);

  /// Shade and belly derived from one colour.
  factory PetColors.from(Color c) {
    final h = HSLColor.fromColor(c);
    return PetColors(
      c,
      h.withLightness((h.lightness * 0.72).clamp(0.0, 1.0)).toColor(),
      h.withLightness((h.lightness + (1 - h.lightness) * 0.72).clamp(0.0, 1.0)).withSaturation(h.saturation * 0.7).toColor(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PetColors && other.fur == fur && other.shade == shade && other.belly == belly;
  @override
  int get hashCode => Object.hash(fur, shade, belly);
}

/// Something the cat wears.
enum CatAccessory {
  none('None'),
  headphones('Headphones'),
  glasses('Glasses'),
  bow('Bow'),
  crown('Crown'),
  wizard('Wizard'),
  beanie('Beanie');

  final String label;
  const CatAccessory(this.label);
  static CatAccessory byName(String? n) =>
      CatAccessory.values.firstWhere((c) => c.name == n, orElse: () => CatAccessory.none);
}

/// Animated cat for the app (loops its mood on its own).
class CatPet extends StatefulWidget {
  final CatMood mood;
  final CatCoat coat;
  final CatAccessory accessory;
  final double size;
  const CatPet(
      {super.key, required this.mood, this.coat = CatCoat.ginger, this.accessory = CatAccessory.none, this.size = 120});

  @override
  State<CatPet> createState() => _CatPetState();
}

class _CatPetState extends State<CatPet> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: CatPainter.loop(widget.mood))..repeat();

  @override
  void didUpdateWidget(CatPet old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood) {
      _c.duration = CatPainter.loop(widget.mood);
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            size: Size.square(widget.size),
            painter: CatPainter(mood: widget.mood, coat: widget.coat, accessory: widget.accessory, t: _c.value),
          ),
        ),
      );
}

/// Draws the cat in a square. [t] is the loop phase, 0..1.
class CatPainter extends CustomPainter {
  final CatMood mood;
  final CatCoat coat;
  final CatAccessory accessory;
  final double t;

  /// Custom fur colours; when set they replace [coat]'s (and its pattern).
  final PetColors? colors;
  CatPainter({required this.mood, required this.coat, this.accessory = CatAccessory.none, required this.t, this.colors});

  Color get _furC => colors?.fur ?? coat.fur;
  Color get _shadeC => colors?.shade ?? coat.shade;
  Color get _bellyC => colors?.belly ?? coat.belly;

  /// The coat pattern applies only to the preset coat.
  CatCoat? get _pattern => colors == null ? coat : null;

  /// Length of one animation loop per mood.
  static Duration loop(CatMood m) => switch (m) {
        CatMood.sleep => const Duration(milliseconds: 3200),
        CatMood.work => const Duration(milliseconds: 1400),
        CatMood.ask => const Duration(milliseconds: 1600),
        CatMood.done => const Duration(milliseconds: 1200),
      };

  static const _ink = Color(0xFF2A2230);
  static const _pink = Color(0xFFFF9EB1);

  double get _w => 2 * math.pi * t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    switch (mood) {
      case CatMood.sleep:
        _sleep(canvas);
      case CatMood.work:
        _work(canvas);
      case CatMood.ask:
        _ask(canvas);
      case CatMood.done:
        _done(canvas);
    }
    canvas.restore();
  }

  Paint _fill(Color c) => Paint()
    ..color = c
    ..isAntiAlias = true;
  Paint _line(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  void _shadow(Canvas c, double cx, double y, double w, [double a = 0.22]) {
    c.drawOval(Rect.fromCenter(center: Offset(cx, y), width: w, height: w * 0.16),
        _fill(Colors.black.withValues(alpha: a)));
  }

  // ---------------------------------------------------------------- head

  /// Head centred at (cx, cy), radius r. [eyes]: 'open', 'closed', 'happy', 'look'.
  void _head(Canvas c, double cx, double cy, double r,
      {String eyes = 'open', double earTwitch = 0, bool mouthOpen = false, double lookX = 0, double lookY = 0}) {
    final fur = _fill(_furC);
    final outline = _line(_ink.withValues(alpha: 0.85), 1.6);
    // Ears.
    for (final s in [-1.0, 1.0]) {
      final tw = s > 0 ? earTwitch : 0.0;
      c.save();
      c.translate(cx + s * r * 0.62, cy - r * 0.55);
      c.rotate(s * (0.28 + tw));
      final ear = Path()
        ..moveTo(-r * 0.36, r * 0.18)
        ..quadraticBezierTo(-r * 0.12, -r * 0.62, 0, -r * 0.7)
        ..quadraticBezierTo(r * 0.12, -r * 0.62, r * 0.36, r * 0.18)
        ..close();
      c.drawPath(ear, fur);
      c.drawPath(ear, outline);
      final inner = Path()
        ..moveTo(-r * 0.2, r * 0.08)
        ..quadraticBezierTo(-r * 0.06, -r * 0.4, 0, -r * 0.46)
        ..quadraticBezierTo(r * 0.06, -r * 0.4, r * 0.2, r * 0.08)
        ..close();
      c.drawPath(inner, _fill(_pink.withValues(alpha: 0.9)));
      c.restore();
    }
    // Face: wide at the cheeks.
    final face = Path()
      ..moveTo(cx, cy - r * 0.92)
      ..cubicTo(cx + r * 0.78, cy - r * 0.92, cx + r * 1.12, cy - r * 0.2, cx + r * 1.06, cy + r * 0.28)
      ..cubicTo(cx + r * 1.0, cy + r * 0.82, cx + r * 0.5, cy + r * 0.92, cx, cy + r * 0.92)
      ..cubicTo(cx - r * 0.5, cy + r * 0.92, cx - r * 1.0, cy + r * 0.82, cx - r * 1.06, cy + r * 0.28)
      ..cubicTo(cx - r * 1.12, cy - r * 0.2, cx - r * 0.78, cy - r * 0.92, cx, cy - r * 0.92)
      ..close();
    c.drawPath(face, fur);
    if (_pattern == CatCoat.calico) {
      c.save();
      c.clipPath(face);
      c.drawCircle(Offset(cx - r * 0.7, cy - r * 0.6), r * 0.62, _fill(_shadeC));
      c.drawCircle(Offset(cx + r * 0.85, cy - r * 0.7), r * 0.42, _fill(const Color(0xFF3B3236)));
      c.restore();
    } else if (_pattern == CatCoat.siamese) {
      c.save();
      c.clipPath(face);
      c.drawOval(Rect.fromCenter(center: Offset(cx, cy + r * 0.3), width: r * 1.5, height: r * 1.1), _fill(_shadeC.withValues(alpha: 0.75)));
      c.restore();
    } else if (_pattern == CatCoat.tuxedo) {
      c.save();
      c.clipPath(face);
      final bib = Path()
        ..moveTo(cx - r * 0.35, cy + r)
        ..lineTo(cx, cy - r * 0.35)
        ..lineTo(cx + r * 0.35, cy + r)
        ..close();
      c.drawPath(bib, _fill(Colors.white));
      c.restore();
    } else {
      // Forehead stripes.
      final st = _line(_shadeC, r * 0.11);
      for (final dx in [-0.22, 0.0, 0.22]) {
        c.drawLine(Offset(cx + r * dx, cy - r * 0.9), Offset(cx + r * dx * 0.8, cy - r * (dx == 0 ? 0.55 : 0.64)), st);
      }
    }
    // Muzzle.
    c.drawOval(Rect.fromCenter(center: Offset(cx, cy + r * 0.42), width: r * 1.0, height: r * 0.62), _fill(_bellyC));
    c.drawPath(face, outline);
    // Blush.
    for (final s in [-1.0, 1.0]) {
      c.drawOval(Rect.fromCenter(center: Offset(cx + s * r * 0.66, cy + r * 0.34), width: r * 0.36, height: r * 0.2),
          _fill(_pink.withValues(alpha: 0.55)));
    }
    // Eyes.
    final ey = cy + r * 0.02;
    for (final s in [-1.0, 1.0]) {
      final ex = cx + s * r * 0.42;
      switch (eyes) {
        case 'closed':
          final p = Path()
            ..moveTo(ex - r * 0.17, ey)
            ..quadraticBezierTo(ex, ey + r * 0.14, ex + r * 0.17, ey);
          c.drawPath(p, _line(_ink, 1.8));
        case 'happy':
          final p = Path()
            ..moveTo(ex - r * 0.17, ey + r * 0.06)
            ..quadraticBezierTo(ex, ey - r * 0.16, ex + r * 0.17, ey + r * 0.06);
          c.drawPath(p, _line(_ink, 2.0));
        default:
          final o = Offset(ex + lookX * r * 0.06, ey + lookY * r * 0.06);
          c.drawOval(Rect.fromCenter(center: o, width: r * 0.27, height: r * 0.34), _fill(_ink));
          c.drawCircle(o.translate(-r * 0.04, -r * 0.07), r * 0.06, _fill(Colors.white));
          c.drawCircle(o.translate(r * 0.05, r * 0.06), r * 0.03, _fill(Colors.white.withValues(alpha: 0.8)));
      }
    }
    // Nose + mouth.
    final ny = cy + r * 0.3;
    final nose = Path()
      ..moveTo(cx - r * 0.09, ny)
      ..lineTo(cx + r * 0.09, ny)
      ..lineTo(cx, ny + r * 0.09)
      ..close();
    c.drawPath(nose, _fill(_pink));
    final m = _line(_ink, 1.3);
    if (mouthOpen) {
      final p = Path()
        ..moveTo(cx - r * 0.16, ny + r * 0.14)
        ..quadraticBezierTo(cx, ny + r * 0.42, cx + r * 0.16, ny + r * 0.14)
        ..close();
      c.drawPath(p, _fill(const Color(0xFF8E3247)));
      c.drawCircle(Offset(cx, ny + r * 0.28), r * 0.07, _fill(_pink));
    } else {
      final p = Path()
        ..moveTo(cx - r * 0.16, ny + r * 0.13)
        ..quadraticBezierTo(cx - r * 0.08, ny + r * 0.2, cx, ny + r * 0.1)
        ..quadraticBezierTo(cx + r * 0.08, ny + r * 0.2, cx + r * 0.16, ny + r * 0.13);
      c.drawPath(p, m);
    }
    // Whiskers.
    final wk = _line(_ink.withValues(alpha: 0.55), 0.9);
    for (final s in [-1.0, 1.0]) {
      for (final k in [-1.0, 1.0]) {
        c.drawLine(Offset(cx + s * r * 0.62, ny + r * 0.08 * k), Offset(cx + s * r * 1.22, ny + r * 0.02 + r * 0.14 * k), wk);
      }
    }
    _wear(c, cx, cy, r);
  }

  void _wear(Canvas c, double cx, double cy, double r) {
    final ol = _line(_ink.withValues(alpha: 0.9), 1.4);
    switch (accessory) {
      case CatAccessory.none:
        return;
      case CatAccessory.headphones:
        final band = Path()
          ..moveTo(cx - r * 1.02, cy - r * 0.05)
          ..cubicTo(cx - r * 1.05, cy - r * 1.35, cx + r * 1.05, cy - r * 1.35, cx + r * 1.02, cy - r * 0.05);
        c.drawPath(band, _line(_ink, r * 0.26));
        c.drawPath(band, _line(const Color(0xFF59C3FF), r * 0.16));
        for (final sx in [-1.0, 1.0]) {
          final cup = RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx + sx * r * 1.0, cy + r * 0.05), width: r * 0.42, height: r * 0.62),
              Radius.circular(r * 0.2));
          c.drawRRect(cup, _fill(const Color(0xFF2F80ED)));
          c.drawRRect(cup, ol);
        }
      case CatAccessory.glasses:
        final ey = cy + r * 0.02;
        final g = _line(_ink, 1.8);
        for (final sx in [-1.0, 1.0]) {
          final rect = RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx + sx * r * 0.42, ey), width: r * 0.62, height: r * 0.5), Radius.circular(r * 0.16));
          c.drawRRect(rect, _fill(Colors.white.withValues(alpha: 0.18)));
          c.drawRRect(rect, g);
        }
        c.drawLine(Offset(cx - r * 0.11, ey - r * 0.04), Offset(cx + r * 0.11, ey - r * 0.04), g);
      case CatAccessory.bow:
        final o = Offset(cx + r * 0.62, cy - r * 0.72);
        final pink = _fill(const Color(0xFFFF5C8A));
        for (final sx in [-1.0, 1.0]) {
          final w = Path()
            ..moveTo(o.dx, o.dy)
            ..lineTo(o.dx + sx * r * 0.42, o.dy - r * 0.26)
            ..lineTo(o.dx + sx * r * 0.42, o.dy + r * 0.26)
            ..close();
          c.drawPath(w, pink);
          c.drawPath(w, ol);
        }
        c.drawCircle(o, r * 0.11, _fill(const Color(0xFFFF2E6A)));
      case CatAccessory.crown:
        final b = cy - r * 0.82;
        final p = Path()
          ..moveTo(cx - r * 0.5, b)
          ..lineTo(cx - r * 0.55, b - r * 0.5)
          ..lineTo(cx - r * 0.25, b - r * 0.25)
          ..lineTo(cx, b - r * 0.62)
          ..lineTo(cx + r * 0.25, b - r * 0.25)
          ..lineTo(cx + r * 0.55, b - r * 0.5)
          ..lineTo(cx + r * 0.5, b)
          ..close();
        c.drawPath(p, _fill(const Color(0xFFFFC94D)));
        c.drawPath(p, ol);
        c.drawCircle(Offset(cx, b - r * 0.18), r * 0.08, _fill(const Color(0xFFFF5C8A)));
      case CatAccessory.wizard:
        final b = cy - r * 0.7;
        final hat = Path()
          ..moveTo(cx - r * 0.75, b)
          ..quadraticBezierTo(cx - r * 0.1, b - r * 0.6, cx + r * 0.25, b - r * 1.45)
          ..quadraticBezierTo(cx + r * 0.3, b - r * 0.5, cx + r * 0.75, b)
          ..close();
        c.drawPath(hat, _fill(const Color(0xFF5B3FD9)));
        c.drawPath(hat, ol);
        c.drawOval(Rect.fromCenter(center: Offset(cx, b), width: r * 1.9, height: r * 0.3), _fill(const Color(0xFF4630B8)));
        c.drawOval(Rect.fromCenter(center: Offset(cx, b), width: r * 1.9, height: r * 0.3), ol);
        _sparkle(c, Offset(cx + r * 0.05, b - r * 0.55), r * 0.16, const Color(0xFFFFE27A));
      case CatAccessory.beanie:
        final b = cy - r * 0.5;
        final cap = Path()
          ..moveTo(cx - r * 0.95, b)
          ..cubicTo(cx - r * 0.95, b - r * 0.95, cx + r * 0.95, b - r * 0.95, cx + r * 0.95, b)
          ..close();
        c.drawPath(cap, _fill(const Color(0xFFFF6B4A)));
        c.drawPath(cap, ol);
        final brim = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, b), width: r * 2.0, height: r * 0.3), Radius.circular(r * 0.15));
        c.drawRRect(brim, _fill(const Color(0xFFE04E2F)));
        c.drawRRect(brim, ol);
        c.drawCircle(Offset(cx, b - r * 0.78), r * 0.16, _fill(Colors.white));
        c.drawCircle(Offset(cx, b - r * 0.78), r * 0.16, ol);
    }
  }

  void _paw(Canvas c, Offset o, double r) {
    c.drawOval(Rect.fromCenter(center: o, width: r * 2.1, height: r * 1.6), _fill(_bellyC));
    c.drawOval(Rect.fromCenter(center: o, width: r * 2.1, height: r * 1.6), _line(_ink.withValues(alpha: 0.85), 1.4));
    final toe = _line(_ink.withValues(alpha: 0.4), 0.8);
    c.drawLine(o.translate(-r * 0.35, -r * 0.1), o.translate(-r * 0.35, r * 0.5), toe);
    c.drawLine(o.translate(r * 0.35, -r * 0.1), o.translate(r * 0.35, r * 0.5), toe);
  }

  void _tail(Canvas c, Offset base, double swing, {double len = 1}) {
    final p = Path()
      ..moveTo(base.dx, base.dy)
      ..cubicTo(base.dx + 16 * len, base.dy + 2, base.dx + 22 * len, base.dy - 14 * len,
          base.dx + 16 * len + swing, base.dy - 26 * len);
    c.drawPath(p, _line(_ink.withValues(alpha: 0.85), 9.6));
    c.drawPath(p, _line(_furC, 7));
    final tip = Offset(base.dx + 16 * len + swing, base.dy - 26 * len);
    c.drawCircle(tip, 3.4, _fill(_pattern == CatCoat.calico ? const Color(0xFF3B3236) : _shadeC));
  }

  /// Sitting body: pear shape centred at cx, bottom at by.
  void _body(Canvas c, double cx, double by, double w, double h) {
    final top = by - h;
    final p = Path()
      ..moveTo(cx, top)
      ..cubicTo(cx + w * 0.42, top, cx + w * 0.56, by - h * 0.25, cx + w * 0.5, by)
      ..lineTo(cx - w * 0.5, by)
      ..cubicTo(cx - w * 0.56, by - h * 0.25, cx - w * 0.42, top, cx, top)
      ..close();
    c.drawPath(p, _fill(_furC));
    c.save();
    c.clipPath(p);
    c.drawOval(Rect.fromCenter(center: Offset(cx, by - h * 0.32), width: w * 0.56, height: h * 0.9), _fill(_bellyC));
    if (_pattern == CatCoat.calico) {
      c.drawCircle(Offset(cx + w * 0.42, by - h * 0.7), w * 0.3, _fill(_shadeC));
    }
    c.restore();
    c.drawPath(p, _line(_ink.withValues(alpha: 0.85), 1.6));
  }

  // ---------------------------------------------------------------- moods

  void _sleep(Canvas c) {
    final breath = math.sin(_w);
    _shadow(c, 50, 84, 70);
    // Tail wrapping round the front.
    final tail = Path()
      ..moveTo(80, 76)
      ..cubicTo(92, 80, 84, 90, 60, 88)
      ..quadraticBezierTo(44, 87, 34, 84);
    c.drawPath(tail, _line(_ink.withValues(alpha: 0.85), 9.6));
    // Loaf body.
    final bh = 30 + breath * 1.4;
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(22, 84 - bh, 64, bh), Radius.circular(bh * 0.55));
    c.drawRRect(body, _fill(_furC));
    c.save();
    c.clipRRect(body);
    if (_pattern == CatCoat.calico) {
      c.drawCircle(Offset(70, 84 - bh), 15, _fill(_shadeC));
      c.drawCircle(Offset(48, 82 - bh), 7, _fill(const Color(0xFF3B3236)));
    } else {
      final st = _line(_shadeC, 3.2);
      for (final x in [58.0, 66.0, 74.0]) {
        c.drawLine(Offset(x, 84 - bh), Offset(x - 2, 84 - bh + 9), st);
      }
    }
    c.restore();
    c.drawRRect(body, _line(_ink.withValues(alpha: 0.85), 1.6));
    c.drawPath(tail, _line(_furC, 7));
    c.drawCircle(const Offset(34, 84), 3.4, _fill(_pattern == CatCoat.calico ? const Color(0xFF3B3236) : _shadeC));
    // Head resting on the paws.
    _paw(c, const Offset(30, 82), 4.6);
    _paw(c, const Offset(41, 83), 4.6);
    _head(c, 36, 66 + breath * 0.8, 17, eyes: 'closed');
    // z z z
    for (var i = 0; i < 3; i++) {
      final ph = (t + i / 3) % 1.0;
      final a = ph < 0.15 ? ph / 0.15 : (ph > 0.75 ? (1 - ph) / 0.25 : 1.0);
      final zs = 4.5 + ph * 4;
      final o = Offset(56 + ph * 22 + math.sin(ph * 6) * 2, 54 - ph * 40);
      final z = Path()
        ..moveTo(o.dx - zs / 2, o.dy - zs / 2)
        ..lineTo(o.dx + zs / 2, o.dy - zs / 2)
        ..lineTo(o.dx - zs / 2, o.dy + zs / 2)
        ..lineTo(o.dx + zs / 2, o.dy + zs / 2);
      c.drawPath(z, _line(Colors.white.withValues(alpha: a.clamp(0, 1) * 0.95), 1.6 + ph * 0.6));
    }
  }

  void _work(Canvas c) {
    final bob = math.sin(_w * 2) * 0.8;
    _shadow(c, 50, 90, 76);
    _tail(c, const Offset(64, 84), math.sin(_w) * 4, len: 0.9);
    _body(c, 50, 88, 46, 38);
    _head(c, 50, 42 + bob, 20, eyes: 'open', lookY: 1, earTwitch: (t > 0.55 && t < 0.65) ? 0.18 : 0);
    // Laptop seen from behind: lid + keyboard base.
    final lid = RRect.fromRectAndRadius(const Rect.fromLTWH(26, 60, 48, 28), const Radius.circular(4));
    c.drawRRect(lid, _fill(const Color(0xFFDDE1EA)));
    c.drawRRect(lid, _line(_ink.withValues(alpha: 0.85), 1.6));
    // Mark mark on the lid.
    c.drawCircle(const Offset(50, 74), 4.2, _fill(const Color(0xFF8C7BFF)));
    c.drawCircle(const Offset(50, 74), 1.8, _fill(Colors.white));
    final base = RRect.fromRectAndRadius(const Rect.fromLTWH(20, 87, 60, 5), const Radius.circular(2.5));
    c.drawRRect(base, _fill(const Color(0xFFB9BFCC)));
    c.drawRRect(base, _line(_ink.withValues(alpha: 0.85), 1.4));
    // Paws tapping on the keys, alternating.
    final ph = (t * 4) % 1.0;
    final left = ph < 0.5;
    final up = math.sin(ph * 2 * math.pi).abs() * 3.6;
    _paw(c, Offset(34, 60 - (left ? up : 0)), 4.8);
    _paw(c, Offset(66, 60 - (left ? 0 : up)), 4.8);
    // Typing bubble.
    final bubble = RRect.fromRectAndRadius(const Rect.fromLTWH(70, 8, 26, 15), const Radius.circular(7.5));
    c.drawRRect(bubble, _fill(Colors.white));
    c.drawPath(
        Path()
          ..moveTo(74, 21)
          ..lineTo(70, 27)
          ..lineTo(79, 22)
          ..close(),
        _fill(Colors.white));
    for (var i = 0; i < 3; i++) {
      final on = ((t * 3).floor() % 3) >= i;
      c.drawCircle(Offset(77 + i * 6.0, 15.5), 2, _fill(_ink.withValues(alpha: on ? 0.9 : 0.25)));
    }
  }

  void _ask(Canvas c) {
    _shadow(c, 50, 90, 60);
    _tail(c, const Offset(62, 86), math.sin(_w) * 5);
    _body(c, 50, 90, 44, 40);
    _paw(c, const Offset(42, 89), 4.8);
    // Waving arm.
    final ang = -0.4 + math.sin(_w * 2) * 0.45;
    c.save();
    c.translate(36, 62);
    c.rotate(ang - 0.9);
    final arm = RRect.fromRectAndRadius(const Rect.fromLTWH(-4.5, -20, 9, 22), const Radius.circular(4.5));
    c.drawRRect(arm, _fill(_furC));
    c.drawRRect(arm, _line(_ink.withValues(alpha: 0.85), 1.5));
    _paw(c, const Offset(0, -20), 5);
    c.restore();
    _paw(c, const Offset(58, 89), 4.8);
    _head(c, 52, 42, 20, eyes: 'open', lookX: -0.5, mouthOpen: true, earTwitch: math.sin(_w) * 0.08);
    // "!" bubble.
    final pop = 1 + math.sin(_w * 2) * 0.06;
    c.save();
    c.translate(82, 16);
    c.scale(pop);
    c.drawCircle(Offset.zero, 10, _fill(const Color(0xFFFFC94D)));
    c.drawCircle(Offset.zero, 10, _line(_ink.withValues(alpha: 0.85), 1.4));
    c.drawLine(const Offset(0, -5), const Offset(0, 1.5), _line(_ink, 2.6));
    c.drawCircle(const Offset(0, 5.2), 1.5, _fill(_ink));
    c.restore();
  }

  void _done(Canvas c) {
    final jump = math.sin(_w).abs();
    final y = -jump * 10;
    final sway = math.sin(_w) * 0.12;
    _shadow(c, 50, 92, 52 - jump * 14, 0.2 - jump * 0.08);
    // Confetti.
    const cols = [Color(0xFFFF6B8B), Color(0xFFFFC94D), Color(0xFF6BE3B0), Color(0xFF8C7BFF), Color(0xFF59C3FF)];
    for (var i = 0; i < 14; i++) {
      final seed = i * 37.0;
      final ph = (t + i / 14) % 1.0;
      final x = 8 + (seed * 7.3) % 84 + math.sin(ph * 6 + i) * 3;
      final yy = 4 + ph * 78;
      c.save();
      c.translate(x, yy);
      c.rotate(ph * 8 + i);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-2, -1, 4, 2.2), const Radius.circular(1)),
          _fill(cols[i % cols.length].withValues(alpha: ph > 0.85 ? (1 - ph) / 0.15 : 1)));
      c.restore();
    }
    c.save();
    c.translate(50, 90 + y);
    c.rotate(sway);
    c.translate(-50, -90);
    _tail(c, const Offset(62, 84), math.sin(_w * 2) * 6);
    _body(c, 50, 90, 42, 38);
    _paw(c, const Offset(41, 89), 4.8);
    _paw(c, const Offset(59, 89), 4.8);
    _head(c, 50, 42, 20, eyes: 'happy', mouthOpen: true);
    // Arms up.
    for (final s in [-1.0, 1.0]) {
      c.save();
      c.translate(50 + s * 16, 64);
      c.rotate(-s * (2.6 + math.sin(_w * 2) * 0.25));
      final arm = RRect.fromRectAndRadius(const Rect.fromLTWH(-4.5, 0, 9, 22), const Radius.circular(4.5));
      c.drawRRect(arm, _fill(_furC));
      c.drawRRect(arm, _line(_ink.withValues(alpha: 0.85), 1.5));
      _paw(c, const Offset(0, 21), 5);
      c.restore();
    }
    c.restore();
    // Sparkles.
    for (final s in [const Offset(14, 30), const Offset(86, 44)]) {
      final k = (math.sin(_w * 2 + s.dx) + 1) / 2;
      _sparkle(c, s, 3 + k * 3.5, Colors.white.withValues(alpha: 0.5 + k * 0.5));
    }
  }

  void _sparkle(Canvas c, Offset o, double r, Color col) {
    final p = Path()
      ..moveTo(o.dx, o.dy - r)
      ..quadraticBezierTo(o.dx, o.dy, o.dx + r, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + r)
      ..quadraticBezierTo(o.dx, o.dy, o.dx - r, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy - r)
      ..close();
    c.drawPath(p, _fill(col));
  }

  @override
  bool shouldRepaint(CatPainter old) => old.t != t || old.mood != mood || old.coat != coat || old.accessory != accessory || old.colors != colors;
}
