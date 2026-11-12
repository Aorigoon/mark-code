import 'package:flutter/material.dart';
import '../../core/widgets/mark_logo.dart';


/// Black splash that continues the native Android splash (same mascot, same
/// size, same pure black) and holds for about 7.5 s in total.
///
/// The app ([child]) is built underneath from the first frame, so the
/// bootstrap (proot + rootfs) and the agent start while the splash is shown;
/// the splash only covers it visually, then fades away.
class SplashGate extends StatefulWidget {
  final Widget child;

  /// How long the Flutter part holds. The native splash before it takes
  /// roughly another second, so the whole open is about 7–8 s.
  final Duration hold;
  const SplashGate({super.key, required this.child, this.hold = const Duration(milliseconds: 1800)});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> with TickerProviderStateMixin {
  /// Intro: wordmark and tagline rise in, the mascot lifts a little.
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..forward();

  /// Loops for the gentle float and the shimmer on the progress line.
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();

  /// Fills the thin progress line across the whole hold.
  late final AnimationController _progress = AnimationController(vsync: this, duration: widget.hold)..forward();

  bool _gone = false;
  bool _fading = false;

  @override
  void initState() {
    super.initState();
    _progress.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(() => _fading = true);
    });
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Built (and bootstrapping) from the start, just covered.
        Positioned.fill(child: widget.child),
        if (!_gone)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: _fading,
              child: AnimatedOpacity(
                opacity: _fading ? 0 : 1,
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                onEnd: () {
                  if (_fading && mounted) {
                    setState(() => _gone = true);
                    _loop.stop();
                  }
                },
                child: _SplashArt(intro: _intro, loop: _loop, progress: _progress),
              ),
            ),
          ),
      ],
    );
  }
}

class _SplashArt extends StatelessWidget {
  final Animation<double> intro;
  final Animation<double> loop;
  final Animation<double> progress;
  const _SplashArt({required this.intro, required this.loop, required this.progress});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: AnimatedBuilder(
        animation: Listenable.merge([intro, loop, progress]),
        builder: (context, _) {
          // Held perfectly still, same size and spot as the native splash.
          const lift = 0.0;
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.translate(
                offset: Offset(0, lift),
                child: Transform.scale(
                  scale: 1.0,
                  child: const MarkLogo(size: 120, color: Colors.white),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
