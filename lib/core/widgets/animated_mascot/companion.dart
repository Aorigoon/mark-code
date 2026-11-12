import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mascot.dart' show MascotState;

/// Tiny animated chibi companions (original designs, drawn in code) that
/// walk along the message box, sit in the profile button and react to what
/// the AI is doing. Settings > Theme settings picks one and where it sits.
enum Companion { none, orbiter, kuma, pengu, mochi, neko, kitsune, usagi, obake, robo }

extension CompanionInfo on Companion {
  String get label => switch (this) {
    Companion.none => 'None',
    Companion.orbiter => 'Orbiter',
    Companion.kuma => 'Kuma',
    Companion.pengu => 'Pengu',
    Companion.mochi => 'Mochi',
    Companion.neko => 'Neko',
    Companion.kitsune => 'Kitsune',
    Companion.usagi => 'Usagi',
    Companion.obake => 'Obake',
    Companion.robo => 'Robo',
  };

  String get blurb => switch (this) {
    Companion.none => 'No character',
    Companion.orbiter => 'Tiny planet, floats',
    Companion.kuma => 'Little bear, walks',
    Companion.pengu => 'Penguin, waddles',
    Companion.mochi => 'Mochi blob, walks',
    Companion.neko => 'Sleepy cat',
    Companion.kitsune => 'Clever fox',
    Companion.usagi => 'Bouncy bunny',
    Companion.obake => 'Shy ghost, floats',
    Companion.robo => 'Tiny robot',
  };

  /// Floats instead of walking on legs.
  bool get floats => this == Companion.orbiter || this == Companion.obake;
}

enum CompanionPlace { composer, profile, both }

/// The chosen character, where it sits, and where the user left it.
class CompanionPrefs extends ChangeNotifier {
  CompanionPrefs._();
  static final instance = CompanionPrefs._();

  static const _kChar = 'mui.companion';
  static const _kPlace = 'mui.companion.place';
  static const _kDocked = 'mui.companion.docked';
  static const _kFx = 'mui.companion.fx';
  static const _kFy = 'mui.companion.fy';

  Companion character = Companion.orbiter;
  CompanionPlace place = CompanionPlace.both;

  /// True: walks along the message box. False: stays where it was dropped.
  bool docked = true;

  /// Where it was dropped, as fractions of the chat area.
  double fx = 0.8, fy = 0.5;

  // The profile button never shows the companion (user, 2026-10-15): it always walks the message box.
  bool get onComposer => character != Companion.none;
  bool get onProfile => false;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      character = Companion.values.firstWhere((c) => c.name == p.getString(_kChar), orElse: () => Companion.orbiter);
      place = CompanionPlace.values.firstWhere(
        (c) => c.name == p.getString(_kPlace),
        orElse: () => CompanionPlace.both,
      );
      docked = p.getBool(_kDocked) ?? true;
      fx = (p.getDouble(_kFx) ?? 0.8).clamp(0.0, 1.0);
      fy = (p.getDouble(_kFy) ?? 0.5).clamp(0.0, 1.0);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setCharacter(Companion c) async {
    character = c;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString(_kChar, c.name);
  }

  Future<void> setPlace(CompanionPlace v) async {
    place = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString(_kPlace, v.name);
  }

  Future<void> dock() async {
    docked = true;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_kDocked, true);
  }

  Future<void> drop(double x, double y) async {
    docked = false;
    fx = x.clamp(0.0, 1.0);
    fy = y.clamp(0.0, 1.0);
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    p.setBool(_kDocked, false);
    p.setDouble(_kFx, fx);
    p.setDouble(_kFy, fy);
  }
}

/// What the AI is doing right now, for companions outside a chat (profile).
class CompanionActivity {
  CompanionActivity._();
  static final mood = ValueNotifier<MascotState>(MascotState.idle);

  static String label(MascotState s) => switch (s) {
    MascotState.idle => 'Resting',
    MascotState.thinking => 'Thinking…',
    MascotState.typing => 'Writing…',
    MascotState.success => 'All done!',
    MascotState.error => 'Something went wrong',
  };
}

/// One animated companion. Idle: bobs and blinks. Thinking: stops, paw on
/// chin, thought cloud. Writing: busy bounce. Success: hops with sparkles.
/// Error: shakes. [walking] swings its legs; [facing] -1 turns it left.
/// Tap: waves and says hello in a little bubble.
class CompanionView extends StatefulWidget {
  final Companion character;
  final MascotState mood;
  final double size;
  final bool greet;
  final bool walking;
  final double facing;

  /// Walk cycle phase, advanced by whoever moves it (0..1 = one step pair).
  final double step;

  const CompanionView({
    super.key,
    required this.character,
    this.mood = MascotState.idle,
    this.size = 46,
    this.greet = true,
    this.walking = false,
    this.facing = 1,
    this.step = 0,
  });

  @override
  State<CompanionView> createState() => _CompanionViewState();
}

class _CompanionViewState extends State<CompanionView> with TickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  final _rand = math.Random();
  String? _bubble;

  static const _hellos = [
    'Hello, hi! 👋',
    'Hi hi! ✨',
    'Hey there!',
    'Konnichiwa!',
    'Need a hand?',
    'Yay, you’re here!',
  ];

  @override
  void initState() {
    super.initState();
    _scheduleBlink();
  }

  void _scheduleBlink() {
    Future.delayed(Duration(milliseconds: 1800 + _rand.nextInt(2600)), () async {
      if (!mounted) return;
      await _blink.forward();
      if (!mounted) return;
      await _blink.reverse();
      _scheduleBlink();
    });
  }

  void _tap() {
    if (!widget.greet) return;
    setState(() => _bubble = _hellos[_rand.nextInt(_hellos.length)]);
    _wave.forward(from: 0);
    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _bubble = null);
    });
  }

  @override
  void dispose() {
    _loop.dispose();
    _blink.dispose();
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    if (widget.character == Companion.none) return SizedBox(width: s, height: s);
    final art = SizedBox(
      width: s,
      height: s,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            // Perf: keeps the companion's own frames from repainting the chat,
            // the composer glass and everything else behind it.
            child: RepaintBoundary(
              child: AnimatedBuilder(
              animation: Listenable.merge([_loop, _blink, _wave]),
              builder: (context, _) => CustomPaint(
                painter: _ChibiPainter(
                  kind: widget.character,
                  mood: widget.mood,
                  t: _loop.value,
                  blink: _blink.value,
                  wave: _wave.value,
                  walking: widget.walking,
                  facing: widget.facing,
                  step: widget.step,
                ),
              ),
            ),
            ),
          ),
          if (_bubble != null)
            Positioned(
              bottom: s * 0.95,
              left: -60,
              right: -60,
              child: Center(child: _Bubble(text: _bubble!)),
            ),
        ],
      ),
    );
    if (!widget.greet) return art;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: _tap, child: art);
  }
}

class _Bubble extends StatelessWidget {
  final String text;
  const _Bubble({required this.text});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutBack,
    builder: (context, v, child) => Transform.scale(scale: v, alignment: Alignment.bottomCenter, child: child),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF17171A)),
      ),
    ),
  );
}

class _ChibiPainter extends CustomPainter {
  final Companion kind;
  final MascotState mood;
  final double t, blink, wave, facing, step;
  final bool walking;
  _ChibiPainter({
    required this.kind,
    required this.mood,
    required this.t,
    required this.blink,
    required this.wave,
    required this.walking,
    required this.facing,
    required this.step,
  });

  static const _ink = Color(0xFF221E2B);

  ({Color fur, Color inner, Color accent}) get _palette => switch (kind) {
    Companion.orbiter => (
      fur: const Color(0xFF8C7BFF),
      inner: const Color(0xFFFFC86B),
      accent: const Color(0xFF2A2357),
    ),
    Companion.kuma => (fur: const Color(0xFFB98256), inner: const Color(0xFFF3D9BC), accent: const Color(0xFF4A2E1C)),
    Companion.pengu => (fur: const Color(0xFF2C3550), inner: const Color(0xFFFFFFFF), accent: const Color(0xFFFFA63D)),
    Companion.mochi => (fur: const Color(0xFFFFEFF3), inner: const Color(0xFF7ED492), accent: const Color(0xFFFF9CB5)),
    Companion.neko => (fur: const Color(0xFFF6E7D8), inner: const Color(0xFFFFB3C1), accent: const Color(0xFF3A3A44)),
    Companion.kitsune => (
      fur: const Color(0xFFFF9F55),
      inner: const Color(0xFFFFF1E4),
      accent: const Color(0xFF7A3A12),
    ),
    Companion.usagi => (fur: const Color(0xFFFFFFFF), inner: const Color(0xFFFFC2D4), accent: const Color(0xFF5B4A66)),
    Companion.obake => (fur: const Color(0xFFEFF1FF), inner: const Color(0xFFB9C3FF), accent: const Color(0xFF4A4F7A)),
    Companion.robo => (fur: const Color(0xFFBFD7EA), inner: const Color(0xFF6FE3C1), accent: const Color(0xFF26323D)),
    Companion.none => (fur: Colors.transparent, inner: Colors.transparent, accent: Colors.transparent),
  };

  bool get _thinking => mood == MascotState.thinking;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final p = _palette;
    final ph = t * 2 * math.pi;
    final sp = step * 2 * math.pi;
    final walk = walking && !kind.floats;

    // Motion per mood.
    var dy = kind.floats ? math.sin(ph) * w * 0.045 : math.sin(ph) * w * 0.018;
    var tilt = 0.0;
    var dx = 0.0;
    if (walk) dy = -(math.sin(sp).abs()) * w * 0.035;
    if (walking && kind.floats) tilt = 0.08;
    switch (mood) {
      case MascotState.thinking:
        tilt = 0.14 + math.sin(ph) * 0.05;
      case MascotState.typing:
        if (!walk) dy = -(math.sin(ph * 4).abs()) * w * 0.045;
      case MascotState.success:
        dy = -(math.sin(ph * 2).abs()) * w * 0.09;
      case MascotState.error:
        dx = math.sin(ph * 10) * w * 0.025;
      case MascotState.idle:
        break;
    }

    final r = w * 0.29;
    final cy = w * 0.47;

    // Ground shadow (does not bob).
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w / 2, w * 0.96), width: r * (kind.floats ? 1.0 : 1.4), height: r * 0.22),
      Paint()..color = Colors.black.withValues(alpha: kind.floats ? 0.10 : 0.16),
    );

    canvas.save();
    canvas.translate(w / 2 + dx, cy + dy);
    canvas.scale(facing < 0 ? -1 : 1, 1);
    canvas.rotate(tilt);

    final furPaint = Paint()..color = p.fur;
    final innerPaint = Paint()..color = p.inner;

    // Legs.
    if (!kind.floats) _legs(canvas, r, sp, walk, p);

    // Tail.
    if (kind == Companion.kitsune || kind == Companion.neko) _tail(canvas, r, ph, p);
    if (kind == Companion.kuma) canvas.drawCircle(Offset(-r * 0.6, r * 1.0), r * 0.16, furPaint);

    // Body.
    _body(canvas, r, ph, sp, walk, p);

    // Ears / antenna (behind head).
    _ears(canvas, r, ph, p);

    // Orbiter: back half of the ring and the moon when behind.
    final moonA = ph * 1.5;
    if (kind == Companion.orbiter) {
      _ring(canvas, r, p, back: true);
      if (math.sin(moonA) < 0) _moon(canvas, r, moonA, p);
    }

    // Head.
    _head(canvas, r, p, furPaint, innerPaint);

    // Face.
    _face(canvas, r, w, p);

    if (kind == Companion.orbiter) {
      _ring(canvas, r, p, back: false);
      if (math.sin(moonA) >= 0) _moon(canvas, r, moonA, p);
    }

    // Arm: waves on tap, paw on chin while thinking.
    _arm(canvas, r, p);

    canvas.restore();

    // Thought cloud.
    if (_thinking) {
      final cloud = Paint()..color = Colors.white.withValues(alpha: 0.92);
      final bx = w * 0.82, by = w * 0.08;
      canvas.drawCircle(Offset(w * 0.66, w * 0.3), w * 0.025, cloud);
      canvas.drawCircle(Offset(w * 0.73, w * 0.2), w * 0.04, cloud);
      final rr = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(bx, by), width: w * 0.44, height: w * 0.2),
        Radius.circular(w * 0.1),
      );
      canvas.drawRRect(rr, cloud);
      for (var i = 0; i < 3; i++) {
        final a = (math.sin(ph * 2 - i * 0.9) + 1) / 2;
        canvas.drawCircle(
          Offset(bx - w * 0.1 + i * w * 0.1, by - a * w * 0.02),
          w * 0.028,
          Paint()..color = _ink.withValues(alpha: 0.35 + 0.55 * a),
        );
      }
    }
    if (mood == MascotState.success) {
      final sp2 = Paint()..color = const Color(0xFFFFD86B).withValues(alpha: 0.6 + 0.4 * math.sin(ph * 3).abs());
      _star(canvas, Offset(w * 0.12, w * 0.2), w * 0.06, sp2);
      _star(canvas, Offset(w * 0.9, w * 0.3), w * 0.045, sp2);
    }
  }

  void _legs(Canvas canvas, double r, double sp, bool walk, ({Color fur, Color inner, Color accent}) p) {
    final legColor = switch (kind) {
      Companion.pengu => p.accent,
      Companion.robo => p.accent,
      Companion.mochi => const Color(0xFFF7D3DC),
      _ => Color.lerp(p.fur, Colors.black, 0.12)!,
    };
    final paint = Paint()..color = legColor;
    final top = kind == Companion.mochi ? r * 0.85 : r * 1.15;
    final len = r * 0.42;
    for (final (i, x) in [(0, -r * 0.27), (1, r * 0.27)]) {
      final swing = walk ? math.sin(sp + i * math.pi) * 0.55 : 0.0;
      canvas.save();
      canvas.translate(x, top);
      canvas.rotate(swing);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(-r * 0.11, 0, r * 0.22, len), Radius.circular(r * 0.11)),
        paint,
      );
      // Foot.
      canvas.drawOval(Rect.fromCenter(center: Offset(r * 0.05, len), width: r * 0.32, height: r * 0.16), paint);
      canvas.restore();
    }
  }

  void _tail(Canvas canvas, double r, double ph, ({Color fur, Color inner, Color accent}) p) {
    final sway = math.sin(ph) * 0.25;
    canvas.save();
    canvas.translate(-r * 0.55, r * 1.05);
    canvas.rotate(-0.9 + sway);
    final tail = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(-r * 0.2, -r * 0.6, kind == Companion.kitsune ? r * 0.1 : 0, -r * 0.85);
    canvas.drawPath(
      tail,
      Paint()
        ..color = p.fur
        ..style = PaintingStyle.stroke
        ..strokeWidth = kind == Companion.kitsune ? r * 0.32 : r * 0.14
        ..strokeCap = StrokeCap.round,
    );
    if (kind == Companion.kitsune) canvas.drawCircle(Offset(r * 0.1, -r * 0.85), r * 0.14, Paint()..color = p.inner);
    canvas.restore();
  }

  void _body(Canvas canvas, double r, double ph, double sp, bool walk, ({Color fur, Color inner, Color accent}) p) {
    final furPaint = Paint()..color = p.fur;
    switch (kind) {
      case Companion.obake:
        final body = Path()
          ..moveTo(-r * 0.95, 0)
          ..quadraticBezierTo(-r * 1.0, r * 1.15, -r * 0.7, r * 1.2)
          ..quadraticBezierTo(-r * 0.45, r * (0.95 + 0.1 * math.sin(ph * 2)), -r * 0.2, r * 1.2)
          ..quadraticBezierTo(r * 0.05, r * (0.95 + 0.1 * math.cos(ph * 2)), r * 0.3, r * 1.2)
          ..quadraticBezierTo(r * 0.6, r * 0.95, r * 0.95, r * 1.15)
          ..quadraticBezierTo(r * 1.0, r * 0.4, r * 0.95, 0)
          ..close();
        canvas.drawPath(body, furPaint);
      case Companion.orbiter:
        // Little flame jet under the planet.
        final f = 0.8 + 0.2 * math.sin(ph * 6);
        final flame = Path()
          ..moveTo(-r * 0.22, r * 0.85)
          ..quadraticBezierTo(0, r * (1.2 + 0.35 * f), r * 0.22, r * 0.85)
          ..close();
        canvas.drawPath(flame, Paint()..color = const Color(0xFFFFB45C));
      case Companion.mochi:
        break; // The head is the body.
      default:
        final body = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(0, r * 0.92), width: r * 1.2, height: r * 0.72),
          Radius.circular(r * 0.36),
        );
        final bodyColor = kind == Companion.robo ? p.accent.withValues(alpha: 0.9) : p.fur;
        canvas.drawRRect(body, Paint()..color = bodyColor);
        if (kind == Companion.pengu || kind == Companion.kuma) {
          canvas.drawOval(
            Rect.fromCenter(center: Offset(0, r * 0.98), width: r * 0.75, height: r * 0.55),
            Paint()..color = kind == Companion.pengu ? Colors.white : p.inner,
          );
        }
        // Left arm swings with the walk.
        final swing = walk ? math.sin(sp) * 0.5 : 0.0;
        canvas.save();
        canvas.translate(-r * 0.55, r * 0.72);
        canvas.rotate(0.5 + swing);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(-r * 0.11, 0, r * 0.22, r * 0.42), Radius.circular(r * 0.11)),
          Paint()..color = kind == Companion.pengu ? p.fur : p.fur,
        );
        canvas.restore();
    }
  }

  void _arm(Canvas canvas, double r, ({Color fur, Color inner, Color accent}) p) {
    if (kind == Companion.obake || kind == Companion.orbiter) {
      if (!_thinking && wave == 0) return;
      // Floating stubby hand.
      final o = _thinking
          ? Offset(r * 0.42, r * 0.62)
          : Offset(r * 1.05, r * (0.1 - 0.15 * math.sin(wave * math.pi * 4)));
      canvas.drawCircle(o, r * 0.16, Paint()..color = kind == Companion.orbiter ? p.inner : p.fur);
      return;
    }
    final armColor = kind == Companion.mochi ? const Color(0xFFF7D3DC) : p.fur;
    final shoulder = kind == Companion.mochi ? Offset(r * 0.9, r * 0.35) : Offset(r * 0.55, r * 0.72);
    double angle;
    if (wave > 0) {
      angle = -0.6 - 1.4 * math.sin(wave * math.pi) - math.sin(wave * math.pi * 4) * 0.5 * (1 - wave);
    } else if (_thinking) {
      angle = kind == Companion.mochi ? 2.2 : 2.7; // up to the chin
    } else {
      angle = -0.5;
    }
    canvas.save();
    canvas.translate(shoulder.dx, shoulder.dy);
    canvas.rotate(angle);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-r * 0.11, 0, r * 0.22, r * 0.46), Radius.circular(r * 0.11)),
      Paint()..color = armColor,
    );
    canvas.restore();
  }

  void _ears(Canvas canvas, double r, double ph, ({Color fur, Color inner, Color accent}) p) {
    final furPaint = Paint()..color = p.fur;
    final innerPaint = Paint()..color = p.inner;
    switch (kind) {
      case Companion.neko:
      case Companion.kitsune:
        for (final sgn in [-1.0, 1.0]) {
          final ear = Path()
            ..moveTo(sgn * r * 0.85, -r * 0.35)
            ..lineTo(sgn * r * 0.72, -r * (kind == Companion.kitsune ? 1.35 : 1.15))
            ..lineTo(sgn * r * 0.2, -r * 0.82)
            ..close();
          canvas.drawPath(ear, furPaint);
          final inner = Path()
            ..moveTo(sgn * r * 0.72, -r * 0.5)
            ..lineTo(sgn * r * 0.68, -r * (kind == Companion.kitsune ? 1.12 : 0.98))
            ..lineTo(sgn * r * 0.36, -r * 0.8)
            ..close();
          canvas.drawPath(inner, innerPaint);
        }
      case Companion.kuma:
        for (final sgn in [-1.0, 1.0]) {
          canvas.drawCircle(Offset(sgn * r * 0.72, -r * 0.72), r * 0.3, furPaint);
          canvas.drawCircle(Offset(sgn * r * 0.72, -r * 0.72), r * 0.16, innerPaint);
        }
      case Companion.usagi:
        for (final sgn in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(sgn * r * 0.38, -r * 0.8);
          canvas.rotate(sgn * (0.18 + 0.06 * math.sin(ph + sgn)));
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(-r * 0.2, -r * 1.05, r * 0.4, r * 1.1), Radius.circular(r * 0.2)),
            furPaint,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(-r * 0.09, -r * 0.92, r * 0.18, r * 0.82), Radius.circular(r * 0.09)),
            innerPaint,
          );
          canvas.restore();
        }
      case Companion.robo:
        final line = Paint()
          ..color = p.accent
          ..strokeWidth = r * 0.07
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(0, -r * 0.9), Offset(0, -r * 1.25), line);
        final glow = 0.5 + 0.5 * math.sin(ph * 3);
        canvas.drawCircle(Offset(0, -r * 1.3), r * 0.13, Paint()..color = Color.lerp(p.inner, Colors.white, glow)!);
      case Companion.mochi:
        // Sprout.
        final stem = Paint()
          ..color = const Color(0xFF4FAF66)
          ..strokeWidth = r * 0.07
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(0, -r * 0.75), Offset(0, -r * 1.05), stem);
        final sway = math.sin(ph) * 0.2;
        for (final sgn in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(0, -r * 1.02);
          canvas.rotate(sgn * (0.7 + sway));
          canvas.drawOval(Rect.fromLTWH(-r * 0.1, -r * 0.42, r * 0.2, r * 0.4), innerPaint);
          canvas.restore();
        }
      default:
        break;
    }
  }

  void _head(Canvas canvas, double r, ({Color fur, Color inner, Color accent}) p, Paint furPaint, Paint innerPaint) {
    switch (kind) {
      case Companion.robo:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: r * 2.0, height: r * 1.8),
            Radius.circular(r * 0.55),
          ),
          furPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(0, r * 0.05), width: r * 1.6, height: r * 1.15),
            Radius.circular(r * 0.42),
          ),
          Paint()..color = p.accent,
        );
      case Companion.obake:
        canvas.drawCircle(Offset.zero, r * 0.98, furPaint);
      case Companion.orbiter:
        final rect = Rect.fromCircle(center: Offset.zero, radius: r);
        canvas.drawCircle(
          Offset.zero,
          r,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(-0.4, -0.5),
              colors: [Color(0xFFB9AEFF), Color(0xFF7B67F5), Color(0xFF4B3BC2)],
            ).createShader(rect),
        );
        // Craters.
        final crater = Paint()..color = Colors.white.withValues(alpha: 0.14);
        canvas.drawCircle(Offset(-r * 0.55, -r * 0.45), r * 0.14, crater);
        canvas.drawCircle(Offset(r * 0.6, -r * 0.3), r * 0.09, crater);
      case Companion.mochi:
        canvas.drawOval(Rect.fromCenter(center: Offset(0, r * 0.1), width: r * 2.15, height: r * 1.85), furPaint);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(-r * 0.45, -r * 0.45), width: r * 0.5, height: r * 0.25),
          Paint()..color = Colors.white.withValues(alpha: 0.8),
        );
      case Companion.pengu:
        canvas.drawCircle(Offset.zero, r, furPaint);
        canvas.drawCircle(Offset(-r * 0.3, r * 0.12), r * 0.52, innerPaint);
        canvas.drawCircle(Offset(r * 0.3, r * 0.12), r * 0.52, innerPaint);
      case Companion.kuma:
        canvas.drawCircle(Offset.zero, r, furPaint);
        canvas.drawOval(Rect.fromCenter(center: Offset(0, r * 0.42), width: r * 0.78, height: r * 0.52), innerPaint);
      case Companion.kitsune:
        canvas.drawCircle(Offset.zero, r, furPaint);
        final mask = Path()
          ..moveTo(-r * 0.9, r * 0.1)
          ..quadraticBezierTo(0, r * 1.25, r * 0.9, r * 0.1)
          ..quadraticBezierTo(0, r * 0.45, -r * 0.9, r * 0.1);
        canvas.drawPath(mask, innerPaint);
      default:
        canvas.drawCircle(Offset.zero, r, furPaint);
    }
  }

  void _face(Canvas canvas, double r, double w, ({Color fur, Color inner, Color accent}) p) {
    final eyeY = kind == Companion.robo ? r * 0.02 : (kind == Companion.mochi ? r * 0.12 : r * 0.08);
    final eyeX = kind == Companion.pengu ? r * 0.32 : r * 0.42;
    final open = (1 - blink).clamp(0.08, 1.0);
    final happy = mood == MascotState.success || (wave > 0 && wave < 0.8);
    final eyeColor = kind == Companion.robo ? p.inner : (kind == Companion.orbiter ? Colors.white : _ink);
    final look = walking ? Offset(r * 0.06, 0) : (_thinking ? Offset(r * 0.05, -r * 0.08) : Offset.zero);
    for (final sgn in [-1.0, 1.0]) {
      final c = Offset(sgn * eyeX, eyeY) + look;
      if (happy) {
        final arc = Path()
          ..moveTo(c.dx - r * 0.15, c.dy + r * 0.04)
          ..quadraticBezierTo(c.dx, c.dy - r * 0.18, c.dx + r * 0.15, c.dy + r * 0.04);
        canvas.drawPath(
          arc,
          Paint()
            ..color = eyeColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.03
            ..strokeCap = StrokeCap.round,
        );
        continue;
      }
      if (mood == MascotState.error) {
        final l = Paint()
          ..color = eyeColor
          ..strokeWidth = w * 0.028
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(c + Offset(-r * 0.12, -r * 0.12), c + Offset(r * 0.12, r * 0.12), l);
        canvas.drawLine(c + Offset(r * 0.12, -r * 0.12), c + Offset(-r * 0.12, r * 0.12), l);
        continue;
      }
      canvas.drawOval(Rect.fromCenter(center: c, width: r * 0.32, height: r * 0.42 * open), Paint()..color = eyeColor);
      if (open > 0.5 && kind != Companion.robo) {
        final hl = Paint()..color = kind == Companion.orbiter ? p.accent : Colors.white;
        canvas.drawCircle(c + Offset(-r * 0.06, -r * 0.09), r * 0.07, hl);
        canvas.drawCircle(c + Offset(r * 0.07, r * 0.08), r * 0.032, hl);
      }
    }

    if (kind != Companion.robo) {
      final blush = Paint()..color = const Color(0xFFFF8FAB).withValues(alpha: 0.5);
      final bx = kind == Companion.pengu ? r * 0.55 : r * 0.64;
      canvas.drawOval(Rect.fromCenter(center: Offset(-bx, r * 0.36), width: r * 0.28, height: r * 0.15), blush);
      canvas.drawOval(Rect.fromCenter(center: Offset(bx, r * 0.36), width: r * 0.28, height: r * 0.15), blush);
    }

    final my = r * 0.4;
    final mouthColor = kind == Companion.robo ? p.inner : (kind == Companion.orbiter ? Colors.white : _ink);
    final mouth = Paint()
      ..color = mouthColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.02
      ..strokeCap = StrokeCap.round;
    if (kind == Companion.pengu) {
      final beak = Path()
        ..moveTo(-r * 0.13, r * 0.3)
        ..lineTo(r * 0.13, r * 0.3)
        ..lineTo(0, r * (mood == MascotState.typing ? 0.52 : 0.46))
        ..close();
      canvas.drawPath(beak, Paint()..color = p.accent);
      return;
    }
    if (kind == Companion.kuma)
      canvas.drawOval(
        Rect.fromCenter(center: Offset(0, r * 0.3), width: r * 0.22, height: r * 0.15),
        Paint()..color = _ink,
      );
    if (mood == MascotState.typing || (wave > 0 && wave < 0.7)) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(0, my + r * 0.04), width: r * 0.16, height: r * 0.14),
        Paint()..color = mouthColor,
      );
    } else if (_thinking) {
      canvas.drawLine(Offset(-r * 0.06, my + r * 0.02), Offset(r * 0.08, my), mouth);
    } else if (kind == Companion.neko || kind == Companion.kitsune || kind == Companion.kuma) {
      final m = Path()
        ..moveTo(-r * 0.12, my)
        ..quadraticBezierTo(-r * 0.06, my + r * 0.09, 0, my)
        ..quadraticBezierTo(r * 0.06, my + r * 0.09, r * 0.12, my);
      canvas.drawPath(m, mouth);
    } else {
      canvas.drawArc(
        Rect.fromCenter(center: Offset(0, my - r * 0.03), width: r * 0.2, height: r * 0.14),
        0.2,
        math.pi - 0.4,
        false,
        mouth,
      );
    }
  }

  void _ring(Canvas canvas, double r, ({Color fur, Color inner, Color accent}) p, {required bool back}) {
    canvas.save();
    canvas.rotate(-0.32);
    final rect = Rect.fromCenter(center: Offset(0, r * 0.05), width: r * 2.9, height: r * 0.7);
    canvas.drawArc(
      rect,
      back ? math.pi : 0,
      math.pi,
      false,
      Paint()
        ..color = p.inner.withValues(alpha: back ? 0.55 : 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.14
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  void _moon(Canvas canvas, double r, double a, ({Color fur, Color inner, Color accent}) p) {
    final o = Offset(math.cos(a) * r * 1.55, -r * 0.55 + math.sin(a) * r * 0.35);
    canvas.drawCircle(o, r * 0.17, Paint()..color = const Color(0xFFE9F1FF));
    canvas.drawCircle(o + Offset(r * 0.04, -r * 0.03), r * 0.05, Paint()..color = const Color(0xFFBFCBE3));
  }

  void _star(Canvas c, Offset o, double s, Paint p) {
    final path = Path()
      ..moveTo(o.dx, o.dy - s)
      ..quadraticBezierTo(o.dx, o.dy, o.dx + s, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + s)
      ..quadraticBezierTo(o.dx, o.dy, o.dx - s, o.dy)
      ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy - s);
    c.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_ChibiPainter o) =>
      o.t != t ||
      o.blink != blink ||
      o.wave != wave ||
      o.kind != kind ||
      o.mood != mood ||
      o.step != step ||
      o.facing != facing ||
      o.walking != walking;
}

/// The companion layer over a chat (Chat tab, project chats, scheduled-task
/// chats). Docked, it walks by itself from one end of the message box to the
/// other and back, stopping now and then; while the AI thinks it stops and
/// thinks. Drag it anywhere to leave it there; drop it on the message box to
/// send it walking again.
class CompanionLayer extends StatefulWidget {
  final MascotState mood;

  /// Height of the message box area at the bottom of the chat.
  final double composerHeight;

  const CompanionLayer({super.key, required this.mood, required this.composerHeight});

  static const size = 54.0;

  @override
  State<CompanionLayer> createState() => _CompanionLayerState();
}

class _CompanionLayerState extends State<CompanionLayer> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _prefs = CompanionPrefs.instance;
  final _rand = math.Random();
  Duration _last = Duration.zero;
  double _x = -1; // px from left while docked; -1 = not placed yet
  double _dir = 1;
  double _step = 0;
  double _pause = 1.2; // seconds left standing still
  bool _moving = false;
  Offset? _drag; // top-left while dragging
  double _width = 0;

  static const _s = CompanionLayer.size;

  // Perf: the walk ticker only runs while the companion is actually walking.
  // While it stands still (a rest, thinking, hidden, dragged away) the ticker
  // is stopped and a plain timer wakes it, so the chat does not redraw 60 times
  // a second for nothing. The walk itself looks exactly the same.
  Timer? _resume;

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_onPrefs);
    _wake();
  }

  void _onPrefs() {
    setState(() {});
    _wake();
  }

  @override
  void didUpdateWidget(CompanionLayer old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood) _wake();
  }

  /// Starts the walk ticker when the companion may walk now.
  void _wake() {
    if (!mounted) return;
    if (!_prefs.onComposer || _prefs.character == Companion.none || !_canWalk) {
      _sleep();
      return;
    }
    if (_pause > 0 && _x >= 0) {
      // Standing for a moment: let a timer end the rest instead of the ticker.
      _sleep();
      _resume = Timer(Duration(milliseconds: (_pause * 1000).round()), () {
        _pause = 0;
        _wake();
      });
      return;
    }
    _resume?.cancel();
    _resume = null;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _sleep() {
    _resume?.cancel();
    _resume = null;
    if (_ticker.isActive) _ticker.stop();
    if (_moving && mounted) setState(() => _moving = false);
  }

  @override
  void dispose() {
    _prefs.removeListener(_onPrefs);
    _resume?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  bool get _canWalk =>
      _prefs.docked && _drag == null && (widget.mood == MascotState.idle || widget.mood == MascotState.typing);

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = now;
    if (!_prefs.onComposer) {
      _sleep();
      return;
    }
    if (_width <= 0) return; // not laid out yet
    final minX = 14.0, maxX = math.max(minX, _width - 14 - _s);
    if (_x < 0) _x = minX + _rand.nextDouble() * (maxX - minX);
    if (!_canWalk || _pause > 0) {
      _wake(); // stops the ticker; a timer ends the rest
      return;
    }
    final speed = widget.mood == MascotState.typing ? 46.0 : 30.0;
    var x = _x + _dir * speed * dt;
    if (x <= minX || x >= maxX) {
      x = x.clamp(minX, maxX);
      _dir = -_dir;
      _pause = 0.6 + _rand.nextDouble() * 1.4; // look around, then walk back
    } else if (_rand.nextDouble() < dt * 0.07) {
      _pause = 1.5 + _rand.nextDouble() * 2.5; // a little rest midway
    }
    setState(() {
      _x = x;
      _moving = true;
      _step = (_step + dt * (speed / 30) * 1.6) % 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_prefs.onComposer) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        _width = box.maxWidth;
        final w = box.maxWidth, h = box.maxHeight;
        final dockTop = h - widget.composerHeight - _s + 8;
        Offset pos;
        if (_drag != null) {
          pos = _drag!;
        } else if (_prefs.docked) {
          pos = Offset(_x < 0 ? w - 14 - _s : _x, dockTop);
        } else {
          pos = Offset(_prefs.fx * (w - _s), _prefs.fy * (dockTop - 8));
        }
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: pos.dx,
              top: pos.dy,
              child: GestureDetector(
                onPanStart: (_) {
                  setState(() => _drag = pos);
                  _sleep();
                },
                onPanUpdate: (d) => setState(() {
                  final n = _drag! + d.delta;
                  _drag = Offset(n.dx.clamp(0.0, w - _s), n.dy.clamp(0.0, h - _s));
                }),
                onPanEnd: (_) {
                  final p = _drag!;
                  setState(() => _drag = null);
                  // Dropped on (or just above) the message box: walk again.
                  if ((p.dy - dockTop).abs() < 46 || p.dy > dockTop) {
                    _x = p.dx.clamp(14.0, math.max(14.0, w - 14 - _s));
                    _pause = 0.8;
                    _prefs.dock();
                  } else {
                    _prefs.drop(p.dx / math.max(1, w - _s), p.dy / math.max(1, dockTop - 8));
                  }
                  _wake();
                },
                child: AnimatedScale(
                  scale: _drag != null ? 1.15 : 1,
                  duration: const Duration(milliseconds: 150),
                  child: CompanionView(
                    character: _prefs.character,
                    mood: widget.mood,
                    size: _s,
                    walking: _moving,
                    facing: _dir,
                    step: _step,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The companion inside the round profile button at the top right.
class ProfileCompanion extends StatelessWidget {
  final double size;
  const ProfileCompanion({super.key, this.size = 38});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([CompanionPrefs.instance, CompanionActivity.mood]),
    builder: (context, _) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2F55), Color(0xFF3E2B57)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      alignment: Alignment.center,
      child: OverflowBox(
        maxWidth: size * 1.18,
        maxHeight: size * 1.18,
        child: CompanionView(
          character: CompanionPrefs.instance.character,
          mood: CompanionActivity.mood.value,
          size: size * 1.12,
          greet: false,
        ),
      ),
    ),
  );
}
