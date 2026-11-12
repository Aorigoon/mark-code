import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../settings/pages/agent_editor_screen.dart';
import '../agents_catalog.dart';

/// "Agents" from the + sheet: every built-in and custom agent. Returns the picked agent.
Future<AgentEntry?> showAgentSheet(BuildContext context, {String? current}) => showMuiSheet<AgentEntry>(
      context,
      maxHeightFactor: 0.64,
      builder: (_) => AgentSheet(current: current),
    );

/// Round avatar: the agent's emoji, or its icon.
class AgentAvatar extends StatelessWidget {
  final AgentEntry entry;
  final double size;
  final bool selected;
  const AgentAvatar(this.entry, {super.key, this.size = 38, this.selected = false});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surfaceHigher,
          shape: BoxShape.circle,
        ),
        child: entry.emoji != null && entry.emoji!.isNotEmpty
            ? Text(entry.emoji!, style: TextStyle(fontSize: size * 0.5))
            : Icon(entry.icon, size: size * 0.5, color: selected ? AppColors.onAccent : AppColors.textPrimary),
      );
}

class AgentSheet extends StatefulWidget {
  final String? current;
  const AgentSheet({super.key, this.current});

  @override
  State<AgentSheet> createState() => _AgentSheetState();
}

class _AgentSheetState extends State<AgentSheet> {
  late Future<List<AgentEntry>> _custom = AgentsCatalog.custom();

  Widget _row(AgentEntry e) {
    final selected = e.name == widget.current;
    return SheetRow(
      leading: AgentAvatar(e, selected: selected),
      title: e.label,
      subtitle: e.description,
      badge: e.primary ? null : const MiniPill('Helper'),
      selected: selected,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      trailing: selected ? const Icon(Icons.check_rounded, size: 20) : null,
      onTap: () => Navigator.pop(context, e),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SheetListView(
      title: 'Agents',
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        SheetCard(children: [for (final e in AgentsCatalog.builtIns) _row(e)]),
        FutureBuilder<List<AgentEntry>>(
          future: _custom,
          builder: (context, snap) {
            final list = snap.data ?? const <AgentEntry>[];
            if (list.isEmpty) return const SizedBox(height: 12);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SheetLabel('Your agents', padding: EdgeInsets.fromLTRB(6, 18, 6, 10)),
              SheetCard(children: [for (final e in list) _row(e)]),
              const SizedBox(height: 12),
            ]);
          },
        ),
        SheetCard(children: [
          SheetRow(
            leading: const Icon(Icons.add_rounded, size: 22),
            title: 'Create agent',
            trailing: const RowChevron(),
            onTap: () async {
              final created = await Navigator.push<bool>(
                  context, MaterialPageRoute(builder: (_) => const AgentEditorScreen()));
              if (created == true && mounted) setState(() => _custom = AgentsCatalog.custom());
            },
          ),
        ]),
      ],
    );
  }
}
