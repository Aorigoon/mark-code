part of 'step_ui.dart';

// Thinking block, typewriter markdown and tool input formatting.

// ---------------------------------------------------------------- thinking

/// Soft collapsible "Thinking…" block; streams while open.
class ThinkingBlock extends StatefulWidget {
  final String text;
  final bool done;
  const ThinkingBlock({super.key, required this.text, required this.done});

  @override
  State<ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<ThinkingBlock> {
  bool? _open;

  @override
  Widget build(BuildContext context) {
    final open = _open ?? !widget.done;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _open = !open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.lightbulb_outline_rounded, size: 17, color: AppColors.textTertiary),
              const SizedBox(width: 10),
              Shimmer(
                enabled: !widget.done,
                child: Text(widget.done ? 'Thought' : 'Thinking…',
                    style: TextStyle(fontSize: 15, color: AppColors.textSecondary)),
              ),
              const SizedBox(width: 2),
              Icon(open ? Icons.keyboard_arrow_down_rounded : Icons.chevron_right_rounded,
                  size: 19, color: AppColors.textTertiary),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topLeft,
          child: open
              ? Container(
                  margin: const EdgeInsets.only(left: 8, top: 2, bottom: 4),
                  padding: const EdgeInsets.only(left: 18),
                  decoration: const BoxDecoration(border: Border(left: BorderSide(color: Color(0xFF2E2E33), width: 1.5))),
                  child: Text(widget.text.trim(),
                      style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.textTertiary)),
                )
              : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- typing effect

/// Markdown that reveals new characters smoothly as streaming deltas arrive.
class TypewriterMarkdown extends StatefulWidget {
  final String text;
  final bool animate;
  final bool muted;
  final bool selectable;
  const TypewriterMarkdown(
      {super.key, required this.text, this.animate = false, this.muted = false, this.selectable = true});

  @override
  State<TypewriterMarkdown> createState() => _TypewriterMarkdownState();
}

class _TypewriterMarkdownState extends State<TypewriterMarkdown> with SingleTickerProviderStateMixin {
  late double _shown = widget.animate ? 0 : widget.text.length.toDouble();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    if (_shown < widget.text.length) _ticker.start();
  }

  @override
  void didUpdateWidget(TypewriterMarkdown old) {
    super.didUpdateWidget(old);
    final t = widget.text;
    if (!widget.animate || !t.startsWith(old.text.substring(0, _shown.floor().clamp(0, old.text.length)))) {
      _shown = t.length.toDouble();
    }
    if (_shown < t.length && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero ? 0.016 : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final target = widget.text.length;
    final backlog = target - _shown;
    if (backlog <= 0) {
      _ticker.stop();
      _last = Duration.zero;
      return;
    }
    // Catch up within ~0.35 s, but never slower than 60 chars/s.
    final speed = (backlog / 0.35).clamp(60.0, 4000.0);
    final before = _shown.floor();
    _shown = (_shown + speed * dt).clamp(0, target.toDouble());
    if (_shown.floor() != before) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = _shown.floor().clamp(0, widget.text.length);
    final text = n >= widget.text.length ? widget.text : widget.text.substring(0, n);
    if (widget.muted) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(text.trim(), style: TextStyle(fontSize: 15, height: 1.5, color: AppColors.textSecondary)),
      );
    }
    return MarkdownText(text: text, selectable: widget.selectable);
  }
}

/// Pretty "key: value" lines for a tool input (no raw JSON braces).
String describeInput(Json input) {
  final b = StringBuffer();
  input.forEach((k, v) {
    if (v == null) return;
    final value = v is String ? v : const JsonEncoder.withIndent('  ').convert(v);
    b.writeln('$k: $value');
  });
  return b.toString().trim();
}
