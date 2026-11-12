import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'cat_pet.dart';

/// The characters a Mark widget can show. Every one has the same four moods
/// as the cat ([CatMood]: sleep, work, ask, done), drawn in the same flat,
/// outlined sticker style in a 100 x 100 box.
enum PetKind {
  cat('Cat', 'Curious and cozy'),
  dog('Dog', 'Your loyal helper'),
  cow('Cow', 'Calm and steady'),
  ship('Ship', 'Sails through tasks'),
  owl('Owl', 'The night thinker'),
  robot('Robot', 'Beep boop, on it');

  final String label;
  final String tagline;
  const PetKind(this.label, this.tagline);
  static PetKind byName(String? n) => PetKind.values.firstWhere((k) => k.name == n, orElse: () => PetKind.cat);
}

/// One named coat of a character.
class PetCoatOption {
  final String name;
  final String label;
  final PetColors colors;
  const PetCoatOption(this.name, this.label, this.colors);
}

const _dogCoats = [
  PetCoatOption('golden', 'Golden', PetColors(Color(0xFFE8B26A), Color(0xFFB9803A), Color(0xFFFFF1DA))),
  PetCoatOption('choco', 'Choco', PetColors(Color(0xFFA0663F), Color(0xFF6E4127), Color(0xFFF3DCC6))),
  PetCoatOption('husky', 'Husky', PetColors(Color(0xFF9AA4B5), Color(0xFF5F6B7E), Color(0xFFFFFFFF))),
  PetCoatOption('shiba', 'Shiba', PetColors(Color(0xFFEE8F4E), Color(0xFFC2652B), Color(0xFFFFF4E6))),
  PetCoatOption('dalmatian', 'Dalmatian', PetColors(Color(0xFFF7F5F2), Color(0xFF2F2B30), Color(0xFFFFFFFF))),
  PetCoatOption('night', 'Night', PetColors(Color(0xFF45404A), Color(0xFF2A262D), Color(0xFFD9C2A8))),
  PetCoatOption('cream', 'Cream', PetColors(Color(0xFFF5E6CC), Color(0xFFD4BC94), Color(0xFFFFFFFF))),
  PetCoatOption('blue', 'Blueberry', PetColors(Color(0xFF8FB4FF), Color(0xFF5B7FD6), Color(0xFFEFF4FF))),
];

const _cowCoats = [
  PetCoatOption('classic', 'Classic', PetColors(Color(0xFFF8F6F2), Color(0xFF2E2A2E), Color(0xFFFFB9C6))),
  PetCoatOption('brown', 'Jersey', PetColors(Color(0xFFF6EFE6), Color(0xFF8B5A3C), Color(0xFFFFC2B0))),
  PetCoatOption('highland', 'Highland', PetColors(Color(0xFFD98848), Color(0xFFA35A26), Color(0xFFFFD9B8))),
  PetCoatOption('black', 'Angus', PetColors(Color(0xFF3B3638), Color(0xFFF2EEE8), Color(0xFFFFB0BF))),
  PetCoatOption('strawberry', 'Strawberry', PetColors(Color(0xFFFFEEF3), Color(0xFFFF7FA8), Color(0xFFFFC7D6))),
  PetCoatOption('mint', 'Mint', PetColors(Color(0xFFE3F8EE), Color(0xFF39B68A), Color(0xFFFFC9D2))),
  PetCoatOption('choco', 'Choco milk', PetColors(Color(0xFF8A5A40), Color(0xFF4E2F20), Color(0xFFF5C7B4))),
  PetCoatOption('lilac', 'Lilac', PetColors(Color(0xFFF1EAFF), Color(0xFF9479E0), Color(0xFFFFC9DE))),
];

const _owlCoats = [
  PetCoatOption('brown', 'Tawny', PetColors(Color(0xFFAE8155), Color(0xFF7A5634), Color(0xFFF3E0C4))),
  PetCoatOption('snowy', 'Snowy', PetColors(Color(0xFFF4F4F2), Color(0xFFAAB2BD), Color(0xFFFFFFFF))),
  PetCoatOption('barn', 'Barn', PetColors(Color(0xFFE6C38A), Color(0xFFB48649), Color(0xFFFFF7EA))),
  PetCoatOption('night', 'Midnight', PetColors(Color(0xFF4C5174), Color(0xFF2E3152), Color(0xFFBFC1E3))),
  PetCoatOption('rose', 'Rose', PetColors(Color(0xFFF59AB8), Color(0xFFC9547F), Color(0xFFFFE6EE))),
  PetCoatOption('teal', 'Lagoon', PetColors(Color(0xFF4FC1B5), Color(0xFF2B8A80), Color(0xFFDDF7F3))),
  PetCoatOption('gold', 'Sunny', PetColors(Color(0xFFF7C948), Color(0xFFD69E1E), Color(0xFFFFF5D6))),
  PetCoatOption('grey', 'Ash', PetColors(Color(0xFF9EA2AA), Color(0xFF6C7079), Color(0xFFE8EAEE))),
];

const _robotCoats = [
  PetCoatOption('silver', 'Silver', PetColors(Color(0xFFD9DEE6), Color(0xFF9AA3B2), Color(0xFF6EE7FF))),
  PetCoatOption('mint', 'Mint', PetColors(Color(0xFFA8EBD3), Color(0xFF5EBF9E), Color(0xFF7CFFB2))),
  PetCoatOption('orange', 'Rocket', PetColors(Color(0xFFFFA45C), Color(0xFFD9732C), Color(0xFFFFE66E))),
  PetCoatOption('navy', 'Navy', PetColors(Color(0xFF4A5D8F), Color(0xFF2E3B60), Color(0xFF59C3FF))),
  PetCoatOption('pink', 'Bubblegum', PetColors(Color(0xFFFFB3D1), Color(0xFFE07AA5), Color(0xFFFF6FAE))),
  PetCoatOption('gold', 'Gold', PetColors(Color(0xFFF2CF6B), Color(0xFFC49A2E), Color(0xFFFFF3B0))),
  PetCoatOption('black', 'Stealth', PetColors(Color(0xFF3A3B42), Color(0xFF24252B), Color(0xFFFF5C5C))),
  PetCoatOption('white', 'Snow', PetColors(Color(0xFFF7F8FA), Color(0xFFC7CCD6), Color(0xFF8C7BFF))),
];

const _shipCoats = [
  PetCoatOption('red', 'Cherry', PetColors(Color(0xFFE5484D), Color(0xFF1F2A44), Color(0xFFFFFFFF))),
  PetCoatOption('navy', 'Admiral', PetColors(Color(0xFF2E4372), Color(0xFFF2C14E), Color(0xFFF6F1E7))),
  PetCoatOption('yellow', 'Sunny', PetColors(Color(0xFFF7C948), Color(0xFF2A3A5C), Color(0xFFFFFFFF))),
  PetCoatOption('mint', 'Seafoam', PetColors(Color(0xFF5ED3B0), Color(0xFF1F6F5C), Color(0xFFFFF8EC))),
  PetCoatOption('pink', 'Coral', PetColors(Color(0xFFFF8A80), Color(0xFF8E2C4C), Color(0xFFFFF0E8))),
  PetCoatOption('wood', 'Oak', PetColors(Color(0xFFB07A4F), Color(0xFF6B4527), Color(0xFFF7EBD7))),
  PetCoatOption('pirate', 'Pirate', PetColors(Color(0xFF34343B), Color(0xFFC9A227), Color(0xFF24242A))),
  PetCoatOption('sky', 'Sky', PetColors(Color(0xFF7CC4FF), Color(0xFF2F6FB8), Color(0xFFFFFFFF))),
];

/// Named coats of [k] (the cat's come from [CatCoat]).
List<PetCoatOption> petCoats(PetKind k) => switch (k) {
      PetKind.cat => [for (final c in CatCoat.values) PetCoatOption(c.name, c.label, PetColors(c.fur, c.shade, c.belly))],
      PetKind.dog => _dogCoats,
      PetKind.cow => _cowCoats,
      PetKind.owl => _owlCoats,
      PetKind.robot => _robotCoats,
      PetKind.ship => _shipCoats,
    };

PetCoatOption petCoat(PetKind k, String? name) {
  final all = petCoats(k);
  return all.firstWhere((c) => c.name == name, orElse: () => all.first);
}

/// Painter for [kind] in [mood] at loop phase [t] (0..1). [custom] replaces the
/// named [coat]'s colours.
CustomPainter petPainter({
  required PetKind kind,
  required CatMood mood,
  String? coat,
  PetColors? custom,
  CatAccessory accessory = CatAccessory.none,
  required double t,
}) {
  if (kind == PetKind.cat) {
    return CatPainter(mood: mood, coat: CatCoat.byName(coat), colors: custom, accessory: accessory, t: t);
  }
  final colors = custom ?? petCoat(kind, coat).colors;
  return switch (kind) {
    PetKind.dog => DogPainter(mood: mood, colors: colors, accessory: accessory, t: t),
    PetKind.cow => CowPainter(mood: mood, colors: colors, accessory: accessory, t: t),
    PetKind.owl => OwlPainter(mood: mood, colors: colors, accessory: accessory, t: t),
    PetKind.robot => RobotPainter(mood: mood, colors: colors, accessory: accessory, t: t),
    _ => ShipPainter(mood: mood, colors: colors, accessory: accessory, t: t),
  };
}

/// A white version of [kind] used for the LED dot-matrix silhouette.
PetColors petWhite(PetKind kind) => switch (kind) {
      PetKind.robot => const PetColors(Color(0xFFF6F3EE), Color(0xFFD8D2C8), Color(0xFFFFFFFF)),
      PetKind.cow => const PetColors(Color(0xFFF6F3EE), Color(0xFFBDB6AC), Color(0xFFFFFFFF)),
      _ => const PetColors(Color(0xFFF6F3EE), Color(0xFFD8D2C8), Color(0xFFFFFFFF)),
    };

/// Animated character. Ticks with a throttled [Ticker] (default 30 fps), which
/// Flutter mutes on its own when the route is covered or the app is in the
/// background, so nothing runs off screen. [animate] false draws one still
/// frame (thumbnails in long grids).
class PetView extends StatefulWidget {
  final PetKind kind;
  final CatMood mood;
  final String? coat;
  final PetColors? custom;
  final CatAccessory accessory;
  final double size;
  final bool animate;
  final int fps;

  /// Phase of the still frame when [animate] is false.
  final double still;
  const PetView({
    super.key,
    required this.kind,
    required this.mood,
    this.coat,
    this.custom,
    this.accessory = CatAccessory.none,
    this.size = 120,
    this.animate = true,
    this.fps = 30,
    this.still = 0.25,
  });

  @override
  State<PetView> createState() => _PetViewState();
}

class _PetViewState extends State<PetView> with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  late final ValueNotifier<double> _t = ValueNotifier(widget.still);
  double _lastMs = -1000;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  void _sync() {
    if (widget.animate && _ticker == null) {
      _ticker = createTicker(_tick)..start();
    } else if (!widget.animate && _ticker != null) {
      _ticker!.dispose();
      _ticker = null;
      _t.value = widget.still;
    }
  }

  void _tick(Duration e) {
    final ms = e.inMicroseconds / 1000;
    if (ms - _lastMs < 1000 / widget.fps) return;
    _lastMs = ms;
    final loop = CatPainter.loop(widget.mood).inMilliseconds;
    _t.value = (ms % loop) / loop;
  }

  @override
  void didUpdateWidget(PetView old) {
    super.didUpdateWidget(old);
    _sync();
    if (!widget.animate) _t.value = widget.still;
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: ValueListenableBuilder<double>(
          valueListenable: _t,
          builder: (_, t, __) => CustomPaint(
            size: Size.square(widget.size),
            painter: petPainter(
                kind: widget.kind,
                mood: widget.mood,
                coat: widget.coat,
                custom: widget.custom,
                accessory: widget.accessory,
                t: t),
          ),
        ),
      );
}

// ===================================================================== base

const _ink = Color(0xFF2A2230);
const _pink = Color(0xFFFF9EB1);

/// Shared drawing kit of the non-cat characters (same _ink, blush and props as
/// [CatPainter], so they sit together in one gallery).
abstract class PetPainter extends CustomPainter {
  final CatMood mood;
  final PetColors colors;
  final CatAccessory accessory;
  final double t;
  PetPainter({required this.mood, required this.colors, this.accessory = CatAccessory.none, required this.t});

  static const confettiColors = [
    Color(0xFFFF6B8B),
    Color(0xFFFFC94D),
    Color(0xFF6BE3B0),
    Color(0xFF8C7BFF),
    Color(0xFF59C3FF)
  ];

  double get w => 2 * math.pi * t;
  Color get fur => colors.fur;
  Color get shade => colors.shade;
  Color get belly => colors.belly;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    switch (mood) {
      case CatMood.sleep:
        sleep(canvas);
      case CatMood.work:
        work(canvas);
      case CatMood.ask:
        ask(canvas);
      case CatMood.done:
        done(canvas);
    }
    canvas.restore();
  }

  void sleep(Canvas c);
  void work(Canvas c);
  void ask(Canvas c);
  void done(Canvas c);

  Paint fill(Color c) => Paint()
    ..color = c
    ..isAntiAlias = true;
  Paint line(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  Paint get outline => line(_ink.withValues(alpha: 0.85), 1.6);

  void shadow(Canvas c, double cx, double y, double w, [double a = 0.22]) =>
      c.drawOval(Rect.fromCenter(center: Offset(cx, y), width: w, height: w * 0.16), fill(Colors.black.withValues(alpha: a)));

  void sparkle(Canvas c, Offset o, double r, Color col) {
    final p = Path()
      ..moveTo(o.dx, o.dy - r)
      ..quadraticBezierTo(o.dx, o.dy, o.dx + r, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + r)
      ..quadraticBezierTo(o.dx, o.dy, o.dx - r, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy - r)
      ..close();
    c.drawPath(p, fill(col));
  }

  void confetti(Canvas c, {int n = 14}) {
    for (var i = 0; i < n; i++) {
      final seed = i * 37.0;
      final ph = (t + i / n) % 1.0;
      final x = 8 + (seed * 7.3) % 84 + math.sin(ph * 6 + i) * 3;
      final yy = 4 + ph * 78;
      c.save();
      c.translate(x, yy);
      c.rotate(ph * 8 + i);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-2, -1, 4, 2.2), const Radius.circular(1)),
          fill(confettiColors[i % confettiColors.length].withValues(alpha: ph > 0.85 ? (1 - ph) / 0.15 : 1)));
      c.restore();
    }
  }

  void sparkles(Canvas c) {
    for (final s in [const Offset(14, 30), const Offset(86, 44)]) {
      final k = (math.sin(w * 2 + s.dx) + 1) / 2;
      sparkle(c, s, 3 + k * 3.5, Colors.white.withValues(alpha: 0.5 + k * 0.5));
    }
  }

  /// Rising z's starting near [from].
  void zzz(Canvas c, Offset from) {
    for (var i = 0; i < 3; i++) {
      final ph = (t + i / 3) % 1.0;
      final a = ph < 0.15 ? ph / 0.15 : (ph > 0.75 ? (1 - ph) / 0.25 : 1.0);
      final zs = 4.5 + ph * 4;
      final o = Offset(from.dx + ph * 22 + math.sin(ph * 6) * 2, from.dy - ph * 40);
      final z = Path()
        ..moveTo(o.dx - zs / 2, o.dy - zs / 2)
        ..lineTo(o.dx + zs / 2, o.dy - zs / 2)
        ..lineTo(o.dx - zs / 2, o.dy + zs / 2)
        ..lineTo(o.dx + zs / 2, o.dy + zs / 2);
      c.drawPath(z, line(Colors.white.withValues(alpha: a.clamp(0, 1) * 0.95), 1.6 + ph * 0.6));
    }
  }

  /// "..." bubble that fills dot by dot.
  void typingBubble(Canvas c, [Offset at = const Offset(70, 8)]) {
    final bubble = RRect.fromRectAndRadius(Rect.fromLTWH(at.dx, at.dy, 26, 15), const Radius.circular(7.5));
    c.drawRRect(bubble, fill(Colors.white));
    c.drawPath(
        Path()
          ..moveTo(at.dx + 4, at.dy + 13)
          ..lineTo(at.dx, at.dy + 19)
          ..lineTo(at.dx + 9, at.dy + 14)
          ..close(),
        fill(Colors.white));
    for (var i = 0; i < 3; i++) {
      final on = ((t * 3).floor() % 3) >= i;
      c.drawCircle(Offset(at.dx + 7 + i * 6.0, at.dy + 7.5), 2, fill(_ink.withValues(alpha: on ? 0.9 : 0.25)));
    }
  }

  /// Yellow "!" bubble that pulses.
  void alertBubble(Canvas c, [Offset at = const Offset(82, 16)]) {
    final pop = 1 + math.sin(w * 2) * 0.06;
    c.save();
    c.translate(at.dx, at.dy);
    c.scale(pop);
    c.drawCircle(Offset.zero, 10, fill(const Color(0xFFFFC94D)));
    c.drawCircle(Offset.zero, 10, line(_ink.withValues(alpha: 0.85), 1.4));
    c.drawLine(const Offset(0, -5), const Offset(0, 1.5), line(_ink, 2.6));
    c.drawCircle(const Offset(0, 5.2), 1.5, fill(_ink));
    c.restore();
  }

  /// Laptop seen from behind (lid with the Mark dot + keyboard base).
  void laptop(Canvas c) {
    final lid = RRect.fromRectAndRadius(const Rect.fromLTWH(26, 60, 48, 28), const Radius.circular(4));
    c.drawRRect(lid, fill(const Color(0xFFDDE1EA)));
    c.drawRRect(lid, outline);
    c.drawCircle(const Offset(50, 74), 4.2, fill(const Color(0xFF8C7BFF)));
    c.drawCircle(const Offset(50, 74), 1.8, fill(Colors.white));
    final base = RRect.fromRectAndRadius(const Rect.fromLTWH(20, 87, 60, 5), const Radius.circular(2.5));
    c.drawRRect(base, fill(const Color(0xFFB9BFCC)));
    c.drawRRect(base, line(_ink.withValues(alpha: 0.85), 1.4));
  }

  /// Two eyes centred at (cx, ey), [gap] apart. [mode]: open, closed, happy.
  void eyes(Canvas c, double cx, double ey, double r, String mode,
      {double gap = 0.42, double lookX = 0, double lookY = 0, double scale = 1, Color color = _ink}) {
    for (final s in [-1.0, 1.0]) {
      final ex = cx + s * r * gap;
      switch (mode) {
        case 'closed':
          final p = Path()
            ..moveTo(ex - r * 0.17 * scale, ey)
            ..quadraticBezierTo(ex, ey + r * 0.14 * scale, ex + r * 0.17 * scale, ey);
          c.drawPath(p, line(color, 1.8));
        case 'happy':
          final p = Path()
            ..moveTo(ex - r * 0.17 * scale, ey + r * 0.06)
            ..quadraticBezierTo(ex, ey - r * 0.16 * scale, ex + r * 0.17 * scale, ey + r * 0.06);
          c.drawPath(p, line(color, 2.0));
        default:
          final o = Offset(ex + lookX * r * 0.06, ey + lookY * r * 0.06);
          c.drawOval(Rect.fromCenter(center: o, width: r * 0.27 * scale, height: r * 0.34 * scale), fill(color));
          c.drawCircle(o.translate(-r * 0.04 * scale, -r * 0.07 * scale), r * 0.06 * scale, fill(Colors.white));
          c.drawCircle(o.translate(r * 0.05 * scale, r * 0.06 * scale), r * 0.03 * scale,
              fill(Colors.white.withValues(alpha: 0.8)));
      }
    }
  }

  void blush(Canvas c, double cx, double y, double r, {double gap = 0.66}) {
    for (final s in [-1.0, 1.0]) {
      c.drawOval(Rect.fromCenter(center: Offset(cx + s * r * gap, y), width: r * 0.36, height: r * 0.2),
          fill(_pink.withValues(alpha: 0.55)));
    }
  }

  /// Small smile ("w") or open mouth below (cx, y).
  void mouth(Canvas c, double cx, double y, double r, bool open) {
    if (open) {
      final p = Path()
        ..moveTo(cx - r * 0.16, y)
        ..quadraticBezierTo(cx, y + r * 0.3, cx + r * 0.16, y)
        ..close();
      c.drawPath(p, fill(const Color(0xFF8E3247)));
      c.drawCircle(Offset(cx, y + r * 0.15), r * 0.065, fill(_pink));
    } else {
      final p = Path()
        ..moveTo(cx - r * 0.16, y)
        ..quadraticBezierTo(cx - r * 0.08, y + r * 0.08, cx, y - r * 0.02)
        ..quadraticBezierTo(cx + r * 0.08, y + r * 0.08, cx + r * 0.16, y);
      c.drawPath(p, line(_ink, 1.3));
    }
  }

  /// What the character wears, around a head centred at (cx, cy) of radius r
  /// (same geometry as the cat's).
  void wear(Canvas c, double cx, double cy, double r) {
    final ol = line(_ink.withValues(alpha: 0.9), 1.4);
    switch (accessory) {
      case CatAccessory.none:
        return;
      case CatAccessory.headphones:
        final band = Path()
          ..moveTo(cx - r * 1.02, cy - r * 0.05)
          ..cubicTo(cx - r * 1.05, cy - r * 1.35, cx + r * 1.05, cy - r * 1.35, cx + r * 1.02, cy - r * 0.05);
        c.drawPath(band, line(_ink, r * 0.26));
        c.drawPath(band, line(const Color(0xFF59C3FF), r * 0.16));
        for (final sx in [-1.0, 1.0]) {
          final cup = RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx + sx * r * 1.0, cy + r * 0.05), width: r * 0.42, height: r * 0.62),
              Radius.circular(r * 0.2));
          c.drawRRect(cup, fill(const Color(0xFF2F80ED)));
          c.drawRRect(cup, ol);
        }
      case CatAccessory.glasses:
        final ey = cy + r * 0.02;
        final g = line(_ink, 1.8);
        for (final sx in [-1.0, 1.0]) {
          final rect = RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(cx + sx * r * 0.42, ey), width: r * 0.62, height: r * 0.5),
              Radius.circular(r * 0.16));
          c.drawRRect(rect, fill(Colors.white.withValues(alpha: 0.18)));
          c.drawRRect(rect, g);
        }
        c.drawLine(Offset(cx - r * 0.11, ey - r * 0.04), Offset(cx + r * 0.11, ey - r * 0.04), g);
      case CatAccessory.bow:
        final o = Offset(cx + r * 0.62, cy - r * 0.72);
        final p = fill(const Color(0xFFFF5C8A));
        for (final sx in [-1.0, 1.0]) {
          final wing = Path()
            ..moveTo(o.dx, o.dy)
            ..lineTo(o.dx + sx * r * 0.42, o.dy - r * 0.26)
            ..lineTo(o.dx + sx * r * 0.42, o.dy + r * 0.26)
            ..close();
          c.drawPath(wing, p);
          c.drawPath(wing, ol);
        }
        c.drawCircle(o, r * 0.11, fill(const Color(0xFFFF2E6A)));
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
        c.drawPath(p, fill(const Color(0xFFFFC94D)));
        c.drawPath(p, ol);
        c.drawCircle(Offset(cx, b - r * 0.18), r * 0.08, fill(const Color(0xFFFF5C8A)));
      case CatAccessory.wizard:
        final b = cy - r * 0.7;
        final hat = Path()
          ..moveTo(cx - r * 0.75, b)
          ..quadraticBezierTo(cx - r * 0.1, b - r * 0.6, cx + r * 0.25, b - r * 1.45)
          ..quadraticBezierTo(cx + r * 0.3, b - r * 0.5, cx + r * 0.75, b)
          ..close();
        c.drawPath(hat, fill(const Color(0xFF5B3FD9)));
        c.drawPath(hat, ol);
        final brim = Rect.fromCenter(center: Offset(cx, b), width: r * 1.9, height: r * 0.3);
        c.drawOval(brim, fill(const Color(0xFF4630B8)));
        c.drawOval(brim, ol);
        sparkle(c, Offset(cx + r * 0.05, b - r * 0.55), r * 0.16, const Color(0xFFFFE27A));
      case CatAccessory.beanie:
        final b = cy - r * 0.5;
        final cap = Path()
          ..moveTo(cx - r * 0.95, b)
          ..cubicTo(cx - r * 0.95, b - r * 0.95, cx + r * 0.95, b - r * 0.95, cx + r * 0.95, b)
          ..close();
        c.drawPath(cap, fill(const Color(0xFFFF6B4A)));
        c.drawPath(cap, ol);
        final brim = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, b), width: r * 2.0, height: r * 0.3), Radius.circular(r * 0.15));
        c.drawRRect(brim, fill(const Color(0xFFE04E2F)));
        c.drawRRect(brim, ol);
        c.drawCircle(Offset(cx, b - r * 0.78), r * 0.16, fill(Colors.white));
        c.drawCircle(Offset(cx, b - r * 0.78), r * 0.16, ol);
    }
  }

  @override
  bool shouldRepaint(PetPainter old) =>
      old.t != t || old.mood != mood || old.colors != colors || old.accessory != accessory || old.runtimeType != runtimeType;
}

// ================================================================ creatures

/// A sitting creature (dog, cow, owl, robot): the cat's poses with
/// per-character head, body, limbs and tail.
abstract class CreaturePainter extends PetPainter {
  CreaturePainter({required super.mood, required super.colors, super.accessory, required super.t});

  /// Head centred at (cx, cy), radius r. [eyes]: open, closed, happy.
  void head(Canvas c, double cx, double cy, double r,
      {String eyes = 'open', double earTwitch = 0, bool mouthOpen = false, double lookX = 0, double lookY = 0});

  void tail(Canvas c, Offset base, double swing, {double len = 1}) {}

  /// Sitting body: pear shape centred at cx, bottom at by.
  void body(Canvas c, double cx, double by, double w, double h) {
    final p = bodyPath(cx, by, w, h);
    c.drawPath(p, fill(fur));
    c.save();
    c.clipPath(p);
    c.drawOval(Rect.fromCenter(center: Offset(cx, by - h * 0.32), width: w * 0.56, height: h * 0.9), fill(belly));
    bodyPattern(c, cx, by, w, h);
    c.restore();
    c.drawPath(p, outline);
  }

  Path bodyPath(double cx, double by, double w, double h) {
    final top = by - h;
    return Path()
      ..moveTo(cx, top)
      ..cubicTo(cx + w * 0.42, top, cx + w * 0.56, by - h * 0.25, cx + w * 0.5, by)
      ..lineTo(cx - w * 0.5, by)
      ..cubicTo(cx - w * 0.56, by - h * 0.25, cx - w * 0.42, top, cx, top)
      ..close();
  }

  void bodyPattern(Canvas c, double cx, double by, double w, double h) {}

  void paw(Canvas c, Offset o, double r) {
    final rect = Rect.fromCenter(center: o, width: r * 2.1, height: r * 1.6);
    c.drawOval(rect, fill(belly));
    c.drawOval(rect, line(_ink.withValues(alpha: 0.85), 1.4));
    final toe = line(_ink.withValues(alpha: 0.4), 0.8);
    c.drawLine(o.translate(-r * 0.35, -r * 0.1), o.translate(-r * 0.35, r * 0.5), toe);
    c.drawLine(o.translate(r * 0.35, -r * 0.1), o.translate(r * 0.35, r * 0.5), toe);
  }

  /// Arm hanging from the origin down to (0, len) in local coordinates.
  void arm(Canvas c, double len) {
    final a = RRect.fromRectAndRadius(Rect.fromLTWH(-4.5, 0, 9, len), const Radius.circular(4.5));
    c.drawRRect(a, fill(fur));
    c.drawRRect(a, line(_ink.withValues(alpha: 0.85), 1.5));
    paw(c, Offset(0, len - 1), 5);
  }

  @override
  void sleep(Canvas c) {
    final breath = math.sin(w);
    shadow(c, 50, 84, 70);
    final bh = 30 + breath * 1.4;
    final b = RRect.fromRectAndRadius(Rect.fromLTWH(22, 84 - bh, 64, bh), Radius.circular(bh * 0.55));
    tail(c, const Offset(80, 78), math.sin(w) * 2, len: 0.7);
    c.drawRRect(b, fill(fur));
    c.save();
    c.clipRRect(b);
    c.drawOval(Rect.fromLTWH(30, 84 - bh * 0.45, 50, bh * 0.7), fill(belly.withValues(alpha: 0.7)));
    bodyPattern(c, 60, 84, 60, bh);
    c.restore();
    c.drawRRect(b, outline);
    paw(c, const Offset(30, 82), 4.6);
    paw(c, const Offset(41, 83), 4.6);
    head(c, 36, 66 + breath * 0.8, 17, eyes: 'closed');
    zzz(c, const Offset(56, 54));
  }

  @override
  void work(Canvas c) {
    final bob = math.sin(w * 2) * 0.8;
    shadow(c, 50, 90, 76);
    tail(c, const Offset(64, 84), math.sin(w * 2) * 4, len: 0.9);
    body(c, 50, 88, 46, 38);
    head(c, 50, 42 + bob, 20, eyes: 'open', lookY: 1, earTwitch: (t > 0.55 && t < 0.65) ? 0.18 : 0);
    laptop(c);
    final ph = (t * 4) % 1.0;
    final left = ph < 0.5;
    final up = math.sin(ph * 2 * math.pi).abs() * 3.6;
    paw(c, Offset(34, 60 - (left ? up : 0)), 4.8);
    paw(c, Offset(66, 60 - (left ? 0 : up)), 4.8);
    typingBubble(c);
  }

  @override
  void ask(Canvas c) {
    shadow(c, 50, 90, 60);
    tail(c, const Offset(62, 86), math.sin(w * 2) * 5);
    body(c, 50, 90, 44, 40);
    paw(c, const Offset(42, 89), 4.8);
    final ang = -0.4 + math.sin(w * 2) * 0.45;
    c.save();
    c.translate(36, 62);
    c.rotate(ang - 0.9 + math.pi);
    arm(c, 22);
    c.restore();
    paw(c, const Offset(58, 89), 4.8);
    head(c, 52, 42, 20, eyes: 'open', lookX: -0.5, mouthOpen: true, earTwitch: math.sin(w) * 0.08);
    alertBubble(c);
  }

  @override
  void done(Canvas c) {
    final jump = math.sin(w).abs();
    final y = -jump * 10;
    final sway = math.sin(w) * 0.12;
    shadow(c, 50, 92, 52 - jump * 14, 0.2 - jump * 0.08);
    confetti(c);
    c.save();
    c.translate(50, 90 + y);
    c.rotate(sway);
    c.translate(-50, -90);
    tail(c, const Offset(62, 84), math.sin(w * 2) * 6);
    body(c, 50, 90, 42, 38);
    paw(c, const Offset(41, 89), 4.8);
    paw(c, const Offset(59, 89), 4.8);
    head(c, 50, 42, 20, eyes: 'happy', mouthOpen: true);
    for (final s in [-1.0, 1.0]) {
      c.save();
      c.translate(50 + s * 16, 64);
      c.rotate(-s * (2.6 + math.sin(w * 2) * 0.25));
      arm(c, 22);
      c.restore();
    }
    c.restore();
    sparkles(c);
  }
}

// --------------------------------------------------------------------- dog

class DogPainter extends CreaturePainter {
  DogPainter({required super.mood, required super.colors, super.accessory, required super.t});

  bool get _spotted => fur.computeLuminance() > 0.75 && shade.computeLuminance() < 0.1;

  @override
  void head(Canvas c, double cx, double cy, double r,
      {String eyes = 'open', double earTwitch = 0, bool mouthOpen = false, double lookX = 0, double lookY = 0}) {
    final face = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, cy), width: r * 2.1, height: r * 1.86), Radius.circular(r * 0.9)));
    c.drawPath(face, fill(fur));
    c.save();
    c.clipPath(face);
    // Blaze down the forehead and an eye patch.
    c.drawOval(Rect.fromCenter(center: Offset(cx, cy - r * 0.55), width: r * 0.36, height: r * 0.9), fill(belly.withValues(alpha: 0.9)));
    c.drawOval(Rect.fromCenter(center: Offset(cx + r * 0.45, cy - r * 0.02), width: r * 0.62, height: r * 0.6),
        fill(shade.withValues(alpha: _spotted ? 1 : 0.55)));
    if (_spotted) {
      c.drawCircle(Offset(cx - r * 0.7, cy - r * 0.6), r * 0.13, fill(shade));
      c.drawCircle(Offset(cx - r * 0.35, cy - r * 0.78), r * 0.08, fill(shade));
    }
    c.restore();
    // Muzzle.
    final mz = Rect.fromCenter(center: Offset(cx, cy + r * 0.45), width: r * 1.1, height: r * 0.72);
    c.drawOval(mz, fill(belly));
    c.drawPath(face, outline);
    blush(c, cx, cy + r * 0.3, r, gap: 0.68);
    this.eyes(c, cx, cy - r * 0.02, r, eyes, lookX: lookX, lookY: lookY, scale: 1.05);
    // Nose.
    final ny = cy + r * 0.28;
    c.drawOval(Rect.fromCenter(center: Offset(cx, ny), width: r * 0.36, height: r * 0.24), fill(_ink));
    c.drawCircle(Offset(cx - r * 0.06, ny - r * 0.05), r * 0.05, fill(Colors.white.withValues(alpha: 0.7)));
    c.drawLine(Offset(cx, ny + r * 0.1), Offset(cx, ny + r * 0.2), line(_ink, 1.2));
    if (mouthOpen) {
      final m = Path()
        ..moveTo(cx - r * 0.24, ny + r * 0.22)
        ..quadraticBezierTo(cx, ny + r * 0.6, cx + r * 0.24, ny + r * 0.22)
        ..close();
      c.drawPath(m, fill(const Color(0xFF8E3247)));
      // Tongue.
      final tg = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, ny + r * 0.46), width: r * 0.24, height: r * 0.3), Radius.circular(r * 0.12));
      c.drawRRect(tg, fill(const Color(0xFFFF7A93)));
    } else {
      final m = Path()
        ..moveTo(cx - r * 0.22, ny + r * 0.2)
        ..quadraticBezierTo(cx - r * 0.1, ny + r * 0.3, cx, ny + r * 0.2)
        ..quadraticBezierTo(cx + r * 0.1, ny + r * 0.3, cx + r * 0.22, ny + r * 0.2);
      c.drawPath(m, line(_ink, 1.3));
    }
    // Floppy ears.
    for (final s in [-1.0, 1.0]) {
      final flap = s > 0 ? earTwitch : earTwitch * 0.5;
      c.save();
      c.translate(cx + s * r * 0.8, cy - r * 0.7);
      c.rotate(s * (0.18 + flap));
      final ear = Path()
        ..moveTo(-r * 0.22, 0)
        ..quadraticBezierTo(s * r * 0.55, -r * 0.1, s * r * 0.42, r * 0.9)
        ..quadraticBezierTo(s * r * 0.2, r * 1.1, 0, r * 0.75)
        ..quadraticBezierTo(-s * r * 0.1, r * 0.3, -r * 0.22, 0)
        ..close();
      c.drawPath(ear, fill(_spotted ? shade : Color.lerp(shade, fur, 0.2)!));
      c.drawPath(ear, outline);
      c.restore();
    }
    wear(c, cx, cy, r);
  }

  @override
  void bodyPattern(Canvas c, double cx, double by, double w, double h) {
    if (_spotted) {
      c.drawCircle(Offset(cx + w * 0.3, by - h * 0.7), w * 0.09, fill(shade));
      c.drawCircle(Offset(cx - w * 0.32, by - h * 0.45), w * 0.07, fill(shade));
      c.drawCircle(Offset(cx + w * 0.12, by - h * 0.25), w * 0.05, fill(shade));
    }
  }

  @override
  void tail(Canvas c, Offset base, double swing, {double len = 1}) {
    // Wags twice as fast as the cat's.
    final wag = math.sin(w * 4) * 6 * len + swing;
    final p = Path()
      ..moveTo(base.dx, base.dy)
      ..quadraticBezierTo(base.dx + 14 * len, base.dy - 2, base.dx + 12 * len + wag, base.dy - 20 * len);
    c.drawPath(p, line(_ink.withValues(alpha: 0.85), 9.6));
    c.drawPath(p, line(fur, 7));
    c.drawCircle(Offset(base.dx + 12 * len + wag, base.dy - 20 * len), 3.2, fill(_spotted ? shade : belly));
  }
}

// --------------------------------------------------------------------- cow

class CowPainter extends CreaturePainter {
  CowPainter({required super.mood, required super.colors, super.accessory, required super.t});

  static const _horn = Color(0xFFF6E7C8);

  @override
  void head(Canvas c, double cx, double cy, double r,
      {String eyes = 'open', double earTwitch = 0, bool mouthOpen = false, double lookX = 0, double lookY = 0}) {
    // Horns.
    for (final s in [-1.0, 1.0]) {
      final h = Path()
        ..moveTo(cx + s * r * 0.42, cy - r * 0.7)
        ..quadraticBezierTo(cx + s * r * 0.75, cy - r * 1.0, cx + s * r * 0.62, cy - r * 1.32)
        ..quadraticBezierTo(cx + s * r * 0.95, cy - r * 1.05, cx + s * r * 0.72, cy - r * 0.62)
        ..close();
      c.drawPath(h, fill(_horn));
      c.drawPath(h, line(_ink.withValues(alpha: 0.85), 1.3));
    }
    // Ears sticking out sideways.
    for (final s in [-1.0, 1.0]) {
      c.save();
      c.translate(cx + s * r * 0.9, cy - r * 0.42);
      c.rotate(s * (0.25 + (s > 0 ? earTwitch * 1.5 : 0)));
      final ear = Rect.fromCenter(center: Offset(s * r * 0.32, 0), width: r * 0.78, height: r * 0.42);
      c.drawOval(ear, fill(fur));
      c.drawOval(ear, outline);
      c.drawOval(Rect.fromCenter(center: Offset(s * r * 0.36, 0), width: r * 0.46, height: r * 0.2), fill(belly));
      c.restore();
    }
    final face = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, cy - r * 0.02), width: r * 1.9, height: r * 1.92), Radius.circular(r * 0.86)));
    c.drawPath(face, fill(fur));
    c.save();
    c.clipPath(face);
    c.drawCircle(Offset(cx - r * 0.72, cy - r * 0.62), r * 0.5, fill(shade));
    c.drawOval(Rect.fromCenter(center: Offset(cx + r * 0.78, cy - r * 0.1), width: r * 0.62, height: r * 0.8), fill(shade));
    c.restore();
    // Tuft.
    for (final dx in [-0.12, 0.0, 0.12]) {
      c.drawCircle(Offset(cx + r * dx, cy - r * 0.92), r * 0.14, fill(shade));
    }
    // Muzzle.
    final mz = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy + r * 0.52), width: r * 1.5, height: r * 0.8), Radius.circular(r * 0.4));
    c.drawRRect(mz, fill(belly));
    c.drawPath(face, outline);
    c.drawRRect(mz, line(_ink.withValues(alpha: 0.6), 1.2));
    for (final s in [-1.0, 1.0]) {
      c.drawOval(Rect.fromCenter(center: Offset(cx + s * r * 0.34, cy + r * 0.42), width: r * 0.16, height: r * 0.22),
          fill(_ink.withValues(alpha: 0.75)));
    }
    this.eyes(c, cx, cy - r * 0.12, r, eyes, gap: 0.44, lookX: lookX, lookY: lookY);
    mouth(c, cx, cy + r * 0.7, r, mouthOpen);
    wear(c, cx, cy, r);
  }

  @override
  void bodyPattern(Canvas c, double cx, double by, double w, double h) {
    c.drawCircle(Offset(cx + w * 0.38, by - h * 0.72), w * 0.2, fill(shade));
    c.drawOval(Rect.fromCenter(center: Offset(cx - w * 0.4, by - h * 0.35), width: w * 0.3, height: w * 0.22), fill(shade));
  }

  @override
  void paw(Canvas c, Offset o, double r) {
    final rect = Rect.fromCenter(center: o, width: r * 2.1, height: r * 1.6);
    c.drawOval(rect, fill(fur));
    c.save();
    c.clipRect(Rect.fromLTRB(rect.left - 1, o.dy + r * 0.15, rect.right + 1, rect.bottom + 1));
    c.drawOval(rect, fill(const Color(0xFF4A3A3A)));
    c.restore();
    c.drawOval(rect, line(_ink.withValues(alpha: 0.85), 1.4));
    c.drawLine(o.translate(0, r * 0.15), o.translate(0, r * 0.8), line(_ink.withValues(alpha: 0.5), 0.8));
  }

  @override
  void tail(Canvas c, Offset base, double swing, {double len = 1}) {
    final tip = Offset(base.dx + 14 * len + swing, base.dy - 22 * len);
    final p = Path()
      ..moveTo(base.dx, base.dy)
      ..quadraticBezierTo(base.dx + 18 * len, base.dy - 2, tip.dx, tip.dy);
    c.drawPath(p, line(_ink.withValues(alpha: 0.85), 4.2));
    c.drawPath(p, line(fur, 2.2));
    final tuft = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(tip.dx - 4, tip.dy - 6, tip.dx, tip.dy - 9)
      ..quadraticBezierTo(tip.dx + 4, tip.dy - 6, tip.dx, tip.dy)
      ..close();
    c.drawPath(tuft, fill(shade));
    c.drawPath(tuft, line(_ink.withValues(alpha: 0.85), 1.2));
  }
}

// --------------------------------------------------------------------- owl

class OwlPainter extends CreaturePainter {
  OwlPainter({required super.mood, required super.colors, super.accessory, required super.t});

  static const _beak = Color(0xFFFFA62B);

  @override
  void head(Canvas c, double cx, double cy, double r,
      {String eyes = 'open', double earTwitch = 0, bool mouthOpen = false, double lookX = 0, double lookY = 0}) {
    // Ear tufts.
    for (final s in [-1.0, 1.0]) {
      c.save();
      c.translate(cx + s * r * 0.7, cy - r * 0.68);
      c.rotate(s * (0.35 + (s > 0 ? earTwitch : 0)));
      final tuft = Path()
        ..moveTo(-r * 0.28, r * 0.15)
        ..lineTo(0, -r * 0.55)
        ..lineTo(r * 0.28, r * 0.15)
        ..close();
      c.drawPath(tuft, fill(shade));
      c.drawPath(tuft, outline);
      c.restore();
    }
    final face = Path()
      ..addOval(Rect.fromCenter(center: Offset(cx, cy), width: r * 2.2, height: r * 1.95));
    c.drawPath(face, fill(fur));
    // Facial disc: two overlapping circles.
    for (final s in [-1.0, 1.0]) {
      c.drawCircle(Offset(cx + s * r * 0.42, cy + r * 0.02), r * 0.52, fill(belly));
    }
    c.drawPath(face, outline);
    // Big eyes.
    for (final s in [-1.0, 1.0]) {
      final o = Offset(cx + s * r * 0.42, cy + r * 0.02);
      if (eyes == 'open') {
        c.drawCircle(o, r * 0.36, fill(Colors.white));
        c.drawCircle(o, r * 0.36, line(_ink.withValues(alpha: 0.5), 1.0));
      }
    }
    this.eyes(c, cx, cy + r * 0.02, r, eyes, lookX: lookX * 1.5, lookY: lookY * 1.5, scale: 1.25);
    // Beak.
    final by = cy + r * 0.3;
    final beak = Path()
      ..moveTo(cx - r * 0.14, by)
      ..lineTo(cx + r * 0.14, by)
      ..lineTo(cx, by + (mouthOpen ? r * 0.2 : r * 0.3))
      ..close();
    c.drawPath(beak, fill(_beak));
    c.drawPath(beak, line(_ink.withValues(alpha: 0.8), 1.1));
    if (mouthOpen) {
      final low = Path()
        ..moveTo(cx - r * 0.1, by + r * 0.26)
        ..lineTo(cx + r * 0.1, by + r * 0.26)
        ..lineTo(cx, by + r * 0.4)
        ..close();
      c.drawPath(low, fill(const Color(0xFFE08A12)));
    }
    blush(c, cx, cy + r * 0.48, r, gap: 0.72);
    wear(c, cx, cy, r);
  }

  @override
  Path bodyPath(double cx, double by, double w, double h) {
    final top = by - h;
    return Path()
      ..moveTo(cx, top)
      ..cubicTo(cx + w * 0.6, top, cx + w * 0.6, by - h * 0.05, cx + w * 0.3, by)
      ..lineTo(cx - w * 0.3, by)
      ..cubicTo(cx - w * 0.6, by - h * 0.05, cx - w * 0.6, top, cx, top)
      ..close();
  }

  @override
  void bodyPattern(Canvas c, double cx, double by, double w, double h) {
    final v = line(shade.withValues(alpha: 0.65), 1.3);
    for (var row = 0; row < 3; row++) {
      for (var k = -1; k <= 1; k++) {
        final x = cx + k * w * 0.14 + (row.isOdd ? w * 0.07 : 0);
        final y = by - h * 0.62 + row * h * 0.16;
        c.drawPath(
            Path()
              ..moveTo(x - 2.4, y)
              ..quadraticBezierTo(x, y + 2.6, x + 2.4, y),
            v);
      }
    }
  }

  @override
  void paw(Canvas c, Offset o, double r) {
    final tal = line(_beak, 2.2);
    for (final dx in [-0.5, 0.0, 0.5]) {
      c.drawLine(o.translate(dx * r * 0.6, -r * 0.3), o.translate(dx * r * 1.1, r * 0.55), tal);
    }
  }

  @override
  void arm(Canvas c, double len) {
    final wing = Path()
      ..moveTo(-5, 0)
      ..quadraticBezierTo(-7, len * 0.6, 0, len + 2)
      ..quadraticBezierTo(7, len * 0.6, 5, 0)
      ..close();
    c.drawPath(wing, fill(shade));
    c.drawPath(wing, line(_ink.withValues(alpha: 0.85), 1.5));
    c.drawLine(Offset(0, len * 0.3), Offset(0, len * 0.85), line(fur.withValues(alpha: 0.7), 1.2));
  }

  @override
  void sleep(Canvas c) {
    final sway = math.sin(w) * 0.03;
    // Branch.
    c.drawLine(const Offset(8, 86), const Offset(92, 84), line(const Color(0xFF6B4A2E), 5));
    c.drawLine(const Offset(70, 85), const Offset(84, 76), line(const Color(0xFF6B4A2E), 3));
    c.drawCircle(const Offset(86, 74), 3.5, fill(const Color(0xFF6BBF59)));
    c.save();
    c.translate(48, 84);
    c.rotate(sway);
    c.translate(-48, -84);
    body(c, 48, 84, 46, 40);
    for (final s in [-1.0, 1.0]) {
      c.save();
      c.translate(48 + s * 19, 54);
      c.rotate(s * 0.15);
      arm(c, 22);
      c.restore();
    }
    paw(c, const Offset(41, 85), 4.6);
    paw(c, const Offset(55, 85), 4.6);
    head(c, 48, 40 + math.sin(w) * 0.8, 19, eyes: 'closed');
    c.restore();
    zzz(c, const Offset(66, 30));
  }
}

// ------------------------------------------------------------------- robot

class RobotPainter extends CreaturePainter {
  RobotPainter({required super.mood, required super.colors, super.accessory, required super.t});

  static const _screen = Color(0xFF1B2030);
  Color get led => belly;

  @override
  void head(Canvas c, double cx, double cy, double r,
      {String eyes = 'open', double earTwitch = 0, bool mouthOpen = false, double lookX = 0, double lookY = 0}) {
    // Antenna with a blinking bulb.
    final tilt = earTwitch * 8;
    c.drawLine(Offset(cx, cy - r * 0.85), Offset(cx + tilt, cy - r * 1.32), line(_ink.withValues(alpha: 0.85), 1.8));
    final glow = (math.sin(w * 2) + 1) / 2;
    c.drawCircle(Offset(cx + tilt, cy - r * 1.36), r * 0.24, fill(led.withValues(alpha: 0.25 + glow * 0.3)));
    c.drawCircle(Offset(cx + tilt, cy - r * 1.36), r * 0.14, fill(led));
    c.drawCircle(Offset(cx + tilt, cy - r * 1.36), r * 0.14, line(_ink.withValues(alpha: 0.85), 1.1));
    // Ear bolts.
    for (final s in [-1.0, 1.0]) {
      final bolt = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx + s * r * 1.08, cy), width: r * 0.3, height: r * 0.62), Radius.circular(r * 0.1));
      c.drawRRect(bolt, fill(shade));
      c.drawRRect(bolt, line(_ink.withValues(alpha: 0.85), 1.3));
    }
    final face = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: r * 2.1, height: r * 1.76), Radius.circular(r * 0.5));
    c.drawRRect(face, fill(fur));
    // Highlight.
    c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(cx - r * 0.86, cy - r * 0.78, r * 0.8, r * 0.16), Radius.circular(r * 0.08)),
        fill(Colors.white.withValues(alpha: 0.45)));
    c.drawRRect(face, outline);
    // Screen face.
    final scr = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy + r * 0.08), width: r * 1.62, height: r * 1.12), Radius.circular(r * 0.34));
    c.drawRRect(scr, fill(_screen));
    final ledP = line(led, 2.2);
    final ey = cy - r * 0.02;
    for (final s in [-1.0, 1.0]) {
      final ex = cx + s * r * 0.4 + lookX * r * 0.08;
      final eyy = ey + lookY * r * 0.06;
      switch (eyes) {
        case 'closed':
          c.drawLine(Offset(ex - r * 0.16, eyy + r * 0.04), Offset(ex + r * 0.16, eyy + r * 0.04), ledP);
        case 'happy':
          c.drawPath(
              Path()
                ..moveTo(ex - r * 0.16, eyy + r * 0.08)
                ..lineTo(ex, eyy - r * 0.1)
                ..lineTo(ex + r * 0.16, eyy + r * 0.08),
              ledP);
        default:
          final blink = t > 0.9 && t < 0.95;
          c.drawRRect(
              RRect.fromRectAndRadius(
                  Rect.fromCenter(center: Offset(ex, eyy), width: r * 0.22, height: blink ? r * 0.06 : r * 0.34),
                  Radius.circular(r * 0.11)),
              fill(led));
      }
    }
    final my = cy + r * 0.38;
    if (mouthOpen) {
      c.drawOval(Rect.fromCenter(center: Offset(cx, my), width: r * 0.3, height: r * 0.22), line(led, 1.8));
    } else {
      c.drawPath(
          Path()
            ..moveTo(cx - r * 0.22, my - r * 0.02)
            ..quadraticBezierTo(cx, my + r * 0.14, cx + r * 0.22, my - r * 0.02),
          line(led, 1.8));
    }
    for (final s in [-1.0, 1.0]) {
      c.drawOval(Rect.fromCenter(center: Offset(cx + s * r * 0.62, cy + r * 0.34), width: r * 0.24, height: r * 0.13),
          fill(_pink.withValues(alpha: 0.6)));
    }
    wear(c, cx, cy, r);
  }

  @override
  Path bodyPath(double cx, double by, double w, double h) => Path()
    ..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(cx - w * 0.44, by - h * 0.92, cx + w * 0.44, by), Radius.circular(w * 0.18)));

  @override
  void body(Canvas c, double cx, double by, double w, double h) {
    final p = bodyPath(cx, by, w, h);
    c.drawPath(p, fill(fur));
    c.drawPath(p, outline);
    // Chest panel with a beating heart light.
    final panel = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, by - h * 0.42), width: w * 0.46, height: h * 0.36), Radius.circular(3));
    c.drawRRect(panel, fill(_screen));
    final beat = 1 + math.sin(w * 4).abs() * 0.18;
    c.save();
    c.translate(cx, by - h * 0.43);
    c.scale(beat);
    final heart = Path()
      ..moveTo(0, 2.4)
      ..cubicTo(-4.2, -0.6, -2.6, -4.2, 0, -2.0)
      ..cubicTo(2.6, -4.2, 4.2, -0.6, 0, 2.4)
      ..close();
    c.drawPath(heart, fill(led));
    c.restore();
    for (final s in [-1.0, 1.0]) {
      c.drawCircle(Offset(cx + s * w * 0.32, by - h * 0.78), 1.6, fill(shade));
    }
  }

  @override
  void paw(Canvas c, Offset o, double r) {
    final f = RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: r * 2.1, height: r * 1.5), Radius.circular(r * 0.5));
    c.drawRRect(f, fill(shade));
    c.drawRRect(f, line(_ink.withValues(alpha: 0.85), 1.4));
  }

  @override
  void arm(Canvas c, double len) {
    final a = RRect.fromRectAndRadius(Rect.fromLTWH(-3.2, 0, 6.4, len), const Radius.circular(3.2));
    c.drawRRect(a, fill(shade));
    c.drawRRect(a, line(_ink.withValues(alpha: 0.85), 1.4));
    c.drawCircle(Offset(0, len * 0.5), 2.2, fill(fur));
    c.drawCircle(Offset(0, len), 4.6, fill(fur));
    c.drawCircle(Offset(0, len), 4.6, line(_ink.withValues(alpha: 0.85), 1.4));
  }

  @override
  void sleep(Canvas c) {
    final breath = math.sin(w);
    shadow(c, 50, 90, 64);
    // Charging cable to the floor.
    final cable = Path()
      ..moveTo(70, 80)
      ..cubicTo(84, 82, 82, 92, 92, 90);
    c.drawPath(cable, line(_ink.withValues(alpha: 0.8), 2));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(88, 86, 8, 6), const Radius.circular(1.5)), fill(shade));
    body(c, 50, 90, 44, 36);
    paw(c, const Offset(40, 89), 4.6);
    paw(c, const Offset(60, 89), 4.6);
    for (final s in [-1.0, 1.0]) {
      c.save();
      c.translate(50 + s * 21, 62);
      c.rotate(s * 0.12);
      arm(c, 18);
      c.restore();
    }
    // Drooped head.
    c.save();
    c.translate(50, 50);
    c.rotate(-0.12 + breath * 0.02);
    c.translate(-50, -50);
    head(c, 50, 44 + breath * 0.6, 19, eyes: 'closed');
    c.restore();
    // Battery filling up.
    final lvl = t;
    final bat = RRect.fromRectAndRadius(const Rect.fromLTWH(72, 12, 18, 10), const Radius.circular(2.5));
    c.drawRRect(bat, fill(Colors.white.withValues(alpha: 0.9)));
    c.drawRect(const Rect.fromLTWH(90, 15, 2, 4), fill(Colors.white.withValues(alpha: 0.9)));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(74, 14, 14 * lvl, 6), const Radius.circular(1.2)),
        fill(const Color(0xFF4ADE80)));
    c.drawRRect(bat, line(_ink.withValues(alpha: 0.85), 1.2));
    zzz(c, const Offset(62, 40));
  }
}

// --------------------------------------------------------------------- ship

/// A little boat with a face on its cabin, rocking on the waves.
/// sleep: anchored at night under the moon, sail furled.
/// work: sailing with the wind, sail full, spray at the bow.
/// ask: rocking hard, flag flying and a "!" bubble.
/// done: jumping a wave in a burst of confetti.
class ShipPainter extends PetPainter {
  ShipPainter({required super.mood, required super.colors, super.accessory, required super.t});

  Color get hull => fur;
  Color get trim => shade;
  Color get sail => belly;

  static const _sea = Color(0xFF59B7F2);
  static const _seaDeep = Color(0xFF2E86D1);

  void _waves(Canvas c, double speed, double amp, {double y = 80}) {
    // The sea is a soft rounded pool that fades out at the sides, so it sits
    // nicely on any widget background instead of ending in hard edges.
    c.save();
    c.clipRRect(RRect.fromLTRBR(2, y - 8, 98, 99, const Radius.circular(16)));
    for (final (k, col, dy) in [(0, _seaDeep, 6.0), (1, _sea, 0.0)]) {
      final ph = w * speed + k * 1.7;
      final p = Path()..moveTo(-2, 102);
      for (var x = -2.0; x <= 102; x += 4) {
        p.lineTo(x, y + dy + math.sin(x / 9 + ph) * amp);
      }
      p
        ..lineTo(102, 102)
        ..close();
      final a = k == 0 ? 0.95 : 0.9;
      c.drawPath(
          p,
          Paint()
            ..isAntiAlias = true
            ..shader = LinearGradient(colors: [
              col.withValues(alpha: 0),
              col.withValues(alpha: a),
              col.withValues(alpha: a),
              col.withValues(alpha: 0),
            ], stops: const [0, 0.16, 0.84, 1])
                .createShader(const Rect.fromLTWH(0, 0, 100, 100)));
    }
    // Foam caps.
    final foam = line(Colors.white.withValues(alpha: 0.75), 1.4);
    for (var i = 0; i < 4; i++) {
      final x = ((i * 27 + t * 100 * speed) % 110) - 5;
      c.drawPath(
          Path()
            ..moveTo(x - 4, y + 9 + math.sin(x / 9 + w * speed) * amp)
            ..quadraticBezierTo(x, y + 6, x + 4, y + 9 + math.sin(x / 9 + w * speed) * amp),
          foam..color = Colors.white.withValues(alpha: 0.75 * (1 - ((x - 50).abs() / 55).clamp(0.0, 1.0))));
    }
    c.restore();
  }

  void _hull(Canvas c) {
    final p = Path()
      ..moveTo(14, 64)
      ..lineTo(88, 64)
      ..quadraticBezierTo(84, 82, 70, 84)
      ..lineTo(30, 84)
      ..quadraticBezierTo(18, 82, 14, 64)
      ..close();
    c.drawPath(p, fill(hull));
    c.save();
    c.clipPath(p);
    c.drawRect(const Rect.fromLTWH(10, 64, 82, 5), fill(trim));
    c.drawRect(const Rect.fromLTWH(10, 80, 82, 6), fill(Colors.black.withValues(alpha: 0.12)));
    c.restore();
    c.drawPath(p, outline);
    for (final x in [58.0, 70.0]) {
      c.drawCircle(Offset(x, 74), 3.2, fill(const Color(0xFFDFF3FF)));
      c.drawCircle(Offset(x, 74), 3.2, line(trim, 1.4));
    }
  }

  void _mast(Canvas c) {
    c.drawLine(const Offset(56, 64), const Offset(56, 16), line(_ink.withValues(alpha: 0.85), 3.2));
    c.drawLine(const Offset(56, 64), const Offset(56, 16), line(const Color(0xFF8A5A3B), 1.6));
  }

  void _flag(Canvas c, double flutter) {
    final p = Path()..moveTo(56, 15);
    for (var i = 0; i <= 6; i++) {
      final x = 56 + i * 2.2;
      p.lineTo(x, 15 + math.sin(i * 0.9 + w * flutter) * 1.4);
    }
    for (var i = 6; i >= 0; i--) {
      final x = 56 + i * 2.2;
      p.lineTo(x, 22 + math.sin(i * 0.9 + w * flutter) * 1.4);
    }
    p.close();
    c.drawPath(p, fill(trim));
    c.drawPath(p, line(_ink.withValues(alpha: 0.8), 1.1));
  }

  /// Full sail between the mast and the boom; [puff] bellies it out.
  void _sail(Canvas c, double puff) {
    final main = Path()
      ..moveTo(58, 20)
      ..quadraticBezierTo(80 + puff * 6, 36, 84, 58)
      ..lineTo(58, 58)
      ..close();
    c.drawPath(main, fill(sail));
    c.drawPath(main, outline);
    c.drawLine(const Offset(60, 38), Offset(78 + puff * 3, 40), line(trim.withValues(alpha: 0.5), 1.2));
    final jib = Path()
      ..moveTo(54, 23)
      ..quadraticBezierTo(42 - puff * 4, 41, 48, 58)
      ..lineTo(54, 58)
      ..close();
    c.drawPath(jib, fill(Color.lerp(sail, trim, 0.15)!));
    c.drawPath(jib, outline);
  }

  void _furled(Canvas c) {
    c.drawLine(const Offset(56, 58), const Offset(84, 58), line(const Color(0xFF8A5A3B), 2.4));
    final roll = RRect.fromRectAndRadius(const Rect.fromLTWH(58, 53, 24, 5.5), const Radius.circular(2.75));
    c.drawRRect(roll, fill(sail));
    c.drawRRect(roll, line(_ink.withValues(alpha: 0.85), 1.2));
    for (final x in [64.0, 72.0]) {
      c.drawLine(Offset(x, 52.5), Offset(x, 58.5), line(trim, 1.2));
    }
  }

  /// Cabin with the face; returns nothing, accessory goes around it.
  void _cabin(Canvas c, {String eyes = 'open', bool mouthOpen = false, double lookX = 0, double lookY = 0}) {
    const cx = 34.0, cy = 52.0, r = 11.0;
    final house = RRect.fromRectAndCorners(const Rect.fromLTWH(22, 41, 24, 23),
        topLeft: const Radius.circular(9), topRight: const Radius.circular(9));
    // A dark sail (pirate) would hide the face: the cabin stays light then.
    c.drawRRect(house, fill(sail.computeLuminance() < 0.3 ? const Color(0xFFF3E6D0) : Color.lerp(sail, hull, 0.08)!));
    c.drawRRect(house, outline);
    c.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(20, 39, 28, 4), const Radius.circular(2)), fill(trim));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(20, 39, 28, 4), const Radius.circular(2)),
        line(_ink.withValues(alpha: 0.85), 1.2));
    blush(c, cx, cy + 4.2, r, gap: 0.62);
    this.eyes(c, cx, cy, r, eyes, gap: 0.4, lookX: lookX, lookY: lookY);
    mouth(c, cx, cy + 4.6, r, mouthOpen);
    wear(c, cx, cy, r);
  }

  void _boat(Canvas c, {required double rock, required double lift, required void Function(Canvas) rig,
      String eyes = 'open', bool mouthOpen = false, double lookX = 0, double lookY = 0}) {
    c.save();
    c.translate(50, 80 + lift);
    c.rotate(rock);
    c.scale(1.06);
    c.translate(-50, -80);
    _mast(c);
    rig(c);
    _hull(c);
    _cabin(c, eyes: eyes, mouthOpen: mouthOpen, lookX: lookX, lookY: lookY);
    c.restore();
  }

  @override
  void sleep(Canvas c) {
    // Moon and twinkling stars.
    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: const Offset(18, 16), radius: 8)),
      Path()..addOval(Rect.fromCircle(center: const Offset(22.5, 12.5), radius: 7)),
    );
    c.drawPath(moon, fill(const Color(0xFFFFE9A8)));
    for (final (i, s) in [const Offset(38, 10), const Offset(8, 34), const Offset(90, 20)].indexed) {
      final k = (math.sin(w + i * 2.1) + 1) / 2;
      sparkle(c, s, 1.6 + k * 1.8, Colors.white.withValues(alpha: 0.4 + k * 0.6));
    }
    // Anchor rope.
    c.drawLine(const Offset(86, 66), const Offset(92, 92), line(const Color(0xFFB98A5E), 1.2));
    final bob = math.sin(w) * 1.2;
    _boat(c, rock: math.sin(w) * 0.03, lift: bob, rig: (c) {
      _flag(c, 0.6);
      _furled(c);
    }, eyes: 'closed');
    _waves(c, 1, 1.4);
    zzz(c, const Offset(40, 36));
  }

  @override
  void work(Canvas c) {
    // Wind streaks.
    final wind = line(Colors.white.withValues(alpha: 0.7), 1.3);
    for (var i = 0; i < 3; i++) {
      final ph = (t * 2 + i / 3) % 1.0;
      final x = 100 - ph * 110;
      final y = 18.0 + i * 12;
      c.drawLine(Offset(x, y), Offset(x + 10, y), wind..color = Colors.white.withValues(alpha: 0.7 * (1 - ph)));
    }
    _boat(c, rock: math.sin(w * 2) * 0.05, lift: math.sin(w * 2) * 1.4, rig: (c) {
      _flag(c, 3);
      _sail(c, (math.sin(w * 2) + 1) / 2);
    }, lookX: 0.6, lookY: 0.3);
    // Spray at the bow.
    for (var i = 0; i < 4; i++) {
      final ph = (t * 2 + i / 4) % 1.0;
      c.drawCircle(Offset(88 + ph * 8, 72 - math.sin(ph * math.pi) * 10), 1.4 * (1 - ph) + 0.4,
          fill(Colors.white.withValues(alpha: 0.85 * (1 - ph))));
    }
    _waves(c, 2, 2);
    typingBubble(c, const Offset(24, 2));
  }

  @override
  void ask(Canvas c) {
    _boat(c, rock: math.sin(w * 2) * 0.12, lift: math.sin(w * 2 + 1) * 1.6, rig: (c) {
      _flag(c, 4);
      _sail(c, 0.3);
    }, mouthOpen: true, lookY: -0.6);
    _waves(c, 1.5, 3);
    alertBubble(c, const Offset(18, 18));
  }

  @override
  void done(Canvas c) {
    final jump = math.sin(w).abs();
    confetti(c);
    _boat(c, rock: math.sin(w) * 0.16, lift: -jump * 6, rig: (c) {
      _flag(c, 4);
      _sail(c, 1);
    }, eyes: 'happy', mouthOpen: true);
    _waves(c, 2, 2.6);
    // Splash when it lands.
    if (jump < 0.25) {
      final k = 1 - jump / 0.25;
      for (final s in [-1.0, 1.0]) {
        for (var i = 0; i < 3; i++) {
          c.drawCircle(Offset(50 + s * (30 + i * 5), 78 - i * 3 * k), 1.6, fill(Colors.white.withValues(alpha: 0.8 * k)));
        }
      }
    }
    sparkles(c);
  }
}
