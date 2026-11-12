import 'package:flutter/material.dart';

import 'settings_ui.dart';

/// Round glass "jump to latest" arrow, centered, shown when the list is
/// scrolled far up from the bottom. Tapping animates to the end.
class ScrollToBottomButton extends StatefulWidget {
  final ScrollController controller;

  /// Distance from the bottom (px) after which the arrow appears.
  final double threshold;

  /// Called after the jump (e.g. to re-enable sticking to the bottom).
  final VoidCallback? onJump;

  const ScrollToBottomButton({super.key, required this.controller, this.threshold = 600, this.onJump});

  @override
  State<ScrollToBottomButton> createState() => _ScrollToBottomButtonState();
}

class _ScrollToBottomButtonState extends State<ScrollToBottomButton> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_check);
  }

  @override
  void didUpdateWidget(covariant ScrollToBottomButton old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_check);
      widget.controller.addListener(_check);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final c = widget.controller;
    if (!c.hasClients) return;
    final p = c.position;
    final far = p.maxScrollExtent - p.pixels > widget.threshold;
    if (far != _show && mounted) setState(() => _show = far);
  }

  Future<void> _jump() async {
    final c = widget.controller;
    if (!c.hasClients) return;
    final p = c.position;
    final dist = p.maxScrollExtent - p.pixels;
    // Long chats: jump most of the way, then glide the last screen.
    if (dist > 3000) c.jumpTo(p.maxScrollExtent - 1200);
    await c.animateTo(c.position.maxScrollExtent,
        duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
    // Content may have grown while animating (streaming reply).
    if (c.hasClients) c.jumpTo(c.position.maxScrollExtent);
    widget.onJump?.call();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !_show,
      child: AnimatedOpacity(
        opacity: _show ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: AnimatedScale(
          scale: _show ? 1 : 0.85,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          child: Center(
            child: GlassCircleButton(
              size: 40,
              tooltip: 'Scroll to latest',
              onTap: _jump,
              child: const Icon(Icons.arrow_downward_rounded, size: 20, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
