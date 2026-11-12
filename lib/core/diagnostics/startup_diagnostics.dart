import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the last errors so a release build never hides a crash behind a
/// plain black or grey screen.
class StartupDiagnostics {
  StartupDiagnostics._();
  static final errors = ValueNotifier<List<String>>(const []);

  static void record(Object error, StackTrace? stack) {
    final line = '$error\n${(stack ?? StackTrace.empty).toString().split('\n').take(8).join('\n')}';
    final list = [...errors.value, line];
    errors.value = list.length > 5 ? list.sublist(list.length - 5) : list;
  }

  static void install() {
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      record(d.exception, d.stack);
      prev?.call(d);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      record(e, s);
      return true;
    };
    ErrorWidget.builder = (d) => _ErrorBox(text: '${d.exception}');
  }
}

class _ErrorBox extends StatelessWidget {
  final String text;
  const _ErrorBox({required this.text});
  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF1A1A1A),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text('Mark error: $text',
              style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12), maxLines: 12),
        ),
      );
}

/// Black while waiting. If waiting takes too long it says so and shows the
/// last error with a copy button, instead of staying black forever.
class StartupWait extends StatefulWidget {
  final String stage;
  const StartupWait({super.key, required this.stage});
  @override
  State<StartupWait> createState() => _StartupWaitState();
}

class _StartupWaitState extends State<StartupWait> {
  bool _slow = false;
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_slow) return const ColoredBox(color: Colors.black);
    return Material(
      color: Colors.black,
      child: SafeArea(
        child: ValueListenableBuilder<List<String>>(
          valueListenable: StartupDiagnostics.errors,
          builder: (context, errs, _) {
            final report = 'Stage: ${widget.stage}\n\n${errs.isEmpty ? 'No error recorded.' : errs.join('\n\n')}';
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Mark is taking longer than usual to start',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(report,
                        style: const TextStyle(color: Color(0xFFBDBDBD), fontSize: 12, height: 1.4)),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Clipboard.setData(ClipboardData(text: report)),
                  child: const Text('Copy details'),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}
