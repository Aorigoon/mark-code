import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'bootstrap_service.dart';

class ProotResult {
  final int exitCode;
  final String output;
  const ProotResult(this.exitCode, this.output);
  bool get ok => exitCode == 0;
}

/// Shared proot invocation used by the terminal PTY, the OpenCode server and
/// one-shot helper commands (gh, wrangler, ...). Keeping it in one place means
/// every process sees the exact same Linux environment.
class ProotRunner {
  ProotRunner._();

  /// Extra PATH entries where installers drop binaries (opencode, npm -g, bun).
  static const userPath =
      r'export PATH="$HOME/.opencode/bin:$HOME/.local/bin:$HOME/.bun/bin:$HOME/bin:/usr/local/bin:$PATH"; ';

  static Map<String, String> environment(LinuxEnvironment env, {String term = 'xterm-256color'}) {
    if (env.isDesktop) {
      return {...Platform.environment, 'TERM': term, 'HOME': env.homePath};
    }
    final binDir = env.binDir;
    return {
      'TERM': term,
      'PATH': '/usr/local/bin:/bin:/usr/bin:/sbin:/usr/sbin',
      'HOME': '/root',
      'LANG': 'en_US.UTF-8',
      'PAGER': 'cat',
      'PROOT_TMP_DIR': env.rootfsPath,
      'TMPDIR': '/tmp',
      'PROOT_NO_SECCOMP': '1',
      'PROOT_LOADER': '$binDir/loader',
      'PROOT_LOADER_32': '$binDir/loader32',
      'LD_LIBRARY_PATH': binDir,
    };
  }

  /// proot flags up to (not including) the program to run.
  static List<String> baseArgs(LinuxEnvironment env, {bool killOnExit = false}) => [
        if (killOnExit) '--kill-on-exit',
        '--link2symlink', '-0', '-r', env.rootfsPath,
        '-b', '/dev', '-b', '/proc', '-b', '/sys',
        '-b', '/storage/emulated/0:/root/storage',
        '-w', '/root',
      ];

  /// Starts `bash -lc <command>` inside the rootfs as a plain (non-PTY) process.
  static Future<Process> start(LinuxEnvironment env, String command, {Map<String, String>? extraEnv}) {
    if (env.isDesktop) {
      // Desktop: asal shell, asal tools, asal HOME.
      return Process.start(
        Platform.isWindows ? 'cmd.exe' : '/bin/bash',
        Platform.isWindows ? ['/c', command] : ['-lc', '$userPath$command'],
        environment: {...environment(env, term: 'dumb'), ...?extraEnv},
        workingDirectory: env.homePath,
      );
    }
    return Process.start(
      env.prootPath,
      [...baseArgs(env, killOnExit: true), '/bin/bash', '-lc', '$userPath$command'],
      environment: {...environment(env, term: 'dumb'), ...?extraEnv},
      workingDirectory: env.rootfsPath,
    );
  }

  /// Runs a command to completion, streaming each output line to [onLine].
  static Future<ProotResult> run(
    LinuxEnvironment env,
    String command, {
    void Function(String line)? onLine,
    Duration timeout = const Duration(minutes: 10),
    Map<String, String>? extraEnv,
  }) async {
    final process = await start(env, command, extraEnv: extraEnv);
    final out = StringBuffer();
    void pipe(Stream<List<int>> s) => s
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
          out.writeln(line);
          onLine?.call(line);
        });
    pipe(process.stdout);
    pipe(process.stderr);
    final code = await process.exitCode.timeout(timeout, onTimeout: () {
      process.kill();
      return -1;
    });
    return ProotResult(code, out.toString());
  }

  /// Maps a path inside the rootfs (e.g. `/root/app.apk`) to the host path.
  static String hostPath(LinuxEnvironment env, String guestPath) {
    if (env.isDesktop) {
      // Guest '/root/...' asal HOME me map hota hai; baaqi absolute
      // path asal hi rehta hai.
      if (guestPath == '/root') return env.homePath;
      if (guestPath.startsWith('/root/')) {
        return '${env.homePath}${guestPath.substring(5)}';
      }
      if (guestPath.startsWith('~/')) {
        return '${env.homePath}/${guestPath.substring(2)}';
      }
      return guestPath.startsWith('/')
          ? guestPath
          : '${env.homePath}/$guestPath';
    }
    if (guestPath.startsWith('/root/storage/')) {
      return guestPath.replaceFirst('/root/storage', '/storage/emulated/0');
    }
    if (guestPath.startsWith('~/')) guestPath = '/root/${guestPath.substring(2)}';
    return '${env.rootfsPath}${guestPath.startsWith('/') ? '' : '/root/'}$guestPath';
  }
}
