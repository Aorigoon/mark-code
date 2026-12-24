part of 'composer.dart';

// Composer buttons (send, mic, round), waveform and surface.


class _SendButton extends StatelessWidget {
  final bool busy;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onStop;
  const _SendButton({
    required this.busy,
    required this.enabled,
    required this.onSend,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    // Kaam ke beech bhi message ja sakta hai (parallel run): text ho to
    // send, khaali ho to stop — Muse jaisa.
    final showStop = busy && !enabled;
    final active = busy || enabled;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: active ? AppColors.accent : AppColors.surfaceHigher,
        shape: BoxShape.circle,
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: showStop ? onStop : (enabled ? onSend : null),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              showStop ? Icons.stop_rounded : Icons.arrow_upward_rounded,
              size: 22,
              color: active ? AppColors.onAccent : AppColors.textTertiary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Mic button: outline mic at rest; while listening a filled disc with a
/// ring that breathes with the voice level.
class _MicButton extends StatelessWidget {
  final bool listening;
  final double level;
  final VoidCallback onTap;
  const _MicButton({required this.listening, required this.level, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: listening ? 'Stop listening' : 'Voice input',
        child: SizedBox(
          width: 44,
          height: 44,
          child: Stack(alignment: Alignment.center, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: listening ? 36 + 8 * level : 36,
              height: listening ? 36 + 8 * level : 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: listening ? AppColors.ink.withValues(alpha: 0.10 + 0.12 * level) : Colors.transparent,
              ),
            ),
            Material(
              type: MaterialType.transparency,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Icon(listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                      size: 22, color: AppColors.textPrimary),
                ),
              ),
            ),
          ]),
        ),
      );
}

/// 44px round button used by the voice row.
class _RoundBtn extends StatelessWidget {
  final String tooltip;
  final Color background;
  final Widget icon;
  final VoidCallback onTap;
  const _RoundBtn({required this.tooltip, required this.background, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: background,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Center(child: icon)),
          ),
        ),
      );
}

/// Live waveform: 24 rounded bars that ripple with time and swell with the voice level.
class _Waveform extends StatelessWidget {
  final Animation<double> wave;
  final double level;
  const _Waveform({required this.wave, required this.level});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: wave,
        builder: (context, _) {
          final t = wave.value * 2 * math.pi;
          final lv = level.clamp(0.0, 1.0);
          return LayoutBuilder(builder: (context, c) {
            final maxH = c.maxHeight.isFinite ? c.maxHeight : 44.0;
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 24; i++)
                  Builder(builder: (_) {
                    final phase = 0.5 + 0.5 * math.sin(t + i * 0.55);
                    final amp = 0.18 + 0.12 * phase + 0.7 * lv * (0.4 + 0.6 * phase);
                    final h = (maxH * amp).clamp(5.0, maxH);
                    return Container(
                      width: 3,
                      height: h,
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  }),
              ],
            );
          });
        },
      );
}


/// The composer card: solid dark ([ComposerStyle.dark]) or frosted glass
/// ([ComposerStyle.glass]: backdrop blur, translucent tint, hairline border).
class _ComposerSurface extends StatelessWidget {
  final Widget child;
  const _ComposerSurface({required this.child});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(28);
    if (!UiStyle.instance.glassComposer) {
      return Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: r,
          border: Border.all(color: AppColors.ink.withValues(alpha: 0.08), width: 0.8),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: child,
      );
    }
    final light = AppColors.light;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: light ? 0.08 : 0.22), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: light
                    ? [Colors.white.withValues(alpha: 0.66), Colors.white.withValues(alpha: 0.48)]
                    : [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0.05)],
              ),
              border: Border.all(color: light ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.13), width: 0.8),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
