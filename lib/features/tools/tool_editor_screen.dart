import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../services/app_hooks.dart';
import '../shell/glass_search_bar.dart' show GlassBarAction;
import 'tool_repository.dart';

/// Create or edit a tool the way skills are made: pick or name its family,
/// give it a name, say when to use it and write its instructions. Saved as
/// `~/.config/opencode/mark-tools/<family>/<name>/TOOL.md`, so the AI finds
/// it with `mark_tools` and it shows under "Made by you or AI".
class ToolEditorScreen extends StatefulWidget {
  final ToolDoc? tool;
  const ToolEditorScreen({super.key, this.tool});

  @override
  State<ToolEditorScreen> createState() => _ToolEditorScreenState();
}

class _ToolEditorScreenState extends State<ToolEditorScreen> {
  final _family = TextEditingController();
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _body = TextEditingController();
  final _skill = TextEditingController();
  List<String> _families = const ['my-tools'];
  String _picked = 'my-tools';
  bool _newFamily = false;
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.tool == null;

  @override
  void initState() {
    super.initState();
    final t = widget.tool;
    if (t != null) {
      _picked = t.group;
      _name.text = t.name;
      _desc.text = t.description;
      _body.text = t.body.replaceFirst(RegExp('^# ${RegExp.escape(t.name)}\\s*\\n'), '');
      _skill.text = t.skill ?? '';
    }
    ToolRepository.families().then((f) {
      if (!mounted) return;
      setState(() => _families = {...f, _picked}.toList()..sort());
    });
  }

  @override
  void dispose() {
    _family.dispose();
    _name.dispose();
    _desc.dispose();
    _body.dispose();
    _skill.dispose();
    super.dispose();
  }

  String get _group => _newFamily ? ToolRepository.slug(_family.text) : _picked;

  Future<void> _save() async {
    final nav = Navigator.of(context);
    setState(() => _error = null);
    if (_newFamily && _group.isEmpty) return setState(() => _error = 'Name the new family.');
    if (ToolRepository.slug(_name.text).isEmpty) return setState(() => _error = 'Give the tool a name.');
    if (_desc.text.trim().isEmpty) {
      return setState(() => _error = 'Add a one-line description so the AI knows when to use it.');
    }
    if (_body.text.trim().isEmpty) return setState(() => _error = 'Write how the tool works.');
    setState(() => _saving = true);
    try {
      await ToolRepository.save(
        group: _group,
        name: _name.text,
        description: _desc.text,
        instructions: _body.text,
        skill: _skill.text.trim().isEmpty ? null : _skill.text,
        madeBy: widget.tool?.madeBy ?? 'user',
        existingPath: widget.tool?.path,
      );
      nav.pop(true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  /// The old path: describe it and let the AI build and test it in a chat.
  Future<void> _askMark() async {
    final what = [_name.text.trim(), _desc.text.trim(), _body.text.trim()].where((s) => s.isNotEmpty).join('. ');
    Navigator.of(context).popUntil((r) => r.isFirst);
    unawaited(
      AppHooks.startChat(
        'skills/tool-maker Make a new tool in the "${_group.isEmpty ? 'my-tools' : _group}" family'
        '${what.isEmpty ? '' : ': $what'}',
      ),
    );
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      t,
      style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w600),
    ),
  );

  Widget _chip(String label, bool selected, VoidCallback onTap, {IconData? icon}) => Padding(
    padding: const EdgeInsets.only(right: 8, bottom: 8),
    child: Material(
      color: selected ? AppColors.ink : AppColors.ink.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: selected ? AppColors.background : AppColors.textPrimary),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: selected ? AppColors.background : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final slug = ToolRepository.slug(_name.text);
    return MuiPage(
      title: _isNew ? 'New tool' : widget.tool!.name,
      actions: [
        GlassBarAction(
          label: _saving ? 'Saving…' : 'Save',
          onTap: () {
            if (!_saving) _save();
          },
        ),
      ],
      padding: const EdgeInsets.symmetric(horizontal: 20),
      children: [
        Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.ink.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.handyman_outlined, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'A tool is one reusable step, like drawing a map or making a meme. '
                'Skills and the AI use it whenever the job comes up again.',
                style: TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        _label('Family'),
        Wrap(
          children: [
            for (final f in _families)
              _chip(ToolRepository.groupLabel(f), !_newFamily && _picked == f, () {
                setState(() {
                  _newFamily = false;
                  _picked = f;
                });
              }),
            _chip('New family', _newFamily, () => setState(() => _newFamily = true), icon: Icons.add_rounded),
          ],
        ),
        if (_newFamily) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _family,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'e.g. Documentary'),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 20),
        _label('Name'),
        TextField(
          controller: _name,
          enabled: _isNew,
          decoration: const InputDecoration(hintText: 'e.g. border-map'),
          onChanged: (_) => setState(() {}),
        ),
        if (_isNew && slug.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 6),
            child: Text(
              'Saved as tools/${_group.isEmpty ? '…' : _group}/$slug',
              style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
            ),
          ),
        const SizedBox(height: 20),
        _label('When to use it'),
        TextField(
          controller: _desc,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'e.g. Use when a video needs a map with countries highlighted'),
        ),
        const SizedBox(height: 20),
        _label('How it works'),
        TextField(
          controller: _body,
          minLines: 10,
          maxLines: 30,
          style: const TextStyle(fontSize: 15, height: 1.5),
          decoration: const InputDecoration(
            hintText: 'Steps, commands, rules and examples the AI should follow when it uses this tool',
          ),
        ),
        const SizedBox(height: 20),
        _label('Managed by a skill (optional)'),
        TextField(
          controller: _skill,
          decoration: const InputDecoration(hintText: 'e.g. youtube'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, style: const TextStyle(color: AppColors.danger)),
        ],
        if (_isNew) ...[
          const SizedBox(height: 22),
          SheetCard(
            children: [
              SheetRow(
                leading: const IconSquare(Icons.auto_awesome_outlined, size: 40),
                title: 'Let Mark build it',
                subtitle: 'Mark writes the tool and any script, tests it and adds it here.',
                subtitleLines: 2,
                trailing: const RowChevron(),
                onTap: _askMark,
              ),
            ],
          ),
        ],
        const SizedBox(height: 28),
      ],
    );
  }
}
