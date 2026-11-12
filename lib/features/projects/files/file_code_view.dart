import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../agent/widgets/markdown_text.dart' show ChatCodeStyle;
import '../project_service.dart' show formatBytes;
import 'file_icons.dart';
import 'syntax_highlight.dart';

/// Read-only view of one project file, shown in place on the files page:
/// the file name (with a Copy icon), then the code full-width like a plain
/// page: line-number gutter, wrapped lines, chat syntax colours. Images
/// preview inline.
class FileCodeView extends StatefulWidget {
  /// Absolute host (Android) path.
  final String path;

  /// Path relative to the project, shown under the name.
  final String? relative;

  /// Back to the file tree (the shell's top-left back arrow calls it; the
  /// view itself has no back control).
  final VoidCallback? onBack;

  const FileCodeView({super.key, required this.path, this.onBack, this.relative});

  @override
  State<FileCodeView> createState() => _FileCodeViewState();
}

sealed class _Content {}

class _Text extends _Content {
  final String text;
  final bool truncated;
  _Text(this.text, this.truncated);
}

class _Image extends _Content {}

class _Binary extends _Content {}

class _Missing extends _Content {
  final String why;
  _Missing(this.why);
}

class _FileCodeViewState extends State<FileCodeView> {
  static const _maxBytes = 1024 * 1024;
  static const _maxHighlight = 200 * 1024;

  late final Future<_Content> _content = _load();
  int _size = 0;

  String get _name => widget.path.split('/').last;

  Future<_Content> _load() async {
    final f = File(widget.path);
    if (!await f.exists()) return _Missing('This file no longer exists.');
    _size = await f.length();
    if (isImageFile(_name)) return _Image();
    final raf = await f.open();
    try {
      final bytes = await raf.read(_size > _maxBytes ? _maxBytes : _size);
      final head = bytes.length > 8000 ? bytes.sublist(0, 8000) : bytes;
      if (head.contains(0)) return _Binary();
      return _Text(utf8.decode(bytes, allowMalformed: true), _size > _maxBytes);
    } finally {
      await raf.close();
    }
  }

  // Highlighted code split into lines, built once per loaded text.
  String? _linesFor;
  List<List<TextSpan>> _lines = const [];

  List<List<TextSpan>> _linesOf(String text, TextStyle base) {
    if (identical(_linesFor, text)) return _lines;
    final spans = text.length <= _maxHighlight
        ? SyntaxHighlighter.highlight(text, _name, base)
        : [TextSpan(text: text, style: base)];
    final out = <List<TextSpan>>[<TextSpan>[]];
    for (final sp in spans) {
      final parts = (sp.text ?? '').split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (i > 0) out.add(<TextSpan>[]);
        final t = parts[i].replaceAll('\t', '    ');
        if (t.isNotEmpty) out.last.add(TextSpan(text: t, style: sp.style));
      }
    }
    // A trailing newline doesn't make an extra visible line.
    if (out.length > 1 && out.last.isEmpty) out.removeLast();
    _linesFor = text;
    _lines = out;
    return out;
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Copied')));
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return FutureBuilder<_Content>(
      future: _content,
      builder: (context, snap) {
        final c = snap.data;
        final sub = [if (widget.relative != null) widget.relative!, if (_size > 0) formatBytes(_size)].join('  ·  ');
        final copyText = c is _Text ? c.text : null;
        final header = <Widget>[
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Text(_name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      letterSpacing: -0.4,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary)),
            ),
            if (copyText != null)
              IconButton(
                onPressed: () => _copy(copyText),
                tooltip: 'Copy',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: AppColors.textSecondary,
                icon: const Icon(Icons.copy_rounded),
              ),
          ]),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
            ),
          if (c is _Text && c.truncated)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Showing the first 1 MB of this file.',
                  style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
            ),
          const SizedBox(height: 14),
        ];

        final Widget body = switch (c) {
          null => const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            ),
          _Missing(:final why) => SliverToBoxAdapter(child: _Note(text: why)),
          _Binary() => SliverToBoxAdapter(
              child: _Note(text: 'Binary file (${formatBytes(_size)}). It can\'t be shown as text.')),
          _Image() => SliverToBoxAdapter(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ChatCodeStyle.radius),
                child: InteractiveViewer(
                  maxScale: 6,
                  child: Image.file(File(widget.path),
                      errorBuilder: (_, _, _) => const _Note(text: 'Could not show this image.')),
                ),
              ),
            ),
          _Text(:final text) => _codeSliver(context, text),
        };

        return CustomScrollView(slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(24, top + 4, 16, 0),
            sliver: SliverList.list(children: header),
          ),
          SliverPadding(padding: const EdgeInsets.fromLTRB(12, 0, 16, 48), sliver: body),
        ]);
      },
    );
  }

  /// The code as a plain page: one lazily built row per source line, a narrow
  /// line-number gutter, and long lines wrapped to the screen width (the
  /// number sits on a line's first visual row only).
  Widget _codeSliver(BuildContext context, String text) {
    final base = ChatCodeStyle.text().copyWith(height: 1.5);
    final lines = _linesOf(text, base);
    final numStyle = base.copyWith(color: AppColors.textTertiary.withValues(alpha: 0.7), fontSize: 11.5);
    final digits = '${lines.length}'.length;
    final tp = TextPainter(
      text: TextSpan(text: '0' * digits, style: numStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final gutter = tp.width + 18;
    tp.dispose();
    return SliverList.builder(
      itemCount: lines.length,
      itemBuilder: (context, i) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: gutter,
          child: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Text('${i + 1}',
                textAlign: TextAlign.right,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: numStyle.copyWith(height: 1.5 * 13 / 11.5)),
          ),
        ),
        Expanded(
          child: Text.rich(TextSpan(children: lines[i]), style: base, softWrap: true),
        ),
      ]),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note({required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Text(text, style: TextStyle(fontSize: 14.5, color: AppColors.textSecondary, height: 1.4)),
      );
}
