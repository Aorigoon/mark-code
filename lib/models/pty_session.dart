import 'package:flutter_pty/flutter_pty.dart';
import 'package:xterm/xterm.dart';

/// One terminal session: its xterm buffer, controller and the PTY behind it.
class PtySession {
  final String id;
  String name;
  final Terminal terminal;
  final TerminalController controller;
  Pty? pty;
  bool isCtrlActive = false;
  bool isAltActive = false;

  /// Rolling copy of recent output, used as a fallback for link scanning.
  String sessionText = '';

  PtySession({required this.id, required this.name})
      : terminal = Terminal(maxLines: 10000),
        controller = TerminalController();
}
