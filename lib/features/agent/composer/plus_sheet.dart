import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../modes.dart';

/// What the user picked in the "+" sheet.
enum PlusAction { camera, photos, files, localFiles, library, recentTasks, skills, agents, tools, customize }

class PlusChoice {
  final PlusAction? action;
  final ChatMode? mode;
  const PlusChoice.action(PlusAction this.action) : mode = null;
  const PlusChoice.mode(ChatMode this.mode) : action = null;
}

Future<PlusChoice?> showPlusSheet(BuildContext context, {ChatMode? current}) =>
    showMuiSheet<PlusChoice>(context, maxHeightFactor: 0.85, builder: (_) => PlusSheet(current: current));

/// Mode picker opened from the composer's mode chip.
Future<ChatMode?> showModeSheet(BuildContext context, {ChatMode? current}) => showMuiSheet<ChatMode>(
      context,
      maxHeightFactor: 0.6,
      builder: (ctx) => SheetListView(
        title: 'Mode',
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          ModeList(current: current, onPick: (m) => Navigator.pop(ctx, m)),
        ],
      ),
    );

/// "+" bottom sheet: Camera / Photos / Files tiles, workspace rows, modes.
class PlusSheet extends StatelessWidget {
  final ChatMode? current;
  const PlusSheet({super.key, this.current});

  @override
  Widget build(BuildContext context) {
    void pick(PlusChoice c) => Navigator.pop(context, c);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        Row(children: [
          _Tile(icon: Icons.photo_camera_outlined, label: 'Camera', onTap: () => pick(const PlusChoice.action(PlusAction.camera))),
          const SizedBox(width: 10),
          _Tile(icon: Icons.photo_library_outlined, label: 'Photos', onTap: () => pick(const PlusChoice.action(PlusAction.photos))),
          const SizedBox(width: 10),
          _Tile(icon: Icons.attach_file_rounded, label: 'Files', onTap: () => pick(const PlusChoice.action(PlusAction.files))),
        ]),
        const SizedBox(height: 12),
        SheetCard(children: [
          _row(Icons.auto_awesome_outlined, 'Skills', () => pick(const PlusChoice.action(PlusAction.skills))),
          _row(Icons.smart_toy_outlined, 'Agents', () => pick(const PlusChoice.action(PlusAction.agents))),
          _row(Icons.handyman_outlined, 'Tools', () => pick(const PlusChoice.action(PlusAction.tools))),
          _row(Icons.tune_rounded, 'Customize', () => pick(const PlusChoice.action(PlusAction.customize))),
        ]),
        const SizedBox(height: 16),
        const SheetLabel('Modes'),
        ModeList(current: current, onPick: (m) => pick(PlusChoice.mode(m))),
        Padding(
          padding: EdgeInsets.fromLTRB(8, 16, 8, 0),
          child: Row(children: [
            Icon(Icons.auto_awesome_outlined, size: 16, color: AppColors.textTertiary),
            SizedBox(width: 6),
            Expanded(
              child: Text('Tip: tap Skills to choose a skill for this chat',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _row(IconData icon, String label, VoidCallback onTap) => SheetRow(
        leading: Icon(icon, size: 22, color: AppColors.textPrimary),
        title: label,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        onTap: onTap,
      );
}

/// The modes as rows with distinct icons in rounded squares.
class ModeList extends StatelessWidget {
  final ChatMode? current;
  final ValueChanged<ChatMode> onPick;
  const ModeList({super.key, required this.current, required this.onPick});

  @override
  Widget build(BuildContext context) => SheetCard(children: [
        for (final m in ChatMode.values)
          SheetRow(
            leading: IconSquare(m.icon,
                size: 38,
                background: m == current ? m.color.withValues(alpha: 0.18) : SheetLook.raised(),
                color: m == current ? m.color : AppColors.textPrimary),
            title: m.label,
            subtitle: m.description,
            selected: m == current,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            trailing: m == current ? const Icon(Icons.check_rounded, size: 20) : null,
            onTap: () => onPick(m),
          ),
      ]);
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Tile({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Expanded(
        child: SheetPanel(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Column(children: [
                Icon(icon, size: 26, color: AppColors.textPrimary),
                const SizedBox(height: 8),
                Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              ]),
            ),
          ),
        ),
      );
}
