import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

/// Collapsible "thinking" block. Expanded while streaming, collapsed when done.
class ReasoningBlock extends StatefulWidget {
  final String text;
  final bool done;
  const ReasoningBlock({super.key, required this.text, required this.done});

  @override
  State<ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<ReasoningBlock> {
  bool? _expanded;

  @override
  Widget build(BuildContext context) {
    final expanded = _expanded ?? !widget.done;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: AppColors.border, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.psychology_outlined, size: 16, color: const Color(0xFFB8AEFF)),
                const SizedBox(width: 6),
                Text(widget.done ? 'Thought' : 'Thinking…',
                    style: TextStyle(fontSize: 12, color: const Color(0xFFB8AEFF))),
                Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 16, color: Colors.white38),
              ]),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 180),
            crossFadeState: expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 8, 6),
              child: Text(widget.text,
                  style: const TextStyle(fontSize: 12.5, color: Colors.white60, fontStyle: FontStyle.italic)),
            ),
          ),
        ],
      ),
    );
  }
}
