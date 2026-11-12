import 'package:flutter/material.dart';

import '../../../services/opencode/models/models.dart';

/// Thin bar showing how full the model's context window is, when known.
class ContextMeter extends StatelessWidget {
  final TokenUsage? usage;
  final OcModel? model;

  const ContextMeter({super.key, this.usage, this.model});

  static String _k(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}k' : '$n';

  @override
  Widget build(BuildContext context) {
    final used = usage?.contextTokens ?? 0;
    final limit = model?.contextLimit ?? 0;
    if (used == 0) return const SizedBox.shrink();
    final ratio = limit > 0 ? (used / limit).clamp(0.0, 1.0) : null;
    final color = ratio == null
        ? Colors.white38
        : ratio > 0.85
            ? Colors.redAccent
            : ratio > 0.6
                ? Colors.orangeAccent
                : Colors.tealAccent;
    return Tooltip(
      message: 'Context: $used${limit > 0 ? ' / $limit' : ''} tokens',
      child: Row(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio ?? 0,
              minHeight: 4,
              color: color,
              backgroundColor: Colors.white10,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(limit > 0 ? '${_k(used)}/${_k(limit)}' : _k(used),
            style: const TextStyle(fontSize: 11, color: Colors.white54)),
      ]),
    );
  }
}

/// Total tokens and approximate cost of one chat, summed over its assistant
/// messages (OpenCode reports `tokens` and `cost` per message).
class ChatUsage {
  final int input;
  final int output;
  final double cost;
  const ChatUsage(this.input, this.output, this.cost);

  int get total => input + output;

  static ChatUsage of(Iterable<OcMessageEntry> entries) {
    var i = 0, o = 0;
    var c = 0.0;
    for (final e in entries) {
      final m = e.info;
      if (!m.isAssistant) continue;
      i += m.tokens.input + m.tokens.cacheRead + m.tokens.cacheWrite;
      o += m.tokens.output + m.tokens.reasoning;
      c += m.cost;
    }
    return ChatUsage(i, o, c);
  }

  static String _k(int n) => n >= 1000000
      ? '${(n / 1000000).toStringAsFixed(1)}M'
      : n >= 1000
          ? '${(n / 1000).toStringAsFixed(1)}k'
          : '$n';

  /// "12.4k tokens · ~$0.03"
  String get label {
    final money = cost <= 0 ? '' : ' · ~\$${cost < 0.01 ? cost.toStringAsFixed(4) : cost.toStringAsFixed(2)}';
    return '${_k(total)} tokens$money';
  }

  /// "8.1k in · 4.3k out"
  String get detail => '${_k(input)} in · ${_k(output)} out';
}
