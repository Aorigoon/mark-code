import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/back_icon.dart';
import '../../../core/widgets/mui_background.dart';
import '../../../core/widgets/settings_ui.dart';
import '../../../services/app_hooks.dart';
import '../../../services/memory_store.dart';
import '../../shell/glass_search_bar.dart';

/// Settings > Memory, laid out like the Profile page: solid cards with
/// toggles, then Export (the memory summary) and Import (from another AI).
class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key});
  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  final _m = MemoryStore.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_m.load());
  }

  void _push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  void _snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _forgetAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Forget everything?'),
        content: const Text('Mark will forget everything in your memory summary.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Forget all')),
        ],
      ),
    );
    if (ok == true) {
      await _m.clear();
      if (mounted) _snack('Memory cleared');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _m,
        builder: (context, _) => MuiPage(
          title: 'Memory',
          children: [
            SettingsGroup(
              solid: true,
              children: [
                _SwitchRow(
                  title: 'Generate memory from chats',
                  subtitle: 'Mark keeps your memory up to date as you chat.',
                  value: _m.autoGenerate,
                  onChanged: _m.setAutoGenerate,
                ),
                _SwitchRow(
                  title: 'Include sensitive topics',
                  subtitle: 'Let Mark save details like health or religious beliefs.',
                  value: _m.sensitive,
                  onChanged: _m.setSensitive,
                ),
              ],
            ),
            SettingsGroup(
              solid: true,
              children: [
                _NavRow(
                  icon: Icons.notes_rounded,
                  title: 'Memory summary',
                  subtitle: _m.isEmpty ? 'Nothing saved yet' : memoryUpdatedLabel(_m.updated),
                  onTap: () => _push(const MemorySummaryScreen()),
                ),
                _NavRow(
                  icon: Icons.block_rounded,
                  title: 'Topics to skip',
                  subtitle: _m.skipTopics.isEmpty ? 'Tell Mark what never to save' : _m.skipTopics.join(', '),
                  onTap: () => _push(const MemorySkipScreen()),
                ),
                _NavRow(
                  icon: Icons.upload_rounded,
                  title: 'Export memory',
                  subtitle: 'Copy or share it to any other AI',
                  onTap: () => _push(const MemoryExportScreen()),
                ),
                _NavRow(
                  icon: Icons.download_rounded,
                  title: 'Import memory',
                  subtitle: 'From ChatGPT, Gemini, Claude or any AI',
                  onTap: () => _push(const MemoryImportScreen()),
                ),
                if (!_m.isEmpty)
                  SettingsRow(
                    icon: Icons.delete_outline_rounded,
                    label: 'Forget all memory',
                    iconColor: AppColors.danger,
                    chevron: false,
                    onTap: _forgetAll,
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
              child: Text('Your memory stays on this phone.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
            ),
          ],
        ),
      );
}

class _SwitchRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({required this.title, required this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                const SizedBox(height: 4),
                Text(subtitle, style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textSecondary)),
              ]),
            ),
            const SizedBox(width: 12),
            Switch(value: value, onChanged: onChanged),
          ]),
        ),
      );
}

class _NavRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool chevron;
  const _NavRow({required this.icon, required this.title, required this.subtitle, this.onTap, this.chevron = true});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Icon(icon, size: 22, color: AppColors.textPrimary),
              const SizedBox(width: 18),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontSize: 16, color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                ]),
              ),
              if (chevron) Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
            ]),
          ),
        ),
      );
}

/// Round frosted button for the summary's top bar.
class _RoundButton extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  const _RoundButton({required this.child, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.textPrimary.withValues(alpha: 0.10),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(dimension: 50, child: Center(child: child)),
        ),
      );
}

/// The full memory, topic by topic, with "Ask or update" at the bottom.
class MemorySummaryScreen extends StatefulWidget {
  const MemorySummaryScreen({super.key});
  @override
  State<MemorySummaryScreen> createState() => _MemorySummaryScreenState();
}

class _MemorySummaryScreenState extends State<MemorySummaryScreen> {
  final _m = MemoryStore.instance;
  final _ask = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ask.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _ask.dispose();
    super.dispose();
  }

  void _send() {
    final q = _ask.text.trim();
    if (q.isEmpty) return;
    _ask.clear();
    Navigator.of(context).popUntil((r) => r.isFirst);
    unawaited(AppHooks.startChat(
        'About my memory (${MemoryStore.fileGuest}): $q\n\nIf this asks to add, change or forget something, update that file.'));
  }

  Future<void> _menu(BuildContext anchor) async {
    final fg = AppColors.textPrimary;
    final v = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(34))),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                    color: AppColors.textTertiary.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(3))),
            const SizedBox(height: 26),
            Text('About memory',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: fg)),
            const SizedBox(height: 14),
            Text(
              'This page is a short overview of what Mark remembers about you, not a complete list. '
              'Ask below to add, change or forget something.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.5, height: 1.45, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final (id, icon, label) in [
                ('copy', Icons.copy_rounded, 'Copy'),
                ('edit', Icons.edit_outlined, 'Edit'),
                ('forget', Icons.delete_outline_rounded, 'Forget all'),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Material(
                    color: AppColors.ink.withValues(alpha: 0.07),
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => Navigator.pop(c, id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(icon, size: 17, color: id == 'forget' ? AppColors.danger : fg),
                          const SizedBox(width: 6),
                          Text(label,
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: id == 'forget' ? AppColors.danger : fg)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 24),
            Row(children: [
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: fg,
                      side: BorderSide(color: AppColors.ink.withValues(alpha: 0.18)),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Cancel', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: fg,
                      foregroundColor: AppColors.background,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Got it', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted) return;
    switch (v) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: _m.text.trim()));
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Memory copied')));
      case 'edit':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const _MemoryEditScreen()));
      case 'forget':
        await _m.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: MuiBackground(
        child: ListenableBuilder(
          listenable: _m,
          builder: (context, _) {
            final topics = _m.topics;
            return Stack(children: [
              Positioned.fill(
                child: topics.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Text('Nothing here yet.\nChat with Mark or import your memory.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 16, height: 1.5, color: AppColors.textSecondary)),
                        ),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(24, top + 96, 24, bottom + 110),
                        children: [
                          for (final t in topics) ...[
                            Text(t.title,
                                style: TextStyle(
                                    fontSize: 25, fontWeight: FontWeight.w800, height: 1.25, color: fg)),
                            const SizedBox(height: 8),
                            SelectableText(t.body,
                                style: TextStyle(fontSize: 17, height: 1.6, color: fg.withValues(alpha: 0.92))),
                            const SizedBox(height: 30),
                          ],
                        ],
                      ),
              ),
              // Top bar: back, title + updated, menu.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: Container(
                  padding: EdgeInsets.fromLTRB(16, top + 10, 16, 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.background.withValues(alpha: 0.95),
                        AppColors.background.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  child: Row(children: [
                    _RoundButton(onTap: () => Navigator.maybePop(context), child: MarkBackIcon(color: fg)),
                    Expanded(
                      child: Column(children: [
                        Text('Memory summary',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg)),
                        const SizedBox(height: 2),
                        Text(memoryUpdatedLabel(_m.updated),
                            style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                      ]),
                    ),
                    Builder(
                      builder: (b) => _RoundButton(
                          onTap: () => _menu(b), child: Icon(Icons.more_vert_rounded, color: fg)),
                    ),
                  ]),
                ),
              ),
              // Ask or update.
              Positioned(
                left: 16,
                right: 16,
                bottom: bottom + 14,
                child: Container(
                  height: 60,
                  padding: const EdgeInsets.only(left: 22, right: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: fg.withValues(alpha: 0.10)),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _ask,
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: (_) => _send(),
                        style: TextStyle(fontSize: 17, color: fg),
                        decoration: InputDecoration(
                          hintText: 'Ask or update',
                          hintStyle: TextStyle(color: AppColors.textTertiary),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isCollapsed: true,
                        ),
                      ),
                    ),
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 150),
                      opacity: _ask.text.trim().isEmpty ? 0.4 : 1,
                      child: IconButton(
                        onPressed: _send,
                        icon: Icon(Icons.arrow_upward_rounded, color: fg, size: 26),
                      ),
                    ),
                  ]),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// Plain editor for the whole memory file.
class _MemoryEditScreen extends StatefulWidget {
  const _MemoryEditScreen();
  @override
  State<_MemoryEditScreen> createState() => _MemoryEditScreenState();
}

class _MemoryEditScreenState extends State<_MemoryEditScreen> {
  late final _c = TextEditingController(text: MemoryStore.instance.text);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MuiPage(
        title: 'Edit memory',
        actions: [
          TextButton(
            onPressed: () async {
              await MemoryStore.instance.setText(_c.text);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
        children: [
          SolidCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
              child: TextField(
                controller: _c,
                maxLines: null,
                minLines: 14,
                style: TextStyle(fontSize: 15, height: 1.5, color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  hintText: '## Overview\nWrite what Mark should remember...',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text('Start each topic with "## " and a name.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
          const SizedBox(height: 30),
        ].map((w) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: w)).toList(),
      );
}

/// The prompt the user pastes into the other AI to get their memory out.
const memoryExportPrompt = '''You are helping me move my context from one AI assistant to another. Go through our past conversations and your saved memory, and write down everything you know about me.

Group it by topic, each starting with a markdown heading like "## Overview": who I am, my work and projects, interests, design and coding preferences, the people and places in my life, goals, and how I like you to answer. Under each heading write full sentences with real detail.

Output only the memory, nothing before or after it.''';

class _Source {
  final String name;
  final String logo;
  final String url;
  const _Source(this.name, this.logo, this.url);
}

const _sources = [
  _Source('ChatGPT', 'assets/logos/openai.png', 'https://chatgpt.com/'),
  _Source('Gemini', 'assets/logos/googlegemini.png', 'https://gemini.google.com/app'),
  _Source('Claude', 'assets/logos/anthropic.png', 'https://claude.ai/new'),
];

/// Import from another AI: copy our prompt there, paste its answer here.
class MemoryImportScreen extends StatefulWidget {
  const MemoryImportScreen({super.key});
  @override
  State<MemoryImportScreen> createState() => _MemoryImportScreenState();
}

class _MemoryImportScreenState extends State<MemoryImportScreen> {
  final _paste = TextEditingController();
  bool _copied = false;
  bool _open = false;
  String? _from;

  @override
  void initState() {
    super.initState();
    _paste.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(const ClipboardData(text: memoryExportPrompt));
    setState(() => _copied = true);
  }

  Widget _step(int n, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.textPrimary.withValues(alpha: 0.10), shape: BoxShape.circle),
            child: Text('$n',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          ),
        ]),
      );

  Widget _pill({required IconData icon, required String label, required VoidCallback? onTap, bool strong = false}) {
    final fg = AppColors.textPrimary;
    return Material(
      color: strong ? fg : fg.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: strong ? AppColors.background : fg),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: strong ? AppColors.background : fg)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    final ready = _paste.text.trim().isNotEmpty;
    return MuiPage(
      title: 'Import memory',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _step(1, 'Copy this prompt into your other AI'),
            SolidCard(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GestureDetector(
                    onTap: () => setState(() => _open = !_open),
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: ShaderMask(
                        shaderCallback: (r) => LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: _open ? [Colors.white, Colors.white] : [Colors.white, Colors.white, Colors.transparent],
                          stops: _open ? const [0, 1] : const [0, 0.55, 1],
                        ).createShader(r),
                        blendMode: BlendMode.dstIn,
                        child: Text(memoryExportPrompt,
                            maxLines: _open ? null : 4,
                            overflow: _open ? null : TextOverflow.clip,
                            style: TextStyle(fontSize: 14.5, height: 1.45, color: AppColors.textSecondary)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    _pill(
                        icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                        label: _copied ? 'Copied' : 'Copy',
                        strong: true,
                        onTap: _copy),
                    const Spacer(),
                    for (final s in _sources)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Tooltip(
                          message: 'Open ${s.name}',
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () async {
                              await _copy();
                              _from = s.name;
                              await launchUrl(Uri.parse(s.url), mode: LaunchMode.externalApplication);
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(s.logo, width: 40, height: 40, fit: BoxFit.cover),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 26),
            _step(2, 'Paste the answer here'),
            SolidCard(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 14, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    controller: _paste,
                    minLines: 6,
                    maxLines: 12,
                    style: TextStyle(fontSize: 15, height: 1.45, color: fg),
                    decoration: InputDecoration(
                      hintText: 'Paste your memory here...',
                      hintStyle: TextStyle(color: AppColors.textTertiary),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                    ),
                  ),
                  Row(children: [
                    _pill(
                      icon: Icons.content_paste_rounded,
                      label: 'Paste',
                      onTap: () async {
                        final d = await Clipboard.getData(Clipboard.kTextPlain);
                        if (d?.text != null) _paste.text = d!.text!;
                      },
                    ),
                    const Spacer(),
                    _pill(
                      icon: Icons.add_rounded,
                      label: 'Add memory',
                      strong: ready,
                      onTap: !ready
                          ? null
                          : () async {
                              await MemoryStore.instance.importText(_paste.text, from: _from);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(const SnackBar(content: Text('Added to your memory')));
                              Navigator.pop(context);
                            },
                    ),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                  'Mark sorts what you add into topics in your memory summary. It stays on this phone.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.textTertiary)),
            ),
            const SizedBox(height: 32),
          ]),
        ),
      ],
    );
  }
}

/// Export: the whole memory ready to copy, share as text or as a file.
class MemoryExportScreen extends StatelessWidget {
  const MemoryExportScreen({super.key});

  static const _prefix =
      'Here is my memory from Mark. Please remember these details about me and use them in our chats:\n\n';

  Widget _action(BuildContext context, IconData icon, String label, VoidCallback? onTap) => Expanded(
        child: Material(
          color: AppColors.textPrimary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(children: [
                Icon(icon, color: AppColors.textPrimary),
                const SizedBox(height: 6),
                Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: MemoryStore.instance,
        builder: (context, _) {
          final m = MemoryStore.instance;
          final text = m.text.trim();
          final empty = m.isEmpty;
          void snack(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
          return MuiPage(
            title: 'Export memory',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 0, 6, 14),
                    child: Text('Take your memory to ChatGPT, Gemini, Claude or any other AI. Paste it into a new chat there.',
                        style: TextStyle(fontSize: 14.5, height: 1.4, color: AppColors.textSecondary)),
                  ),
                  Row(children: [
                    _action(context, Icons.copy_rounded, 'Copy', empty
                        ? null
                        : () {
                            Clipboard.setData(ClipboardData(text: '$_prefix$text'));
                            snack('Memory copied');
                          }),
                    const SizedBox(width: 10),
                    _action(context, Icons.ios_share_rounded, 'Share', empty
                        ? null
                        : () => SharePlus.instance.share(ShareParams(text: '$_prefix$text'))),
                    const SizedBox(width: 10),
                    _action(context, Icons.description_outlined, 'File', empty
                        ? null
                        : () async {
                            final dir = await getTemporaryDirectory();
                            final f = File('${dir.path}/mark-memory.md');
                            await f.writeAsString(text);
                            await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
                          }),
                  ]),
                  const SizedBox(height: 18),
                  SolidCard(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: empty
                          ? Text('Your memory is empty.',
                              style: TextStyle(fontSize: 15, color: AppColors.textSecondary))
                          : SelectableText(text,
                              style: TextStyle(
                                  fontSize: 14.5, height: 1.5, color: AppColors.textSecondary)),
                    ),
                  ),
                  const SizedBox(height: 32),
                ]),
              ),
            ],
          );
        },
      );
}

/// Topics the user never wants Mark to save: typed in the bottom bar,
/// listed with a remove button each.
class MemorySkipScreen extends StatefulWidget {
  const MemorySkipScreen({super.key});
  @override
  State<MemorySkipScreen> createState() => _MemorySkipScreenState();
}

class _MemorySkipScreenState extends State<MemorySkipScreen> {
  final _c = TextEditingController();

  @override
  void initState() {
    super.initState();
    _c.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final v = _c.text.trim();
    if (v.isEmpty) return;
    await MemoryStore.instance.addSkip(v);
    _c.clear();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: MemoryStore.instance,
        builder: (context, _) {
          final m = MemoryStore.instance;
          final fg = AppColors.textPrimary;
          return MuiPage(
            title: 'Topics to skip',
            subtitle: 'Mark never saves anything about these.',
            padding: const EdgeInsets.symmetric(horizontal: 16),
            bottomBar: GlassSearchBar(
              controller: _c,
              hint: 'Add a topic',
              icon: Icons.block_rounded,
              onSubmitted: (_) => _add(),
              trailing: AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: _c.text.trim().isEmpty ? 0.35 : 1,
                child: IconButton(
                  onPressed: _add,
                  icon: Icon(Icons.arrow_upward_rounded, color: fg),
                ),
              ),
            ),
            children: [
              if (m.skipTopics.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 60, 20, 0),
                  child: Text('No topics yet.\nType one below, like "my health" or "salary".',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, height: 1.5, color: AppColors.textSecondary)),
                )
              else
                SolidCard(
                  child: Column(children: [
                    for (var i = 0; i < m.skipTopics.length; i++) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.only(left: 56, right: 16),
                          child: Divider(height: 1, color: AppColors.ink.withValues(alpha: 0.07)),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                        child: Row(children: [
                          Icon(Icons.block_rounded, size: 22, color: AppColors.danger),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Text(m.skipTopics[i], style: TextStyle(fontSize: 16, color: fg)),
                          ),
                          IconButton(
                            tooltip: 'Remove',
                            onPressed: () => m.removeSkip(m.skipTopics[i]),
                            icon: Icon(Icons.close_rounded, color: AppColors.textSecondary),
                          ),
                        ]),
                      ),
                    ],
                  ]),
                ),
              const SizedBox(height: 120),
            ],
          );
        },
      );
}
