import 'package:termoox/core/widgets/scroll_to_bottom.dart';
import 'dart:convert';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../browser/live_browser_card.dart';
import '../shell/top_bar.dart' show FloatingTitle;
import 'widgets/context_sheet.dart';
import 'widgets/compaction_card.dart';
import 'widgets/ask_user_card.dart';
import 'widgets/power_cards.dart';
import '../files/file_card.dart';
import '../secrets/secret_card.dart';
import '../secrets/verify_prompt_card.dart';
import 'widgets/sources_strip.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/widgets/animated_mascot/companion.dart';
import '../../core/widgets/animated_mascot/mascot.dart' show MascotState;
import '../../core/theme/app_colors.dart';
import '../../services/profile_details.dart';
import '../../services/profile_store.dart';
import '../../services/opencode/models/models.dart';
import '../../services/workspace_service.dart';
import '../connectors/connector_sheet.dart';
import '../settings/providers/providers_screen.dart';
import '../skills/skill_repository.dart';
import '../tools/tool_repository.dart';
import '../../core/brand.dart';
import 'widgets/pick_sheet.dart';
import 'composer/attachment.dart';
import 'composer/attachment_preview.dart';
import 'composer/composer.dart';
import 'composer/token_controller.dart';
import 'widgets/thinking_sheet.dart';
import 'composer/plus_sheet.dart';
import 'modes.dart';
import 'recent_tasks_screen.dart';
import 'state/agent_controller.dart';
import 'state/command_echoes.dart';
import 'widgets/agent_sheet.dart';
import 'widgets/engine_card.dart';
import 'widgets/chat_notice.dart';
import 'widgets/message_view.dart';
import 'widgets/message_actions_sheet.dart';
import 'widgets/step_ui.dart';
import 'widgets/model_sheet.dart';
import 'widgets/helpers_sheet.dart';
import 'widgets/sub_agent_page.dart' show openSubAgentPage;
import '../preview/live_preview.dart';
import 'widgets/permission_card.dart';
import 'widgets/run_status.dart';
import 'widgets/slash_command_sheet.dart';

part 'chat_pending_prompt.dart';
part 'chat_view_widgets.dart';

/// The conversation surface used by the home chat and by project chats:
/// empty state or Manus-style turns, inline engine setup card, and the composer.
class ChatView extends StatefulWidget {
  final String? sessionId;

  /// Guest project directory (null = home chats).
  final String? directory;

  /// Project name shown in the composer's project chip.
  final String? projectName;
  final ValueChanged<String> onSessionChanged;

  /// Back from an open conversation to the chat home.
  final VoidCallback? onBack;
  final Widget? emptyState;
  final bool showHeader;

  /// When set, Send hands the typed text and attachments here instead of
  /// sending (Home uses this to start the chat in the Chat tab).
  final void Function(String text, List<Attachment> attachments)? onSubmit;

  /// Scrolls with the conversation, above the first message (a schedule's
  /// title, timing and instructions). A chat with a header is never "empty".
  final Widget? header;

  /// Shown after the last message (a schedule's failed run).
  final Widget? footer;

  /// Extra room above the list for a page's own top bar.
  final double topInset;

  /// The list's scroll offset, for a page that collapses its title.
  final ValueChanged<double>? onScroll;

  /// This chat's own model and thinking level instead of the app-wide pick
  /// (a schedule's), with the pickers that change it.
  final ModelChoice? modelChoice;
  final VoidCallback? onPickModel;
  final VoidCallback? onPickThinking;

  /// Added to the system instructions of every message sent here.
  final String? extraSystem;

  const ChatView({
    super.key,
    required this.sessionId,
    required this.onSessionChanged,
    this.directory,
    this.projectName,
    this.onBack,
    this.emptyState,
    this.showHeader = true,
    this.onSubmit,
    this.header,
    this.footer,
    this.topInset = 0,
    this.onScroll,
    this.modelChoice,
    this.onPickModel,
    this.onPickThinking,
    this.extraSystem,
  });

  /// Attachments handed to the next new chat (Share to Mui). Consumed once.
  static final List<Attachment> pendingAttachments = [];

  @override
  State<ChatView> createState() => ChatViewState();
}

class ChatViewState extends State<ChatView> {
  bool _ownsTitle = false;
  double _lastOffset = 0;
  bool _titleUp = false;

  /// Shows the chat's title under the top bar once the user scrolls.
  void _updateFloatingTitle() {
    final sid = _sid;
    final off = _scroll.offset;
    final delta = off - _lastOffset;
    _lastOffset = off;
    // Up (reading older messages) shows it; down hides it again.
    if (delta < -2) _titleUp = true;
    if (delta > 2) _titleUp = false;
    final show = sid != null && off > 60 && _titleUp;
    final title = show ? _agent.store.session(sid)?.title : null;
    final t = (title == null || title.trim().isEmpty || title.startsWith('New session')) ? null : title.trim();
    if (FloatingTitle.text.value != t) FloatingTitle.text.value = t;
    _ownsTitle = t != null;
  }

  double _composerH = 140;

  /// Height of the message box alone (the companion walks on its top edge).
  double _inputH = 120;
  final _agent = AgentController.instance;
  final _scroll = ScrollController();
  final _input = TokenTextController();

  /// Plan being replied to (swipe or Reply on a plan card).
  String? _replyTo;

  /// The reply quotes an AI message (long-press Reply), not a plan.
  bool _replyQuote = false;
  final _composerFocus = FocusNode();
  final List<Attachment> _attachments = [];
  _PendingPrompt? _pending;

  /// Beech me bheje gaye messages — pehla flush hote hi ye bhi jate hain,
  /// ek doosre ko overwrite nahi karte.
  final List<_PendingPrompt> _queue = [];
  bool _stickToBottom = true;

  String? get _sid => widget.sessionId;

  @override
  void initState() {
    super.initState();
    ActivityChipHidden.instance.load();
    BrowserCardHidden.instance.load();
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      _stickToBottom = _scroll.position.maxScrollExtent - _scroll.offset < 120;
      widget.onScroll?.call(_scroll.offset);
      if (widget.header == null) _updateFloatingTitle();
    });
    _agent.store.addListener(_autoScroll);
    _agent.server.addListener(_onServer);
    TokenTextController.isCommand = (n) => AgentController.instance.commands.any((c) => c.name == n || brandLog(c.name) == n);
    CommandEchoes.load().then((_) {
      if (mounted) setState(() {});
    });
    if (widget.sessionId == null && ChatView.pendingAttachments.isNotEmpty) {
      _attachments.addAll(ChatView.pendingAttachments);
      ChatView.pendingAttachments.clear();
    }
    _load();
  }

  @override
  void didUpdateWidget(ChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionId != widget.sessionId || oldWidget.directory != widget.directory) {
      _stickToBottom = true;
      _load();
    }
  }

  @override
  void dispose() {
    _agent.store.removeListener(_autoScroll);
    _agent.server.removeListener(_onServer);
    if (_ownsTitle) FloatingTitle.text.value = null;
    _scroll.dispose();
    _input.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_agent.server.isRunning) return;
    await _agent.setDirectory(widget.directory);
    final sid = _sid;
    if (sid != null && !_agent.store.hasMessages(sid)) await _agent.loadMessages(sid);
    _autoScroll();
  }

  void _onServer() {
    // Only the visible chat may change the request scope.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    if (_agent.server.isRunning) {
      if (_pending != null && !_sendFailed) {
        _flush();
      } else if (_sid != null && !_agent.store.hasMessages(_sid!)) {
        _load();
      }
    }
  }

  void _autoScroll() {
    if (!_stickToBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  /// Puts [text] in the input and sends it right away (skill import etc.).
  void sendNow(String text) {
    prefill(text);
    unawaited(_send());
  }

  /// Prefills the input (used by suggestion chips / project screens).
  void prefill(String text) {
    _input.text = text;
    _input.selection = TextSelection.collapsed(offset: text.length);
  }

  // ------------------------------------------------------------------ mode tokens

  /// The mode token in the text (`mode/develop`), if any.
  ChatMode? get _tokenMode {
    final p = _input.parse();
    return p.modes.isEmpty ? null : ChatMode.forSlug(p.modes.last);
  }

  Future<void> _pickAgentToken() async {
    final e = await showAgentSheet(context, current: _tokenMode?.agent);
    if (e == null || !mounted) return;
    final mode = ChatMode.forAgent(e.name);
    if (e.builtIn && mode != null) {
      _input.setToken('mode/${mode.slug}');
    } else if (e.name != null) {
      _input.setToken('agent/${e.name}');
    }
  }

  void replyToMessage(String text) {
    setState(() {
      _replyTo = text;
      _replyQuote = true;
    });
    _composerFocus.requestFocus();
  }

  void replyToPlan(String plan) {
    setState(() {
      _replyTo = plan;
      _replyQuote = false;
    });
    if (_tokenMode == null) _input.setToken('mode/plan');
  }

  /// A button on an `ask_user` card: send the choice, switching mode when asked.
  Future<void> answerAsk(AskOption o) async {
    final mode = o.mode == null ? null : ChatMode.forSlug(o.mode!);
    _input.text = mode == null ? o.label : 'mode/${mode.slug} ${o.label}';
    await _send();
  }

  Future<void> approvePlan(String plan) async {
    _input.text = 'mode/agent The plan is approved. Implement it now, step by step.';
    await _send();
  }

  Future<void> _messageActions(OcMessageEntry e) async {
    final sid = _sid;
    if (sid == null) return;
    final v = await showMessageActionsSheet(context);
    if (v == null || !mounted) return;
    switch (v) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: e.plainText));
        _toast('Copied');
      case 'edit':
      case 'revert':
        // The message goes back into the composer so it can be changed and sent again.
        final again = _displayText(e.plainText);
        prefill(again);
        await _agent.revertTo(sid, e.info.id);
        if (!mounted) return;
        if (_input.text.trim().isEmpty) prefill(again);
        _composerFocus.requestFocus();
        if (v == 'revert') _toast('Reverted. Tap Restore to undo.');
    }
  }

  // ------------------------------------------------------------------ send

  /// Sends [text] (mode tokens included) with [attachments], as if typed.
  Future<void> submit(String text, List<Attachment> attachments) async {
    _input.text = text;
    _attachments.addAll(attachments);
    await _send();
  }

  Future<void> _send() async {
    final raw = _input.text.trim();
    if (raw.isEmpty && _attachments.isEmpty) return;
    if (_attachments.any((a) => !a.isReady)) {
      _toast(
        _attachments.any((a) => a.isFailed)
            ? 'Remove or retry the file that failed'
            : 'Waiting for attachments to finish',
      );
      return;
    }
    final handoff = widget.onSubmit;
    if (handoff != null) {
      final atts = List.of(_attachments);
      setState(() {
        _input.clear();
        _attachments.clear();
        _replyTo = null;
      });
      handoff(raw, atts);
      return;
    }
    // A server command typed or picked from the "/" popup: `/review src/`.
    final cm = RegExp(r'^/([A-Za-z0-9._-]+)(?:\s+([\s\S]*))?$').firstMatch(raw);
    // Commands show under Mark's name (`/customize-mark` runs `customize-opencode`).
    final cmd = cm == null
        ? null
        : _agent.commands.where((c) => c.name == cm.group(1)).firstOrNull ??
            _agent.commands.where((c) => brandLog(c.name) == cm.group(1)).firstOrNull;
    if (cmd != null && _attachments.isEmpty) {
      final args = (cm!.group(2) ?? '').trim();
      final prompt = _PendingPrompt('', cmd.agent, const [], display: raw, command: cmd, args: args);
      setState(() {
        _input.clear();
        _replyTo = null;
        if (_pending != null) { _queue.add(prompt); } else { _pending = prompt; }
        _sendFailed = false;
        _stickToBottom = true;
      });
      _autoScroll();
      if (_agent.server.isRunning) {
        await _flush();
      } else {
        unawaited(_agent.server.start());
      }
      return;
    }
    final parsed = _input.parse();
    String? agent;
    if (parsed.modes.isNotEmpty) agent = ChatMode.forSlug(parsed.modes.last)?.agent;
    final lead = <String>[];
    for (final a in parsed.agents) {
      final known = AgentController.instance.agents.where((x) => x.name == a).firstOrNull;
      if (known != null && known.mode != 'subagent') {
        agent = a;
      } else {
        lead.add('Use the @$a subagent (task tool) for this.');
      }
    }
    for (final sk in parsed.skills) {
      lead.add('Use the "$sk" skill (load it with the skill tool) for this.');
    }
    for (final t in parsed.tools) {
      lead.add('Use the "$t" tool (read it with mark_tools) for this.');
    }
    var body = parsed.message;
    final reply = _replyTo;
    if (reply != null && _replyQuote) {
      final q = reply.trim().split('\n').map((l) => '> $l').join('\n');
      body = 'Replying to this part of your earlier message:\n$q\n\n$body';
    } else if (reply != null) {
      body = 'Update your plan with this change, then show the full revised plan:\n$body';
    }
    if (lead.isNotEmpty) body = '${lead.join('\n')}\n\n$body';
    final keepMode = parsed.modes.isEmpty ? null : 'mode/${parsed.modes.last}';
    final display = [
      for (final a in parsed.agents) 'agent/$a',
      for (final sk in parsed.skills) 'skills/$sk',
      for (final t in parsed.tools) 'tools/$t',
      if (parsed.message.isNotEmpty) parsed.message,
    ].join(' ');
    final prompt = _PendingPrompt(body, agent, List.of(_attachments), display: display, skills: parsed.skills, tools: parsed.tools);
    setState(() {
      _input.clear();
      if (keepMode != null) _input.setToken(keepMode);
      _attachments.clear();
      _replyTo = null;
      if (_pending != null) { _queue.add(prompt); } else { _pending = prompt; }
      _sendFailed = false;
      _stickToBottom = true;
    });
    _autoScroll();
    if (_agent.server.isRunning) {
      await _flush();
    } else {
      unawaited(_agent.server.start());
    }
  }

  bool _flushing = false;

  /// Sub-agents of the newest reply and the newest todo list, for the chip.
  ActivitySnapshot _activity(String sid) {
    final store = _agent.store;
    final all = store.messages(sid);
    final agents = <OcToolPart>[];
    for (final e in all.reversed) {
      if (e.info.isUser) break;
      for (final p in e.parts.reversed) {
        if (p is OcToolPart && p.isTask) agents.insert(0, p);
      }
    }
    // While a reply runs, only this turn's task list counts (an old,
    // finished list must not stand in for the new work). Until the model
    // writes one, the chip just says "Working".
    final busy = store.isBusy(sid);
    final turn = <OcMessageEntry>[];
    for (final e in all.reversed) {
      if (e.info.isUser) break;
      turn.insert(0, e);
    }
    final todos = busy ? _latestTodos(turn) : _latestTodos(all);
    final open = todos.any((t) => !const {'completed', 'cancelled'}.contains(asString(t['status'])));
    return ActivitySnapshot(
        agents: agents, todos: todos, showTasks: busy || open, working: busy && todos.isEmpty);
  }

  /// The child session a `task` call runs in: its metadata, else by order.
  String? _childFor(String sid, OcToolPart task) {
    final id = task.childSessionId;
    if (id != null) return id;
    final tasks = taskParts(_agent.store, sid);
    final i = tasks.indexWhere((t) => t.id == task.id);
    final kids = _agent.store.childrenOf(sid);
    return i >= 0 && i < kids.length ? kids[i].id : null;
  }

  /// The pending prompt could not be sent (its bubble shows Failed · Retry).
  bool _sendFailed = false;

  /// Why the last attempt to start a chat failed, shown inline in the chat.
  String? _flushError;

  Future<void> _flush() async {
    final p = _pending;
    if (p == null || _flushing) return;
    if (mounted) {
      setState(() {
        _flushing = true;
        _sendFailed = false;
        _flushError = null;
      });
    } else {
      _flushing = true;
    }
    try {
      await _agent.setDirectory(widget.directory);
      var sid = _sid;
      if (sid == null) {
        final t0 = p.display.isNotEmpty ? p.display : p.text;
        final title = t0.isEmpty ? null : (t0.length > 48 ? '${t0.substring(0, 48)}…' : t0);
        final s = await _agent.createSession(title: title);
        if (s == null) {
          if (mounted) {
            setState(() {
              _flushError = _agent.lastError ?? 'Could not create a chat';
              _sendFailed = true;
            });
          }
          return;
        }
        sid = s.id;
        widget.onSessionChanged(sid);
      }
      if (p.command != null) {
        await _runPendingCommand(sid, p);
        return;
      }
      final skillParts = [...await _skillParts(p.skills), ...await _toolParts(p.tools)];
      final refs = p.attachments.where((a) => !a.isInline).map((a) => '- ${a.guestPath}').toList();
      final text = refs.isEmpty ? p.text : '${p.text}\n\nAttached workspace files:\n${refs.join('\n')}';
      final ok = await _agent.send(
        sid,
        text,
        agent: p.agent,
        files: [
          ...skillParts,
          for (final a in p.attachments)
            if (a.isInline) a.toFilePart(),
        ],
        model: widget.modelChoice,
        extraSystem: widget.extraSystem,
      );
      if (mounted) {
        setState(() {
          if (ok) {
            _pending = null;
          } else {
            _sendFailed = true;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _sendFailed = true);
    } finally {
      _flushing = false;
      if (mounted) setState(() {});
      // Queue wala agla message bhi bhej do (parallel kaam ke beech wala).
      if (_pending == null && _queue.isNotEmpty) {
        _pending = _queue.removeAt(0);
        unawaited(_flush());
      }
    }
  }

  /// The picked skills' instructions as hidden (synthetic) text parts, so
  /// the model reads the whole skill with this message even if it would not
  /// call the skill tool. The chat bubble never shows them.
  Future<List<Json>> _skillParts(List<String> names) async {
    if (names.isEmpty) return const [];
    List<SkillDoc> docs = const [];
    try {
      docs = (await SkillRepository.list(
        projectDir: widget.directory,
      )).where((d) => d.kind == SkillKind.skill).toList();
    } catch (_) {}
    final out = <Json>[];
    for (final n in names) {
      final d = docs.where((d) => d.name == n || d.name.replaceAll(' ', '-') == n).firstOrNull;
      if (d == null) continue;
      out.add({
        'type': 'text',
        'synthetic': true,
        'text':
            '$skillContentOpen name="${d.name}" location="${d.location}/${d.name}">\n'
            'The user picked the "${d.name}" skill for this message. Follow these instructions:\n'
            '${d.description.isEmpty ? '' : 'Description: ${d.description}\n'}\n'
            '${d.body.trim()}\n'
            '$skillContentClose',
      });
    }
    return out;
  }

  /// The picked tools' TOOL.md as hidden parts, like skills, so the model
  /// has the whole tool with this message (the context sheet counts them).
  Future<List<Json>> _toolParts(List<String> names) async {
    if (names.isEmpty) return const [];
    List<ToolDoc> docs = const [];
    try {
      docs = await ToolRepository.list();
    } catch (_) {}
    final out = <Json>[];
    for (final n in names) {
      final d = docs.where((d) => d.name == n).firstOrNull;
      if (d == null) continue;
      final dir = '~/${ToolRepository.rootDir}/${d.group}/${d.path.split('/').last}';
      out.add({
        'type': 'text',
        'synthetic': true,
        'text':
            '$toolContentOpen name="${d.name}" family="${d.group}" location="$dir">\n'
            'The user picked the "${d.name}" tool for this message. Use it as described'
            '${d.files.isEmpty ? '' : ' (its scripts are in $dir)'}:\n'
            '${d.description.isEmpty ? '' : 'Description: ${d.description}\n'}\n'
            '${d.body.trim()}\n'
            '$toolContentClose',
      });
    }
    return out;
  }

  /// Runs a server slash command; the bubble shows "/name args" until the
  /// server's own message (the expanded template) arrives, which then also
  /// shows in the short form (see [_commandDisplay]).
  Future<void> _runPendingCommand(String sid, _PendingPrompt p) async {
    final store = _agent.store;
    int users() => store.messages(sid).where((e) => e.info.isUser).length;
    final before = users();
    await CommandEchoes.add(sid, p.command!.name, p.args);
    _agent.lastError = null;
    final arrived = Completer<String>();
    void check() {
      if (users() > before && !arrived.isCompleted) arrived.complete('msg');
    }

    store.addListener(check);
    final run = _agent.runCommand(sid, p.command!, p.args, model: widget.modelChoice).then((_) => 'done');
    final r = await Future.any([arrived.future, run, Future.delayed(const Duration(seconds: 20), () => 'wait')]);
    store.removeListener(check);
    if (!mounted) return;
    setState(() {
      _pending = null;
      if (r == 'done' && users() == before && _agent.lastError != null) _flushError = _agent.lastError;
    });
  }

  /// "/name args" for a user message that is a command's expanded template.
  String? _commandDisplay(String sid, OcMessageEntry e) {
    final text = e.plainText;
    if (text.length < 12) return null;
    for (final c in _agent.commands) {
      if (c.template.isEmpty || !isCommandExpansion(c.template, text)) continue;
      final args = CommandEchoes.argsFor(sid, c.name, e.info.created);
      return args.isEmpty ? '/${c.name}' : '/${c.name} $args';
    }
    return null;
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // ------------------------------------------------------------------ "+" sheet

  Future<void> _openPlus() async {
    final choice = await showPlusSheet(context, current: _tokenMode);
    if (choice == null || !mounted) return;
    if (choice.mode != null) {
      _input.setToken('mode/${choice.mode!.slug}');
      return;
    }
    try {
      switch (choice.action!) {
        case PlusAction.camera:
          final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2048, imageQuality: 85);
          if (x != null) await _addXFile(x);
        case PlusAction.photos:
          // Photos and videos from the gallery.
          final xs = await ImagePicker().pickMultipleMedia(maxWidth: 2048, imageQuality: 85);
          for (final x in xs) {
            await _addXFile(x);
          }
        case PlusAction.files:
          await _pickInlineFiles();
        case PlusAction.localFiles:
          await _importLocalFiles();
        case PlusAction.library:
          await _pickFromLibrary();
        case PlusAction.recentTasks:
          await _pickRecent();
        case PlusAction.skills:
          await _pickSkill();
        case PlusAction.agents:
          await _pickAgentToken();
        case PlusAction.tools:
          await _pickTool();
        case PlusAction.customize:
          await _pickCommand();
      }
    } catch (e) {
      _toast('$e');
    }
  }

  /// Adds a picked file at once as a loading attachment, then reads it
  /// (images and small files, sent inline) or copies it into the workspace
  /// (videos and large files) while the thumbnail shows the progress.
  void _addPicked({
    required String name,
    String? mime,
    required int? size,
    required Stream<List<int>> Function() open,
    bool forceWorkspace = false,
    String? localPath,
  }) {
    final m = mime ?? Attachment.mimeFor(name);
    // The picked file's own path previews the thumbnail while it is read.
    final a = Attachment.pending(name: name, mime: m, size: size)..hostPath = localPath;
    // Only images go inline as file parts. Models reject other inline types
    // (zip = application/octet-stream: "functionality not supported"), and the
    // bad part stays in the chat history and breaks every later message.
    // Everything else goes into the workspace and is referenced by path.
    final toWorkspace = forceWorkspace || !m.startsWith('image/') || (size != null && size > Attachment.maxInlineBytes);
    setState(() => _attachments.add(a));
    unawaited(
      a.run((a) async {
        if (toWorkspace) {
          final guest = await WorkspaceService.importStream(
            open(),
            name,
            projectDir: widget.directory,
            totalBytes: size,
            onProgress: a.setProgress,
          );
          a.guestPath = guest;
          a.hostPath = await WorkspaceService.hostPath(guest);
        } else {
          final bytes = await readWithProgress(open(), size, a.setProgress);
          if (bytes.length > Attachment.maxInlineBytes) throw Exception('Too large to send inline');
          a.bytes = bytes;
          a.size = bytes.length;
        }
      }),
    );
  }

  Future<void> _addXFile(XFile x) async {
    int? size;
    try {
      size = await x.length();
    } catch (_) {}
    if (!mounted) return;
    _addPicked(
      name: x.name,
      mime: x.mimeType ?? Attachment.mimeFor(x.name),
      size: size,
      localPath: x.path.isEmpty ? null : x.path,
      open: () => x.openRead(),
    );
  }

  Future<void> _pickInlineFiles() async {
    final files = await FilePicker.pickFiles();
    if (!mounted) return;
    for (final f in files) {
      final size = f.lengthSync() ?? await f.length();
      if (!mounted) return;
      _addPicked(name: f.name, size: size, localPath: f.path, open: f.readAsByteStream);
    }
  }

  Future<void> _importLocalFiles() async {
    final files = await FilePicker.pickFiles();
    if (!mounted) return;
    for (final f in files) {
      final size = f.lengthSync() ?? await f.length();
      if (!mounted) return;
      _addPicked(name: f.name, size: size, localPath: f.path, open: f.readAsByteStream, forceWorkspace: true);
    }
  }

  /// Retries the prompt that failed to send.
  void _retrySend() {
    if (_pending == null) return;
    if (_agent.server.isRunning) {
      _flush();
    } else {
      setState(() => _sendFailed = false);
      unawaited(_agent.server.start());
    }
  }

  Future<void> _pickFromLibrary() async {
    final files = await WorkspaceService.listFiles(projectDir: widget.directory);
    if (!mounted) return;
    final root = WorkspaceService.guestDirFor(widget.directory);
    final picked = await _pickSheet<String>(
      title: 'Library',
      empty: 'No files in $root yet',
      items: files,
      label: (f) => f.substring(root.length + 1),
      icon: (_) => Icons.insert_drive_file_outlined,
    );
    if (picked != null) {
      setState(() => _attachments.add(Attachment.workspace(name: picked.split('/').last, guestPath: picked)));
    }
  }

  Future<void> _pickRecent() => showRecentTasks(context, onHomeChat: widget.onSessionChanged);

  Future<void> _pickSkill() async {
    try {
      await SkillRepository.ensureDefaults();
    } catch (_) {}
    final skills = (await SkillRepository.list(
      projectDir: widget.directory,
    )).where((s) => s.kind == SkillKind.skill).toList();
    if (!mounted) return;
    final picked = await _pickSheet<SkillDoc>(
      title: 'Skills',
      empty: 'No skills yet. Add one in Settings, Skills.',
      items: skills,
      label: (s) => s.isProject ? '${s.name} · Project' : s.name,
      subtitle: (s) => s.description,
      icon: (_) => Icons.auto_awesome_outlined,
    );
    if (picked != null) _input.setToken('skills/${picked.name.replaceAll(' ', '-')}');
  }

  Future<void> _pickTool() async {
    var tools = const <ToolDoc>[];
    try {
      tools = await ToolRepository.list();
    } catch (_) {}
    if (!mounted) return;
    final picked = await _pickSheet<ToolDoc>(
      title: 'Tools',
      empty: 'No tools yet. They appear once the engine has started.',
      items: tools,
      label: (t) => t.builtIn ? t.name : '${t.name} · ${t.groupLabel}',
      subtitle: (t) => t.description,
      icon: (t) => t.group == 'youtube' ? Icons.smart_display_outlined : Icons.handyman_outlined,
    );
    if (picked != null) _input.setToken('tools/${picked.name.replaceAll(' ', '-')}');
  }

  /// Customize: the engine's commands (`/init`, `/review`, …) under Mark's name.
  Future<void> _pickCommand() async {
    try {
      await _agent.refreshCommands().timeout(const Duration(seconds: 4));
    } catch (_) {}
    if (!mounted) return;
    final skillNames = <String>{};
    try {
      skillNames.addAll((await SkillRepository.list(projectDir: widget.directory)).map((s) => s.name));
    } catch (_) {}
    if (!mounted) return;
    final cmds = _agent.commands.where((c) => !skillNames.contains(c.name)).toList();
    final picked = await _pickSheet<OcCommand>(
      title: 'Customize',
      empty: 'No commands yet.',
      items: cmds,
      label: (c) => '/${brandLog(c.name)}',
      subtitle: (c) => brandProse(c.description ?? ''),
      icon: (_) => Icons.terminal_rounded,
    );
    if (picked != null) _input.setCommand(brandLog(picked.name));
  }

  Future<T?> _pickSheet<T>({
    required String title,
    required String empty,
    required List<T> items,
    required String Function(T) label,
    String Function(T)? subtitle,
    required IconData Function(T) icon,
  }) =>
      showPickSheet<T>(context,
          title: title, empty: empty, items: items, label: label, subtitle: subtitle, icon: icon);

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_agent, _agent.store, _agent.server, ActivityChipHidden.instance]),
      builder: (context, _) {
        final store = _agent.store;
        final sid = _sid;
        final allEntries = sid == null ? const <OcMessageEntry>[] : store.messages(sid);
        final revertId = sid == null ? null : store.session(sid)?.revertMessageId;
        final entries = revertId == null
            ? allEntries
            : allEntries.where((e) => e.info.id.compareTo(revertId) < 0).toList();
        final busy = sid != null && store.isBusy(sid);
        final mood = _agent.moodFor(sid);
        if (CompanionActivity.mood.value != mood) {
          WidgetsBinding.instance.addPostFrameCallback((_) => CompanionActivity.mood.value = mood);
        }
        final error = sid == null ? null : store.errorFor(sid);
        final perms = sid == null ? const <OcPermission>[] : store.permissionsFor(sid);
        final serverDown = !_agent.server.isRunning;
        final showEngine = serverDown && (_pending != null || _agent.server.hasError) && widget.onSubmit == null;
        final noProvider = !serverDown && _agent.providers.providers.isEmpty && _pending != null;
        final empty = entries.isEmpty && _pending == null && !showEngine && widget.header == null;

        final last = entries.isEmpty ? null : entries.last;
        final thinking = (busy && (last == null || last.info.isUser)) || (_pending != null && !serverDown);

        // Group entries: each user message, then the assistant messages after it.
        final items = <Widget>[];
        var turn = <OcMessageEntry>[];
        // The newest reply that used the browser hosts the live page.
        String? lastBrowserTurn;
        {
          String? cur;
          for (final e in entries) {
            if (e.info.isUser) {
              if (!WatchdogNoteLine.matches(e.plainText)) cur = null;
              continue;
            }
            cur ??= e.info.id;
            if (e.parts.any((p) => p is OcToolPart && (p.tool == 'browser' || p.tool.endsWith('_browser')))) {
              lastBrowserTurn = cur;
            }
          }
        }
        void flushTurn(bool isLast) {
          if (turn.isEmpty) return;
          items.add(
            AssistantTurn(
              entries: List.of(turn),
              active: busy && isLast,
              onPlanReply: replyToPlan,
              onPlanApprove: approvePlan,
              onReply: replyToMessage,
            ),
          );
          // Cards that belong to this reply, in the reply itself.
          final tools = [for (final e in turn) ...e.parts.whereType<OcToolPart>()];
          // Deep search: the pages the AI read, as a Sources row (Perplexity style).
          if (!(busy && isLast)) {
            final sources = SourcesStrip.fromTools(tools);
            if (sources.length >= 2) {
              items.add(SourcesStrip(key: ValueKey('src-${turn.first.info.id}'), sources: sources));
            }
          }
          for (final t in tools) {
            if (t.tool == 'ask_user' || t.tool.endsWith('_ask_user')) {
              items.add(AskUserCard(key: ValueKey('ask-${t.callId}'), part: t, answered: !isLast, onAnswer: answerAsk, onType: _composerFocus.requestFocus));
            } else if (t.tool == 'verify_prompt' || t.tool.endsWith('_verify_prompt')) {
              items.add(VerifyPromptCard(key: ValueKey('ver-${t.callId}'), part: t));
            } else if (t.tool.contains('request_secret')) {
              items.add(SecretRequestCard(key: ValueKey('sec-${t.callId}'), part: t, latest: isLast));
            } else if (t.tool == 'connect_provider' || t.tool.endsWith('_connect_provider')) {
              items.add(ProviderConnectCard(key: ValueKey('prov-${t.callId}'), part: t));
            } else if (t.tool == 'schedule_task' || t.tool.endsWith('_schedule_task')) {
              items.add(ScheduleTaskCard(key: ValueKey('sched-${t.callId}'), part: t));
            } else if (t.tool == 'create_automation' || t.tool.endsWith('_create_automation')) {
              items.add(AutomationCreateCard(key: ValueKey('auto-${t.callId}'), part: t));
            } else if (t.tool.contains('send_file')) {
              for (final f in sentFiles(t)) {
                items.add(
                  AgentFileCard(
                    key: ValueKey('file-${t.callId}-${f.path}'),
                    guestPath: f.path,
                    name: f.name,
                    size: f.size,
                  ),
                );
              }
            }
          }
          final browserCalls = tools.where((t) => t.tool == 'browser' || t.tool.endsWith('_browser')).toList();
          if (browserCalls.isNotEmpty) {
            items.add(
              LiveBrowserCard(
                key: ValueKey('br-${turn.first.info.id}'),
                live: turn.first.info.id == lastBrowserTurn,
                sessionId: sid,
                cardId: turn.first.info.id,
                busy: busy && isLast,
                lastUrl: lastBrowserUrl(browserCalls),
              ),
            );
          }
          final turnPreview = findPreviewUrl(turn);
          if (turnPreview != null) {
            items.add(LivePreviewCard(key: ValueKey('pv-${turn.first.info.id}-$turnPreview'), url: turnPreview));
          }
          turn = <OcMessageEntry>[];
        }

        var compactAuto = false;
        for (var i = 0; i < entries.length; i++) {
          final e = entries[i];
          if (e.isCompactionRequest) {
            // OpenCode's "compact now" message: the summary card stands for it.
            flushTurn(false);
            compactAuto = e.compactionAuto;
            continue;
          }
          if (e.info.isCompaction) {
            // The compaction summary: a folded message box, not a long answer.
            flushTurn(false);
            items.add(CompactionCard.of(e,
                key: ValueKey('compact-${e.info.id}'), auto: compactAuto, active: busy && i == entries.length - 1));
            compactAuto = false;
            continue;
          }
          if (e.info.isUser) {
            if (WatchdogNoteLine.matches(e.plainText)) {
              // The app's own note to the AI after a stuck command: the AI
              // carries on in the same reply, so the user sees one Mark.
              continue;
            }
            flushTurn(false);
            final (text, files) = bubbleContentOf(e, _commandDisplay(sid!, e) ?? _displayText(e.plainText));
            // The engine's own hidden follow-up (e.g. "continue" after a compaction).
            if (text.trim().isEmpty && files.isEmpty) continue;
            items.add(UserBubble(text: text, files: files, onLongPress: () => _messageActions(e)));
          } else {
            turn.add(e);
          }
        }
        flushTurn(true);
        // What the watchdog sees right now: a silent command or model, with Stop / Wait.
        if (sid != null) items.add(StallBanner(key: ValueKey('stall-$sid'), sessionId: sid));
        // A stop or error the session reported that no message carries yet
        // shows in the chat after the last reply, never above the composer.
        if (error != null && !busy && _pending == null) {
          final lastTurn = <OcMessageEntry>[];
          for (final e in entries.reversed) {
            if (e.info.isUser) break;
            lastTurn.add(e);
          }
          final shown = lastTurn.any((e) => e.info.error != null);
          if (!shown) {
            items.add(
              store.errorIsAbort(sid!)
                  ? const ChatNotice.stopped(key: ValueKey('session-stopped'))
                  : ChatNotice(key: const ValueKey('session-error'), text: error),
            );
          }
        }

        final choice = widget.modelChoice;
        final model = choice == null
            ? _agent.selectedModel
            : (_agent.providers.findRef(choice.ref) ?? _agent.selectedModel);
        final variantLabel = choice == null
            ? thinkingLabel(_agent.selectedVariant)
            : thinkingLabel(model != null && model.variants.contains(choice.variant) ? choice.variant : null);
        final retry = sid == null ? null : store.status(sid);
        final ctxUsed = sid == null ? 0 : store.contextUsed(sid);
        final bottomRoom = _composerH + 12;
        final activity = sid == null ? const ActivitySnapshot() : _activity(sid);
        final activityHidden = sid != null && ActivityChipHidden.instance.isHidden(sid, activity);
        return Stack(
          children: [
            Positioned.fill(
              child: empty
                  ? Padding(
                      padding: EdgeInsets.only(bottom: bottomRoom - 20),
                      child: ChatEmptyStatus(
                        mood: mood,
                        // A chat opened from the saved list before its messages
                        // are in: say so instead of a bare greeting.
                        loading: sid != null && !store.hasMessages(sid)
                            ? (serverDown ? 'Starting the engine' : 'Loading chat')
                            : null,
                        child: widget.emptyState ?? const ChatEmptyState(),
                      ),
                    )
                  : NotificationListener<SizeChangedLayoutNotification>(
                      onNotification: (_) {
                        _autoScroll();
                        return true;
                      },
                      child: ListView(
                        controller: _scroll,
                        padding: EdgeInsets.fromLTRB(
                          20,
                          8 + MediaQuery.paddingOf(context).top + widget.topInset,
                          20,
                          bottomRoom,
                        ),
                        children: [
                          ?widget.header,
                          ...items,
                          // OpenCode is retrying a failed model call: say why
                          // instead of a silent spinner.
                          if (retry != null && retry.state == SessionRunState.retry)
                            ChatNotice(
                              key: const ValueKey('session-retry'),
                              text:
                                  friendlyProviderError(retry.message ?? 'The model request failed') +
                                  (retry.attempt > 0 ? ' Retrying (attempt ${retry.attempt})…' : ' Retrying…'),
                            ),
                          if (_pending != null)
                            UserBubble(
                              text: _pending!.display,
                              files: [for (final a in _pending!.attachments) BubbleFile.of(a)],
                              sendState: _sendFailed
                                  ? SendState.failed
                                  : (_pending!.attachments.isNotEmpty ? SendState.sending : SendState.sent),
                              onRetry: _retrySend,
                            ),
                          if (showEngine) const EngineCard(),
                          if (noProvider) const _NoProviderCard(),
                          if (revertId != null && !busy) _RevertStrip(onRestore: () => _agent.unrevert(sid!)),
                          if (_flushError != null)
                            ChatNotice(text: _flushError)
                          else if (thinking && !_sendFailed)
                            const PendingTurn(),
                          if (!busy && _pending == null) ?widget.footer,
                        ],
                      ),
                    ),
            ),
            if (!empty)
              Positioned(
                left: 0,
                right: 0,
                bottom: _composerH + 10,
                child: ScrollToBottomButton(controller: _scroll, onJump: () => _stickToBottom = true),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _MeasureSize(
                onChange: (h) {
                  if (mounted && (h - _composerH).abs() > 1) setState(() => _composerH = h);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (activity.visible && !activityHidden)
                      TasksChip(
                        snapshot: activity,
                        active: busy,
                        listenable: store,
                        read: () => sid == null ? const ActivitySnapshot() : _activity(sid),
                        onOpenAgent: (t) => openSubAgentPage(context, t, childId: _childFor(sid!, t)),
                        onHide: () => ActivityChipHidden.instance.hide(sid!, _activity(sid)),
                        bottomGap: _composerH + 4,
                      ),
                    for (final p in perms) PermissionCard(permission: p),
                    _MeasureSize(
                      onChange: (h) {
                        if (mounted && (h - _inputH).abs() > 1) setState(() => _inputH = h);
                      },
                      child: Composer(
                        controller: _input,
                        focusNode: _composerFocus,
                        busy: busy,
                        compact: !empty,
                        modeLabel: _tokenMode?.label ?? 'Agent',
                        modeIcon: _tokenMode?.icon ?? Icons.auto_awesome_rounded,
                        agentRunning: busy,
                        modelLabel: (model?.name.trim().isNotEmpty ?? false)
                            ? model!.name
                            : (model?.id ?? 'Choose model'),
                        onModel: widget.onPickModel ?? () => showModelSheet(context),
                        thinkingLabel: variantLabel,
                        onThinking: widget.onPickThinking ?? () => showThinkingSheet(context),
                        replyText: _replyTo,
                        onCancelReply: () => setState(() => _replyTo = null),
                        attachments: _attachments,
                        onPlus: _openPlus,
                        onConnectors: () => showConnectorSheet(context),
                        onAgent: () {
                          if (sid != null) showHelpersSheet(context, sid);
                        },
                        onMode: _openPlus,
                        onSend: _send,
                        onStop: () {
                          if (sid != null) _agent.abort(sid);
                        },
                        onClearMode: () {},
                        onRemoveAttachment: (a) => setState(() => _attachments.remove(a)),
                        loadSlashItems: () => loadSlashItems(directory: widget.directory),
                        contextUsed: ctxUsed,
                        contextLimit: model?.contextLimit ?? 0,
                        onContext: () => showContextSheet(context,
                            used: ctxUsed, limit: model?.contextLimit ?? 0, modelId: model?.id, sessionId: sid),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Companion character: walks along the message box, can be
            // dragged anywhere in the chat.
            Positioned.fill(
              child: CompanionLayer(mood: mood, composerHeight: _inputH),
            ),
          ],
        );
      },
    );
  }
}
