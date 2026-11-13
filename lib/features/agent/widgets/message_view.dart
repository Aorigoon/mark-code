import 'dart:ui' show ImageFilter;

import 'dart:async';

import 'package:flutter/material.dart';

import '../composer/token_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../../services/opencode/models/models.dart';
import '../composer/attachment_preview.dart';
import '../genui/ui_card_view.dart';
import '../genui/rich_card_view.dart';
import 'markdown_text.dart';
import '../modes.dart';
import '../state/agent_controller.dart';
import 'chat_notice.dart';
import 'sub_agent_page.dart';
import 'step_sheet.dart';
import 'step_ui.dart';
import 'plan_card.dart';
import 'message_hold_menu.dart';
import '../../chats/chat_stats.dart';

/// Renders one message on its own (used by the helpers sheet): a user bubble,
/// or an assistant message as a finished turn.
class MessageView extends StatelessWidget {
  final OcMessageEntry entry;
  const MessageView({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    if (entry.info.isUser) {
      final (text, files) = bubbleContentOf(entry, entry.plainText);
      return UserBubble(text: text, files: files);
    }
    return AssistantTurn(entries: [entry], active: false, showHeader: false);
  }

  /// Kept for older callers: one part as a widget.
  static Widget? buildPart(OcPart part) => _ProcessItem.of(part, active: false);
}

/// The grey bubble on the right for the user's messages.
///
/// Attached files show above the text: images as rounded thumbnails (tap for
/// a full-screen pinch-zoom viewer), videos as tiles, other files as chips.
class UserBubble extends StatelessWidget {
  final String text;
  final List<BubbleFile> files;
  final VoidCallback? onLongPress;

  /// Sending shows a small ring on each file; failed shows "Failed · Retry".
  final SendState sendState;
  final VoidCallback? onRetry;
  const UserBubble({
    super.key,
    required this.text,
    this.files = const [],
    this.onLongPress,
    this.sendState = SendState.sent,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 10, left: 48),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (files.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: text.trim().isEmpty ? 0 : 6),
              child: GestureDetector(
                onLongPress: onLongPress,
                child: SentAttachments(files: files, state: sendState, onRetry: onRetry),
              ),
            ),
          if (files.isEmpty && sendState == SendState.failed)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: FailedRetry(onRetry: onRetry)),
          if (text.trim().isNotEmpty)
            GestureDetector(
              onLongPress: onLongPress,
              child: CollapsibleBubbleText(text: text, selectable: onLongPress == null, bubble: true),
            ),
        ]),
      ),
    );
  }
}

/// Bubble text that folds to [maxLines] with a soft fade and a small
/// "Show more" when it is long. One tap opens it, a double tap folds it
/// again. Short text is unchanged.
///
/// With [bubble] it also draws the user bubble around itself: solid while
/// folded, a frosted glass card while a long message is open.
class CollapsibleBubbleText extends StatefulWidget {
  final String text;
  final bool selectable;
  final int maxLines;
  final bool bubble;
  const CollapsibleBubbleText(
      {super.key, required this.text, this.selectable = true, this.maxLines = 8, this.bubble = false});

  @override
  State<CollapsibleBubbleText> createState() => _CollapsibleBubbleTextState();
}

class _CollapsibleBubbleTextState extends State<CollapsibleBubbleText> {
  static const _style = TextStyle(fontSize: 16, height: 1.45);
  static const _pad = EdgeInsets.symmetric(horizontal: 18, vertical: 12);
  bool _expanded = false;

  // Skill / agent tokens and a leading /command show as highlighted text.
  Widget _text({int? maxLines}) => widget.selectable && maxLines == null && !_expanded
      ? SelectableText.rich(tokenSpan(widget.text), style: _style, maxLines: maxLines)
      : Text.rich(tokenSpan(widget.text), style: _style, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.clip);

  Widget _solid(Widget child) => !widget.bubble
      ? child
      : Container(
          padding: _pad,
          decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(22)),
          child: child,
        );

  Widget _glass(Widget child) {
    if (!widget.bubble) return child;
    final light = AppColors.light;
    final r = BorderRadius.circular(22);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: light ? 0.08 : 0.25), blurRadius: 22, offset: const Offset(0, 8))],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: _pad,
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: light
                    ? [Colors.white.withValues(alpha: 0.78), Colors.white.withValues(alpha: 0.56)]
                    : [Colors.white.withValues(alpha: 0.13), Colors.white.withValues(alpha: 0.06)],
              ),
              border: Border.all(color: light ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.16), width: 0.8),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final inner = widget.bubble ? c.maxWidth - _pad.horizontal : c.maxWidth;
      final tp = TextPainter(
        text: tokenSpan(widget.text, style: _style),
        maxLines: widget.maxLines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: inner);
      final long = tp.didExceedMaxLines;
      tp.dispose();
      if (!long) return _solid(_text());
      final label = Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(_expanded ? 'Double-tap to collapse' : 'Show more',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
      );
      final body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: _expanded
              ? _text()
              : ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white, Colors.white, Colors.transparent],
                    stops: [0, 0.7, 1],
                  ).createShader(r),
                  child: _text(maxLines: widget.maxLines),
                ),
        ),
        label,
      ]);
      // Single tap opens; once open, only a double tap folds it, so a stray
      // tap while reading never collapses it.
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _expanded ? null : () => setState(() => _expanded = true),
        onDoubleTap: _expanded ? () => setState(() => _expanded = false) : null,
        child: _expanded ? _glass(body) : _solid(body),
      );
    });
  }
}

/// Header row of an assistant turn: "Mark" · optional mode badge (text only).
class AssistantHeader extends StatelessWidget {
  final bool active;
  final String? badge;
  const AssistantHeader({super.key, this.active = false, this.badge});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Row(children: [
          const Text('Mark', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.2)),
          if (badge != null) ...[const SizedBox(width: 8), MiniPill(badge!)],
        ]),
      );
}

/// Shown right after sending, before the first part arrives.
class PendingTurn extends StatelessWidget {
  final bool showHeader;
  const PendingTurn({super.key, this.showHeader = true});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (showHeader) AssistantHeader(active: true),
        // Phase 1: the message is on its way and the engine is starting the run.
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: WorkingIndicator(label: 'Working…'),
        ),
      ]);
}

/// All assistant messages answering one user message, Manus-style: header,
/// a collapsible "Worked for 1m 11s" line holding thinking + steps, then the
/// answer as plain markdown (no bubble). While running, steps show live.
class AssistantTurn extends StatefulWidget {
  final List<OcMessageEntry> entries;
  final bool active;
  final bool showHeader;
  final ValueChanged<String>? onPlanReply;
  final ValueChanged<String>? onPlanApprove;

  /// Reply to (quote) this answer from the long-press menu.
  final ValueChanged<String>? onReply;
  const AssistantTurn(
      {super.key,
      required this.entries,
      required this.active,
      this.showHeader = true,
      this.onPlanReply,
      this.onPlanApprove,
      this.onReply});

  @override
  State<AssistantTurn> createState() => _AssistantTurnState();
}

class _AssistantTurnState extends State<AssistantTurn> {
  bool _open = false;
  Timer? _clock;

  /// Commands page is se taaza process parts parhta hai (live).
  List<OcPart> _latestProcess = const [];

  @override
  void initState() {
    super.initState();
    _syncClock();
  }

  @override
  void didUpdateWidget(AssistantTurn old) {
    super.didUpdateWidget(old);
    _syncClock();
  }

  void _syncClock() {
    if (widget.active && _clock == null) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
    } else if (!widget.active) {
      _clock?.cancel();
      _clock = null;
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Duration? get _elapsed {
    DateTime? start;
    DateTime? end;
    for (final e in widget.entries) {
      final c = e.info.created;
      if (c != null && (start == null || c.isBefore(start))) start = c;
      final d = e.info.completed;
      if (d != null && (end == null || d.isAfter(end))) end = d;
    }
    if (start == null) return null;
    final stop = widget.active ? DateTime.now() : end;
    return stop?.difference(start);
  }

  @override
  Widget build(BuildContext context) {
    final parts = <OcPart>[for (final e in widget.entries) ...e.parts];
    final visible = parts.where(_isVisible).toList();

    // The answer = text parts after the last step / thought.
    var lastProcess = -1;
    for (var i = 0; i < visible.length; i++) {
      if (visible[i] is! OcTextPart) lastProcess = i;
    }
    final process = <OcPart>[];
    final cards = <OcToolPart>[];
    OcToolPart? plan;
    for (final p in visible.take(lastProcess + 1)) {
      if (p is OcToolPart && (p.tool == 'ui_card' || p.tool == 'show_card')) {
        cards.add(p);
      } else if (p is OcToolPart && (p.tool == 'todowrite') && PlanChecklist.todosOf(p).isNotEmpty) {
        plan = p;
      } else if (p is OcToolPart && p.tool == 'todoread') {
        continue;
      } else {
        process.add(p);
      }
    }
    final answer = visible.skip(lastProcess + 1).whereType<OcTextPart>().toList();
    _latestProcess = process;
    // Only the last step counts: a step the watchdog stopped and the AI then
    // continued from is part of one reply, not a stop.
    final last = widget.entries.isEmpty ? null : widget.entries.last;
    final stopped = last != null && last.info.error != null && last.info.aborted;
    final errors = <String>{
      for (final e in widget.entries)
        if (e.info.error != null && !e.info.aborted) e.info.error!,
    };
    final agentName = widget.entries.map((e) => e.info.agent).whereType<String>().firstOrNull;
    final mode = ChatMode.forAgent(agentName);
    final badge = agentName == null || agentName == 'build'
        ? null
        : (mode?.label ?? agentName);

    final elapsed = _elapsed;
    final children = <Widget>[
      if (widget.showHeader) AssistantHeader(active: widget.active, badge: badge),
    ];

    if (widget.active) {
      // One status line at a time, in order:
      //   1. "Working…"   the run started, the model has not begun yet
      //   2. "Thinking…"  the model began its step (step-start arrived)
      //   3. "Working · 1m 2s" above the live steps once it does something
      if (process.isEmpty && answer.isEmpty) {
        final started = parts.isNotEmpty;
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: WorkingIndicator(
              key: ValueKey(started),
              label: started
                  ? (elapsed == null ? 'Thinking…' : 'Thinking · ${formatDuration(elapsed)}')
                  : 'Working…',
            ),
          ),
        ));
      } else if (process.isNotEmpty) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 4),
          child: WorkingIndicator(
              label: elapsed == null ? 'Working…' : 'Working · ${formatDuration(elapsed)}', fontSize: 14),
        ));
      }
      // Kaam chalte hue steps inline nahi dikhte — sirf jawab + ek
      // chhoti chip (chal raha command + progress). Tap par Commands
      // page khulta hai (live list).
      if (process.isNotEmpty) {
        children.add(_CommandsChip(
          process: process,
          onTap: () => openCommandsPage(context, () => _latestProcess),
        ));
      }
    } else if (process.isNotEmpty) {
      children.add(InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(elapsed == null ? 'Worked on this' : 'Worked for ${formatDuration(elapsed)}',
                style: TextStyle(fontSize: 14.5, color: AppColors.textTertiary)),
            const SizedBox(width: 4),
            AnimatedRotation(
              turns: _open ? 0.25 : 0,
              duration: const Duration(milliseconds: 180),
              child: Icon(Icons.chevron_right_rounded, size: 19, color: AppColors.textTertiary),
            ),
            const SizedBox(width: 4),
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => showChatStatsSheet(context, widget.entries.first.info.sessionId),
              child: Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.insert_chart_outlined_rounded, size: 17, color: AppColors.textTertiary),
              ),
            ),
          ]),
        ),
      ));
      children.add(AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        alignment: Alignment.topLeft,
        child: _open
            ? Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final p in process) ?_ProcessItem.of(p, active: false),
                ]),
              )
            : const SizedBox(width: double.infinity),
      ));
    }

    // The task list lives in the floating Tasks chip above the composer.
    for (final c in cards) {
      final w = c.tool == 'show_card' ? RichCardView.fromToolPart(c) : UiCardView.fromToolPart(c);
      children.add(w ?? StepLine(title: stepTitle(c), status: c.status));
    }
    final planMode = agentName == 'plan';
    final fullText = answer.map((t) => t.text).join('\n\n');
    // A short intro may come before the card ("Research ready... open the card"):
    // it shows as normal text above the card.
    final cut = RegExp(r'<!--\s*card').firstMatch(fullText)?.start ?? 0;
    final intro = cut > 0 ? stripPreviewLines(fullText.substring(0, cut)).trim() : '';
    final answerText = cut > 0 ? fullText.substring(cut) : fullText;
    if (!widget.active && answer.isNotEmpty && looksLikePlan(answerText, planMode: planMode)) {
      if (intro.isNotEmpty) {
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: MarkdownText(text: intro, selectable: false),
        ));
      }
      // Keeps the card marker: it may carry the card's label (<!-- card: Research -->).
      final cardText = stripPreviewLines(answerText).trimLeft();
      children.add(PlanCard(
        text: cardText,
        onReply: widget.onPlanReply,
        onApprove: isRealPlan(cardText, planMode: planMode) ? widget.onPlanApprove : null,
      ));
    } else {
      final texts = [
        for (final t in answer)
          TypewriterMarkdown(
            key: ValueKey(t.id),
            text: stripCardMarker(stripPreviewLines(t.text)),
            animate: widget.active,
            selectable: false,
          ),
      ];
      if (widget.active || texts.isEmpty) {
        children.addAll(texts);
      } else {
        // Long press: blur, lift, Like / Copy / Select text / Reply.
        children.add(MessageHoldMenu(
          id: widget.entries.last.info.id,
          text: stripCardMarker(stripPreviewLines(answerText)),
          onReply: widget.onReply,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: texts),
        ));
      }
    }
    // Stops and errors sit quietly at the end of the reply, in the chat.
    for (final e in errors) {
      children.add(ChatNotice(text: e));
    }
    if (stopped && errors.isEmpty && !widget.active) children.add(const ChatNotice.stopped());
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  static bool _isVisible(OcPart p) => switch (p) {
        OcTextPart t => !t.synthetic && t.text.trim().isNotEmpty,
        OcReasoningPart r => r.text.trim().isNotEmpty,
        OcToolPart _ || OcFilePart _ || OcSubtaskPart _ => true,
        _ => false,
      };
}

/// One item inside the work section: thought, narrative text, step or file.
class _ProcessItem {
  static Widget? of(OcPart part, {required bool active, bool isLast = false}) => switch (part) {
        OcTextPart p when p.synthetic || p.text.trim().isEmpty => null,
        OcTextPart p => TypewriterMarkdown(key: ValueKey(p.id), text: p.text, animate: active, muted: true),
        OcReasoningPart p when p.text.trim().isEmpty => null,
        OcReasoningPart p => ThinkingBlock(key: ValueKey(p.id), text: p.text, done: p.done || !active || !isLast),
        OcToolPart p when p.tool == 'ui_card' => UiCardView.fromToolPart(p),
        OcToolPart p when p.tool == 'show_card' => RichCardView.fromToolPart(p),
        OcToolPart p when p.tool == 'todowrite' || p.tool == 'todoread' => null,
        OcToolPart p => _Step(part: p),
        OcFilePart p => FileChip(name: p.filename ?? p.mime),
        OcSubtaskPart p => StepLine(title: 'Helper: ${p.description}', status: ToolStatus.running, icon: Icons.smart_toy_outlined),
        _ => null,
      };
}

class _Step extends StatelessWidget {
  final OcToolPart part;
  const _Step({required this.part});

  @override
  Widget build(BuildContext context) => StepLine(
        title: part.isTask ? _taskTitle(part) : stepTitle(part),
        status: part.status,
        icon: part.isTask ? Icons.smart_toy_outlined : null,
        onTap: () => part.isTask ? openSubAgentPage(context, part) : showStepSheet(context, part),
      );
}

/// Chhoti chip — run chalte hue jawab ke neeche dikhti hai: chal raha
/// command + kitne ho gaye. Tap par Commands page khulta hai.
class _CommandsChip extends StatelessWidget {
  final List<OcPart> process;
  final VoidCallback onTap;
  const _CommandsChip({required this.process, required this.onTap});

  String get _label {
    OcToolPart? running;
    var done = 0;
    for (final p in process) {
      if (p is OcToolPart) {
        if (p.isActive) {
          running = p;
        } else {
          done++;
        }
      }
    }
    if (running != null) return '${running.tool}…';
    if (done > 0) return '$done command${done == 1 ? '' : 's'}';
    return 'Thinking…';
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.textTertiary),
            ]),
          ),
        ),
      );
}

/// Commands page — is turn ke saare steps (live list): har tool call,
/// uska status aur output. Har row par tap karne se uska detail page
/// khulta hai (StepPage).
class CommandsPage extends StatelessWidget {
  final List<OcPart> Function() getParts;
  const CommandsPage({super.key, required this.getParts});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Commands')),
      body: ListenableBuilder(
        listenable: AgentController.instance.store,
        builder: (context, _) {
          final parts = getParts();
          if (parts.isEmpty) {
            return const Center(child: Text('Abhi koi command nahi chali.'));
          }
          return ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            children: [
              for (final p in parts) ?_ProcessItem.of(p, active: true),
            ],
          );
        },
      ),
    );
  }
}

Future<void> openCommandsPage(
  BuildContext context,
  List<OcPart> Function() getParts,
) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CommandsPage(getParts: getParts)),
    );

/// Small file chip (attachments, generated files).
class FileChip extends StatelessWidget {
  final String name;
  final IconData icon;
  const FileChip({super.key, required this.name, this.icon = Icons.insert_drive_file_outlined});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(14)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
          ),
        ]),
      );
}

String _taskTitle(OcToolPart part) {
  final d = part.input['description'];
  final what = d is String && d.trim().isNotEmpty ? d.trim() : 'working';
  return part.isActive ? 'Sub agent is working · $what' : 'Sub agent · $what';
}

final _previewLine = RegExp(r'^\s*[-*]?\s*(\*\*)?(Live )?preview( link)?(\*\*)?\s*:?\s*(\*\*)?\s*<?https?://(127\.0\.0\.1|localhost|0\.0\.0\.0):\d+\S*\s*$',
    caseSensitive: false, multiLine: true);

/// Removes "Preview: http://127.0.0.1:5173" lines; the live preview card shows it.
String stripPreviewLines(String text) => text.replaceAll(_previewLine, '').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
