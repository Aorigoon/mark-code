import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import 'onboarding_ui.dart';

/// One option on a choice step, with the line the card shows when picked.
typedef OnbOption = ({String label, IconData icon, String message});

/// A step with a two-column grid of glass chips (pick one).
class ChoiceStep extends StatefulWidget {
  final String title;
  final String question;
  final String hint;
  final List<OnbOption> options;
  final String? initial;
  final int step;
  final int steps;
  final String confirmLabel;
  final ValueChanged<String> onDone;
  const ChoiceStep({
    super.key,
    required this.title,
    required this.question,
    required this.hint,
    required this.options,
    required this.step,
    required this.steps,
    required this.onDone,
    this.initial,
    this.confirmLabel = 'CONFIRM',
  });

  @override
  State<ChoiceStep> createState() => _ChoiceStepState();
}

class _ChoiceStepState extends State<ChoiceStep> {
  late String? _sel = widget.initial;

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    final picked = widget.options.where((o) => o.label == _sel).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OnbHeading(title: widget.title, question: widget.question),
      const SizedBox(height: 40),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            childAspectRatio: 2.3,
            padding: EdgeInsets.zero,
            children: [
              for (final o in widget.options)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _sel = o.label);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: _sel == o.label ? fg.withValues(alpha: 0.22) : fg.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: _sel == o.label ? fg.withValues(alpha: 0.75) : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(o.icon, size: 19, color: fg.withValues(alpha: _sel == o.label ? 1 : 0.75)),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          o.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: kAppFontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: fg.withValues(alpha: _sel == o.label ? 1 : 0.85),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ),
      OnbCard(
        step: widget.step,
        steps: widget.steps,
        message: picked?.message ?? widget.hint,
        enabled: _sel != null,
        label: widget.confirmLabel,
        onConfirm: () => widget.onDone(_sel!),
      ),
    ]);
  }
}
