import 'dart:io';

/// Built-in slash commands shown under + > Customize, written to
/// `~/.config/opencode/commands/` (https://opencode.ai/docs/commands/).
/// `$ARGUMENTS` is whatever the user types after the command.
/// Names must not match a skill name (skills are hidden from that list).
class MarkCommands {
  MarkCommands._();

  static const dir = '.config/opencode/commands';

  static const files = <String, (String, String)>{
    'explain': ('Explain a file, code or error in simple words', r'''
Explain $ARGUMENTS in simple, clear words. If it is a file or folder, read it
first. Start with what it does in one or two lines, then the important parts.
Use short examples when they help. Do not change any files.
'''),
    'fix': ('Find the real cause of an error and fix it', r'''
Find and fix this problem: $ARGUMENTS
Reproduce it first (run the failing command or read the error), find the root
cause, make the smallest correct change, then run it again to prove it works.
If no problem is given, run the project and fix the first error you find.
'''),
    'test': ('Write and run tests for this project', r'''
Add focused tests for $ARGUMENTS (or the most important untested code if
nothing is named). Use the project's existing test framework. Run the tests,
fix failures, and report what is covered.
'''),
    'run': ('Start this project and show the preview', r'''
Find how this project runs (package.json, pubspec.yaml, requirements, README),
install what is missing, and start it. Start servers with the start_server tool
bound to 127.0.0.1, never in the foreground. $ARGUMENTS
'''),
    'build-apk': ('Build an Android APK of this Flutter project', r'''
Build a release APK of the Flutter project in the current directory
(flutter pub get, then flutter build apk --release). Fix build errors as they
come. When it is done, send the APK to the user with the send_file tool.
$ARGUMENTS
'''),
    'commit': ('Check the changes and commit them with a clear message', r'''
Run git status and git diff, check the changes for mistakes or secrets, then
commit them with a short, clear message that says what changed and why.
Do not push unless asked. $ARGUMENTS
'''),
    'optimize': ('Make code faster and cleaner without changing what it does', r'''
Improve $ARGUMENTS (or the main code if nothing is named): remove dead code
and duplication, simplify, and fix slow parts. Keep the behaviour the same and
run the project or tests after the changes.
'''),
    'security': ('Check the project for security problems', r'''
Review this project for security problems: leaked keys or passwords, unsafe
input handling, open ports, outdated packages with known issues. List each
problem with where it is and how to fix it, most serious first. $ARGUMENTS
'''),
    'readme': ('Write or update the README for this project', r'''
Read the project and write a clear README.md: what it is, how to install, how
to run, and how to build. Keep it short and correct. $ARGUMENTS
'''),
    'summarize': ('Summarize this chat so far', r'''
Summarize this conversation: the goal, what was done, decisions made, and what
is still left to do. Short bullet points. $ARGUMENTS
'''),
    'translate': ('Translate text to English or Urdu', r'''
Translate this text. If it is in English, translate it to Urdu; otherwise to
English. Keep the meaning and tone, and reply with only the translation:
$ARGUMENTS
'''),
  };

  static Future<void> write(String homePath) async {
    final d = Directory('$homePath/$dir');
    await d.create(recursive: true);
    for (final e in files.entries) {
      final (desc, body) = e.value;
      await File('${d.path}/${e.key}.md').writeAsString('---\ndescription: $desc\n---\n$body');
    }
  }
}
