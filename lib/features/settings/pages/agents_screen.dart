import 'package:flutter/material.dart';

import '../../../core/widgets/settings_ui.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../agent/agents_catalog.dart';
import '../../skills/skill_editor_screen.dart';
import '../../skills/skill_repository.dart';
import 'agent_editor_screen.dart';

/// Built-in and custom agents.
class AgentsScreen extends StatefulWidget {
  const AgentsScreen({super.key});

  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends State<AgentsScreen> {
  late Future<List<SkillDoc>> _future = SkillRepository.list();

  void _reload() => setState(() => _future = SkillRepository.list());

  Future<void> _open({SkillDoc? doc}) async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => SkillEditorScreen(doc: doc)));
    if (changed == true) _reload();
  }

  Future<void> _newAgent() async {
    final created = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const AgentEditorScreen()));
    if (created == true) _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SkillDoc>>(
    future: _future,
    builder: (context, snap) {
      final docs = (snap.data ?? const <SkillDoc>[])
          .where((d) => d.kind == SkillKind.agent && !AgentsCatalog.isBuiltIn(d.name))
          .toList();
      return MuiPage(
        title: 'Agents',
        padding: const EdgeInsets.symmetric(horizontal: 16),
        bottomBar: GlassBottomAction(
          child: GlassPillButton(icon: Icons.add_rounded, label: 'New agent', onTap: _newAgent),
        ),
        children: _agentList(docs),
      );
    },
  );

  List<Widget> _agentList(List<SkillDoc> docs) => [
    const SheetLabel('Built in'),
    SheetCard(
      children: [
        for (final a in AgentsCatalog.builtIns)
          SheetRow(
            leading: IconSquare(a.icon, size: 40),
            title: a.label,
            subtitle: a.description,
            badge: a.primary ? null : const MiniPill('Helper'),
          ),
      ],
    ),
    const SheetLabel('Your agents', padding: EdgeInsets.fromLTRB(6, 20, 6, 10)),
    if (docs.isEmpty)
      SheetCard(
        children: [
          SheetRow(
            leading: const IconSquare(Icons.add_rounded, size: 40),
            title: 'New agent',
            subtitle: 'Give it a name and instructions',
            trailing: const RowChevron(),
            onTap: _newAgent,
          ),
        ],
      )
    else
      SheetCard(
        children: [
          for (final d in docs)
            SheetRow(
              leading: const IconSquare(Icons.smart_toy_outlined, size: 40),
              title: d.name,
              subtitle: d.description.isEmpty ? null : d.description,
              badge: d.mode == 'subagent' ? const MiniPill('Helper') : null,
              trailing: const RowChevron(),
              onTap: () => _open(doc: d),
            ),
        ],
      ),
  ];
}
