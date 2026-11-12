import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import 'onboarding_ui.dart';

/// Step 2: age, on a huge diagonal wheel with a diamond slider under it.
class AgeStep extends StatefulWidget {
  final int initial;
  final int step;
  final int steps;
  final ValueChanged<int> onDone;
  const AgeStep({super.key, this.initial = 22, required this.step, required this.steps, required this.onDone});

  @override
  State<AgeStep> createState() => _AgeStepState();
}

class _AgeStepState extends State<AgeStep> {
  late int _age = widget.initial;
  late final _wheel = FixedExtentScrollController(initialItem: _age);

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  String get _message {
    final a = _age;
    if (a <= 9) return 'Never too early to build!';
    if (a <= 12) return 'Little builder, big ideas!';
    if (a <= 15) return 'Unleash youthful energy!';
    if (a <= 18) return 'Step into your potential!';
    if (a <= 21) return 'Your greatness journey begins!';
    if (a <= 24) return 'Fulfill dreams with passion!';
    if (a <= 27) return 'Build a great foundation!';
    if (a <= 30) return 'An amazing era of your life!';
    if (a <= 35) return 'Prosper and achieve greatness!';
    if (a <= 40) return 'Chase goals with passion!';
    if (a <= 45) return 'Lead with wisdom and courage!';
    if (a <= 50) return 'Master your path to success!';
    if (a <= 60) return 'Your premium years of wisdom!';
    if (a <= 70) return 'Stay curious, stay unstoppable!';
    if (a <= 85) return 'Age is a number, keep shining!';
    return 'Your spirit is forever young!';
  }

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const OnbHeading(title: 'Age', question: 'How old are you?'),
      Expanded(
        child: ClipRect(
          child: ShaderMask(
            shaderCallback: (b) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
              stops: [0, 0.25, 0.75, 1],
            ).createShader(b),
            blendMode: BlendMode.dstIn,
            child: OverflowBox(
              maxWidth: 1500,
              maxHeight: 1500,
              child: Transform.rotate(
                angle: -35 * math.pi / 180,
                child: SizedBox(
                  width: 1500,
                  height: 1500,
                  child: ListWheelScrollView.useDelegate(
                    clipBehavior: Clip.none,
                    controller: _wheel,
                    itemExtent: 150,
                    physics: const FixedExtentScrollPhysics(),
                    diameterRatio: 4,
                    onSelectedItemChanged: (i) {
                      HapticFeedback.selectionClick();
                      setState(() => _age = i);
                    },
                    childDelegate: ListWheelChildBuilderDelegate(
                      childCount: 101,
                      builder: (_, i) {
                        final on = i == _age;
                        return Transform.rotate(
                          angle: 35 * math.pi / 180,
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 250),
                              style: TextStyle(
                                fontFamily: kAppFontFamily,
                                fontSize: on ? 160 : 70,
                                fontWeight: FontWeight.w800,
                                color: on ? fg : fg.withValues(alpha: 0.12),
                                height: 1,
                                letterSpacing: -4,
                              ),
                              child: Text('$i'),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(children: [
          Text('0', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: fg.withValues(alpha: 0.7))),
          const SizedBox(width: 8),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 1.5,
                activeTrackColor: fg,
                inactiveTrackColor: fg.withValues(alpha: 0.2),
                thumbShape: _Diamond(radius: 8, edge: fg.withValues(alpha: 0.4)),
                thumbColor: fg,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: _age.toDouble(),
                min: 0,
                max: 100,
                onChanged: (v) {
                  setState(() => _age = v.round());
                  _wheel.jumpToItem(_age);
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('∞', style: TextStyle(fontSize: 18, color: fg.withValues(alpha: 0.7))),
        ]),
      ),
      const SizedBox(height: 24),
      OnbCard(step: widget.step, steps: widget.steps, message: _message, enabled: true, onConfirm: () => widget.onDone(_age)),
    ]);
  }
}

class _Diamond extends SliderComponentShape {
  final double radius;
  final Color edge;
  const _Diamond({required this.radius, required this.edge});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size.fromRadius(radius);

  @override
  void paint(PaintingContext context, Offset c,
      {required Animation<double> activationAnimation,
      required Animation<double> enableAnimation,
      required bool isDiscrete,
      required TextPainter labelPainter,
      required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required TextDirection textDirection,
      required double value,
      required double textScaleFactor,
      required Size sizeWithOverflow}) {
    final path = Path()
      ..moveTo(c.dx, c.dy - radius)
      ..lineTo(c.dx + radius, c.dy)
      ..lineTo(c.dx, c.dy + radius)
      ..lineTo(c.dx - radius, c.dy)
      ..close();
    context.canvas
      ..drawPath(path, Paint()..color = sliderTheme.thumbColor ?? Colors.white)
      ..drawPath(path, Paint()
        ..color = edge
        ..style = PaintingStyle.stroke);
  }
}
