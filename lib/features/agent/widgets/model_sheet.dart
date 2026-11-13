import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand_logos.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../../services/opencode/models/models.dart';
import '../../settings/providers/disabled_providers.dart';
import '../../settings/providers/providers_screen.dart';
import '../state/agent_controller.dart';

/// Opens the model picker (from the conversation title or the home pill).
Future<void> showModelSheet(BuildContext context) => showMuiSheet<void>(
  context,
  maxHeightFactor: 0.62,
  builder: (_) => const ModelSheet(),
);

/// The same model sheet, but it returns the picked model (null = dismissed).
Future<OcModel?> pickModel(BuildContext context, {String? selectedRef}) async {
  OcModel? picked;
  await showMuiSheet<void>(
    context,
    maxHeightFactor: 0.62,
    builder: (_) =>
        ModelSheet(selectedRef: selectedRef, onPick: (m) => picked = m),
  );
  return picked;
}

/// Short capability tag shown next to a model name.
String? modelTag(OcModel m) {
  final n = '${m.id} ${m.name}'.toLowerCase();
  if (RegExp(
    r'mini|flash|haiku|lite|nano|fast|turbo|small|instant',
  ).hasMatch(n))
    return 'Fast';
  if (m.reasoning) return 'Reasoning';
  return null;
}

/// Models of the connected providers, grouped by provider. Each row: name,
/// small capability pill and a check on the selected one.
class ModelSheet extends StatelessWidget {
  /// When set, the sheet only picks (for a new agent) and leaves the chat's model alone.
  final ValueChanged<OcModel>? onPick;
  final String? selectedRef;
  const ModelSheet({super.key, this.onPick, this.selectedRef});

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
        // Sirf connected providers ke models — doc comment yehi kehta tha
        // lekin check tha hi nahi, is liye 239 providers ke models aa rahe the.
        final providers = agent.providers.providers
            .where(
              (p) =>
                  p.models.isNotEmpty &&
                  agent.providers.connected.contains(p.id) &&
                  !DisabledProviders.ids.value.contains(p.id),
            )
            .toList();
        return SheetListView(
          title: 'Model',
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            if (providers.isEmpty) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(6, 4, 6, 16),
                child: Text(
                  'Connect a provider to choose a model.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
            for (final p in providers) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
                child: Row(
                  children: [
                    LetterLogo(p.name, size: 18, asset: brandLogo(p.id)),
                    const SizedBox(width: 8),
                    Text(
                      p.name,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textTertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              SheetCard(
                children: [
                  for (final m in p.models)
                    SheetRow(
                      title: m.name,
                      selected:
                          (onPick == null
                              ? agent.selectedModelRef
                              : selectedRef) ==
                          m.ref,
                      badge: modelTag(m) == null
                          ? null
                          : MiniPill(modelTag(m)!),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      trailing:
                          (onPick == null
                                  ? agent.selectedModelRef
                                  : selectedRef) ==
                              m.ref
                          ? Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: AppColors.textPrimary,
                            )
                          : const SizedBox(width: 20),
                      onTap: () {
                        if (onPick != null) {
                          onPick!(m);
                          Navigator.pop(context);
                          return;
                        }
                        agent.selectModel(m);
                        agent.settings.setDefaultModel(m.ref);
                        Navigator.pop(context);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 4),
            SheetCard(
              children: [
                SheetRow(
                  leading: Icon(
                    Icons.hub_outlined,
                    size: 21,
                    color: AppColors.textSecondary,
                  ),
                  title: providers.isEmpty
                      ? 'Connect a provider'
                      : 'Manage providers',
                  trailing: const RowChevron(),
                  onTap: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    nav.push(
                      MaterialPageRoute(
                        builder: (_) => const ProvidersScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
