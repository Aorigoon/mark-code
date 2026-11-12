import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';

/// Shared pieces of the first-launch screens: big title, typed question,
/// header, and the white card at the bottom with dots and CONFIRM.
const kOnbInk = Color(0xFF141416);

TextStyle onbTitleStyle() => TextStyle(
      fontFamily: kAppFontFamily,
      fontSize: 48,
      fontWeight: FontWeight.w800,
      color: AppColors.textPrimary,
      letterSpacing: -1.2,
      height: 1.1,
    );

TextStyle onbQuestionStyle() => TextStyle(
      fontFamily: kAppFontFamily,
      fontSize: 20,
      fontWeight: FontWeight.w500,
      color: AppColors.textPrimary.withValues(alpha: 0.82),
      letterSpacing: 0.1,
      height: 1.35,
    );

/// Types its text in, letter by letter.
class TypedText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Duration speed;
  const TypedText({super.key, required this.text, required this.style, this.speed = const Duration(milliseconds: 30)});

  @override
  State<TypedText> createState() => _TypedTextState();
}

class _TypedTextState extends State<TypedText> {
  int _n = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(TypedText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _start();
  }

  void _start() {
    _t?.cancel();
    _n = 0;
    _t = Timer.periodic(widget.speed, (t) {
      if (!mounted) return t.cancel();
      if (_n >= widget.text.length) return t.cancel();
      setState(() => _n++);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        // Reserves the full height so the page does not jump while typing.
        Opacity(opacity: 0, child: Text(widget.text, style: widget.style)),
        Text(widget.text.substring(0, _n.clamp(0, widget.text.length)), style: widget.style),
      ]);
}

/// Title + typed question at the top of every step.
class OnbHeading extends StatelessWidget {
  final String title;
  final String question;
  const OnbHeading({super.key, required this.title, required this.question});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: onbTitleStyle()),
          const SizedBox(height: 16),
          TypedText(text: question, style: onbQuestionStyle()),
        ]),
      );
}

/// Frosted back button.
class OnbBack extends StatelessWidget {
  final VoidCallback onTap;
  const OnbBack({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    return GestureDetector(
      onTap: onTap,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: fg.withValues(alpha: 0.10),
              shape: BoxShape.circle,
              border: Border.all(color: fg.withValues(alpha: 0.18)),
            ),
            child: Icon(Icons.arrow_back_ios_new_rounded, size: 17, color: fg),
          ),
        ),
      ),
    );
  }
}

/// The floating white card: step dots, a line that changes with the choice,
/// and the CONFIRM pill.
class OnbCard extends StatelessWidget {
  final int step;
  final int steps;
  final String message;
  final bool enabled;
  final VoidCallback onConfirm;
  final String label;
  const OnbCard({
    super.key,
    required this.step,
    required this.steps,
    required this.message,
    required this.enabled,
    required this.onConfirm,
    this.label = 'CONFIRM',
  });

  Widget _dot(bool on) => AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: on ? 10 : 6,
        height: on ? 10 : 6,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: on ? kOnbInk : const Color(0xFFE2E2E7),
          shape: BoxShape.circle,
          border: on ? Border.all(color: kOnbInk.withValues(alpha: 0.25), width: 2) : null,
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(36),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 32, offset: const Offset(0, 8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < steps; i++) _dot(i == step)]),
          const SizedBox(height: 22),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
                child: c,
              ),
            ),
            child: Text(
              message,
              key: ValueKey(message),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: kAppFontFamily,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E1E22),
                letterSpacing: -0.2,
              ),
            ),
          ),
          const SizedBox(height: 26),
          GestureDetector(
            onTap: enabled ? onConfirm : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 220,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: enabled ? kOnbInk : const Color(0xFFF1F1F4),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: kAppFontFamily,
                  color: enabled ? Colors.white : const Color(0xFF9A9AA3),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
              ),
            ),
          ),
        ]),
      );
}
