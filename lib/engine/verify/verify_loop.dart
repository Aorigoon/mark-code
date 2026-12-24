/// Verify loop — "loops ko baar-baar check karta rahe".
///
/// Agent ke har change ke baad checks chalte hain (analyze, test, build).
/// Fail ho to failure report agent ko wapas jati hai, wo fix karta hai,
/// aur loop dobara chalta hai — jab tak sab pass na hon ya
/// [maxAttempts] khatam na hon.
///
/// Kaam tab khatam hota hai jab checks pass hon. Pehle nahi.
///
/// Ye engine chalata hai, model nahi: AgentLoop done se pehle gate
/// par aur AppBuilder build ke baad. Model ke "test pass hai" kehne
/// par bharosa nahi — command asal me yahan chalti hai.
library;

import 'dart:convert';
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

  const VerifyLoop({required this.checks, this.maxAttempts = 3, this.onCheck});

  /// Ek dafa saare checks chalata hai. Khud fix nahi karta, sirf
  /// report karta hai — fix round caller (AgentLoop/AppBuilder)
  /// chalata hai. Check throw kare to wo fail hai, crash nahi.
  /// Koi check hi na ho to pass NAHI — khaali verify jhoot hai.
  Future<VerifyReport> runOnce(ToolContext ctx, {int attempt = 1}) async {
    if (checks.isEmpty) {
      return VerifyReport(
        passed: false,
        attempts: attempt,
        lastOutcomes: const [
          VerifyOutcome(
            passed: false,
            summary: 'koi verify check nahi chala (toolchain nahi mila)',
          ),
        ],
      );
    }
    final outcomes = <VerifyOutcome>[];
    for (final check in checks) {
      VerifyOutcome outcome;
      try {
        outcome = await check.run(ctx);
      } catch (e) {
        outcome = VerifyOutcome(
          passed: false,
          summary: '${check.name} chal hi nahi saka',
          details: '$e',
        );
      }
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

/// Workspace dekh kar asal checks chuno — engine ka faisla, model ka
/// nahi. Toolchain na mile to khaali list (caller saaf batayega ke
/// verify nahi ho saka; file-maujoodgi ko test pass nahi kehte).
/// Sirf wahi command jo project type se pakki ho: pubspec par
/// flutter/dart analyze (+ test/ ho to test), package.json par
/// maujood script hi (test pehle, warna build).
Future<List<VerifyCheck>> detectVerifyChecks(ToolContext ctx) async {
  Future<bool> hasTool(String name) async {
    try {
      final res = await ctx.runner.run(
        'which $name',
        cwd: ctx.workspaceDir,
        timeout: const Duration(seconds: 15),
      );
      return res.ok;
    } catch (_) {
      return false;
    }
  }

  Future<bool> exists(String rel) => File('${ctx.workspaceDir}/$rel').exists();
  final hasTests = await Directory('${ctx.workspaceDir}/test').exists();

  if (await exists('pubspec.yaml')) {
    if (await hasTool('flutter')) {
      return [FlutterChecks.analyze, if (hasTests) FlutterChecks.test];
    }
    if (await hasTool('dart')) {
      return [
        const ShellCheck('analyze', 'dart analyze'),
        if (hasTests) const ShellCheck('test', 'dart test'),
      ];
    }
    return const [];
  }
  if (await exists('package.json') && await hasTool('npm')) {
    try {
      final json = jsonDecode(
        await File('${ctx.workspaceDir}/package.json').readAsString(),
      );
      final scripts = json is Map ? json['scripts'] : null;
      if (scripts is Map) {
        if (scripts.containsKey('test')) {
          return const [ShellCheck('test', 'npm test')];
        }
        if (scripts.containsKey('build')) {
          return const [ShellCheck('build', 'npm run build')];
        }
      }
    } catch (_) {
      // package.json parha nahi gaya — andaze par command nahi.
    }
  }
  return const [];
}
