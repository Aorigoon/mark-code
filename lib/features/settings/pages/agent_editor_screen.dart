import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart';
import '../../shell/glass_search_bar.dart' show GlassBarAction;
import '../../agent/agents_catalog.dart';
import '../../agent/widgets/model_sheet.dart';
import '../../skills/skill_repository.dart';

/// A tool group the agent can be allowed to use.
class _Tool {
  final String label;
  final String sub;
  final IconData icon;
  final List<String> ids;
  const _Tool(this.label, this.sub, this.icon, this.ids);
}

const _tools = [
  _Tool('Run commands', 'Terminal and scripts', Icons.terminal_rounded, ['bash']),
  _Tool('Read files', 'Open and search the code', Icons.description_outlined, ['read', 'list', 'glob', 'grep']),
  _Tool('Edit files', 'Create and change files', Icons.edit_note_rounded, ['edit', 'write', 'patch']),
  _Tool('Search the web', 'Search and read web pages', Icons.travel_explore_rounded, ['websearch', 'webfetch']),
  _Tool('Browser', 'Use the live browser', Icons.public_rounded, ['browser']),
  _Tool('Helpers', 'Run sub agents in parallel', Icons.hub_outlined, ['task']),
  _Tool('Task list', 'Plan with ticked tasks', Icons.checklist_rounded, ['todowrite', 'todoread']),
  _Tool('Start servers', 'Run apps with a live preview', Icons.play_circle_outline_rounded, ['start_server']),
  _Tool('Ask for secrets', 'Request API keys safely', Icons.key_outlined, ['request_secret']),
  _Tool('Send files', 'Share zips and documents', Icons.attach_file_rounded, ['send_file']),
  _Tool('Action cards', 'Connect buttons in chat', Icons.dashboard_customize_outlined, ['ui_card']),
  _Tool('Link cards', 'Repo and link previews in chat', Icons.style_outlined, ['show_card']),
];

/// New agent: a name, instructions, the model it uses and which tools it may
/// use. Saved as an OpenCode agent markdown file. Pops `true`.
class AgentEditorScreen extends StatefulWidget {
  const AgentEditorScreen({super.key});

  @override
  State<AgentEditorScreen> createState() => _AgentEditorScreenState();
}

class _AgentEditorScreenState extends State<AgentEditorScreen> {
  final _name = TextEditingController();
  final _prompt = TextEditingController();
  final Set<String> _on = {for (final t in _tools) t.label};
  String? _model; // provider/model, null = default
  String _modelName = 'Default model';
  bool _helper = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _prompt.dispose();
    super.dispose();
  }

  String get _slug =>
      _name.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

  Future<void> _pickModel() async {
    final m = await pickModel(context, selectedRef: _model);
    if (m != null && mounted) {
      setState(() {
        _model = m.ref;
        _modelName = m.name.isEmpty ? m.id : m.name;
      });
    }
  }

  void _defaultModel() => setState(() {
    _model = null;
    _modelName = 'Default model';
  });

  Future<void> _save() async {
    final slug = _slug;
    if (slug.isEmpty) {
      setState(() => _error = 'Give your agent a name.');
      return;
    }
    if (AgentsCatalog.isBuiltIn(slug)) {
      setState(() => _error = 'That name is taken by a built-in agent.');
      return;
    }
    if (_prompt.text.trim().isEmpty) {
      setState(() => _error = 'Tell the agent what to do.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final first = _prompt.text.trim().split('\n').first;
    final desc = (first.length > 80 ? '${first.substring(0, 80)}…' : first).replaceAll('"', "'");
    final tools = StringBuffer();
    for (final t in _tools) {
      for (final id in t.ids) {
        tools.writeln('  $id: ${_on.contains(t.label)}');
      }
    }
    final content =
        '''---
description: "$desc"
mode: ${_helper ? 'subagent' : 'primary'}
${_model == null ? '' : 'model: $_model\n'}tools:
$tools---
${_prompt.text.trim()}
''';
    try {
      final path = await SkillRepository.pathFor(SkillKind.agent, slug);
      await SkillRepository.save(path, content);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = 'Could not save: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MuiPage(
      title: 'New agent',
      actions: [
        GlassBarAction(
          label: _saving ? 'Saving…' : 'Create',
          onTap: () {
            if (!_saving) _save();
          },
        ),
      ],
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        _field(_name, 'Name', 'e.g. Code reviewer', lines: 1),
        const SizedBox(height: 12),
        _field(_prompt, 'Instructions', 'What should this agent do, and how?', lines: 7),
        const SizedBox(height: 20),
        _label('Model'),
        _group([
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            title: Text(_modelName, style: TextStyle(fontSize: 15.5, color: AppColors.textPrimary)),
            subtitle: _model == null
                ? Text('Follows the chat', style: TextStyle(fontSize: 13, color: AppColors.textTertiary))
                : null,
            trailing: _model == null
                ? Icon(Icons.unfold_more_rounded, color: AppColors.textTertiary)
                : IconButton(
                    tooltip: 'Use the chat model',
                    icon: Icon(Icons.close_rounded, size: 20, color: AppColors.textTertiary),
                    onPressed: _defaultModel,
                  ),
            onTap: _pickModel,
          ),
        ]),
        const SizedBox(height: 20),
        _label('Tools'),
        _group([
          for (final t in _tools)
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              secondary: Icon(t.icon, size: 21, color: AppColors.textSecondary),
              title: Text(t.label, style: TextStyle(fontSize: 15.5, color: AppColors.textPrimary)),
              subtitle: Text(t.sub, style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
              value: _on.contains(t.label),
              onChanged: (v) => setState(() => v ? _on.add(t.label) : _on.remove(t.label)),
            ),
        ]),
        const SizedBox(height: 20),
        _group([
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text('Helper only', style: TextStyle(fontSize: 15.5, color: AppColors.textPrimary)),
            subtitle: Text(
              'Other agents call it; it does not show in the chat picker',
              style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
            ),
            value: _helper,
            onChanged: (v) => setState(() => _helper = v),
          ),
        ]),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, style: const TextStyle(color: AppColors.danger)),
        ],
      ],
    );
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
    child: Text(
      t,
      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textTertiary),
    ),
  );

  Widget _group(List<Widget> children) => GlassCard(child: Column(children: children));

  Widget _field(TextEditingController c, String label, String hint, {required int lines}) => GlassCard(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
        TextField(
          controller: c,
          minLines: lines,
          maxLines: lines == 1 ? 1 : 16,
          style: TextStyle(fontSize: 15.5, color: AppColors.textPrimary, height: 1.4),
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.only(top: 6),
            hintText: hint,
            hintStyle: TextStyle(color: AppColors.textTertiary),
          ),
        ),
      ],
    ),
  );
}
