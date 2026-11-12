import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart' show FrostedBox;

/// Floating command composer, shaped like the chat composer: a frosted pill
/// with the text field, a mic inside it, and a send button.
class InputBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmit;
  final VoidCallback onMic;
  final bool listening;
  final double micLevel;

  const InputBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmit,
    required this.onMic,
    this.listening = false,
    this.micLevel = 0,
  });

  void _send() {
    final text = controller.text;
    if (text.isEmpty) return;
    onSubmit(text);
    controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: FrostedBox(
        radius: 26,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 5, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
                cursorColor: AppColors.textPrimary,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.send,
                autocorrect: false,
                enableSuggestions: false,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: listening ? 'Listening…' : 'Type a command…',
                  hintStyle: TextStyle(color: AppColors.textTertiary, fontSize: 15),
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            _Mic(listening: listening, level: micLevel, onTap: onMic),
            const SizedBox(width: 4),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final active = value.text.isNotEmpty;
                return GestureDetector(
                  onTap: _send,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: active ? AppColors.textPrimary : AppColors.ink.withValues(alpha: 0.08),
                    ),
                    child: Icon(Icons.arrow_upward_rounded,
                        size: 20, color: active ? AppColors.background : AppColors.textTertiary),
                  ),
                );
              },
            ),
          ]),
        ),
      ),
    );
  }
}

class _Mic extends StatelessWidget {
  final bool listening;
  final double level;
  final VoidCallback onTap;
  const _Mic({required this.listening, required this.level, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: listening ? 'Stop voice input' : 'Speak a command',
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: listening ? AppColors.textPrimary : Colors.transparent,
                  boxShadow: listening
                      ? [
                          BoxShadow(
                            color: AppColors.textPrimary.withValues(alpha: 0.25),
                            blurRadius: 4 + 14 * level,
                            spreadRadius: 1 + 5 * level,
                          ),
                        ]
                      : null,
                ),
                child: Icon(listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                    size: 21, color: listening ? AppColors.background : AppColors.textSecondary),
              ),
            ),
          ),
        ),
      );
}
