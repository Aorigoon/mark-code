import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../shell/glass_search_bar.dart' show GlassBarAction;
import 'skill_repository.dart';

/// Create or edit a skill (or an existing agent file) with separate fields:
/// name, description and instructions. "Markdown" switches to the raw file.
class SkillEditorScreen extends StatefulWidget {
  final SkillDoc? doc;
  final SkillKind? newKind;
  const SkillEditorScreen({super.key, this.doc, this.newKind});

  @override
  State<SkillEditorScreen> createState() => _SkillEditorScreenState();
}

class _SkillEditorScreenState extends State<SkillEditorScreen> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _body = TextEditingController();
  final _raw = TextEditingController();
  bool _rawMode = false;
  bool _saving = false;
  String? _error;

  bool get _isNew => widget.doc == null;
  SkillKind get _kind => widget.doc?.kind ?? widget.newKind ?? SkillKind.skill;

  @override
  void initState() {
    super.initState();
    final doc = widget.doc;
    if (doc != null) {
      _name.text = doc.name;
      _desc.text = doc.description;
      _body.text = doc.body;
      File(doc.path).readAsString().then((t) {
        if (mounted) setState(() => _raw.text = t);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _body.dispose();
    _raw.dispose();
    super.dispose();
  }

  String get _slug =>
      _name.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

  Future<void> _save() async {
    final nav = Navigator.of(context);
    setState(() => _error = null);
    String path;
    String content;
    if (_rawMode && !_isNew) {
      path = widget.doc!.path;
      content = _raw.text;
    } else {
      final name = _isNew ? _slug : widget.doc!.name;
      if (name.isEmpty) return setState(() => _error = 'Give the skill a name.');
      if (_desc.text.trim().isEmpty) return setState(() => _error = 'Add a one-line description so the AI knows when to use it.');
      if (_body.text.trim().isEmpty) return setState(() => _error = 'Write the instructions.');
      path = _isNew ? await SkillRepository.pathFor(_kind, name) : widget.doc!.path;
      if (_kind == SkillKind.skill) {
        content = SkillRepository.buildSkill(name, _desc.text.trim(), _body.text);
      } else {
        content = '---\ndescription: ${_desc.text.trim().replaceAll('\n', ' ')}\nmode: ${widget.doc?.mode ?? 'subagent'}\n---\n${_body.text.trim()}\n';
      }
    }
    setState(() => _saving = true);
    try {
      await SkillRepository.save(path, content);
      nav.pop(true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = 'Could not save: $e';
      });
    }
  }

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${widget.doc!.name}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await SkillRepository.delete(widget.doc!);
    nav.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final label = _kind == SkillKind.skill ? 'skill' : 'agent';
    return MuiPage(
      title: _isNew ? 'New $label' : widget.doc!.name,
      actions: [
        if (!_isNew)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GlassCircleButton(
              tooltip: 'Delete',
              onTap: _delete,
              child: Icon(Icons.delete_outline_rounded, size: 21, color: AppColors.textPrimary),
            ),
          ),
        GlassBarAction(label: _saving ? 'Saving…' : 'Save', onTap: () {
          if (!_saving) _save();
        }),
      ],
      body: !_rawMode
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(children: [
                _modeSwitch(),
                const SizedBox(height: 12),
                Expanded(
                  child: TextField(
                    controller: _raw,
                    expands: true,
                    maxLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.5),
                  ),
                ),
              ]),
            ),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      children: _rawMode
          ? null
          : [
                if (!_isNew) ...[_modeSwitch(), const SizedBox(height: 18)],
                Row(children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16)),
                    child: Icon(_kind == SkillKind.skill ? Icons.auto_awesome_outlined : Icons.smart_toy_outlined, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      _kind == SkillKind.skill
                          ? 'A skill teaches Mark how to do one job well. The AI loads it when the description matches the task.'
                          : 'Edit what this agent does and how it behaves.',
                      style: TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textSecondary),
                    ),
                  ),
                ]),
                const SizedBox(height: 26),
                _label('Name'),
                TextField(
                  controller: _name,
                  enabled: _isNew,
                  decoration: const InputDecoration(hintText: 'e.g. git-release'),
                  onChanged: (_) => setState(() {}),
                ),
                if (_isNew && _name.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, top: 6),
                    child: Text('Saved as /$_slug',
                        style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                  ),
                const SizedBox(height: 20),
                _label('When to use it'),
                TextField(
                  controller: _desc,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(hintText: 'e.g. Use when the user asks to publish a release'),
                ),
                const SizedBox(height: 20),
                _label('Instructions'),
                TextField(
                  controller: _body,
                  minLines: 10,
                  maxLines: 30,
                  style: const TextStyle(fontSize: 15, height: 1.5),
                  decoration: const InputDecoration(
                    hintText: 'Step-by-step instructions, rules and examples the AI should follow',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(_error!, style: const TextStyle(color: AppColors.danger)),
                ],
              ],
    );
  }

  Widget _modeSwitch() => SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Form'), icon: Icon(Icons.tune_rounded, size: 18)),
          ButtonSegment(value: true, label: Text('Markdown'), icon: Icon(Icons.code_rounded, size: 18)),
        ],
        selected: {_rawMode},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() => _rawMode = s.first),
      );

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 13, color: AppColors.textTertiary, fontWeight: FontWeight.w600)),
      );
}
