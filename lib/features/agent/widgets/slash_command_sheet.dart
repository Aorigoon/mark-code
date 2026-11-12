import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import '../../skills/skill_repository.dart';
import '../state/agent_controller.dart';

/// One row of the inline "/" suggestions: a server command or a skill.
class SlashItem {
  final String name;
  final String description;
  final bool isProject;
  final OcCommand? command;
  final SkillDoc? skill;

  SlashItem.command(OcCommand this.command)
      : name = command.name,
        description = command.description ?? '',
        isProject = false,
        skill = null;

  SlashItem.skill(SkillDoc this.skill)
      : name = skill.name,
        description = skill.description,
        isProject = skill.isProject,
        command = null;

  bool get isSkill => skill != null;

  /// What replaces the typed `/query` in the composer.
  String get insertText => isSkill ? 'skills/${name.replaceAll(' ', '-')}' : '/$name';

  String get _haystack => '$name $description'.toLowerCase().replaceAll(RegExp(r'[-_./]'), ' ');

  /// Every word of [query] appears somewhere in the name or description
  /// (case-insensitive), so "d", "dev" and "dev kit" all find "developer-kit".
  bool matches(String query) {
    final words = query.toLowerCase().split(RegExp(r'[\s\-_./]+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return true;
    final h = _haystack;
    final compact = h.replaceAll(' ', '');
    return words.every((w) => h.contains(w) || compact.contains(w));
  }

  /// Sort key: name starts with the query first, then name contains it.
  int rank(String query) {
    final q = query.toLowerCase();
    final n = name.toLowerCase();
    if (q.isEmpty) return isSkill ? 1 : 0;
    if (n.startsWith(q)) return 0;
    if (n.contains(q)) return 1;
    return 2;
  }
}

/// Commands and skills for the "/" popup, read fresh (a skill the AI just
/// wrote shows without restarting). Skills that the server also exposes as a
/// command are listed once, as a skill.
Future<List<SlashItem>> loadSlashItems({String? directory}) async {
  final ctrl = AgentController.instance;
  List<SkillDoc> skills = const [];
  try {
    await SkillRepository.ensureDefaults();
  } catch (_) {}
  try {
    skills = (await SkillRepository.list(projectDir: directory ?? ctrl.directory))
        .where((d) => d.kind == SkillKind.skill)
        .toList();
  } catch (_) {}
  // The server's list is refreshed in the background (a slow engine must not
  // hold the popup); the next "/" shows commands added since.
  ctrl.refreshCommands().catchError((_) {});
  final skillNames = {for (final s in skills) s.name};
  return [
    for (final c in ctrl.commands)
      if (!skillNames.contains(c.name)) SlashItem.command(c),
    // Skills and agents are no longer picked from "/" (Zain, v1.38): only commands.
  ];
}

/// Filters and orders [items] for [query].
List<SlashItem> filterSlashItems(List<SlashItem> items, String query) {
  final out = items.where((i) => i.matches(query)).toList();
  final idx = {for (var i = 0; i < out.length; i++) out[i]: i};
  out.sort((a, b) {
    final r = a.rank(query).compareTo(b.rank(query));
    if (r != 0) return r;
    if (a.isProject != b.isProject) return a.isProject ? -1 : 1;
    return idx[a]!.compareTo(idx[b]!);
  });
  return out;
}

/// The "/" suggestion list that sits right above the composer: smoked glass,
/// grey rows, about five rows tall and scrollable.
class SlashPopup extends StatelessWidget {
  static const double rowHeight = 54;
  static const int visibleRows = 5;

  final List<SlashItem> items;
  final int highlighted;
  final bool loading;
  final ValueChanged<SlashItem> onPick;
  final ScrollController? scroll;
  const SlashPopup({
    super.key,
    required this.items,
    required this.onPick,
    this.highlighted = -1,
    this.loading = false,
    this.scroll,
  });

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final rows = items.isEmpty ? 1 : items.length.clamp(1, visibleRows);
    final height = rows * rowHeight + 12 + (items.length > visibleRows ? rowHeight * 0.4 : 0);
    Widget body;
    if (items.isEmpty) {
      body = SizedBox(
        height: rowHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(loading ? 'Loading…' : 'No matching commands or skills',
                style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
          ),
        ),
      );
    } else {
      body = ListView.builder(
        controller: scroll,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemExtent: rowHeight,
        itemCount: items.length,
        itemBuilder: (context, i) => _SlashRow(item: items[i], selected: i == highlighted, onTap: () => onPick(items[i])),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: items.isEmpty ? rowHeight + 12 : height.toDouble(),
          padding: items.isEmpty ? const EdgeInsets.symmetric(vertical: 6) : EdgeInsets.zero,
          decoration: BoxDecoration(
            color: light ? Colors.white.withValues(alpha: 0.9) : const Color(0xFF0D0D0F).withValues(alpha: 0.86),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.ink.withValues(alpha: 0.10), width: 0.8),
          ),
          child: Material(type: MaterialType.transparency, child: body),
        ),
      ),
    );
  }
}

class _SlashRow extends StatelessWidget {
  final SlashItem item;
  final bool selected;
  final VoidCallback onTap;
  const _SlashRow({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.ink.withValues(alpha: 0.08) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            Icon(item.isSkill ? Icons.auto_awesome_outlined : Icons.terminal_rounded,
                size: 18, color: AppColors.textSecondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                    child: Text(item.isSkill ? item.name : '/${item.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  ),
                  if (item.isProject) ...[const SizedBox(width: 8), const ProjectTag()],
                ]),
                if (item.description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(item.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
                  ),
              ]),
            ),
            const SizedBox(width: 8),
            Text(item.isSkill ? 'Skill' : 'Command', style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary)),
          ]),
        ),
      );
}

/// Small monochrome "Project" label for project-local skills.
class ProjectTag extends StatelessWidget {
  const ProjectTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.ink.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.ink.withValues(alpha: 0.16), width: 0.8),
        ),
        child: Text('Project',
            style: TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w500, color: AppColors.textSecondary)),
      );
}
