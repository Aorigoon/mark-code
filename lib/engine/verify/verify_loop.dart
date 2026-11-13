/// Verify loop — "loops ko baar-baar check karta rahe".
///
/// Agent ke har change ke baad checks chalte hain (analyze, test, build).
/// Fail ho to failure report agent ko wapas jati hai, wo fix karta hai,
/// aur loop dobara chalta hai — jab tak sab pass na hon ya
/// [maxAttempts] khatam na hon.
///
/// Kaam tab khatam hota hai jab checks pass hon. Pehle nahi.
library;

import 'dart:io';

import '../tools/tool.dart';

class VerifyOutcome {
  final bool passed;
  final String summary;
  final String details;
  const VerifyOutcome({
    required this.passed,
    required this.summary,
    this.details = '',
  });
}

abstract class VerifyCheck {
  String get name;
  Future<VerifyOutcome> run(ToolContext ctx);
}

/// Koi bhi shell command ek check hai (exit 0 = pass).
class ShellCheck implements VerifyCheck {
  @override
  final String name;
  final String command;
  final Duration timeout;

  const ShellCheck(
    this.name,
    this.command, {
    this.timeout = const Duration(minutes: 5),
  });

  @override
  Future<VerifyOutcome> run(ToolContext ctx) async {
    final res = await ctx.runner.run(
      command,
      cwd: ctx.workspaceDir,
      timeout: timeout,
    );
    final tail = _tail('${res.stdout}\n${res.stderr}', 4000);
    return VerifyOutcome(
      passed: res.ok,
      summary: res.ok ? '$name pass' : '$name FAIL (exit ${res.exitCode})',
      details: tail,
    );
  }

  String _tail(String text, int max) =>
      text.length <= max ? text : '…${text.substring(text.length - max)}';
}

/// File maujood hai ya nahi — toolchain na ho to yehi verify hai
/// (phone par flutter/node aksar installed nahi hote).
class FileExistsCheck implements VerifyCheck {
  @override
  final String name;
  final String relativePath;

  const FileExistsCheck(this.name, this.relativePath);

  @override
  Future<VerifyOutcome> run(ToolContext ctx) async {
    final file = File('${ctx.workspaceDir}/$relativePath');
    final ok = await file.exists();
    return VerifyOutcome(
      passed: ok,
      summary: ok ? '$name maujood hai' : '$name NAHI mila ($relativePath)',
    );
  }
}

/// Flutter/Dart ke tayyar checks.
class FlutterChecks {
  static const analyze = ShellCheck(
    'analyze',
    'flutter analyze --no-fatal-infos --no-fatal-warnings',
  );
  static const test = ShellCheck('test', 'flutter test');
  static const buildDebugApk = ShellCheck(
    'build',
    'flutter build apk --debug',
    timeout: Duration(minutes: 10),
  );
  static const buildWeb = ShellCheck(
    'build-web',
    'flutter build web',
    timeout: Duration(minutes: 10),
  );
}

class VerifyReport {
  final bool passed;
  final int attempts;
  final List<VerifyOutcome> lastOutcomes;

  const VerifyReport({
    required this.passed,
    required this.attempts,
    required this.lastOutcomes,
  });

  /// Agent ko wapas bhejne wala failure text.
  String get failureReport {
    final failed = lastOutcomes.where((o) => !o.passed).toList();
    if (failed.isEmpty) return 'Sab checks pass hain.';
    final b = StringBuffer('Verify fail hui. Ye theek karo:\n');
    for (final f in failed) {
      b.writeln('## ${f.summary}');
      if (f.details.isNotEmpty) b.writeln(f.details);
    }
    return b.toString();
  }
}

class VerifyLoop {
  final List<VerifyCheck> checks;
  final int maxAttempts;
  final void Function(int attempt, VerifyOutcome outcome)? onCheck;

  const VerifyLoop({
    required this.checks,
    this.maxAttempts = 3,
    this.onCheck,
  });

  /// Ek dafa saare checks chalata hai. Agent isko fix ke baad dobara
  /// chalata hai — [run] khud fix nahi karta, sirf report karta hai.
  Future<VerifyReport> runOnce(ToolContext ctx, {int attempt = 1}) async {
    final outcomes = <VerifyOutcome>[];
    for (final check in checks) {
      final outcome = await check.run(ctx);
      outcomes.add(outcome);
      onCheck?.call(attempt, outcome);
    }
    return VerifyReport(
      passed: outcomes.every((o) => o.passed),
      attempts: attempt,
      lastOutcomes: outcomes,
    );
  }
}
