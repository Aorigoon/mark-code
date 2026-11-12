import 'package:flutter/material.dart';

import '../../core/widgets/mui_background.dart';
import 'age_step.dart';
import 'choice_step.dart';
import 'name_step.dart';
import 'onboarding_prefs.dart';
import 'onboarding_ui.dart';
import 'pet_step.dart';
import 'ready_step.dart';

/// First launch, after sign-in: name, age, why they are here, what they will
/// build, how much they code, reply language, then notifications + the cat
/// widget. About a minute, while Linux keeps setting up underneath.
/// No skip: each step has its own CONFIRM.
class OnboardingFlow extends StatefulWidget {
  final String suggestedName;
  final VoidCallback onFinished;
  const OnboardingFlow({super.key, this.suggestedName = '', required this.onFinished});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  static const _steps = 9;
  int _i = 0;
  late String _name = widget.suggestedName.trim().split(RegExp(r'\s+')).first;
  int _age = 22;
  String? _goal;
  String? _build;
  String? _level;
  String? _lang;
  String? _petKind;
  String _petName = '';

  void _next() => setState(() => _i++);

  // From Ready, "No pet" goes back to the pet wheel (its name step was skipped).
  void _back() => setState(() => _i = (_i == 8 && _petKind == null) ? 6 : _i - 1);

  Future<void> _finish() async {
    await OnboardingPrefs.instance.finish({
      'name': _name,
      'age': _age,
      'goal': _goal,
      'wants_to_build': _build,
      'coding_level': _level,
      'reply_language': _lang,
      'pet_kind': _petKind,
      'pet_name': _petName,
    });
    widget.onFinished();
  }

  Widget _step() {
    switch (_i) {
      case 0:
        return NameStep(
          key: const ValueKey(0),
          initial: _name,
          steps: _steps,
          onDone: (n) {
            _name = n;
            _next();
          },
        );
      case 1:
        return AgeStep(
          key: const ValueKey(1),
          initial: _age,
          step: 1,
          steps: _steps,
          onDone: (a) {
            _age = a;
            _next();
          },
        );
      case 2:
        return ChoiceStep(
          key: const ValueKey(2),
          title: 'Why',
          question: 'What brings you to Mark?',
          hint: 'So Mark knows how to help',
          initial: _goal,
          step: 2,
          steps: _steps,
          options: const [
            (label: 'Learning', icon: Icons.menu_book_rounded, message: 'Learn by building real things!'),
            (label: 'Side project', icon: Icons.rocket_launch_outlined, message: 'Let\'s finally ship it!'),
            (label: 'Work', icon: Icons.work_outline_rounded, message: 'Get more done, faster!'),
            (label: 'Startup', icon: Icons.trending_up_rounded, message: 'From idea to launch!'),
            (label: 'Freelance', icon: Icons.handshake_outlined, message: 'Deliver to clients in record time!'),
            (label: 'Just fun', icon: Icons.celebration_outlined, message: 'Fun is the best reason!'),
          ],
          onDone: (v) {
            _goal = v;
            _next();
          },
        );
      case 3:
        return ChoiceStep(
          key: const ValueKey(3),
          title: 'Build',
          question: 'What do you want to make with Mark?',
          hint: 'Pick what excites you most',
          initial: _build,
          step: 3,
          steps: _steps,
          options: const [
            (label: 'Apps', icon: Icons.phone_android_rounded, message: 'Your next app, built on your phone!'),
            (label: 'Websites', icon: Icons.language_rounded, message: 'Live on the web in minutes!'),
            (label: 'Games', icon: Icons.sports_esports_rounded, message: 'Let the fun begin!'),
            (label: 'Bots', icon: Icons.smart_toy_outlined, message: 'Bots that work while you sleep!'),
            (label: 'AI tools', icon: Icons.auto_awesome_rounded, message: 'Smart tools, made by you!'),
            (label: 'Exploring', icon: Icons.explore_outlined, message: 'Curiosity is the best start!'),
          ],
          onDone: (v) {
            _build = v;
            _next();
          },
        );
      case 4:
        return ChoiceStep(
          key: const ValueKey(4),
          title: 'Code',
          question: 'How much do you code?',
          hint: 'Mark explains as much as you need',
          initial: _level,
          step: 4,
          steps: _steps,
          options: const [
            (label: 'Never', icon: Icons.emoji_objects_outlined, message: 'No code needed, Mark does it!'),
            (label: 'A little', icon: Icons.school_outlined, message: 'Learn as you build!'),
            (label: 'Developer', icon: Icons.code_rounded, message: 'Ship faster than ever!'),
            (label: 'Pro', icon: Icons.terminal_rounded, message: 'Full power, no hand-holding!'),
          ],
          onDone: (v) {
            _level = v;
            _next();
          },
        );
      case 5:
        return ChoiceStep(
          key: const ValueKey(5),
          title: 'Talk',
          question: 'Which language should Mark reply in?',
          hint: 'Write to Mark in any language',
          initial: _lang,
          step: 5,
          steps: _steps,
          options: const [
            (label: 'English', icon: Icons.translate_rounded, message: 'Mark will reply in English'),
            (label: 'Roman Urdu', icon: Icons.chat_bubble_outline_rounded, message: 'Mark aap se Roman Urdu mein baat karega'),
            (label: 'Urdu', icon: Icons.text_fields_rounded, message: 'مارک اردو میں جواب دے گا'),
            (label: 'Hindi', icon: Icons.text_fields_rounded, message: 'मार्क हिंदी में जवाब देगा'),
            (label: 'Hinglish', icon: Icons.forum_outlined, message: 'Mark Hinglish mein reply karega'),
            (label: 'Match me', icon: Icons.auto_awesome_rounded, message: 'Mark replies in whatever you write'),
          ],
          onDone: (v) {
            _lang = v;
            _next();
          },
        );
      case 6:
        return PetKindStep(
          key: const ValueKey(6),
          initial: _petKind,
          step: 6,
          steps: _steps,
          onDone: (k) {
            _petKind = k;
            if (k == null) {
              _petName = '';
              setState(() => _i = 8);
            } else {
              _next();
            }
          },
        );
      case 7:
        return PetNameStep(
          key: ValueKey('7$_petKind'),
          kind: _petKind ?? 'Other',
          initial: _petName,
          step: 7,
          steps: _steps,
          onDone: (n) {
            _petName = n;
            _next();
          },
        );
      default:
        return ReadyStep(
          key: const ValueKey(8),
          name: _name,
          step: 8,
          steps: _steps,
          onDone: _finish,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _i > 0) _back();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // The keyboard covers the confirm card instead of pushing it over the name.
        resizeToAvoidBottomInset: false,
        body: MuiBackground(
          child: SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                height: 56,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedOpacity(
                      opacity: _i > 0 ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(
                        ignoring: _i == 0,
                        child: OnbBack(onTap: _back),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0.05, 0), end: Offset.zero).animate(a),
                      child: c,
                    ),
                  ),
                  child: _step(),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
