import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/engine/tools/builtin_tools.dart';
import 'package:termoox/engine/tools/command_runner.dart';
import 'package:termoox/engine/tools/extra_tools.dart';
import 'package:termoox/engine/tools/tool.dart';

void main() {
  late Directory tmp;
  late ToolContext ctx;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('mark_extra_');
    ctx = ToolContext(workspaceDir: tmp.path, runner: NativeCommandRunner());
  });
  tearDown(() async => tmp.delete(recursive: true));

  group('apply_patch', () {
    test('modify + create + delete', () async {
      await File('${tmp.path}/a.txt').writeAsString('one\ntwo\nthree');
      await File('${tmp.path}/gone.txt').writeAsString('x');
      final r = await ApplyPatchTool().execute({
        'patch': '''
--- a/a.txt
+++ b/a.txt
@@ -1,3 +1,3 @@
 one
-two
+TWO
 three
--- /dev/null
+++ b/b.txt
@@ -0,0 +1,1 @@
+hello
--- a/gone.txt
+++ /dev/null
@@ -1,1 +0,0 @@
-x
''',
      }, ctx);
      expect(r.ok, isTrue, reason: r.error);
      expect(await File('${tmp.path}/a.txt').readAsString(), 'one\nTWO\nthree');
      expect(await File('${tmp.path}/b.txt').readAsString(), 'hello');
      expect(await File('${tmp.path}/gone.txt').exists(), isFalse);
    });

    test('context na mile to file nahi badalti', () async {
      await File('${tmp.path}/a.txt').writeAsString('one\ntwo');
      final r = await ApplyPatchTool().execute({
        'patch': '''
--- a/a.txt
+++ b/a.txt
@@ -1,1 +1,1 @@
-nope
+yes
''',
      }, ctx);
      expect(r.ok, isFalse);
      expect(await File('${tmp.path}/a.txt').readAsString(), 'one\ntwo');
    });

    test('workspace se bahar path reject', () async {
      final r = await ApplyPatchTool().execute({
        'patch': '''
--- /dev/null
+++ b/../evil.txt
@@ -0,0 +1,1 @@
+x
''',
      }, ctx);
      expect(r.ok, isFalse);
    });
  });

  group('web tools', () {
    test('htmlToText tags hatata hai', () {
      expect(
        WebFetchTool.htmlToText('<p>Hello <b>world</b></p><script>x</script>'),
        'Hello world',
      );
    });

    test('DDG lite parse', () {
      const html = """
<a href='//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com' class='result-link'>Example</a>
<td class='result-snippet'>A snippet</td>
""";
      final r = WebSearchTool.parseLiteResults(html);
      expect(r.single, contains('Example'));
      expect(r.single, contains('https://example.com'));
      expect(r.single, contains('A snippet'));
    });

    test('ghalat URL reject', () async {
      final r = await WebFetchTool().execute({
        'url': 'file:///etc/passwd',
      }, ctx);
      expect(r.ok, isFalse);
    });
  });

  test('defaultTools me naye tools hain, subagent ko bhi milte hain', () {
    final names = defaultTools().map((t) => t.name).toSet();
    expect(names, containsAll(['apply_patch', 'web_fetch', 'web_search']));
    final sub = subagentTools().map((t) => t.name).toSet();
    expect(sub, containsAll(['apply_patch', 'web_fetch', 'web_search']));
  });
}
