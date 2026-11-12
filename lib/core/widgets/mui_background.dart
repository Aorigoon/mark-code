import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/theme_controller.dart';

/// Hark-style page background: a deep tinted gradient (random hue per launch)
/// with soft cloud glows. Light mode uses a pale version of the same tint.
class MuiBackground extends StatelessWidget {
  final Widget child;
  const MuiBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final c = BackgroundTint.colors(light);
    final cloud = BackgroundTint.cloud(light);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: c, stops: const [0, 0.55, 1]),
      ),
      child: Stack(fit: StackFit.expand, children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.7, -0.75),
                  radius: 0.9,
                  colors: [cloud, cloud.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.8, 0.55),
                  radius: 1.0,
                  colors: [cloud.withValues(alpha: cloud.a * 0.8), cloud.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
        child,
      ]),
    );
  }
}
