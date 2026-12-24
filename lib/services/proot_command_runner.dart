/// Mobile command runner — shell commands proot Linux ke andar chalte hain.
///
/// Engine file tools host paths par kaam karte hain (rootfs ki asal
/// location), lekin commands guest paths par chalte hain — is liye
/// `cwd` ko host se guest me badla jata hai (rootfs prefix hata kar).
library;

import '../engine/tools/command_runner.dart';
import 'bootstrap_service.dart';
import 'proot_runner.dart';

class ProotCommandRunner implements CommandRunner {
  @override
  Future<CommandResult> run(
    String command, {
    String? cwd,
    Duration timeout = const Duration(seconds: 120),
    Map<String, String>? env,
  }) async {
    final linuxEnv = await BootstrapService.bootstrap();
    if (linuxEnv.isDesktop) {
      return NativeCommandRunner().run(
        command,
        cwd: cwd,
        timeout: timeout,
        env: env,
      );
    }
    var full = command;
    if (cwd != null && cwd.isNotEmpty) {
      final guestCwd = _guestPath(linuxEnv, cwd);
      full = 'cd ${_quote(guestCwd)} && $command';
    }
    final r = await ProotRunner.run(
      linuxEnv,
      full,
      timeout: timeout,
      extraEnv: env,
    );
    // Proot stdout+stderr mila kar deta hai.
    return CommandResult(
      exitCode: r.exitCode,
      stdout: r.output,
      stderr: '',
      timedOut: r.exitCode == -1,
    );
  }

  String _guestPath(LinuxEnvironment env, String hostPath) {
    final root = env.rootfsPath;
    if (hostPath.startsWith(root)) {
      final rest = hostPath.substring(root.length);
      return rest.isEmpty ? '/' : rest;
    }
    return '/root';
  }

  String _quote(String s) => "'${s.replaceAll("'", "'\\''")}'";
}
