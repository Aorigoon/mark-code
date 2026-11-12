import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/bootstrap_service.dart';
import '../../services/proot_runner.dart';
import '../../utils/url_opener.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet;

/// Runs a CLI login (e.g. `gh auth login --web`, `wrangler login`) inside
/// proot and surfaces the device code + login URL it prints.
Future<bool?> showDeviceLoginSheet(BuildContext context, {required String title, required String command}) {
  return showSmokedSheet<bool>(
    context,
    useSafeArea: false,
    useRootNavigator: false,
    isDismissible: false,
    builder: (_) => _DeviceLoginSheet(title: title, command: command),
  );
}

class _DeviceLoginSheet extends StatefulWidget {
  final String title;
  final String command;
  const _DeviceLoginSheet({required this.title, required this.command});

  @override
  State<_DeviceLoginSheet> createState() => _DeviceLoginSheetState();
}

class _DeviceLoginSheetState extends State<_DeviceLoginSheet> {
  static final _codeRe = RegExp(r'\b([A-Z0-9]{4}-[A-Z0-9]{4})\b');
  static final _urlRe = RegExp(r'https?://[^\s"<>]+');

  final List<String> _lines = [];
  Process? _process;
  String? _code;
  String? _url;
  int? _exit;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final env = await BootstrapService.bootstrap();
    // BROWSER=echo makes CLIs print the URL instead of trying to open one.
    final p = await ProotRunner.start(env, widget.command, extraEnv: {'BROWSER': 'echo'});
    _process = p;
    for (final s in [p.stdout, p.stderr]) {
      s.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen(_onLine);
    }
    final code = await p.exitCode;
    if (mounted) setState(() => _exit = code);
  }

  void _onLine(String line) {
    if (!mounted) return;
    setState(() {
      _lines.add(line);
      _code ??= _codeRe.firstMatch(line)?.group(1);
      _url ??= _urlRe.firstMatch(line)?.group(0);
    });
    if (line.toLowerCase().contains('press enter')) _process?.stdin.writeln();
  }

  @override
  void dispose() {
    if (_exit == null) _process?.kill();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final done = _exit != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          if (_code != null) ...[
            const Text('Copy this code:', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 6),
            Row(
              children: [
                SelectableText(
                  _code!,
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 2),
                ),
                IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () => Clipboard.setData(ClipboardData(text: _code!)),
                ),
              ],
            ),
          ],
          if (_url != null)
            FilledButton.icon(
              onPressed: () => openUrl(context, _url!),
              icon: const Icon(Icons.open_in_new),
              label: Text(_code != null ? 'Open sign-in page' : 'Open sign-in link'),
            ),
          if (_code == null && _url == null && !done) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Container(
            height: 140,
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8)),
            child: SingleChildScrollView(
              reverse: true,
              child: Text(_lines.join('\n'), style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (done)
                Text(
                  _exit == 0 ? '✅ Connected' : '❌ Exit $_exit',
                  style: TextStyle(color: _exit == 0 ? Colors.greenAccent : Colors.redAccent),
                ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context, _exit == 0), child: Text(done ? 'Done' : 'Cancel')),
            ],
          ),
        ],
      ),
    );
  }
}
