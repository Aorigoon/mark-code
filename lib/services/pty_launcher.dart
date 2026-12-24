import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_pty/flutter_pty.dart';

import '../models/pty_session.dart';
import 'bootstrap_service.dart';
import 'proot_runner.dart';

/// Starts a bash shell inside the proot Ubuntu rootfs and wires it to a session.
class PtyLauncher {
  PtyLauncher._();

  static void start(
    PtySession session,
    LinuxEnvironment env, {
    required void Function() onModifierConsumed,
  }) {
    if (!env.isDesktop) _prepareShell(env);
    final pty = env.isDesktop
        ? Pty.start(
            Platform.isWindows ? 'cmd.exe' : '/bin/bash',
            arguments: Platform.isWindows ? const [] : const ['-i'],
            environment: ProotRunner.environment(env),
            workingDirectory: env.homePath,
          )
        : Pty.start(
            env.prootPath,
            arguments: [...ProotRunner.baseArgs(env), '/bin/bash', '--rcfile', '/etc/mark.bashrc', '-i'],
            environment: ProotRunner.environment(env),
            workingDirectory: env.rootfsPath,
          );
    session.pty = pty;

    pty.output
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(session.terminal.write);

    session.terminal.onOutput = (input) {
      if (input.isEmpty) return;
      var text = input;
      session.sessionText += text;
      if (session.sessionText.length > 20000) {
        session.sessionText = session.sessionText.substring(session.sessionText.length - 20000);
      }
      if (session.isCtrlActive && text.length == 1) {
        text = _applyCtrl(text);
        session.isCtrlActive = false;
        onModifierConsumed();
      }
      if (session.isAltActive) {
        text = '\x1b$text';
        session.isAltActive = false;
        onModifierConsumed();
      }
      pty.write(Uint8List.fromList(utf8.encode(text)));
    };

    session.terminal.onResize = (w, h, pw, ph) => session.pty?.resize(h, w);
  }

  static bool _prepared = false;

  /// Clean prompt "mark@localhost:~#" and no "groups: cannot find name for
  /// group ID" noise: Android hands the app extra group IDs that the Ubuntu
  /// rootfs does not know, so they are added to /etc/group once.
  static void _prepareShell(LinuxEnvironment env) {
    if (_prepared) return;
    _prepared = true;
    final root = env.rootfsPath;
    try {
      File('$root/etc/mark.bashrc').writeAsStringSync(r'''
[ -f /etc/bash.bashrc ] && . /etc/bash.bashrc
[ -f ~/.bashrc ] && . ~/.bashrc
export PATH="$HOME/.opencode/bin:$HOME/.local/bin:$HOME/.bun/bin:$HOME/bin:/usr/local/bin:$PATH"
PS1='\[\e[1;32m\]mark@localhost\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]\$ '
''');
    } catch (_) {}
    try {
      final groupFile = File('$root/etc/group');
      final text = groupFile.existsSync() ? groupFile.readAsStringSync() : '';
      final known = {
        for (final l in const LineSplitter().convert(text))
          if (l.split(':').length > 2) l.split(':')[2]
      };
      final r = Process.runSync('/system/bin/id', ['-G']);
      final ids = '${r.stdout}'.trim().split(RegExp(r'\s+')).where((g) => g.isNotEmpty && !known.contains(g));
      if (ids.isNotEmpty) {
        final add = ids.map((g) => 'aid_$g:x:$g:').join('\n');
        groupFile.writeAsStringSync('${text.endsWith('\n') || text.isEmpty ? text : '$text\n'}$add\n');
      }
    } catch (_) {}
  }

  static String _applyCtrl(String text) {
    final c = text.codeUnitAt(0);
    if (c >= 97 && c <= 122) return String.fromCharCode(c - 96);
    if (c >= 65 && c <= 90) return String.fromCharCode(c - 64);
    if (c == 32) return String.fromCharCode(0);
    if (c == 91) return String.fromCharCode(27);
    return text;
  }
}
