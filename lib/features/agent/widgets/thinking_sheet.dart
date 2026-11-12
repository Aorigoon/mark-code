import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../../services/opencode/models/models.dart';
import '../state/agent_controller.dart';

String thinkingLabel(String? variant) {
  if (variant == null) return 'Default';
  return switch (variant) {
    'xhigh' => 'Max',
    'max' => 'Max',
    _ => variant[0].toUpperCase() + variant.substring(1),
  };
}

String _describe(String v) => switch (v) {
      'none' => 'No thinking, fastest answers',
      'minimal' => 'Barely thinks before answering',
      'low' => 'Quick, light reasoning',
      'medium' => 'Balanced speed and depth',
      'high' => 'Thinks deeply, slower',
      'xhigh' => 'Very deep reasoning',
      'max' => 'Maximum thinking budget, slowest',
      _ => 'Model variant "$v"',
    };

/// Levels shown for a model: its variants in order, always with Medium and
/// Max when it can think at all. Max is the strongest it offers.
List<String> levelsFor(List<String> variants) {
  if (variants.isEmpty) return const [];
  final out = [...variants.where((v) => v != 'xhigh' && v != 'max')];
  if (!out.contains('medium')) out.add('medium');
  if (!out.contains('high')) out.add('high');
  out.add(variants.contains('max') ? 'max' : (variants.contains('xhigh') ? 'xhigh' : 'max'));
  const order = ['none', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max'];
  out.sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
  return out;
}

/// Thinking level for the selected model (OpenCode model variants).
///
/// With [onPick] it edits another selection (a schedule's model [model] and
/// its [current] level) instead of the chat's.
Future<void> showThinkingSheet(BuildContext context,
    {OcModel? model, String? current, ValueChanged<String?>? onPick}) {
  final agent = AgentController.instance;
  final m = onPick == null ? agent.selectedModel : (model ?? agent.selectedModel);
  final cur = onPick == null ? agent.selectedVariant : current;
  final currentLevel = cur;
  void select(String? v) => onPick == null ? agent.selectVariant(v) : onPick(v);
  return showMuiSheet<void>(
    context,
    maxHeightFactor: 0.7,
    builder: (ctx) => SheetListView(title: 'Thinking level', padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      if (m == null)
        Padding(
          padding: EdgeInsets.all(12),
          child: Text('Choose a model first.', style: TextStyle(color: AppColors.textSecondary)),
        )
      else ...[
        SheetCard(children: [
          SheetRow(
            leading: const Icon(Icons.tune_rounded, size: 21),
            title: 'Default',
            subtitle: 'Default for ${m.name}',
            selected: currentLevel == null,
            trailing: currentLevel == null ? const Icon(Icons.check_rounded, size: 20) : null,
            onTap: () {
              select(null);
              Navigator.pop(ctx);
            },
          ),
          for (final v in levelsFor(m.variants))
            SheetRow(
              leading: Icon(
                  v == 'max' || v == 'xhigh' ? Icons.local_fire_department_outlined : Icons.psychology_alt_outlined,
                  size: 21),
              title: thinkingLabel(v),
              subtitle: _describe(v),
              selected: currentLevel == v,
              trailing: currentLevel == v ? const Icon(Icons.check_rounded, size: 20) : null,
              onTap: () {
                select(v);
                Navigator.pop(ctx);
              },
            ),
        ]),
        if (m.variants.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(8, 12, 8, 0),
            child: Text("This model doesn't offer thinking levels, so it always uses its default.",
                style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
          ),
      ],
    ]),
  );
}
