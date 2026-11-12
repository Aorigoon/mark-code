import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import 'markdown_text.dart';
import '../../../services/opencode/models/models.dart';

class AskOption {
  final String label;
  final String style;
  final String? mode;
  const AskOption(this.label, this.style, this.mode);
}

/// Parses the `ask_user` tool part (its output, or its input while it runs).
(String, String?, List<AskOption>)? parseAsk(OcToolPart part) {
  Map j = part.input;
  try {
    final o = jsonDecode(part.output ?? '');
    if (o is Map && o['question'] != null) j = o;
  } catch (_) {}
  final q = (j['question'] ?? '').toString().trim();
  final opts = [
    for (final o in (j['options'] as List? ?? const []))
      if (o is Map && (o['label'] ?? '').toString().trim().isNotEmpty)
        AskOption(o['label'].toString().trim(), (o['style'] ?? 'normal').toString(), o['mode']?.toString()),
  ];
  if (q.isEmpty) return null;
  final d = j['detail']?.toString().trim();
  return (q, d == null || d.isEmpty ? null : d, opts);
}

/// A question from the agent, shown as plain chat text (no card): the
/// question in the normal reply style, then its suggested answers as quiet
/// numbered text lines. Tap one to send it, or just type any answer in the
/// chat box below; the next message the user sends is the answer.
class AskUserCard extends StatefulWidget {
  final OcToolPart part;
  final bool answered;
  final void Function(AskOption option) onAnswer;
  final VoidCallback? onType;
  const AskUserCard({super.key, required this.part, required this.answered, required this.onAnswer, this.onType});

  @override
  State<AskUserCard> createState() => _AskUserCardState();
}

class _AskUserCardState extends State<AskUserCard> {
  String? _picked;

  void _pick(AskOption o) {
    HapticFeedback.selectionClick();
    setState(() => _picked = o.label);
    widget.onAnswer(o);
  }

  @override
  Widget build(BuildContext context) {
    final parsed = parseAsk(widget.part);
    if (parsed == null) return const SizedBox.shrink();
    final (q, detail, options) = parsed;
    final done = widget.answered || _picked != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          MarkdownText(text: detail == null ? q : '$q\n\n$detail', selectable: false),
          if (options.isNotEmpty) const SizedBox(height: 6),
          for (var i = 0; i < options.length; i++)
            _AnswerLine(
              n: i + 1,
              option: options[i],
              picked: _picked == options[i].label,
              faded: done && _picked != options[i].label,
              onTap: done ? null : () => _pick(options[i]),
            ),
          if (!done && widget.onType != null)
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onType,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 12, 4),
                  child: Text(
                    options.isEmpty ? 'Type your answer below' : 'Or type your own answer below',
                    style: TextStyle(fontSize: 13.5, color: AppColors.textTertiary),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One suggested answer as a text line: "1  Delete it". Picked = check + bold.
class _AnswerLine extends StatelessWidget {
  final int n;
  final AskOption option;
  final bool picked;
  final bool faded;
  final VoidCallback? onTap;
  const _AnswerLine({required this.n, required this.option, required this.picked, required this.faded, this.onTap});

  @override
  Widget build(BuildContext context) {
    final danger = option.style == 'danger';
    final fg = danger ? AppColors.danger : AppColors.textPrimary;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: faded ? 0.35 : 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 26,
                child: picked
                    ? Icon(Icons.check_rounded, size: 19, color: AppColors.accent)
                    : Text('$n.', style: TextStyle(fontSize: 16, height: 1.45, color: AppColors.textTertiary)),
              ),
              Expanded(
                child: Text(
                  option.label,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.45,
                    color: fg,
                    fontWeight: picked ? FontWeight.w600 : FontWeight.w400,
                    decoration: onTap == null ? null : TextDecoration.underline,
                    decorationColor: fg.withValues(alpha: 0.25),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
