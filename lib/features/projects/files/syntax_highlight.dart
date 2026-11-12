import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'file_icons.dart';

/// A small, monochrome-friendly highlighter: comments are dim and italic,
/// strings softer, keywords bold, numbers slightly dimmed. Not a parser;
/// good enough to make code easy to scan.
class SyntaxHighlighter {
  SyntaxHighlighter._();

  static const _keywords = {
    'abstract', 'as', 'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue', 'def', 'default',
    'del', 'do', 'elif', 'else', 'enum', 'export', 'extends', 'false', 'final', 'finally', 'fn', 'for', 'from',
    'func', 'function', 'fun', 'if', 'impl', 'implements', 'import', 'in', 'interface', 'is', 'lambda', 'late',
    'let', 'match', 'mixin', 'mut', 'new', 'nil', 'none', 'None', 'not', 'null', 'object', 'of', 'override',
    'package', 'pass', 'private', 'protected', 'pub', 'public', 'raise', 'required', 'return', 'self', 'static',
    'struct', 'super', 'switch', 'this', 'throw', 'throws', 'trait', 'true', 'True', 'False', 'try', 'type',
    'typeof', 'use', 'val', 'var', 'void', 'when', 'while', 'with', 'yield', 'and', 'or', 'echo', 'then',
    'fi', 'esac', 'done', 'local', 'readonly', 'int', 'double', 'String', 'bool', 'char', 'float', 'long',
  };

  static final _token = RegExp(
    r'(/\*[\s\S]*?\*/)' // block comment
    r'|(//[^\n]*)' // line comment
    r'|(#[^\n]*)' // hash comment (filtered by language below)
    r'|("""[\s\S]*?"""|' "'''" r"[\s\S]*?'''" r'|"(?:\\.|[^"\\\n])*"|' r"'(?:\\.|[^'\\\n])*'" r'|`(?:\\.|[^`\\])*`)' // strings
    r'|(\b\d+(?:\.\d+)?\b)' // numbers
    r'|([A-Za-z_][A-Za-z0-9_]*)', // words
  );

  static const _hashComments = {'py', 'sh', 'bash', 'zsh', 'rb', 'yaml', 'yml', 'toml', 'ini', 'conf', 'env', 'r', 'pl', 'dockerfile'};
  static const _slashComments = {
    'dart', 'js', 'mjs', 'cjs', 'jsx', 'ts', 'tsx', 'java', 'kt', 'swift', 'go', 'rs', 'c', 'h', 'cpp', 'cc', 'cs', 'php',
    'css', 'scss', 'less', 'gradle', 'json',
  };
  static const _plain = {'md', 'markdown', 'txt', 'rst', 'csv', 'log', ''};

  static bool supports(String name) => !_plain.contains(fileExt(name));

  /// Spans for [code] in a file called [name].
  static List<TextSpan> highlight(String code, String name, TextStyle base) {
    final ext = name.toLowerCase() == 'dockerfile' ? 'dockerfile' : fileExt(name);
    if (_plain.contains(ext)) return [TextSpan(text: code, style: base)];
    final hash = _hashComments.contains(ext);
    final slash = _slashComments.contains(ext) || !hash;
    final comment = base.copyWith(color: AppColors.textTertiary, fontStyle: FontStyle.italic);
    final string = base.copyWith(color: AppColors.textSecondary);
    final number = base.copyWith(color: AppColors.textPrimary.withValues(alpha: 0.75));
    final keyword = base.copyWith(fontWeight: FontWeight.w700);
    final out = <TextSpan>[];
    var last = 0;
    for (final m in _token.allMatches(code)) {
      TextStyle? style;
      if (m.group(1) != null || m.group(2) != null) {
        style = slash ? comment : null;
      } else if (m.group(3) != null) {
        style = hash ? comment : null;
      } else if (m.group(4) != null) {
        style = string;
      } else if (m.group(5) != null) {
        style = number;
      } else if (m.group(6) != null && _keywords.contains(m.group(6))) {
        style = keyword;
      }
      if (style == null) continue;
      if (m.start > last) out.add(TextSpan(text: code.substring(last, m.start), style: base));
      out.add(TextSpan(text: m.group(0), style: style));
      last = m.end;
    }
    if (last < code.length) out.add(TextSpan(text: code.substring(last), style: base));
    return out;
  }
}
