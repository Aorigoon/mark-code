import 'dart:async';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/sheet_ui.dart';
import '../agent/state/agent_controller.dart';
import '../agent/widgets/slash_command_sheet.dart' show ProjectTag;
import '../shell/glass_search_bar.dart';
import '../settings/pages/agent_editor_screen.dart';
import 'github_skill_import.dart';
import '../../services/app_hooks.dart';
import '../../services/skill_vault.dart';
import 'skill_editor_screen.dart';
import 'skill_repository.dart';

/// Skills and agents, each in its own section. The bottom bar holds a search
/// field (name or description) and an "Add" pill that opens a sheet with the
/// actions for the section you're in (write, import from GitHub, create).
///
/// Global skills (~/.config/opencode/skills, available in every project) are
/// listed first; project-local skills (`<project>/.opencode/skills`) follow,
/// grouped per project with a "Project" label, the current project first.
/// The list is read from disk each time the page opens, when the app comes
/// back to the front, and on pull-to-refresh.
class SkillsScreen extends StatefulWidget {
  /// Current project folder (guest path); defaults to the chat's directory.
  final String? directory;
  const SkillsScreen({super.key, this.directory});

  @override
  State<SkillsScreen> createState() => _SkillsScreenState();
}

typedef _SkillLists = ({List<SkillDoc> global, Map<String, List<SkillDoc>> projects});

class _SkillsScreenState extends State<SkillsScreen> with WidgetsBindingObserver {
  late Future<_SkillLists> _future = _load(defaults: true);
  final bool _agents = false;
  final _search = TextEditingController();
  String _query = '';

  bool _match(SkillDoc d) {
    final q = _query.trim().toLowerCase();
    return q.isEmpty || d.name.toLowerCase().contains(q) || d.description.toLowerCase().contains(q);
  }

  String? get _current => widget.directory ?? AgentController.instance.directory;

  Future<_SkillLists> _load({bool defaults = false}) async {
    if (defaults) await SkillRepository.ensureDefaults().catchError((_) {});
    final global = await SkillRepository.list();
    Map<String, List<SkillDoc>> projects = {};
    try {
      projects = await SkillRepository.listAllProjects();
    } catch (_) {}
    // The project you're in comes first.
    final cur = _current;
    if (cur != null) {
      final name = SkillRepository.projectNameOf(cur);
      if (!projects.containsKey(name)) {
        final mine = await SkillRepository.listProject(cur);
        if (mine.isNotEmpty) projects[name] = mine;
      }
      final mine = projects.remove(name);
      if (mine != null) projects = {name: mine, ...projects};
    }
    return (global: global, projects: projects);
  }

  void _reload() => setState(() => _future = _load());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _reload();
  }

  Widget _row(SkillDoc d) => SheetRow(
        leading: const IconSquare(Icons.auto_awesome_outlined, size: 40),
        title: d.name,
        subtitle: d.description.isEmpty ? null : d.description,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (d.isProject) ...[const ProjectTag(), const SizedBox(width: 4)],
          const RowChevron(),
        ]),
        onTap: () => _open(doc: d),
      );

  Future<void> _open({SkillDoc? doc, SkillKind? newKind}) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => SkillEditorScreen(doc: doc, newKind: newKind)),
    );
    if (changed == true) _reload();
  }

  Future<void> _newAgent() async {
    final created =
        await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const AgentEditorScreen()));
    if (created == true) _reload();
  }

  Future<void> _plus() async {
    final pick = await showMuiSheet<String>(
      context,
      maxHeightFactor: 0.45,
      builder: (ctx) => SheetListView(
        title: _agents ? 'Add an agent' : 'Add a skill',
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          SheetCard(children: [
            if (!_agents) ...[
              SheetRow(
                leading: const IconSquare(Icons.edit_note_rounded, size: 40),
                title: 'Write a skill',
                subtitle: 'Name, when to use it, instructions',
                trailing: const RowChevron(),
                onTap: () => Navigator.pop(ctx, 'write'),
              ),
              SheetRow(
                leading: const IconSquare(Icons.cloud_download_outlined, size: 40),
                title: 'Import from GitHub',
                subtitle: 'Paste a repo, folder or SKILL.md link',
                trailing: const RowChevron(),
                onTap: () => Navigator.pop(ctx, 'github'),
              ),
            ] else
              SheetRow(
                leading: const IconSquare(Icons.smart_toy_outlined, size: 40),
                title: 'Create agent',
                subtitle: 'Emoji, tools and instructions',
                trailing: const RowChevron(),
                onTap: () => Navigator.pop(ctx, 'agent'),
              ),
          ]),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'write':
        await _open(newKind: SkillKind.skill);
      case 'github':
        await _importGithub();
      case 'agent':
        await _newAgent();
    }
  }

  Future<void> _importGithub() async {
    final ctl = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    final imported = await showMuiSheet<List<String>>(
      context,
      maxHeightFactor: 0.6,
      builder: (ctx) => _GithubImportSheet(controller: ctl),
    );
    if (imported != null && imported.isNotEmpty) {
      messenger.showSnackBar(SnackBar(
          content: Text(imported.length == 1 ? 'Added skill ${imported.first}' : 'Added ${imported.length} skills')));
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_SkillLists>(
      future: _future,
      builder: (context, snap) {
        Widget? empty;
        var docs = const <SkillDoc>[];
        var projects = const <String, List<SkillDoc>>{};
        if (snap.hasError) {
          empty = _Empty(
              icon: Icons.hourglass_empty_rounded,
              text: 'Linux is still starting. Open this page again in a moment.',
              action: 'Retry',
              onAction: _reload);
        } else if (!snap.hasData) {
          empty = const Center(child: CircularProgressIndicator(strokeWidth: 2));
        } else {
          docs = snap.data!.global.where((d) => (d.kind == SkillKind.agent) == _agents).toList();
          projects = _agents ? const <String, List<SkillDoc>>{} : snap.data!.projects;
          final hasAny = docs.isNotEmpty || projects.isNotEmpty;
          if (_query.trim().isNotEmpty) {
            docs = docs.where(_match).toList();
            projects = {
              for (final e in projects.entries)
                if (e.value.any(_match)) e.key: e.value.where(_match).toList(),
            };
          }
          if (hasAny && docs.isEmpty && projects.isEmpty) {
            empty = Center(
              child: Text('No skills found', style: TextStyle(color: AppColors.textSecondary, fontSize: 15)),
            );
          } else if (docs.isEmpty && projects.isEmpty) {
            empty = _Empty(
              icon: Icons.auto_awesome_outlined,
              text: 'No skills yet',
              action: 'Install default skills',
              onAction: () async {
                await SkillRepository.ensureDefaults().catchError((_) {});
                _reload();
              },
            );
          }
        }
        return MuiPage(
          title: 'Skills',
          // Search (~80%) and a separate "+ Add" pill, like the Schedule page.
          bottomBar: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: GlassSearchBar(
                controller: _search,
                hint: 'Search skills',
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            SafeArea(
              top: false,
              left: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 16, 12),
                child: Tooltip(
                  message: 'Add a skill',
                  child: GlassPillButton(icon: Icons.add_rounded, label: 'Add', compact: true, onTap: _plus),
                ),
              ),
            ),
          ]),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          onRefresh: () async {
            _reload();
            await _future.catchError((_) => (global: const <SkillDoc>[], projects: const <String, List<SkillDoc>>{}));
          },
          empty: empty,
          children: [
            const _VaultCard(),
            const SizedBox(height: 14),
            // Built-in skills apart from the ones the user or AI made later.
            if (docs.any((d) => d.builtIn)) ...[
              const SheetLabel('Built-in'),
              SheetCard(children: [for (final d in docs.where((d) => d.builtIn)) _row(d)]),
              const SizedBox(height: 18),
            ],
            if (docs.any((d) => !d.builtIn)) ...[
              const SheetLabel('Made by you or AI'),
              SheetCard(children: [for (final d in docs.where((d) => !d.builtIn)) _row(d)]),
            ],
            for (final e in projects.entries) ...[
              const SizedBox(height: 18),
              SheetLabel(e.key == SkillRepository.projectNameOf(_current ?? '/-') ? '${e.key} · this project' : e.key),
              SheetCard(children: [for (final d in e.value) _row(d)]),
            ],
          ],
        );
      },
    );
  }
}

/// "Keep a copy on this phone": skills and agents also go to the hidden
/// /storage/emulated/0/.Mark folder, so they come back after a reinstall.
class _VaultCard extends StatelessWidget {
  const _VaultCard();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: SkillVault.instance.enabled,
        builder: (context, on, _) => SheetCard(children: [
          SheetRow(
            leading: const IconSquare(Icons.shield_outlined, size: 40),
            title: 'Keep a copy on this phone',
            subtitle: on
                ? 'Saved in a hidden .Mark folder. They come back if you reinstall Mark.'
                : 'If Mark is deleted, your skills and agents stay safe',
            subtitleLines: 2,
            trailing: Switch(
              value: on,
              onChanged: (v) async {
                final ok = await SkillVault.instance.setEnabled(v);
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Allow storage access so Mark can keep the copy')));
                }
              },
            ),
          ),
        ]),
      );
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onAction;
  const _Empty({required this.icon, required this.text, required this.action, required this.onAction});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 40, color: AppColors.textTertiary),
            const SizedBox(height: 14),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary, fontSize: 15)),
            const SizedBox(height: 18),
            FilledButton(onPressed: onAction, child: Text(action)),
          ]),
        ),
      );
}

class _GithubImportSheet extends StatefulWidget {
  final TextEditingController controller;
  const _GithubImportSheet({required this.controller});

  @override
  State<_GithubImportSheet> createState() => _GithubImportSheetState();
}

class _GithubImportSheetState extends State<_GithubImportSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final link = widget.controller.text.trim();
      // A whole repository (or folder): Mark clones it in a chat and adds
      // every skill itself. A single SKILL.md link is still added directly.
      if (!GithubSkillImport.isSingleFile(link)) {
        if (link.isEmpty) throw 'Paste a GitHub link';
        Navigator.pop(context);
        unawaited(AppHooks.startChat(GithubSkillImport.agentPrompt(link)));
        return;
      }
      final names = await GithubSkillImport.import(link);
      if (mounted) Navigator.pop(context, names);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Import from GitHub', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Paste a repository link. Mark clones it in a chat and adds every skill in it.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
          const SizedBox(height: 18),
          TextField(
            controller: widget.controller,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'github.com/owner/repo',
              prefixIcon: Icon(Icons.link_rounded),
            ),
            onSubmitted: (_) => _go(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            height: 50,
            child: FilledButton(
              onPressed: _busy ? null : _go,
              child: Text(_busy ? 'Importing…' : 'Import with Mark'),
            ),
          ),
        ]),
      );
}
