import 'package:termoox/core/widgets/back_icon.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:xterm/xterm.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/terminal_theme.dart';
import '../../models/pty_session.dart';
import '../../services/bootstrap_service.dart';
import '../../services/foreground_service.dart';
import '../../services/pty_launcher.dart';
import '../../utils/terminal_text.dart';
import '../../utils/url_opener.dart';
import '../system_monitor/system_monitor_screen.dart';
import 'widgets/input_bar.dart';
import 'widgets/key_bar.dart';
import 'widgets/link_sheet.dart';
import 'widgets/loading_view.dart';
import 'widgets/session_sheet.dart';
import 'voice_input.dart';
import 'widgets/terminal_header.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;
import '../../core/widgets/simple_sheet.dart' show SimpleSheetBody, SheetGroup;

class TerminalScreen extends StatefulWidget {
  /// Back arrow in the header (the terminal lives behind Settings → Terminal).
  final VoidCallback? onClose;
  const TerminalScreen({super.key, this.onClose});

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> with WidgetsBindingObserver {
  final List<PtySession> _sessions = [];
  int _current = 0;
  bool _bootstrapping = true;
  String _status = 'Initializing Mark...';
  LinuxEnvironment? _env;

  double _fontSize = 14.0;
  double _baseFontSize = 14.0;

  final _inputController = TextEditingController();
  final _inputFocus = FocusNode();
  bool _showInputBar = true;

  final _voice = VoiceInput();
  String _voicePrefix = '';

  PtySession get _session => _sessions[_current];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    ForegroundService.init();
    _voice.addListener(_onVoiceChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final s in _sessions) {
      s.pty?.kill();
    }
    _voice.removeListener(_onVoiceChanged);
    _voice.dispose();
    _inputController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android may kill PTYs in the background; reopen one if needed on resume.
    if (state == AppLifecycleState.resumed && !_bootstrapping) {
      if (_sessions.isEmpty || _sessions.any((s) => s.pty == null)) _createSession();
    }
  }

  Future<void> _bootstrap() async {
    try {
      _env = await BootstrapService.bootstrap(onStatus: (s) => setState(() => _status = s));
      _createSession();
      setState(() => _bootstrapping = false);
      await ForegroundService.startOrUpdate(_sessions.length);
    } catch (e) {
      setState(() => _status = 'Bootstrap failed: $e');
    }
  }

  void _createSession() {
    final env = _env;
    if (env == null) return;
    final number = _sessions.length + 1;
    final session = PtySession(id: DateTime.now().millisecondsSinceEpoch.toString(), name: 'Session $number');
    _sessions.add(session);
    PtyLauncher.start(session, env, onModifierConsumed: () => setState(() {}));
    _current = _sessions.length - 1;
    setState(() {});
  }

  void _closeSession(int index) {
    _sessions[index].pty?.kill();
    setState(() {
      _sessions.removeAt(index);
      if (_current >= _sessions.length) _current = _sessions.length - 1;
    });
  }

  void _send(List<int> bytes) => _session.pty?.write(Uint8List.fromList(bytes));
  void _sendText(String text) => _send(utf8.encode(text));

  void _scanLinks() {
    showLinkSheet(
      context,
      links: extractLinks(terminalText(_session)),
      showFullPageOption: false,
      fullPageText: () => terminalText(_session),
    );
  }

  void _snack(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _copySelection() async {
    final sel = _session.controller.selection;
    final text = sel == null ? '' : _session.terminal.buffer.getText(sel);
    if (text.isEmpty) {
      _snack('Select text first: long-press in the terminal');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    _snack('Copied');
  }

  Future<void> _editLink() async {
    final links = extractLinks(terminalText(_session));
    final ctrl = TextEditingController(text: links.isEmpty ? 'http://' : links.last);
    final url = await showSmokedSheet<String>(
      context,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Edit link', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(color: SheetLook.card(context), border: Border.all(color: SheetLook.hairline(), width: 0.7), borderRadius: BorderRadius.circular(16)),
            child: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.url,
              style: TextStyle(fontSize: 15, color: AppColors.textPrimary, fontFamily: 'monospace'),
              decoration: const InputDecoration(border: InputBorder.none, filled: false),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: ctrl.text.trim()));
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack('Link copied');
                },
                child: const Text('Copy'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: AppColors.onAccent),
                onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                child: const Text('Open'),
              ),
            ),
          ]),
        ]),
      ),
    );
    if (url != null && url.isNotEmpty && mounted) openUrl(context, url);
  }

  Future<void> _copyPage() async {
    await Clipboard.setData(ClipboardData(text: terminalText(_session)));
    _snack('Full page copied');
  }

  /// ⋮ in the session chip: copy, links, page, keyboard line, monitor.
  void _moreSheet() {
    showSmokedSheet<void>(
      context,
      builder: (ctx) {
        Widget row(IconData i, String t, VoidCallback f, {String? sub}) => TermSheetRow(
              icon: i,
              label: t,
              sub: sub,
              onTap: () {
                Navigator.pop(ctx);
                f();
              },
            );
        return SimpleSheetBody(children: [
          SheetGroup(children: [
            row(Icons.content_copy_rounded, 'Copy', _copySelection, sub: 'Copy the selected text'),
            row(Icons.copy_all_rounded, 'Copy whole page', _copyPage),
          ]),
          SheetGroup(children: [
            row(Icons.link_rounded, 'Copy link', _scanLinks, sub: 'Links on the screen'),
            row(Icons.edit_outlined, 'Edit link', _editLink, sub: 'Change a link, then open or copy it'),
          ]),
          SheetGroup(children: [
            row(_showInputBar ? Icons.keyboard_hide_outlined : Icons.keyboard_outlined,
                _showInputBar ? 'Hide command bar' : 'Show command bar', _toggleInputBar),
            row(Icons.monitor_heart_outlined, 'System monitor',
                () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SystemMonitorScreen()))),
          ]),
        ]);
      },
    );
  }

  void _openSessions() => showSessionSheet(
        context,
        names: [for (final s in _sessions) s.name],
        current: _current,
        onSelect: (i) => setState(() => _current = i),
        onClose: _closeSession,
        onNew: _createSession,
        onClear: () => _send([12]),
      );

  // ignore: unused_element
  Future<void> _copyOrOpenLink() async {
    final text = terminalText(_session);
    final links = extractLinks(text);
    if (links.isNotEmpty) {
      showLinkSheet(context, links: links, showFullPageOption: true, fullPageText: () => terminalText(_session));
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Full page copied!')));
    }
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    setState(() {});
    final err = _voice.lastError;
    if (err != null && !_voice.isListening) {
      _voice.lastError = null;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(err)));
    }
  }

  /// Header mic: dictate into the input line (it is shown if hidden). The
  /// transcript is appended to whatever was already typed; tap again to stop.
  Future<void> _toggleVoice() async {
    if (_voice.isListening) {
      await _voice.stop();
      return;
    }
    setState(() => _showInputBar = true);
    final existing = _inputController.text.trimRight();
    _voicePrefix = existing.isEmpty ? '' : '$existing ';
    await _voice.start((text, isFinal) {
      if (!mounted) return;
      final value = '$_voicePrefix$text';
      _inputController.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    });
  }

  void _toggleInputBar() {
    setState(() => _showInputBar = !_showInputBar);
    if (_showInputBar) _inputFocus.requestFocus();
  }

  List<KeyPair> _keys() {
    final s = _session;
    return [
      KeyPair('ESC', () => _send([27]), 'TAB', () => _send([9])),
      KeyPair(
        '/',
        () => _send([47]),
        'CTRL',
        () => setState(() => s.isCtrlActive = !s.isCtrlActive),
        highlightBottom: s.isCtrlActive,
      ),
      KeyPair(
        '-',
        () => _send([45]),
        'ALT',
        () => setState(() => s.isAltActive = !s.isAltActive),
        highlightBottom: s.isAltActive,
      ),
      KeyPair('HOME', () => _send([27, 91, 72]), '←', () => _send([27, 91, 68])),
      KeyPair('↑', () => _send([27, 91, 65]), '↓', () => _send([27, 91, 66])),
      KeyPair('END', () => _send([27, 91, 70]), '→', () => _send([27, 91, 67])),
      KeyPair('PGUP', () => _send([27, 91, 53, 126]), 'PGDN', () => _send([27, 91, 54, 126])),
      KeyPair('|', () => _send([124]), '\\', () => _send([92])),
      KeyPair(
        'COPY',
        () async {
          final sel = s.controller.selection;
          if (sel == null) return;
          final text = s.terminal.buffer.getText(sel);
          if (text.isNotEmpty) await Clipboard.setData(ClipboardData(text: text));
        },
        'PASTE',
        () async {
          final d = await Clipboard.getData('text/plain');
          if (d?.text != null) s.terminal.paste(d!.text!);
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_bootstrapping && _sessions.isNotEmpty;
    final theme = termooxTerminalTheme;
    return Scaffold(
      backgroundColor: theme.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: !ready
            ? Column(
                children: [
                  if (widget.onClose != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const MarkBackIcon(size: 21),
                        onPressed: widget.onClose,
                      ),
                    ),
                  Expanded(child: LoadingView(status: _status)),
                ],
              )
            : Column(
                children: [
                  Expanded(
                    child: Stack(children: [
                      Positioned.fill(
                        child: GestureDetector(
                          onScaleStart: (_) => _baseFontSize = _fontSize,
                          onScaleUpdate: (d) =>
                              setState(() => _fontSize = (_baseFontSize * d.scale).clamp(8.0, 72.0)),
                          child: TerminalView(
                            _session.terminal,
                            controller: _session.controller,
                            textStyle: TerminalStyle(fontSize: _fontSize),
                            theme: theme,
                            keyboardAppearance: AppColors.light ? Brightness.light : Brightness.dark,
                            padding: EdgeInsets.fromLTRB(8, 60, 8, _showInputBar ? 66 : 6),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: TerminalHeader(
                          sessionName: _session.name,
                          sessionCount: _sessions.length,
                          onBack: widget.onClose,
                          onSessions: _openSessions,
                          onMore: _moreSheet,
                        ),
                      ),
                      if (_showInputBar)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: InputBar(
                            controller: _inputController,
                            focusNode: _inputFocus,
                            listening: _voice.isListening,
                            micLevel: _voice.level,
                            onMic: _toggleVoice,
                            onSubmit: (text) {
                              if (_voice.isListening) _voice.stop();
                              _sendText('$text\n');
                            },
                          ),
                        ),
                    ]),
                  ),
                  KeyBar(keys: _keys()),
                ],
              ),
      ),
    );
  }
}
