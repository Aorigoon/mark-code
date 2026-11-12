import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/back_icon.dart';
import '../../core/widgets/mui_background.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/simple_sheet.dart';
import '../agent/chat_view.dart';
import '../agent/composer/attachment.dart';
import '../agent/state/agent_controller.dart';
import '../shell/top_bar.dart' show GlassBlur;
import 'automation_build_composer.dart';
import 'automation_canvas.dart';
import 'automation_engine.dart';
import 'automation_history.dart';
import 'automation_store.dart';
import 'automations_screen.dart' show showAutomationNameSheet;

/// Small chip for an automation's facts (trigger, agents, status).
class AutoChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  final Color? color;
  const AutoChip({super.key, required this.icon, required this.text, this.onTap, this.color});

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.ink.withValues(alpha: AppColors.light ? 0.06 : 0.08),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 6, 11, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 14, color: color ?? AppColors.textSecondary),
              const SizedBox(width: 5),
              Flexible(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: color ?? AppColors.textSecondary)),
              ),
            ]),
          ),
        ),
      );
}

/// Bottom bar of an automation: a search-bar style "Build with AI" field
/// with a "Workspace" button beside it (it reads "Edit" once the automation
/// has a trigger or agents) that opens the canvas. Tapping the field
/// stretches it sideways over that button into a chat box (text and send).
class AutomationBuildBar extends StatefulWidget {
  final ValueChanged<String> onSend;
  final VoidCallback onAction;
  final String actionLabel;
  final IconData actionIcon;
  final bool startOpen;
  const AutomationBuildBar(
      {super.key,
      required this.onSend,
      required this.onAction,
      this.actionLabel = 'Workspace',
      this.actionIcon = Icons.account_tree_outlined,
      this.startOpen = false});

  @override
  State<AutomationBuildBar> createState() => AutomationBuildBarState();
}

class AutomationBuildBarState extends State<AutomationBuildBar> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  late bool _open = widget.startOpen;
  final _btnKey = GlobalKey();
  double _btnW = 92;

  bool get open => _open;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus && !_open) setState(() => _open = true);
    });
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void close() {
    _focus.unfocus();
    if (_input.text.trim().isEmpty) setState(() => _open = false);
  }

  void _send() {
    final t = _input.text.trim();
    if (t.isEmpty) return;
    _input.clear();
    _focus.unfocus();
    setState(() => _open = false);
    widget.onSend(t);
  }

  @override
  Widget build(BuildContext context) {
    // The field stops just short of the button; its real width is read
    // after layout so any label (Workspace / Edit) lines up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final w = _btnKey.currentContext?.size?.width;
      if (w != null && mounted && (w - _btnW).abs() > 0.5) setState(() => _btnW = w);
    });
    final newW = _btnW;
    final has = _input.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Stack(alignment: Alignment.bottomRight, children: [
          // The Workspace/Edit button sits under the field and is covered when it opens.
          AnimatedOpacity(
            opacity: _open ? 0 : 1,
            duration: const Duration(milliseconds: 160),
            child: IgnorePointer(
              ignoring: _open,
              child: GlassPillButton(
                  key: _btnKey,
                  icon: widget.actionIcon, label: widget.actionLabel, compact: true, onTap: widget.onAction),
            ),
          ),
          AnimatedPadding(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.only(right: _open ? 0 : newW + 8),
            child: GlassBlur(
              radius: 27,
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 54),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 10, 16),
                      child: Icon(Icons.auto_awesome_rounded, size: 20, color: AppColors.textSecondary),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: TextField(
                          controller: _input,
                          focusNode: _focus,
                          minLines: 1,
                          maxLines: _open ? 6 : 1,
                          textCapitalization: TextCapitalization.sentences,
                          style: TextStyle(fontSize: 16, height: 1.35, color: AppColors.textPrimary),
                          decoration: InputDecoration(
                            hintText: 'Build with AI',
                            hintStyle: TextStyle(fontSize: 16, color: AppColors.textTertiary),
                            filled: false,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                    if (_open)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: Material(
                          color: has ? AppColors.accent : AppColors.ink.withValues(alpha: 0.08),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: has ? _send : null,
                            child: SizedBox(
                              width: 38,
                              height: 38,
                              child: Icon(Icons.arrow_upward_rounded,
                                  size: 20, color: has ? AppColors.onAccent : AppColors.textTertiary),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 14),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// One automation's own page, in the Schedules style: its name, then its
/// Build with AI chats like the chat list. The bottom bar is "Build with
/// AI" with Workspace (Edit once built) beside it, which opens the canvas.
class AutomationHomeScreen extends StatefulWidget {
  final String automationId;

  /// Starts with the Build with AI box open (screenshot tests).
  final bool building;
  const AutomationHomeScreen({super.key, required this.automationId, this.building = false});

  @override
  State<AutomationHomeScreen> createState() => _AutomationHomeScreenState();
}

class _AutomationHomeScreenState extends State<AutomationHomeScreen> {
  final _store = AutomationStore.instance;
  final _agent = AgentController.instance;
  final _bar = GlobalKey<AutomationBuildBarState>();
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    _agent.store.addListener(_changed);
    AutomationEngine.live.addListener(_changed);
    _store.reload();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _store.reload());
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    _agent.store.removeListener(_changed);
    AutomationEngine.live.removeListener(_changed);
    _poll?.cancel();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Automation? get _a => _store.byId(widget.automationId);

  void _canvas() => Navigator.push(
      context, MaterialPageRoute(builder: (_) => AutomationCanvasScreen(automationId: widget.automationId)));

  void _openChat(String? sid, {String? text}) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AutomationBuilderChatScreen(automationId: widget.automationId, sessionId: sid, firstText: text),
        ),
      );

  void _send(String text) {
    final a = _a;
    if (a != null) _openChat(null, text: AutomationBuildComposer.prompt(a, text));
  }

  Future<void> _menu() async {
    final a = _a;
    if (a == null) return;
    final pick = await showSimpleSheet(
      context,
      title: a.title,
      rows: ['Rename', a.enabled ? 'Pause' : 'Resume', 'Run history', 'Delete automation'],
      danger: {'Delete automation'},
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'Rename':
        final name = await showAutomationNameSheet(context, initial: a.title);
        if (name != null) await _store.upsert(a.copyWith(title: name));
      case 'Pause':
        await _store.upsert(a.copyWith(enabled: false));
      case 'Resume':
        await _store.upsert(a.copyWith(enabled: true));
      case 'Run history':
        await Navigator.push(
            context, MaterialPageRoute(builder: (_) => AutomationHistoryScreen(automationId: a.id)));
      case 'Delete automation':
        final sure = await showSimpleSheet(context, title: 'Delete "${a.title}"?', rows: ['Delete'], danger: {'Delete'});
        if (sure != 'Delete' || !mounted) return;
        await _store.delete(a.id);
        if (mounted) Navigator.pop(context);
    }
  }

  String _when(DateTime? t) {
    if (t == null) return '';
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    if (t.year == now.year && t.month == now.month && t.day == now.day) return '${two(t.hour)}:${two(t.minute)}';
    final d = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
    if (d == 1) return 'Yesterday';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${t.day} ${m[t.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (a == null) return const MuiPage(title: '', children: []);
    final chats = [...a.chats.reversed];
    final built = a.nodes.isNotEmpty || a.trigger.kind != AutoTriggerKind.manual;
    return PopScope(
      canPop: !(_bar.currentState?.open ?? false),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _bar.currentState?.close();
        setState(() {});
      },
      child: MuiPage(
        title: a.title,
        barCenter: AutoNameChip(title: a.title, onTap: _canvas),
        actions: [
          GlassCircleButton(
            tooltip: 'More',
            onTap: _menu,
            child: Icon(Icons.more_horiz_rounded, size: 22, color: AppColors.textPrimary),
          ),
        ],
        bottomBar: AutomationBuildBar(
          key: _bar,
          onSend: _send,
          onAction: _canvas,
          actionLabel: built ? 'Edit' : 'Workspace',
          actionIcon: built ? Icons.edit_outlined : Icons.account_tree_outlined,
          startOpen: widget.building,
        ),
        children: [
          if (chats.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 28, 0),
              child: Text(
                'Tell Mark what this automation should do. It builds the trigger and the agents for you.',
                style: TextStyle(color: AppColors.textTertiary, fontSize: 17, height: 1.4),
              ),
            ),
          for (final sid in chats)
            _ChatRow(
              title: (_agent.store.session(sid)?.title.trim().isNotEmpty ?? false)
                  ? _agent.store.session(sid)!.title
                  : a.title,
              time: _when(_agent.store.session(sid)?.updated ?? _agent.store.session(sid)?.created),
              onTap: () => _openChat(sid),
            ),
        ],
      ),
    );
  }
}

/// The long chip in the top bar between back and ⋯: the automation's name.
/// Tapping it opens the canvas, where it is built.
class AutoNameChip extends StatelessWidget {
  final String title;
  final VoidCallback? onTap;
  const AutoNameChip({super.key, required this.title, this.onTap});

  @override
  Widget build(BuildContext context) => GlassBlur(
        radius: 21,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 42,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                ),
              ),
            ),
          ),
        ),
      );
}

/// A chat in the chat-list style: title and its time.
class _ChatRow extends StatelessWidget {
  final String title;
  final String time;
  final VoidCallback onTap;
  const _ChatRow({required this.title, required this.time, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 13, 22, 13),
          child: Row(children: [
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 20, height: 1.3, letterSpacing: -0.4, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
            ),
            if (time.isNotEmpty) ...[
              const SizedBox(width: 12),
              Text(time, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
            ],
          ]),
        ),
      );
}

/// A Build with AI chat of one automation. It stays with the automation
/// (out of the main chat list); the first message is sent on open.
class AutomationBuilderChatScreen extends StatefulWidget {
  final String automationId;
  final String? sessionId;
  final String? firstText;
  final List<Attachment> attachments;
  const AutomationBuilderChatScreen({
    super.key,
    required this.automationId,
    this.sessionId,
    this.firstText,
    this.attachments = const [],
  });

  @override
  State<AutomationBuilderChatScreen> createState() => _AutomationBuilderChatScreenState();
}

class _AutomationBuilderChatScreenState extends State<AutomationBuilderChatScreen> {
  final _store = AutomationStore.instance;
  final _chat = GlobalKey<ChatViewState>();
  final _compact = ValueNotifier<bool>(false);
  late String? _sid = widget.sessionId;
  static const _barH = 56.0;

  @override
  void initState() {
    super.initState();
    final text = widget.firstText;
    if (text != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _chat.currentState?.submit(text, widget.attachments));
    }
  }

  @override
  void dispose() {
    _compact.dispose();
    super.dispose();
  }

  Future<void> _remember(String sid) async {
    await _store.reload();
    final a = _store.byId(widget.automationId);
    if (a != null && !a.chats.contains(sid)) await _store.upsert(a.copyWith(chats: [...a.chats, sid]));
  }

  String _system(Automation a) =>
      'This chat builds the Mark automation "${a.title}" (automation_id "${a.id}"). Save every change of its '
      'trigger or agents with create_automation and automation_id "${a.id}": it fills this automation instead of '
      'making a new one. Keep the automation\'s agents generic: each takes text, files or the results of the '
      'agents before it and works with them. Build it like an n8n or Zapier flow: when several agents work toward '
      'one result, add one agent with role "manager" that collects all of them and delivers the final answer '
      '(deliver ["notify"]). For a bot that answers people on the user\'s website use trigger "webhook", give the '
      'answering agent the site links in `knowledge` and deliver ["webhook"]; after it is created, give the user the '
      'webhook_url and webhook_reply_url with a tiny code snippet for their site. Give each agent the accounts and '
      'tools it needs (connected accounts, MCP servers, the built-in browser) in its instruction.';

  @override
  Widget build(BuildContext context) {
    final a = _store.byId(widget.automationId);
    final top = MediaQuery.paddingOf(context).top;
    final title = a?.title ?? 'Automation';
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MuiBackground(
        child: Stack(children: [
          Positioned.fill(
            child: ChatView(
              key: _chat,
              sessionId: _sid,
              directory: a?.projectDir,
              onSessionChanged: (sid) {
                if (_sid != sid) setState(() => _sid = sid);
                _remember(sid);
              },
              showHeader: false,
              topInset: _barH,
              onScroll: (o) {
                final c = o > 56;
                if (c != _compact.value) _compact.value = c;
              },
              extraSystem: a == null ? null : _system(a),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            top: top + 6,
            child: SizedBox(
              height: 42,
              child: Row(children: [
                GlassCircleButton(
                  tooltip: 'Back',
                  onTap: () => Navigator.maybePop(context),
                  child: MarkBackIcon(size: 23, color: AppColors.textPrimary),
                ),
                const SizedBox(width: 10),
                Expanded(child: AutoNameChip(title: title)),
                const SizedBox(width: 52),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
