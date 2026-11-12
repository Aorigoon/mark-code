import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass.dart' show showSmokedSheet;
import '../../../core/widgets/simple_sheet.dart' show SimpleSheetBody, SheetGroup;

/// One icon row in a terminal sheet group.
class TermSheetRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? sub;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool selected;
  final bool danger;
  const TermSheetRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.sub,
    this.trailing,
    this.selected = false,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = danger ? AppColors.danger : AppColors.textPrimary;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        child: Row(children: [
          Icon(icon, size: 21, color: danger ? c : AppColors.textSecondary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label,
                  style: TextStyle(fontSize: 15, color: c, fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
              if (sub != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(sub!, style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                ),
            ]),
          ),
          if (trailing != null) trailing!,
        ]),
      ),
    );
  }
}

/// Sessions sheet (tap the session chip): switch, close, new, clear.
Future<void> showSessionSheet(
  BuildContext context, {
  required List<String> names,
  required int current,
  required ValueChanged<int> onSelect,
  required ValueChanged<int> onClose,
  required VoidCallback onNew,
  required VoidCallback onClear,
}) {
  return showSmokedSheet<void>(
    context,
    builder: (ctx) {
      void run(VoidCallback f) {
        Navigator.pop(ctx);
        f();
      }

      return SimpleSheetBody(title: 'Sessions', children: [
        SheetGroup(children: [
          for (var i = 0; i < names.length; i++)
            TermSheetRow(
              icon: i == current ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
              label: names[i],
              selected: i == current,
              onTap: () => run(() => onSelect(i)),
              trailing: names.length > 1
                  ? GestureDetector(
                      onTap: () => run(() => onClose(i)),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.08), shape: BoxShape.circle),
                        child: Icon(Icons.close_rounded, size: 15, color: AppColors.textSecondary),
                      ),
                    )
                  : null,
            ),
        ]),
        SheetGroup(children: [
          TermSheetRow(icon: Icons.add_rounded, label: 'New session', onTap: () => run(onNew)),
          TermSheetRow(icon: Icons.cleaning_services_outlined, label: 'Clear terminal', onTap: () => run(onClear)),
        ]),
      ]);
    },
  );
}
