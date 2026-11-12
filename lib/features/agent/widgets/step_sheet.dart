import 'package:flutter/material.dart';

import '../../../core/brand.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../../services/opencode/models/models.dart';
import '../../projects/files/syntax_highlight.dart';
import '../state/agent_controller.dart';
import 'markdown_text.dart' show ChatCodeStyle;
import 'step_ui.dart';
import 'tool_call_card.dart' show toolIcon;

/// Opens one step (a command or another tool call) on its own page, shown
/// like a file in a project: the title and status on top, then the command
/// and its output as plain pages of code with line numbers. It updates live
/// while the step runs and has Stop in the top bar.
Future<void> showStepSheet(BuildContext context, OcToolPart part) => openStepPage(context, part);

Future<void> openStepPage(BuildContext context, OcToolPart part) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => StepPage(part: part)));

class StepPage extends StatefulWidget {
  final OcToolPart part;
  const StepPage({super.key, required this.part});

  @override
  State<StepPage> createState() => _StepPageState();
}

class _StepPageState extends State<StepPage> {
  final _scroll = ScrollController();

  /// Follows new output while the user is at the bottom.
  bool _follow = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final atEnd = _scroll.position.pixels >= _scroll.position.maxScrollExtent - 40;
      if (atEnd != _follow) _follow = atEnd;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  OcToolPart _latest() {
    final part = widget.part;
    final store = AgentController.instance.store;
    for (final e in store.messages(part.sessionId)) {
      if (e.info.id != part.messageId) continue;
      for (final p in e.parts) {
        if (p.id == part.id && p is OcToolPart) return p;
      }
    }
    return part;
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
  }

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    return ListenableBuilder(
      listenable: agent.store,
      builder: (context, _) {
        final p = _latest();
        final running = p.isActive;
        final isBash = p.tool == 'bash';
        final command = brandLog(isBash ? asString(p.input['command']) : describeInput(p.input));
        final output = brandLog(p.error ?? p.output ?? '');
        final took = p.start != null && p.end != null ? formatDuration(p.end!.difference(p.start!)) : null;
        final status = switch (p.status) {
          ToolStatus.pending || ToolStatus.running => 'Running',
          ToolStatus.completed => took == null ? 'Done' : 'Done in $took',
          ToolStatus.error => 'Failed',
        };
        final dot = running ? AppColors.warning : (p.status == ToolStatus.error ? AppColors.danger : AppColors.success);
        if (running && _follow) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
          });
        }
        // Same page as the rest of the app (chat background, glass back
        // button, big title that scrolls up into the bar).
        return SelectionArea(
          child: MuiPage(
            title: isBash ? 'Command' : p.tool,
            controller: _scroll,
            actions: [
              if (running)
                TextButton.icon(
                  onPressed: () => agent.abort(p.sessionId),
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  icon: const Icon(Icons.stop_circle_outlined, size: 20),
                  label: const Text('Stop'),
                ),
            ],
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 0, 16, 0),
                sliver: SliverList.list(
                  children: [
                    Row(
                      children: [
                        IconSquare(toolIcon(p.tool), size: 30),
                        const SizedBox(width: 10),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(status, style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
                        ),
                      ],
                    ),
                    if (!isBash) ...[
                      const SizedBox(height: 10),
                      Text(
                        stepTitle(p),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 17, height: 1.3, color: AppColors.textPrimary),
                      ),
                    ],
                    const SizedBox(height: 18),
                  ],
                ),
              ),
              if (command.isNotEmpty) ...[
                _SectionHead(label: isBash ? 'Command' : 'Details', onCopy: () => _copy(command)),
                _CodeLines(text: command, fileName: isBash ? 'command.sh' : 'input.json'),
                const SliverToBoxAdapter(child: SizedBox(height: 22)),
              ],
              if (output.isNotEmpty || running) ...[
                _SectionHead(
                  label: p.error != null ? 'Error' : 'Output',
                  onCopy: output.isEmpty ? null : () => _copy(output),
                ),
                if (output.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 4, 16, 0),
                      child: Text('Waiting for output…', style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
                    ),
                  )
                else
                  _CodeLines(text: _clip(output), error: p.error != null),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Very long output: keep the last 200 KB (the end is what matters).
  static String _clip(String s) => s.length > 200000 ? '…${s.substring(s.length - 200000)}' : s;
}

class _SectionHead extends StatelessWidget {
  final String label;
  final VoidCallback? onCopy;
  const _SectionHead({required this.label, this.onCopy});

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(24, 0, 12, 6),
    sliver: SliverToBoxAdapter(
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 11.5,
                letterSpacing: 0.9,
                fontWeight: FontWeight.w700,
                color: AppColors.textTertiary,
              ),
            ),
          ),
          if (onCopy != null)
            IconButton(
              onPressed: onCopy,
              tooltip: 'Copy',
              visualDensity: VisualDensity.compact,
              iconSize: 17,
              color: AppColors.textSecondary,
              icon: const Icon(Icons.copy_rounded),
            ),
        ],
      ),
    ),
  );
}

/// Text as a plain page of code: a line-number gutter and wrapped lines,
/// syntax colours when [fileName] names a language (same look as a project
/// file).
class _CodeLines extends StatelessWidget {
  final String text;
  final String? fileName;
  final bool error;
  const _CodeLines({required this.text, this.fileName, this.error = false});

  List<List<TextSpan>> _lines(TextStyle base) {
    final spans = fileName != null && text.length < 100000
        ? SyntaxHighlighter.highlight(text, fileName!, base)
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
    if (out.length > 1 && out.last.isEmpty) out.removeLast();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    var base = ChatCodeStyle.text().copyWith(height: 1.5);
    if (error) base = base.copyWith(color: AppColors.danger);
    final lines = _lines(base);
    final numStyle = base.copyWith(color: AppColors.textTertiary.withValues(alpha: 0.7), fontSize: 11.5);
    final tp = TextPainter(
      text: TextSpan(text: '0' * '${lines.length}'.length, style: numStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final gutter = tp.width + 18;
    tp.dispose();
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
      sliver: SliverList.builder(
        itemCount: lines.length,
        itemBuilder: (context, i) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: gutter,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SelectionContainer.disabled(
                  child: Text(
                    '${i + 1}',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: numStyle.copyWith(height: 1.5 * 13 / 11.5),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text.rich(TextSpan(children: lines[i]), style: base, softWrap: true),
            ),
          ],
        ),
      ),
    );
  }
}
