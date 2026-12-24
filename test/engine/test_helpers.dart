/// Engine tests ke shared helpers.
library;

import 'dart:io';

/// Asal `dart` binary ka path — flutter test me
/// [Platform.resolvedExecutable] flutter_tester hota hai, jo .dart
/// script nahi chala sakta. Fake MCP/LSP server scripts ke liye
/// dart-sdk wala binary dhoondho.
String dartExecutable() {
  final fromEnv = Platform.environment['DART_SDK'];
  if (fromEnv != null && File('$fromEnv/bin/dart').existsSync()) {
    return '$fromEnv/bin/dart';
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 10; i++) {
    for (final rel in ['dart-sdk/bin/dart', 'cache/dart-sdk/bin/dart']) {
      final candidate = '${dir.path}/$rel';
      if (File(candidate).existsSync()) return candidate;
    }
    dir = dir.parent;
  }
  return 'dart';
}
