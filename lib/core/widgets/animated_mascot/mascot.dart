import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The single place to change the mascot artwork.
class MascotAssets {
  MascotAssets._();

  /// Default bundled mascot. Replace the file or change this constant.
  static const defaultAsset = 'assets/mascot/mui.png';

}

enum MascotState { idle, thinking, typing, success, error }

/// Optional user-chosen mascot image (set from App Icon > Library).
class MascotPreferences extends ValueNotifier<String?> {
  MascotPreferences._() : super(null);
  static final instance = MascotPreferences._();
  static const _key = 'mascot.customPath';

  Future<void> load() async {
    final path = (await SharedPreferences.getInstance()).getString(_key);
    value = (path != null && File(path).existsSync()) ? path : null;
  }

  Future<void> setCustomPath(String? path) async {
    final p = await SharedPreferences.getInstance();
    path == null ? await p.remove(_key) : await p.setString(_key, path);
    value = path;
  }
}

/// Animated mascot: bob (idle), tilt + pulse (thinking), quick bounce (typing),
/// green glow (success), red glow + shake (error). Blink is a vertical squash.
class Mascot extends StatefulWidget {
  final MascotState state;
  final double size;

  const Mascot({super.key, this.state = MascotState.idle, this.size = 48});

  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with TickerProviderStateMixin {
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  late final AnimationController _blink =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  final _rand = math.Random();

  @override
  void initState() {
    super.initState();
    MascotPreferences.instance.addListener(_onPrefs);
    _scheduleBlink();
  }

  void _onPrefs() => setState(() {});

  void _scheduleBlink() {
    Future.delayed(Duration(milliseconds: 2200 + _rand.nextInt(2800)), () async {
      if (!mounted) return;
      await _blink.forward();
      if (!mounted) return;
      await _blink.reverse();
      _scheduleBlink();
    });
  }

  @override
  void dispose() {
    MascotPreferences.instance.removeListener(_onPrefs);
    _loop.dispose();
    _blink.dispose();
    super.dispose();
  }

  Color? get _glow => switch (widget.state) {
        MascotState.success => Colors.greenAccent,
        MascotState.error => Colors.redAccent,
        MascotState.thinking => Colors.white70,
        MascotState.typing => Colors.lightBlueAccent,
        MascotState.idle => null,
      };

  Widget _image() {
    final custom = MascotPreferences.instance.value;
    final fallback = SizedBox(width: widget.size, height: widget.size);
    if (custom != null) {
      return Image.file(File(custom),
          width: widget.size, height: widget.size, errorBuilder: (_, _, _) => fallback);
    }
    return Image.asset(MascotAssets.defaultAsset,
        width: widget.size, height: widget.size, errorBuilder: (_, _, _) => fallback);
  }

  @override
  Widget build(BuildContext context) {
    final image = ClipRRect(borderRadius: BorderRadius.circular(widget.size * 0.22), child: _image());
    return AnimatedBuilder(
      animation: Listenable.merge([_loop, _blink]),
      child: image,
      builder: (context, child) {
        final t = _loop.value * 2 * math.pi;
        var dy = 0.0, angle = 0.0, scale = 1.0, dx = 0.0;
        switch (widget.state) {
          case MascotState.idle:
            dy = math.sin(t) * widget.size * 0.04;
          case MascotState.thinking:
            angle = math.sin(t) * 0.12;
            scale = 1 + math.sin(t * 2) * 0.03;
          case MascotState.typing:
            dy = -(math.sin(t * 3).abs()) * widget.size * 0.08;
          case MascotState.success:
            scale = 1 + math.sin(t).abs() * 0.08;
          case MascotState.error:
            dx = math.sin(t * 6) * widget.size * 0.03;
        }
        final glow = _glow;
        return Transform.translate(
          offset: Offset(dx, dy),
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(
              scaleX: scale,
              scaleY: scale * (1 - _blink.value * 0.12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.size * 0.22),
                  boxShadow: glow == null
                      ? const []
                      : [
                          BoxShadow(
                            color: glow.withValues(alpha: 0.35 + 0.25 * math.sin(t).abs()),
                            blurRadius: widget.size * 0.35,
                          ),
                        ],
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
