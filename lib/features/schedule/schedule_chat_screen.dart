import 'package:termoox/core/widgets/back_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_controller.dart' show BackgroundTint;
import '../../core/widgets/mui_background.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/simple_sheet.dart';
import '../../services/opencode/opencode_client.dart';
import '../agent/chat_view.dart';
import '../agent/state/agent_controller.dart';
import '../agent/widgets/chat_notice.dart';
import '../agent/widgets/message_view.dart' show CollapsibleBubbleText;
import '../agent/widgets/model_sheet.dart' show pickModel;
import '../agent/widgets/thinking_sheet.dart' show showThinkingSheet;
import 'schedule_editor.dart';
import 'schedule_format.dart';
import 'schedule_live_run.dart';
import 'schedule_store.dart';

/// One schedule as a full agent chat, like a project chat: the schedule's
/// own OpenCode session (every run and everything the user says), rendered
/// by the main [ChatView] with the same composer, model and thinking pickers,
/// tool steps, markdown and cards (ask_user, request_secret, ...).
///
/// The big title, the timing chip and the instructions scroll with the
/// conversation; once scrolled, a compact title shows in the glass top bar.
/// The model and thinking level picked here are saved on the schedule and
/// used by every run. "Run now" runs in the app and streams live.
class ScheduleChatScreen extends StatefulWidget {
  final String taskId;
  const ScheduleChatScreen({super.key, required this.taskId});

  @override
  State<ScheduleChatScreen> createState() => _ScheduleChatScreenState();
}

class _ScheduleChatScreenState extends State<ScheduleChatScreen> with WidgetsBindingObserver {
  final _store = ScheduleStore.instance;
  final _agent = AgentController.instance;
  final _live = ScheduleLiveRun.instance;
  final _compact = ValueNotifier<bool>(false);
  Timer? _poll;
  bool _ensuring = false;

  static const _barH = 56.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store.addListener(_changed);
    _live.addListener(_changed);
    _agent.server.addListener(_ensureSession);
    // Run records come from the runner (also the background isolate).
    _poll = Timer.periodic(const Duration(seconds: 5), (t) {
      _store.reload(); // only rebuilds when a run or task was saved
      if (t.tick % 12 == 0) _changed(); // keeps "Next today 08:00" style labels current
    });
    (_store.loaded ? Future<void>.value() : _store.reload()).then((_) => _ensureSession());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _store.removeListener(_changed);
    _live.removeListener(_changed);
    _agent.server.removeListener(_ensureSession);
    _poll?.cancel();
    _compact.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _store.reload();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  ScheduledTask? get _task => _store.tasks.where((t) => t.id == widget.taskId).firstOrNull;

  /// The schedule's chat: its saved session, else the one earlier runs used;
  /// a missing or deleted one is created in the schedule's folder and saved.
  Future<void> _ensureSession() async {
    final t = _task;
    if (t == null || _ensuring || !_agent.server.isRunning) return;
    _ensuring = true;
    final client = OpenCodeClient(baseUrl: _agent.client.baseUrl)..directory = t.projectDir;
    try {
      final known = t.sessionId ?? ScheduleStore.sessionOf(_store.history[t.id] ?? const []);
      if (known != null) {
        try {
          _agent.store.upsertSession(await client.getSession(known));
          if (t.sessionId != known) await _store.upsert(t.copyWith(sessionId: known));
          return;
        } catch (_) {}
      }
      final s = await client.createSession(title: t.title);
      _agent.store.upsertSession(s);
      _agent.store.setMessages(s.id, []);
      await _store.upsert(t.copyWith(sessionId: s.id));
    } catch (_) {
      // The chat creates one on first send (see onSessionChanged).
    } finally {
      client.close();
      _ensuring = false;
    }
  }

  Future<void> _save(ScheduledTask t) => _store.upsert(t);

  Future<void> _runNow(ScheduledTask t) async {
    if (!t.enabled) {
      _toast('This schedule is paused. Resume it from the menu first.');
      return;
    }
    if (_live.isRunning(t.id)) return;
    final r = await _live.run(t.id);
    if (!mounted || r == null) return;
    if (r.status == 'error') _toast(friendlyProviderError(r.summary ?? 'The run failed.'));
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _edit(ScheduledTask t) async {
    final saved = await Navigator.push<ScheduledTask>(
      context,
      MaterialPageRoute(builder: (_) => ScheduleEditorScreen(task: t)),
    );
    if (saved != null) await _save(saved);
  }

  Future<void> _menu(ScheduledTask t) async {
    final pick = await showSimpleSheet(
      context,
      title: t.title,
      rows: ['Edit', t.enabled ? 'Pause' : 'Resume', 'Delete'],
      danger: {'Delete'},
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'Edit':
        await _edit(t);
      case 'Pause':
        await _store.setEnabled(t.id, false);
      case 'Resume':
        await _store.setEnabled(t.id, true);
      case 'Delete':
        final sure = await showSimpleSheet(
          context,
          title: 'Delete "${t.title}"?',
          rows: ['Delete'],
          danger: {'Delete'},
        );
        if (sure != 'Delete' || !mounted) return;
        await _store.delete(t.id);
        if (mounted) Navigator.pop(context);
    }
  }

  // ------------------------------------------------------------ model

  /// The schedule's model, else the app's current pick.
  ModelChoice _choice(ScheduledTask t) =>
      t.model == null ? ModelChoice(_agent.selectedModelRef, _agent.selectedVariant) : ModelChoice(t.model, t.variant);

  Future<void> _pickModel(ScheduledTask t) async {
    final m = await pickModel(context, selectedRef: t.model ?? _agent.selectedModelRef);
    if (m == null) return;
    await _save(t.copyWith(model: m.ref, clearVariant: true));
  }

  Future<void> _pickThinking(ScheduledTask t) async {
    final c = _choice(t);
    await showThinkingSheet(
      context,
      model: _agent.providers.findRef(c.ref) ?? _agent.selectedModel,
      current: c.variant,
      onPick: (v) {
        final ref = c.ref;
        final base = ref == null ? t : t.copyWith(model: ref);
        _save(v == null ? base.copyWith(clearVariant: true) : base.copyWith(variant: v));
      },
    );
  }

  String _systemFor(ScheduledTask t) =>
      'This chat belongs to the scheduled task "${t.title}" (${t.scheduleLabel}). Each run of the task sends its '
      'instructions here, and the user can talk to you about it between runs. The task\'s current instructions:\n'
      '${t.prompt.trim()}\n'
      'The user changes the instructions and timing from this page (the timing chip and the Edit button above '
      'the chat).';

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final t = _task;
    if (t == null) {
      return MuiPage(
        title: 'Schedule',
        empty: Center(
          child: Text(
            _store.loaded ? 'This schedule was deleted.' : '',
            style: TextStyle(fontSize: 16, color: AppColors.textTertiary),
          ),
        ),
      );
    }
    final top = MediaQuery.paddingOf(context).top;
    final running = _live.isRunning(t.id) || (_store.runs[t.id] != null && effectiveStatus(_store.runs[t.id]!) == 'running');
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MuiBackground(
        child: Stack(children: [
          Positioned.fill(
            child: ChatView(
              key: ValueKey('schedule-chat-${t.id}'),
              sessionId: t.sessionId ?? ScheduleStore.sessionOf(_store.history[t.id] ?? const []),
              directory: t.projectDir,
              projectName: t.projectDir?.split('/').last,
              onSessionChanged: (sid) {
                final cur = _task;
                if (cur != null && cur.sessionId != sid) _save(cur.copyWith(sessionId: sid));
              },
              showHeader: false,
              topInset: _barH,
              onScroll: (o) {
                final c = o > 56;
                if (c != _compact.value) _compact.value = c;
              },
              header: _ScheduleHeader(
                task: t,
                summary: scheduleSummary(t, _store.runs[t.id]),
                running: running,
                onTiming: () => _edit(t),
                onEdit: () => _edit(t),
              ),
              footer: _lastRunNotice(t),
              modelChoice: _choice(t),
              onPickModel: () => _pickModel(t),
              onPickThinking: () => _pickThinking(t),
              extraSystem: _systemFor(t),
            ),
          ),
          Positioned(left: 0, right: 0, top: 0, child: _topBar(t, top, running)),
        ]),
      ),
    );
  }

  /// A run that failed before the model could answer (engine down, provider
  /// outage) leaves nothing in the chat: say why at the end of it.
  Widget? _lastRunNotice(ScheduledTask t) {
    final r = _store.runs[t.id];
    if (r == null) return null;
    final status = effectiveStatus(r);
    if (status != 'error' && status != 'timeout' && status != 'interrupted') return null;
    final why = (r.summary ?? '').trim();
    final head = switch (status) {
      'timeout' => 'The last run timed out.',
      'interrupted' => 'The last run was interrupted.',
      _ => 'The last run failed.',
    };
    return ChatNotice(key: const ValueKey('schedule-last-run'), text: why.isEmpty ? head : '$head ${friendlyProviderError(why)}');
  }

  Widget _topBar(ScheduledTask t, double top, bool running) {
    final bg = BackgroundTint.colors(AppColors.light).first;
    return Stack(children: [
      Positioned.fill(
        child: IgnorePointer(
          child: ValueListenableBuilder<bool>(
            valueListenable: _compact,
            builder: (context, c, _) => AnimatedOpacity(
              opacity: c ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [bg, bg.withValues(alpha: 0.85), bg.withValues(alpha: 0)],
                    stops: const [0, 0.6, 1],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(12, top + 6, 12, 8),
        child: SizedBox(
          height: 42,
          child: Row(children: [
            GlassCircleButton(
              tooltip: 'Back',
              onTap: () => Navigator.maybePop(context),
              child: MarkBackIcon(size: 23, color: AppColors.textPrimary),
            ),
            Expanded(
              child: ValueListenableBuilder<bool>(
                valueListenable: _compact,
                builder: (context, c, _) => AnimatedOpacity(
                  opacity: c ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(t.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  ),
                ),
              ),
            ),
            GlassCircleButton(
              tooltip: running ? 'Running' : 'Run now',
              onTap: running ? null : () => _runNow(t),
              child: running
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 1.8, color: AppColors.textPrimary),
                    )
                  : Icon(Icons.play_arrow_rounded, size: 23, color: AppColors.textPrimary),
            ),
            const SizedBox(width: 8),
            GlassCircleButton(
              tooltip: 'Schedule options',
              onTap: () => _menu(t),
              child: Icon(Icons.more_horiz_rounded, size: 22, color: AppColors.textPrimary),
            ),
          ]),
        ),
      ),
    ]);
  }
}

/// Scrolls away with the chat: big title, the timing chip (tap to change
/// when it runs) and the instructions every run follows.
class _ScheduleHeader extends StatelessWidget {
  final ScheduledTask task;
  final String summary;
  final bool running;
  final VoidCallback onTiming;
  final VoidCallback onEdit;
  const _ScheduleHeader({
    required this.task,
    required this.summary,
    required this.running,
    required this.onTiming,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final project = task.projectDir?.split('/').last;
    final next = summary.startsWith(task.scheduleLabel) ? summary.substring(task.scheduleLabel.length).replaceFirst(' · ', '') : summary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 12),
          child: Text(task.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 32, height: 1.15, letterSpacing: -0.8, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _Chip(
            key: const ValueKey('schedule-timing-chip'),
            icon: Icons.schedule_rounded,
            label: task.scheduleLabel,
            trailing: Icons.expand_more_rounded,
            onTap: onTiming,
          ),
          if (project != null) _Chip(icon: Icons.folder_outlined, label: project),
          if (running)
            const _Chip(icon: Icons.bolt_rounded, label: 'Running now')
          else if (next.isNotEmpty)
            Text(next, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
        ]),
        const SizedBox(height: 14),
        GlassCard(
          radius: 20,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text('Instructions',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textTertiary)),
                ),
                TextButton.icon(
                  onPressed: onEdit,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: CollapsibleBubbleText(text: task.prompt.trim(), selectable: false, maxLines: 4),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
          child: Text(
            task.enabled
                ? 'Every run happens in this chat. Talk to Mark here like any chat.'
                : 'Paused. Resume it from the menu to run again.',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.textTertiary),
          ),
        ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final IconData? trailing;
  final VoidCallback? onTap;
  const _Chip({super.key, required this.icon, required this.label, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.ink.withValues(alpha: 0.08),
        shape: StadiumBorder(side: BorderSide(color: AppColors.ink.withValues(alpha: 0.10), width: 0.8)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 7, 12, 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 15, color: AppColors.textPrimary),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
              if (trailing != null) ...[
                const SizedBox(width: 2),
                Icon(trailing, size: 17, color: AppColors.textSecondary),
              ],
            ]),
          ),
        ),
      );
}
