import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../agent/state/agent_controller.dart';
import '../agent/widgets/context_meter.dart' show ChatUsage;
import 'chat_options_sheet.dart';
import 'chat_stats.dart';
import 'chat_transfer.dart';

/// Slim row under the top bar inside an open chat: title · Share · Stats · ⋯.
/// The model picker lives in the composer, never here.
class ChatHeader extends StatelessWidget {
  final String? sessionId;
  final ValueChanged<String>? onOpenSession;
  final VoidCallback? onDeleted;
  const ChatHeader({super.key, required this.sessionId, this.onOpenSession, this.onDeleted});

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    final sid = sessionId;
    return SizedBox(
      height: 50,
      child: Row(children: [
        const SizedBox(width: 24),
        Expanded(
          child: ListenableBuilder(
            listenable: agent.store,
            builder: (context, _) {
              final s = sid == null ? null : agent.store.rootSessions.where((x) => x.id == sid).firstOrNull;
              final title = Text(s?.title ?? 'New chat',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.textPrimary));
              final usage = sid == null ? null : ChatUsage.of(agent.store.messages(sid));
              if (usage == null || usage.total == 0) return title;
              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                title,
                Text(usage.label, style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
              ]);
            },
          ),
        ),
        if (sid != null) ...[
          IconButton(
            tooltip: 'Share',
            icon: Icon(Icons.ios_share_rounded, size: 21, color: AppColors.textSecondary),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: ChatTransfer.transcript(sid)));
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Conversation copied. Paste it anywhere to share.')));
            },
          ),
          IconButton(
            tooltip: 'Details',
            icon: Icon(Icons.insert_chart_outlined_rounded, size: 22, color: AppColors.textSecondary),
            onPressed: () => showChatStatsSheet(context, sid),
          ),
          IconButton(
            tooltip: 'More',
            icon: Icon(Icons.more_horiz_rounded, size: 24, color: AppColors.textSecondary),
            onPressed: () => showChatOptionsSheet(context, sid, onOpenSession: onOpenSession, onDeleted: onDeleted),
          ),
        ],
        const SizedBox(width: 6),
      ]),
    );
  }
}
