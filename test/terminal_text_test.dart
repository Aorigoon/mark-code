import 'package:flutter_test/flutter_test.dart';
import 'package:termoox/utils/terminal_text.dart';

void main() {
  test('extractLinks finds unique urls and trims trailing punctuation', () {
    const text = 'Open https://example.com/login. or http://localhost:5173) again https://example.com/login.';
    expect(extractLinks(text), ['https://example.com/login', 'http://localhost:5173']);
  });

  test('stripAnsi removes color codes', () {
    expect(stripAnsi('\x1B[1;32mhello\x1B[0m'), 'hello');
  });
}
