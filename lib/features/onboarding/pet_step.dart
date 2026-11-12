import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import 'onboarding_ui.dart';

/// Pet stickers (Fluent Emoji 3D, MIT) with a white sticker edge.
const kPetKinds = ['Cat', 'Dog', 'Bird', 'Fish', 'Rabbit', 'Cow', 'Other'];

String petAsset(String kind) => 'assets/pets/${kind.toLowerCase()}.png';

/// One pet sticker; "Other" is all of them packed small on one card.
class PetSticker extends StatelessWidget {
  final String kind;
  final double size;
  const PetSticker({super.key, required this.kind, required this.size});

  @override
  Widget build(BuildContext context) {
    if (kind != 'Other') {
      return Image.asset(petAsset(kind), width: size, height: size, filterQuality: FilterQuality.medium);
    }
    // All six stickers piled on each other, no card behind them.
    const pile = [
      ('Cow', -0.30, -0.28, -0.20),
      ('Fish', 0.30, -0.30, 0.18),
      ('Rabbit', -0.34, 0.28, 0.14),
      ('Bird', 0.32, 0.26, -0.16),
      ('Dog', 0.06, 0.06, 0.08),
      ('Cat', -0.08, -0.04, -0.10),
    ];
    final cell = size * 0.52;
    return SizedBox.square(
      dimension: size,
      child: Stack(clipBehavior: Clip.none, children: [
        for (final (k, x, y, r) in pile)
          Positioned(
            left: size / 2 - cell / 2 + x * size * 0.62,
            top: size / 2 - cell / 2 + y * size * 0.62,
            child: Transform.rotate(
              angle: r,
              child: Image.asset(petAsset(k), width: cell, height: cell, filterQuality: FilterQuality.medium),
            ),
          ),
      ]),
    );
  }
}

/// Pet step 1: stickers on the same diagonal wheel as Age. The middle one is
/// big, the ones beside it small and faded.
class PetKindStep extends StatefulWidget {
  final String? initial;
  final int step;
  final int steps;
  final ValueChanged<String?> onDone;
  const PetKindStep({super.key, this.initial, required this.step, required this.steps, required this.onDone});

  @override
  State<PetKindStep> createState() => _PetKindStepState();
}

class _PetKindStepState extends State<PetKindStep> {
  late int _i = math.max(0, kPetKinds.indexOf(widget.initial ?? 'Cat'));
  late final _wheel = FixedExtentScrollController(initialItem: _i);

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  String get _message => switch (kPetKinds[_i]) {
        'Cat' => 'A cat! Purr-fect.',
        'Dog' => 'A dog! Best friend ever.',
        'Bird' => 'A bird! Sing it loud.',
        'Fish' => 'A fish! Calm and cool.',
        'Rabbit' => 'A rabbit! Hop hop.',
        'Cow' => 'A cow! Moo-velous.',
        _ => 'Something special!',
      };

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const OnbHeading(title: 'Pet', question: 'Do you have a pet?'),
      Expanded(
        child: ClipRect(
          child: ShaderMask(
            shaderCallback: (b) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
              stops: [0, 0.2, 0.8, 1],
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
                    itemExtent: 190,
                    physics: const FixedExtentScrollPhysics(),
                    diameterRatio: 4,
                    onSelectedItemChanged: (i) {
                      HapticFeedback.selectionClick();
                      setState(() => _i = i);
                    },
                    childDelegate: ListWheelChildBuilderDelegate(
                      childCount: kPetKinds.length,
                      builder: (_, i) {
                        final on = i == _i;
                        return GestureDetector(
                          onTap: () => _wheel.animateToItem(i,
                              duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic),
                          child: Transform.rotate(
                            angle: 35 * math.pi / 180,
                            child: Center(
                              child: AnimatedScale(
                                scale: on ? 1 : 0.5,
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOutBack,
                                child: AnimatedOpacity(
                                  opacity: on ? 1 : 0.4,
                                  duration: const Duration(milliseconds: 260),
                                  child: PetSticker(kind: kPetKinds[i], size: 230),
                                ),
                              ),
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
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
        child: Row(children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              kPetKinds[_i],
              key: ValueKey(_i),
              style: TextStyle(fontFamily: kAppFontFamily, fontSize: 22, fontWeight: FontWeight.w800, color: fg),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 18),
      OnbCard(
        step: widget.step,
        steps: widget.steps,
        message: _message,
        enabled: true,
        onConfirm: () => widget.onDone(kPetKinds[_i]),
      ),
    ]);
  }
}

/// Pet step 2: the sticker bobs at the top; tap anywhere and type the name,
/// it grows big in the middle (same feel as the Name step).
class PetNameStep extends StatefulWidget {
  final String kind;
  final String initial;
  final int step;
  final int steps;
  final ValueChanged<String> onDone;
  const PetNameStep({super.key, required this.kind, this.initial = '', required this.step, required this.steps, required this.onDone});

  @override
  State<PetNameStep> createState() => _PetNameStepState();
}

class _PetNameStepState extends State<PetNameStep> with SingleTickerProviderStateMixin {
  late final _ctl = TextEditingController(text: widget.initial);
  final _focus = FocusNode();
  late final _bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);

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
    _bob.dispose();
    super.dispose();
  }

  String get _name => _ctl.text.trim();

  String get _message {
    if (_name.isEmpty) return 'Tap anywhere to write the name';
    return 'Hi $_name!';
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
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final typing = kb > 80;
    final what = widget.kind == 'Other' ? 'your pet' : 'your ${widget.kind.toLowerCase()}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OnbHeading(title: 'Pet name', question: 'What is $what called?'),
      Expanded(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(bottom: typing ? (kb - 230).clamp(0, double.infinity) : 0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _write,
            child: Stack(fit: StackFit.expand, children: [
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                AnimatedBuilder(
                  animation: _bob,
                  builder: (_, child) {
                    final t = Curves.easeInOut.transform(_bob.value);
                    return Transform.translate(
                      offset: Offset(0, -8 * t),
                      child: Transform.rotate(angle: (t - 0.5) * 0.12, child: child),
                    );
                  },
                  child: PetSticker(kind: widget.kind, size: typing ? 110 : 170),
                ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 220),
                        style: TextStyle(
                          fontFamily: kAppFontFamily,
                          fontSize: 64,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -2,
                          height: 1,
                          color: _name.isEmpty ? fg.withValues(alpha: 0.16) : fg,
                        ),
                        child: Text(_name.isEmpty ? 'Pet name' : _ctl.text, maxLines: 1),
                      ),
                      if (_focus.hasFocus) _Caret(color: fg),
                    ]),
                  ),
                ),
              ]),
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
        step: widget.step,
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
            height: 58,
            margin: const EdgeInsets.only(left: 6),
            decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2)),
          ),
        ),
      );
}
