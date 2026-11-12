import 'package:flutter/material.dart';

import '../../../core/widgets/glass.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import '../../../utils/line_diff.dart';
import '../state/agent_controller.dart';

/// Session diff (GET /session/:id/diff) as collapsible per-file line diffs.
Future<void> showDiffSheet(BuildContext context, String sessionId) => showSmokedSheet<void>(
      context,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        maxChildSize: 0.95,
        builder: (context, scroll) => FutureBuilder<List<OcFileDiff>>(
          future: AgentController.instance.diff(sessionId),
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
            final diffs = snap.data!;
            if (diffs.isEmpty) {
              return Center(child: Text('No file changes', style: TextStyle(color: AppColors.textSecondary)));
            }
            return ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              children: [for (final d in diffs) _FileDiffTile(diff: d)],
            );
          },
        ),
      ),
    );

class _FileDiffTile extends StatelessWidget {
  final OcFileDiff diff;
  const _FileDiffTile({required this.diff});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SheetPanel(
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(diff.file, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
          subtitle: Text.rich(TextSpan(children: [
            TextSpan(text: '+${diff.additions} ', style: const TextStyle(color: Colors.greenAccent)),
            TextSpan(text: '-${diff.deletions}', style: const TextStyle(color: Colors.redAccent)),
          ])),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in lineDiff(diff.before, diff.after))
                    if (l.op != DiffOp.same)
                      Container(
                        color: l.op == DiffOp.add
                            ? Colors.green.withValues(alpha: 0.15)
                            : Colors.red.withValues(alpha: 0.15),
                        child: Text('${l.op == DiffOp.add ? '+' : '-'} ${l.text}',
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
