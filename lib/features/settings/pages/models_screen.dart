import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart';
import '../../../services/opencode/models/models.dart';
import '../../agent/state/agent_controller.dart';
import '../../shell/glass_search_bar.dart';
import '../providers/disabled_providers.dart';

/// Models of the configured providers; tap one to make it the default.
/// A floating search bar at the bottom filters by model or provider name.
class ModelsScreen extends StatefulWidget {
  const ModelsScreen({super.key});

  @override
  State<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends State<ModelsScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _select(OcModel m) async {
    final agent = AgentController.instance;
    await agent.settings.setDefaultModel(m.ref);
    agent.selectModel(m);
    try {
      await agent.client.patchConfig({'model': m.ref});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        agent,
        agent.settings,
        DisabledProviders.ids,
      ]),
      builder: (context, _) {
        // Sirf connected providers ke models — yehi asal Models page hai
        // (pehle sirf picker sheet me filter laga tha, ye page reh gaya tha).
        final providers = agent.providers.providers
            .where(
              (p) =>
                  p.models.isNotEmpty &&
                  agent.providers.connected.contains(p.id) &&
                  !DisabledProviders.ids.value.contains(p.id),
            )
            .toList();
        final q = _query.trim().toLowerCase();
        bool hit(OcProvider p, OcModel m) =>
            q.isEmpty ||
            m.name.toLowerCase().contains(q) ||
            m.id.toLowerCase().contains(q) ||
            p.name.toLowerCase().contains(q) ||
            p.id.toLowerCase().contains(q);
        final groups = [
          for (final p in providers)
            if (p.models.any((m) => hit(p, m)))
              (p, p.models.where((m) => hit(p, m)).toList()),
        ];
        return MuiPage(
          title: 'Models',
          bottomBar: providers.isEmpty
              ? null
              : GlassSearchBar(
                  controller: _search,
                  hint: 'Search models',
                  onChanged: (v) => setState(() => _query = v),
                ),
          empty: providers.isEmpty
              ? const EmptyHint(
                  icon: Icons.memory_rounded,
                  text: 'No models yet. Add an API key first.',
                )
              : groups.isEmpty
              ? EmptyHint(
                  icon: Icons.search_off_rounded,
                  text: 'No models match "${_query.trim()}"',
                )
              : null,
          children: [
            for (final (p, models) in groups)
              SettingsGroup(
                title: p.name,
                children: [
                  for (final m in models)
                    SettingsRow(
                      icon: agent.selectedModelRef == m.ref
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      iconColor: agent.selectedModelRef == m.ref
                          ? AppColors.textPrimary
                          : AppColors.textTertiary,
                      label: m.name.isEmpty ? m.id : m.name,
                      value: m.contextLimit > 0
                          ? '${m.contextLimit ~/ 1000}k'
                          : null,
                      chevron: false,
                      onTap: () => _select(m),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
