import 'dart:io';

import '../bootstrap_service.dart';
import '../proot_runner.dart';

/// What the agent needs to know about where it runs, and the environment
/// variables that stop commands from waiting forever for input.
///
/// Every command the agent runs goes through OpenCode's bash tool inside a
/// proot Ubuntu on the phone. There is no terminal behind it, so a program
/// that asks a question (git asking for a username, apt asking "Do you want
/// to continue?", ssh asking to trust a host) waits until the tool's
/// timeout and the chat looks frozen. These variables make such programs
/// fail at once with a readable error instead.
class EngineEnvironment {
  EngineEnvironment._();

  /// Default timeout of OpenCode's bash tool, in milliseconds. A command the
  /// agent runs without its own `timeout` is killed after this.
  static const bashTimeoutMs = 120000;

  /// Environment for `opencode serve`; every command it runs inherits it.
  static const nonInteractive = <String, String>{
    // git: never prompt for a username/password; fail fast instead.
    'GIT_TERMINAL_PROMPT': '0',
    'GCM_INTERACTIVE': 'never',
    'GIT_ASKPASS': '/bin/false',
    'SSH_ASKPASS': '/bin/false',
    'GIT_SSH_COMMAND': 'ssh -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new',
    // git over https: give up when the transfer stalls below 1 KB/s for 60 s.
    'GIT_HTTP_LOW_SPEED_LIMIT': '1000',
    'GIT_HTTP_LOW_SPEED_TIME': '60',
    'GIT_PAGER': 'cat',
    'PAGER': 'cat',
    'EDITOR': 'true',
    'GIT_EDITOR': 'true',
    // Package managers and installers: assume yes, never ask.
    'DEBIAN_FRONTEND': 'noninteractive',
    'CI': '1',
    'NPM_CONFIG_YES': 'true',
    'NPM_CONFIG_FUND': 'false',
    'NPM_CONFIG_AUDIT': 'false',
    'NPM_CONFIG_UPDATE_NOTIFIER': 'false',
    'PIP_NO_INPUT': '1',
    'PIP_DISABLE_PIP_VERSION_CHECK': '1',
    'PYTHONUNBUFFERED': '1',
    // OpenCode's own bash timeout (documented env var).
    'OPENCODE_EXPERIMENTAL_BASH_DEFAULT_TIMEOUT_MS': '$bashTimeoutMs',
  };

  static const _probe = r'''
. /etc/os-release 2>/dev/null
echo "os=${PRETTY_NAME:-Ubuntu}"
echo "arch=$(uname -m)"
echo "kernel=$(uname -r)"
echo "free=$(df -h /root 2>/dev/null | awk 'NR==2{print $4}')"
for t in git node npm python3 pip3 java gh curl zip; do
  if command -v $t >/dev/null 2>&1; then
    v=$($t --version 2>&1 | head -n 1 | tr -d '\r' | cut -c1-60)
    echo "tool=$t: $v"
  else
    echo "tool=$t: not installed"
  fi
done
''';

  /// Builds the "Where you are running" section appended to the global
  /// AGENTS.md and also saved as `~/.mui/environment.md`. Never throws: a
  /// failed probe still gives the static facts.
  static Future<String> describe(LinuxEnvironment env) async {
    final facts = <String, String>{};
    final tools = <String>[];
    try {
      final r = await ProotRunner.run(env, _probe, timeout: const Duration(seconds: 20));
      for (final line in r.output.split('\n')) {
        final i = line.indexOf('=');
        if (i <= 0) continue;
        final k = line.substring(0, i).trim();
        final v = line.substring(i + 1).trim();
        if (k == 'tool') {
          tools.add(v);
        } else {
          facts[k] = v;
        }
      }
    } catch (_) {}

    final b = StringBuffer()
      ..writeln('## Where you are running (written by Mark at engine start)')
      ..writeln('- Ubuntu userland inside **proot** on an Android phone, not a VM, server or container.')
      ..writeln(
        '- OS: ${facts['os'] ?? 'Ubuntu'} · arch: ${facts['arch'] ?? 'aarch64'} · '
        'Android kernel: ${facts['kernel'] ?? 'unknown'} · Android: ${Platform.operatingSystemVersion}',
      )
      ..writeln(
        '- CPU cores: ${Platform.numberOfProcessors} · free space in /root: ${facts['free'] ?? 'unknown'}. '
        'Live load and battery: `cat ~/.mui/device.json`.',
      )
      ..writeln('- You are already root (fake root via proot). Never use `sudo`.')
      ..writeln(
        '- No systemd, no `service`/`systemctl`, no Docker, no kernel modules, no raw sockets. '
        'Use ports above 1024. Start servers with the `start_server` tool.',
      )
      ..writeln(
        '- Work in `/root` or `/root/projects/<name>`. `/root/storage` is the phone\'s shared storage (FUSE): '
        'no symlinks, no chmod, very slow for git and node_modules. Copy files out of it before working on them.',
      )
      ..writeln(
        '- There is NO terminal behind your commands. Anything that asks a question fails at once '
        '(GIT_TERMINAL_PROMPT=0, DEBIAN_FRONTEND=noninteractive, CI=1 are set).',
      )
      ..writeln(
        '- Your bash tool kills a command after ${bashTimeoutMs ~/ 1000} s unless you pass a longer `timeout`. '
        'Mark also watches every command: one that prints nothing for a long time is stopped and you get a '
        '`[Mark watchdog]` message with the process list. Read it, explain the cause to the user in one or two lines, '
        'then continue differently. Never rerun the same command unchanged.',
      );
    if (tools.isNotEmpty) {
      b.writeln('- Tools: ${tools.join(' · ')}');
    }
    return b.toString();
  }

  /// Writes the environment section to `~/.mui/environment.md` and returns it.
  static Future<String> write(LinuxEnvironment env) async {
    final text = await describe(env);
    try {
      final f = File('${env.homePath}/.mui/environment.md');
      await f.parent.create(recursive: true);
      await f.writeAsString(text);
    } catch (_) {}
    return text;
  }
}
