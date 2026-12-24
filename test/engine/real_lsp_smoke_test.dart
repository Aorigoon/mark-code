/// Asal `dart language-server` ke saath LSP tool ka smoke test
/// (fake server wale tests lsp_codesearch_test.dart me hain).
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/tools/command_runner.dart';
import 'package:termoox/engine/tools/lsp_tool.dart';
import 'package:termoox/engine/tools/tool.dart';

import 'test_helpers.dart';

void main() {
  test('real dart language-server: documentSymbol + hover', () async {
    final dir = await Directory.systemTemp.createTemp('mark-real-lsp-');
    try {
      await Directory('${dir.path}/lib').create(recursive: true);
      await File(
        '${dir.path}/pubspec.yaml',
      ).writeAsString('name: smoke\nenvironment:\n  sdk: ">=3.0.0 <4.0.0"\n');
      await File('${dir.path}/lib/main.dart').writeAsString(
        'class Greeter {\n'
        '  String greet() => "hi";\n'
        '}\n'
        '\n'
        'void main() {\n'
        '  print(Greeter().greet());\n'
        '}\n',
      );
      final dart = dartExecutable();
      final ctx = ToolContext(
        workspaceDir: dir.path,
        runner: NativeCommandRunner(),
        processStarter: (command, {cwd, env}) => Process.start(
          dart,
          command.skip(1).toList(),
          workingDirectory: dir.path,
        ),
      );
      final symbols = await LspTool().execute({
        'operation': 'documentSymbol',
        'file_path': 'lib/main.dart',
      }, ctx);
      expect(symbols.ok, isTrue, reason: symbols.asMessage);
      expect(symbols.output, contains('Greeter'));

      final def = await LspTool().execute({
        'operation': 'goToDefinition',
        'file_path': 'lib/main.dart',
        'line': 6,
        'character': 20,
      }, ctx);
      expect(def.ok, isTrue, reason: def.asMessage);
      expect(def.output, contains('lib/main.dart:2'));
    } finally {
      await LspTool.closeAll();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
