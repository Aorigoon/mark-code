part of 'chat_view.dart';

// Empty state, revert strip, no-provider card and chat helpers.

/// What [ChatView] tells its empty state: the open chat is still loading
/// ([loading], e.g. a chat from the saved list before the engine is up) or
/// Mark is working in it ([mood] thinking / typing).
class ChatEmptyStatus extends InheritedWidget {
  final String? loading;
  final MascotState mood;
  const ChatEmptyStatus({super.key, this.loading, this.mood = MascotState.idle, required super.child});

  static ChatEmptyStatus? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ChatEmptyStatus>();

  @override
  bool updateShouldNotify(ChatEmptyStatus old) => old.loading != loading || old.mood != mood;
}

/// Greeting with the user's name, centered (no logo): "Hi Zen" big, then the
/// question. While Mark works (or the chat is loading) the question turns
/// into a live status line ("Thinking…", "Working…") and comes back when idle.
class ChatEmptyState extends StatelessWidget {
  final String title;
  final String? subtitle;
  const ChatEmptyState({super.key, this.title = 'Where should we start?', this.subtitle});

  /// Words the live line cycles through, or null for the plain [title].
  static List<String>? liveWords(MascotState mood, String? loading) => switch (mood) {
        MascotState.thinking => const ['Thinking', 'Working', 'Figuring it out'],
        MascotState.typing => const ['Writing', 'Working'],
        _ => loading == null ? null : [loading],
      };

  @override
  Widget build(BuildContext context) {
    final scope = ChatEmptyStatus.maybeOf(context);
    final titleStyle =
        TextStyle(fontSize: 22, height: 1.25, fontWeight: FontWeight.w500, color: AppColors.textSecondary, letterSpacing: -0.3);
    Widget line(MascotState mood) {
      final words = liveWords(mood, scope?.loading);
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(anim),
            child: child,
          ),
        ),
        child: words == null
            ? Text(title, key: const ValueKey('title'), textAlign: TextAlign.center, style: titleStyle)
            : LiveStatusLine(key: ValueKey(words.join('|')), words: words, style: titleStyle),
      );
    }

    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight - MediaQuery.paddingOf(context).top),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              ListenableBuilder(
                listenable: Listenable.merge([ProfileStore.instance, ProfileDetails.instance..load()]),
                builder: (_, _) {
                  // The nickname from Settings > Profile wins over the first name.
                  final first = ProfileDetails.instance.callName;
                  final hi = first.isEmpty ? 'Hi there' : 'Hi $first';
                  return Text(hi,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 40,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                          letterSpacing: -1));
                },
              ),
              const SizedBox(height: 8),
              // Inside a chat the chat says how it is doing; anywhere else the
              // companion's mood (the visible chat's) drives it.
              if (scope != null)
                line(scope.mood)
              else
                ValueListenableBuilder<MascotState>(
                  valueListenable: CompanionActivity.mood,
                  builder: (_, mood, _) => line(mood),
                ),
              if (subtitle != null) ...[
                const SizedBox(height: 10),
                Text(subtitle!,
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: AppColors.textTertiary)),
              ],
              const SizedBox(height: 40),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A status word with a soft shimmer sweeping across it and three dots
/// that light up in turn; with several [words] it rolls to the next one
/// every couple of seconds ("Thinking…" → "Working…").
class LiveStatusLine extends StatefulWidget {
  final List<String> words;
  final TextStyle style;
  final Duration every;
  const LiveStatusLine({super.key, required this.words, required this.style, this.every = const Duration(milliseconds: 2600)});

  @override
  State<LiveStatusLine> createState() => _LiveStatusLineState();
}

class _LiveStatusLineState extends State<LiveStatusLine> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
    ..repeat();
  Timer? _timer;
  int _i = 0;

  @override
  void initState() {
    super.initState();
    if (widget.words.length > 1) {
      _timer = Timer.periodic(widget.every, (_) {
        if (mounted) setState(() => _i = (_i + 1) % widget.words.length);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.style.color ?? AppColors.textSecondary;
    final glow = AppColors.textPrimary;
    return AnimatedBuilder(
      animation: _loop,
      builder: (context, _) {
        final t = _loop.value;
        // Each dot brightens in turn across the loop.
        double dot(int k) {
          final d = ((t * 3 - k) % 3 + 3) % 3; // 0..3, 0 = this dot's moment
          return d < 1 ? 1 - d * 0.65 : 0.35;
        }

        final word = widget.words[_i % widget.words.length];
        // A band of light sweeping left to right, off the ends between passes.
        final x = -0.6 + t * 2.2;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            colors: [base, glow, base],
            stops: [(x - 0.25).clamp(0.0, 1.0), x.clamp(0.0, 1.0), (x + 0.25).clamp(0.0, 1.0)],
          ).createShader(r),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: child),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: word),
                for (var k = 0; k < 3; k++)
                  TextSpan(text: '.', style: TextStyle(color: Colors.white.withValues(alpha: dot(k)))),
              ]),
              key: ValueKey(word),
              textAlign: TextAlign.center,
              style: widget.style.copyWith(color: Colors.white),
            ),
          ),
        );
      },
    );
  }
}

/// Opening / closing tags of a skill's instructions sent with a message.
const skillContentOpen = '<mark-skill';
const skillContentClose = '</mark-skill>';

/// Same for a picked tool's TOOL.md.
const toolContentOpen = '<mark-tool';
const toolContentClose = '</mark-tool>';

/// What the user typed, from the text Mark sent: the instructions added in
/// front (skills, sub agents, plan replies) become `skills/x` / `agent/x`
/// tokens again, and any skill instructions are hidden.
String _displayText(String text) {
  // Scheduled runs before 1.19 carried their background note in the text.
  text = text.replaceFirst(RegExp(r'\n*\(This is a scheduled task running in the background\.[\s\S]*\)\s*$'), '');
  var t = text
      .replaceAll(RegExp('$skillContentOpen[\\s\\S]*?$skillContentClose\\s*'), '')
      .replaceAll(RegExp('$toolContentOpen[\\s\\S]*?$toolContentClose\\s*'), '');
  final lead = RegExp(r'^(?:Use the (?:@(\S+) subagent \(task tool\)|"([^"]+)" skill \(load it with the skill tool\)|"([^"]+)" tool \(read it with mark_tools\)) for this\.(?:\n|$))+\n?')
      .firstMatch(t);
  final tokens = <String>[];
  if (lead != null) {
    for (final m in RegExp(r'Use the (?:@(\S+) subagent \(task tool\)|"([^"]+)" skill \(load it with the skill tool\)|"([^"]+)" tool \(read it with mark_tools\)) for this\.')
        .allMatches(lead.group(0)!)) {
      tokens.add(m.group(1) != null
          ? 'agent/${m.group(1)}'
          : m.group(2) != null
              ? 'skills/${m.group(2)}'
              : 'tools/${m.group(3)}');
    }
    t = t.substring(lead.end);
  }
  t = t.replaceFirst('Update your plan with this change, then show the full revised plan:\n', '');
  return [...tokens, if (t.trim().isNotEmpty) t].join(' ');
}

class _RevertStrip extends StatelessWidget {
  final VoidCallback onRestore;
  const _RevertStrip({required this.onRestore});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        decoration: BoxDecoration(
          color: AppColors.ink.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.ink.withValues(alpha: 0.08)),
        ),
        child: Row(children: [
          Icon(Icons.undo_rounded, size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Later messages were reverted', style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
          ),
          TextButton(onPressed: onRestore, child: const Text('Restore')),
        ]),
      );
}

class _NoProviderCard extends StatelessWidget {
  const _NoProviderCard();

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Add an AI provider', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Mark needs an API key (OpenAI, Anthropic, Google, OpenRouter…) to answer.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProvidersScreen())),
            child: const Text('Add API key'),
          ),
        ]),
      );
}

class SentFile {
  final String path;
  final String name;
  final int? size;
  const SentFile(this.path, this.name, this.size);
}

/// Files a `send_file` call handed over (from its result, else its input).
List<SentFile> sentFiles(OcToolPart t) {
  final out = <SentFile>[];
  try {
    final j = t.output == null ? null : jsonDecode(t.output!);
    if (j is Map && j['files'] is List) {
      for (final f in j['files'] as List) {
        if (f is Map && f['ok'] == true) {
          out.add(SentFile(f['path'].toString(), f['name'].toString(), (f['size'] as num?)?.toInt()));
        }
      }
      return out;
    }
  } catch (_) {}
  final paths = t.input['paths'];
  if (t.status == ToolStatus.completed && paths is List) {
    for (final p in paths) {
      final s = p.toString();
      out.add(SentFile(s, s.split('/').last, null));
    }
  }
  return out;
}


/// The page a reply's browser ended on, read from its tool calls.
String? lastBrowserUrl(List<OcToolPart> calls) {
  for (final t in calls.reversed) {
    final out = t.output ?? '';
    final m = RegExp(r'"url"\s*:\s*"([^"]+)"').firstMatch(out);
    if (m != null) return m.group(1);
    final u = t.input['url'];
    if (u is String && u.isNotEmpty) return u.contains('://') ? u : 'https://$u';
  }
  return null;
}


/// Reports its child's height after layout (the floating composer).
class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onChange;
  const _MeasureSize({required this.onChange, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _MeasureBox(onChange);

  @override
  void updateRenderObject(BuildContext context, _MeasureBox renderObject) => renderObject.onChange = onChange;
}

class _MeasureBox extends RenderProxyBox {
  ValueChanged<double> onChange;
  double? _last;
  _MeasureBox(this.onChange);

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h != _last) {
      _last = h;
      WidgetsBinding.instance.addPostFrameCallback((_) => onChange(h));
    }
  }
}

/// The newest todowrite list in a session's messages.
List<Json> _latestTodos(List<OcMessageEntry> entries) {
  for (final e in entries.reversed) {
    for (final p in e.parts.reversed) {
      // The newest list wins, even when empty: todowrite with [] clears
      // the tasks (and hides the chip). Calls still streaming in have no
      // `todos` yet and are skipped.
      if (p is OcToolPart && p.tool == 'todowrite' && p.input['todos'] is List) {
        return PlanChecklist.todosOf(p);
      }
    }
  }
  return const [];
}
