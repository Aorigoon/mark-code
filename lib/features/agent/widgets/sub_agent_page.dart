import 'package:flutter/material.dart';

import '../../../core/widgets/mui_background.dart';
import '../../../services/opencode/models/models.dart';
import '../../shell/home_shell.dart' show HomeShellState;
import '../state/agent_controller.dart';
import 'message_view.dart';
import 'step_ui.dart' show TypewriterMarkdown;

/// Opens a sub agent's own conversation as a full page under the app's top
/// bar: the main agent's instructions as a user message, then everything the
/// sub agent did and its answer, rendered like a normal chat and updated live.
/// The top bar's top-left button turns into a back arrow while it is open;
/// that button or Android back closes it.
void openSubAgentPage(BuildContext context, OcToolPart task, {String? childId}) {
  final shell = HomeShellState.current;
  if (shell != null && shell.mounted) {
    shell.openSubAgent(task, childId: childId);
    return;
  }
  // Outside the shell (never in the app today): a plain page of its own.
  Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => Scaffold(
      backgroundColor: Colors.transparent,
      body: SubAgentPage(task: task, childId: childId),
    ),
    transitionsBuilder: (_, anim, _, child) => subAgentTransition(child, anim),
  ));
}

/// Same soft fade + scale-up as the project Files page.
Widget subAgentTransition(Widget child, Animation<double> anim) {
  final a = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  return FadeTransition(
    opacity: a,
    child: ScaleTransition(scale: Tween(begin: 0.965, end: 1.0).animate(a), child: child),
  );
}

/// The page body: chat-style content on the app background. Lists pad by the
/// MediaQuery top padding, which the shell sets to sit under its top bar.
class SubAgentPage extends StatefulWidget {
  final OcToolPart task;
  final String? childId;
  const SubAgentPage({super.key, required this.task, this.childId});

  @override
  State<SubAgentPage> createState() => _SubAgentPageState();
}

class _SubAgentPageState extends State<SubAgentPage> {
  final _agent = AgentController.instance;
  String? _child;

  @override
  void initState() {
    super.initState();
    _child = widget.task.childSessionId ?? widget.childId;
    _load();
  }

  Future<void> _load() async {
    try {
      if (_child == null) {
        final kids = await _agent.client.children(widget.task.sessionId);
        for (final k in kids) {
          _agent.store.upsertSession(k);
        }
        final desc = asString(widget.task.input['description']);
        final match = kids.where((k) => desc.isNotEmpty && k.title.contains(desc));
        if (match.isNotEmpty) _child = match.first.id;
      }
      if (_child != null && !_agent.store.hasMessages(_child!)) await _agent.loadMessages(_child!);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// The task part as it is now (its status changes while the page is open).
  OcToolPart get _task {
    final t = widget.task;
    for (final e in _agent.store.messages(t.sessionId).reversed) {
      for (final p in e.parts) {
        if (p is OcToolPart && p.callId == t.callId && p.callId.isNotEmpty) return p;
      }
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return MuiBackground(
      child: ListenableBuilder(
        listenable: _agent.store,
        builder: (context, _) {
          final t = _task;
          final entries = _child == null ? const <OcMessageEntry>[] : _agent.store.messages(_child!);
          final running = (_child != null && _agent.store.isBusy(_child!)) || t.isActive;
          return ListView(
            padding: EdgeInsets.fromLTRB(20, top + 8, 20, 40 + bottom),
            children: _conversation(t, entries, running),
          );
        },
      ),
    );
  }

  /// User messages as bubbles, assistant replies as chat turns.
  List<Widget> _conversation(OcToolPart t, List<OcMessageEntry> entries, bool running) {
    final prompt = asString(t.input['prompt']);
    final items = <Widget>[];
    if (prompt.trim().isNotEmpty && !entries.any((e) => e.info.isUser)) items.add(UserBubble(text: prompt));
    var turn = <OcMessageEntry>[];
    void flush(bool isLast) {
      if (turn.isEmpty) return;
      items.add(AssistantTurn(entries: List.of(turn), active: running && isLast, showHeader: false));
      turn = <OcMessageEntry>[];
    }

    for (final e in entries) {
      if (e.info.isUser) {
        flush(false);
        final text = e.plainText.trim().isNotEmpty ? e.plainText : prompt;
        items.add(UserBubble(text: text));
      } else {
        turn.add(e);
      }
    }
    flush(true);
    final waiting = entries.isEmpty || entries.last.info.isUser;
    if (running && waiting) {
      items.add(const PendingTurn(showHeader: false));
    } else if (!running && entries.where((e) => e.info.isAssistant).isEmpty) {
      final text = (t.output ?? t.error ?? '').trim();
      if (text.isNotEmpty) items.add(TypewriterMarkdown(text: text, animate: false));
    }
    return items;
  }
}
