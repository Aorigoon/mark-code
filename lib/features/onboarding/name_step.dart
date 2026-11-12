import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import 'onboarding_ui.dart';

/// Step 1: the name. No input box: tap the page and type, the name grows
/// big in the middle over a soft breathing glow. While the keyboard is up the
/// confirm card stays down behind it (it never jumps over the name); the
/// keyboard's done key confirms.
class NameStep extends StatefulWidget {
  final String initial;
  final int steps;
  final ValueChanged<String> onDone;
  const NameStep({super.key, this.initial = '', required this.steps, required this.onDone});

  @override
  State<NameStep> createState() => _NameStepState();
}

class _NameStepState extends State<NameStep> with SingleTickerProviderStateMixin {
  late final _ctl = TextEditingController(text: widget.initial);
  final _focus = FocusNode();
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _ctl.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    _anim.dispose();
    super.dispose();
  }

  String get _name => _ctl.text.trim();

  String get _message {
    if (_name.isEmpty) return 'Tap anywhere to write your name';
    final first = _name.split(RegExp(r'\s+')).first;
    return 'Nice to meet you, $first!';
  }

  void _write() {
    if (_focus.hasFocus) {
      SystemChannels.textInput.invokeMethod('TextInput.show');
    } else {
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    final shown = _name.isEmpty ? 'Your name' : _ctl.text;
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final typing = kb > 80;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const OnbHeading(title: 'Hello', question: 'What should Mark call you?'),
      Expanded(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          // The card is ~230 high and stays put; only lift the name by the
          // part of the keyboard that rises above it.
          padding: EdgeInsets.only(bottom: typing ? (kb - 230).clamp(0, double.infinity) : 0),
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _write,
          child: Stack(fit: StackFit.expand, children: [
            AnimatedBuilder(
              animation: _anim,
              builder: (_, _) => CustomPaint(painter: _Glow(t: _anim.value, color: fg, on: _name.isNotEmpty)),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        fontFamily: kAppFontFamily,
                        fontSize: 76,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2,
                        height: 1,
                        color: _name.isEmpty ? fg.withValues(alpha: 0.16) : fg,
                      ),
                      child: Text(shown, maxLines: 1),
                    ),
                    if (_focus.hasFocus) _Caret(color: fg),
                  ]),
                ),
              ),
            ),
            if (typing)
              Align(
                alignment: const Alignment(0, 0.62),
                child: AnimatedOpacity(
                  opacity: _name.isEmpty ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Press', style: TextStyle(fontSize: 14, color: fg.withValues(alpha: 0.6))),
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: fg.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
                      child: Icon(Icons.check_rounded, size: 14, color: fg),
                    ),
                    Text('on the keyboard', style: TextStyle(fontSize: 14, color: fg.withValues(alpha: 0.6))),
                  ]),
                ),
              ),
            // The real text field, invisible: it only brings the keyboard.
            Positioned(
              left: 0,
              bottom: 0,
              width: 1,
              height: 1,
              child: Opacity(
                opacity: 0,
                child: TextField(
                  controller: _ctl,
                  focusNode: _focus,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(24)],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _name.isNotEmpty ? widget.onDone(_name) : null,
                  showCursor: false,
                  enableInteractiveSelection: false,
                ),
              ),
            ),
          ]),
        ),
        ),
      ),
      OnbCard(
        step: 0,
        steps: widget.steps,
        message: _message,
        enabled: _name.isNotEmpty,
        onConfirm: () {
          _focus.unfocus();
          widget.onDone(_name);
        },
      ),
    ]);
  }
}

class _Caret extends StatefulWidget {
  final Color color;
  const _Caret({required this.color});

  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Opacity(
          opacity: _c.value < 0.5 ? 1 : 0,
          child: Container(
            width: 4,
            height: 70,
            margin: const EdgeInsets.only(left: 6),
            decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2)),
          ),
        ),
      );
}

/// One soft glow behind the name that breathes slowly; brighter once a name is typed.
class _Glow extends CustomPainter {
  final double t;
  final Color color;
  final bool on;
  _Glow({required this.t, required this.color, required this.on});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide * (0.42 + t * 0.06);
    final a = (on ? 0.16 : 0.08) + t * 0.04;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [color.withValues(alpha: a), color.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(_Glow o) => o.t != t || o.on != on || o.color != color;
}
