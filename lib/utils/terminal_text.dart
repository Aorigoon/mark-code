import '../models/pty_session.dart';

final _ansiPattern = RegExp(r'\x1b(?:[@-Z\\\-_]|\[[0-?]*[ -/]*[@-~]|][^\x07]*\x07)');
final _urlPattern = RegExp(r'https?://[^\s]+');
final _trailingPunctuation = RegExp(r'[.,;:!?)>]+$');

String stripAnsi(String text) => text.replaceAll(_ansiPattern, '');

/// Clean text of the whole terminal buffer, falling back to the raw output log.
String terminalText(PtySession session) {
  try {
    return session.terminal.buffer.getText();
  } catch (_) {
    return stripAnsi(session.sessionText);
  }
}

List<String> extractLinks(String cleanText) {
  return _urlPattern
      .allMatches(cleanText)
      .map((m) => m.group(0)!.replaceAll(_trailingPunctuation, ''))
      .where((url) => url.length > 10)
      .toSet()
      .toList();
}
