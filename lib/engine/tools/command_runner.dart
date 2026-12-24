/// Command execution — platform se alag.
///
/// Mobile par shell commands proot Linux ke andar chalte hain, desktop
/// par seedha OS par. Engine sirf [CommandRunner] interface janta hai;
/// app layer sahi implementation deti hai.
library;

import 'dart:async';
import 'dart:io';

class CommandResult {
  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;

  const CommandResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
    this.timedOut = false,
  });

  bool get ok => exitCode == 0 && !timedOut;
}

abstract class CommandRunner {
  Future<CommandResult> run(
    String command, {
    String? cwd,
    Duration timeout = const Duration(seconds: 120),
    Map<String, String>? env,
  });
}

/// Desktop / seedha OS — `dart:io Process` se.
class NativeCommandRunner implements CommandRunner {
  @override
  Future<CommandResult> run(
    String command, {
    String? cwd,
    Duration timeout = const Duration(seconds: 120),
    Map<String, String>? env,
  }) async {
    final shell = Platform.isWindows ? 'cmd.exe' : '/bin/sh';
    final args = Platform.isWindows ? ['/c', command] : ['-c', command];
    try {
      final proc = await Process.start(
        shell,
        args,
        workingDirectory: cwd,
        environment: env,
        runInShell: false,
      );
      final outBuf = StringBuffer();
      final errBuf = StringBuffer();
      proc.stdout.listen((d) => outBuf.write(String.fromCharCodes(d)));
      proc.stderr.listen((d) => errBuf.write(String.fromCharCodes(d)));
      final code = await proc.exitCode.timeout(
        timeout,
        onTimeout: () {
          proc.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      // Streams ke flush ka thoda wait.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return CommandResult(
        exitCode: code,
        stdout: outBuf.toString(),
        stderr: errBuf.toString(),
        timedOut: code == -1,
      );
    } on TimeoutException {
      return const CommandResult(
        exitCode: -1,
        stdout: '',
        stderr: 'Command timeout.',
        timedOut: true,
      );
    } catch (e) {
      return CommandResult(
        exitCode: -1,
        stdout: '',
        stderr: 'Command start nahi hui: $e',
      );
    }
  }
}
