import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/log_hub.dart';

/// Monospaced, auto-scrolling view of one [LogBuffer].
class LogView extends StatefulWidget {
  final LogBuffer buffer;
  const LogView({super.key, required this.buffer});

  @override
  State<LogView> createState() => _LogViewState();
}

class _LogViewState extends State<LogView> {
  final _scroll = ScrollController();
  bool _follow = true;

  @override
  void initState() {
    super.initState();
    widget.buffer.addListener(_onChange);
    _scroll.addListener(() {
      if (_scroll.hasClients) _follow = _scroll.position.maxScrollExtent - _scroll.offset < 60;
    });
  }

  @override
  void dispose() {
    widget.buffer.removeListener(_onChange);
    _scroll.dispose();
    super.dispose();
  }

  void _onChange() {
    setState(() {});
    if (!_follow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.buffer.lines;
    return Stack(children: [
      Container(
        color: Colors.black,
        child: lines.isEmpty
            ? const Center(child: Text('No logs yet', style: TextStyle(color: Colors.white38)))
            : ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(10),
                itemCount: lines.length,
                itemBuilder: (_, i) => Text(lines[i],
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: Color(0xFFD0D0D0))),
              ),
      ),
      Positioned(
        right: 8,
        top: 8,
        child: Row(children: [
          IconButton.filledTonal(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () => Clipboard.setData(ClipboardData(text: widget.buffer.text)),
          ),
          IconButton.filledTonal(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
            onPressed: widget.buffer.clear,
          ),
        ]),
      ),
    ]);
  }
}
