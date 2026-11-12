import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// One two-row column on the extra-keys bar.
class KeyPair {
  final String top;
  final VoidCallback onTop;
  final String bottom;
  final VoidCallback onBottom;
  final bool highlightTop;
  final bool highlightBottom;

  const KeyPair(
    this.top,
    this.onTop,
    this.bottom,
    this.onBottom, {
    this.highlightTop = false,
    this.highlightBottom = false,
  });
}

/// Termux-style extra keys: two flat rows of plain labels on the terminal
/// background, no boxes. An active modifier (CTRL/ALT) is underlined bold.
class KeyBar extends StatelessWidget {
  final List<KeyPair> keys;

  const KeyBar({super.key, required this.keys});

  @override
  Widget build(BuildContext context) {
    Widget line(bool top) => Expanded(
          child: Row(children: [
            for (final k in keys)
              Expanded(
                child: top
                    ? _Key(label: k.top, onPressed: k.onTop, highlight: k.highlightTop)
                    : _Key(label: k.bottom, onPressed: k.onBottom, highlight: k.highlightBottom),
              ),
          ]),
        );
    return SizedBox(
      height: 76,
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(children: [line(true), line(false)]),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final bool highlight;

  const _Key({required this.label, required this.onPressed, required this.highlight});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      canRequestFocus: false,
      radius: 22,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: highlight ? AppColors.textPrimary : AppColors.textSecondary,
              fontSize: 13,
              fontFamily: 'monospace',
              fontWeight: highlight ? FontWeight.w800 : FontWeight.w500,
              decoration: highlight ? TextDecoration.underline : null,
              decorationColor: AppColors.textPrimary,
              decorationThickness: 2,
            ),
          ),
        ),
      ),
    );
  }
}
