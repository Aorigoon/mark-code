import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/ui_style.dart';
import '../widgets/context_sheet.dart';
import '../widgets/slash_command_sheet.dart';
import '../../connectors/account_connect_sheet.dart' show AccountLogo;
import '../../connectors/connector_registry.dart';
import '../../shell/top_bar.dart' show CrispPlus;
import '../../terminal/voice_input.dart';
import 'attachment.dart';
import 'attachment_preview.dart';

export 'attachment_preview.dart' show openImageViewer;

part 'composer_chips.dart';
part 'composer_attachments.dart';
part 'composer_buttons.dart';

/// Manus-style prompt card: a top row with the mode and project chips, a tall
/// text field, and a bottom row with + · connectors · Use agent … mic · send.
/// In a conversation ([compact]) the chip row only appears when something
/// other than the default is selected.
class Composer extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool busy;
  final bool compact;
  final String modeLabel;
  final IconData modeIcon;
  final bool modeIsDefault;
  final String? projectLabel;
  final List<Attachment> attachments;
  final bool agentRunning;
  final int runningAgents;
  final String modelLabel;
  final VoidCallback? onModel;
  final VoidCallback onPlus;
  final VoidCallback onConnectors;
  final VoidCallback onAgent;
  final VoidCallback onMode;
  final VoidCallback? onProject;
  final VoidCallback onClearMode;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final ValueChanged<Attachment> onRemoveAttachment;
  /// Commands and skills for the inline "/" popup (read when it opens).
  final Future<List<SlashItem>> Function()? loadSlashItems;
  final String thinkingLabel;
  final VoidCallback? onThinking;
  final String? replyText;
  final VoidCallback? onCancelReply;
  /// Context window used / size; the ring next to the mic opens the details.
  final int contextUsed;
  final int contextLimit;
  final VoidCallback? onContext;

  const Composer({
    super.key,
    required this.controller,
    this.focusNode,
    required this.busy,
    required this.modeLabel,
    required this.modeIcon,
    required this.attachments,
    required this.onPlus,
    required this.onConnectors,
    required this.onAgent,
    required this.onMode,
    required this.onClearMode,
    required this.onSend,
    required this.onStop,
    required this.onRemoveAttachment,
    this.contextUsed = 0,
    this.contextLimit = 0,
    this.onContext,
    this.runningAgents = 0,
    this.modelLabel = 'Choose model',
    this.onModel,
    this.compact = false,
    this.modeIsDefault = true,
    this.projectLabel,
    this.onProject,
    this.agentRunning = false,
    this.loadSlashItems,
    this.thinkingLabel = 'Default',
    this.onThinking,
    this.replyText,
    this.onCancelReply,
  });

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> with SingleTickerProviderStateMixin {
  final _voice = VoiceInput();
  String _voiceBase = '';
  String _voiceOriginal = '';
  // Perf: the waveform only animates while the mic is listening. A ticker left
  // repeating here kept the whole screen drawing 60 frames a second, all the time.
  late final AnimationController _wave =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  void _syncWave() {
    if (_voice.isListening) {
      if (!_wave.isAnimating) _wave.repeat();
    } else if (_wave.isAnimating) {
      _wave.stop();
    }
  }

  // ------------------------------------------------------------ "/" popup
  static const _slashPopupEnabled = false;
  final _link = LayerLink();
  final _portal = OverlayPortalController();
  final _slashScroll = ScrollController();
  List<SlashItem> _slashItems = const [];
  bool _slashLoading = false;
  bool _slashLoaded = false;
  int _slashHi = 0;
  int? _dismissedAt;
  String _lastQuery = '';
  ({int start, int end, String query})? _slash;

  @override
  void initState() {
    super.initState();
    ConnectorRegistry.refreshConnected();
    widget.controller.addListener(_syncSlash);
    _voice.addListener(_syncWave);
  }

  @override
  void didUpdateWidget(Composer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_syncSlash);
      widget.controller.addListener(_syncSlash);
    }
  }

  /// The `/word` the cursor is in: after the start of the text or a space.
  ({int start, int end, String query})? _slashToken() {
    // The "/" popup is off: typing "/" no longer opens a list. Skills are
    // picked from the + sheet. A known "/command" still runs on send.
    if (!_slashPopupEnabled) return null;
    final v = widget.controller.value;
    final sel = v.selection;
    if (widget.loadSlashItems == null || !sel.isValid || !sel.isCollapsed) return null;
    final cur = sel.baseOffset.clamp(0, v.text.length);
    final m = RegExp(r'(?:^|\s)/([A-Za-z0-9._-]*)$').firstMatch(v.text.substring(0, cur));
    if (m == null) return null;
    final q = m.group(1)!;
    return (start: m.end - q.length - 1, end: cur, query: q);
  }

  bool get _slashOpen => _slash != null;

  List<SlashItem> get _slashFiltered => _slash == null ? const [] : filterSlashItems(_slashItems, _slash!.query);

  void _syncSlash() {
    var tok = _slashToken();
    if (tok == null) _dismissedAt = null;
    if (tok != null && tok.start == _dismissedAt) tok = null;
    final wasOpen = _slashOpen;
    if (tok?.query != _lastQuery) {
      _slashHi = 0;
      if (_slashScroll.hasClients) _slashScroll.jumpTo(0);
    }
    _lastQuery = tok?.query ?? '';
    if (tok == null && !wasOpen) return;
    setState(() => _slash = tok);
    if (tok != null) {
      _portal.show();
      if (!wasOpen) _loadSlash();
    } else {
      _portal.hide();
    }
  }

  Future<void> _loadSlash() async {
    final load = widget.loadSlashItems;
    if (load == null) return;
    setState(() => _slashLoading = true);
    try {
      final items = await load();
      if (mounted) setState(() => _slashItems = items);
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _slashLoading = false;
          _slashLoaded = true;
        });
      }
    }
  }

  void _dismissSlash() {
    if (_slash == null) return;
    _dismissedAt = _slash!.start;
    _portal.hide();
    setState(() => _slash = null);
  }

  void _pickSlash(SlashItem item) {
    final tok = _slash;
    if (tok == null) return;
    final t = widget.controller.text;
    var end = tok.end;
    while (end < t.length && !RegExp(r'\s').hasMatch(t[end])) {
      end++;
    }
    final insert = '${item.insertText} ';
    final after = t.substring(end).replaceFirst(RegExp(r'^ '), '');
    final text = '${t.substring(0, tok.start)}$insert$after';
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: tok.start + insert.length),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (!_slashOpen || e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final list = _slashFiltered;
    if (k == LogicalKeyboardKey.escape) {
      _dismissSlash();
      return KeyEventResult.handled;
    }
    if (list.isEmpty) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
      setState(() => _slashHi = (_slashHi + (k == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(0, list.length - 1));
      if (_slashScroll.hasClients) {
        final top = _slashHi * SlashPopup.rowHeight;
        final view = _slashScroll.position.viewportDimension;
        if (top < _slashScroll.offset) _slashScroll.jumpTo(top);
        if (top + SlashPopup.rowHeight > _slashScroll.offset + view) {
          _slashScroll.jumpTo(top + SlashPopup.rowHeight - view + 12);
        }
      }
      return KeyEventResult.handled;
    }
    if ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.tab) && !HardwareKeyboard.instance.isShiftPressed) {
      _pickSlash(list[_slashHi.clamp(0, list.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _slashOverlay(BuildContext context, double width) => Align(
        alignment: Alignment.topLeft,
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.topLeft,
          followerAnchor: Alignment.bottomLeft,
          offset: const Offset(0, -8),
          child: SizedBox(
            width: width,
            child: TextFieldTapRegion(
              child: SlashPopup(
                items: _slashFiltered,
                highlighted: _slashHi,
                loading: _slashLoading || !_slashLoaded,
                scroll: _slashScroll,
                onPick: _pickSlash,
              ),
            ),
          ),
        ),
      );

  @override
  void dispose() {
    widget.controller.removeListener(_syncSlash);
    _slashScroll.dispose();
    _voice.removeListener(_syncWave);
    _wave.dispose();
    _voice.dispose();
    super.dispose();
  }

  /// Mic: dictate into the composer. Words appear live after what was typed.
  Future<void> _toggleVoice() async {
    if (_voice.isListening) {
      await _voice.stop();
      return;
    }
    final t = widget.controller.text;
    _voiceOriginal = t;
    _voiceBase = t.isEmpty || t.endsWith(' ') || t.endsWith('\n') ? t : '$t ';
    final ok = await _voice.start((words, isFinal) {
      if (!mounted) return;
      final text = '$_voiceBase$words';
      widget.controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
      if (isFinal) _voiceBase = words.isEmpty ? _voiceBase : '$text ';
    });
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_voice.lastError ?? 'Voice input is not available')));
    }
  }

  Future<void> _cancelVoice() async {
    await _voice.stop();
    if (!mounted) return;
    final t = _voiceOriginal;
    widget.controller.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }

  Future<void> _acceptVoice() async {
    await _voice.stop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: UiStyle.instance, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    return PopScope(
      canPop: !_slashOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _dismissSlash();
      },
      child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: LayoutBuilder(builder: (context, box) => OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (ctx) => _slashOverlay(ctx, box.maxWidth),
          child: CompositedTransformTarget(
          link: _link,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ComposerSurface(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.onModel != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                      child: Row(
                        children: [
                          Flexible(
                            child: _HeadChip(
                              icon: Icons.auto_awesome_outlined,
                              label: shortModelName(widget.modelLabel),
                              onTap: widget.onModel!,
                            ),
                          ),
                          if (widget.onThinking != null) ...[
                            const SizedBox(width: 14),
                            _HeadChip(
                              icon: Icons.psychology_alt_outlined,
                              label: widget.thinkingLabel,
                              onTap: widget.onThinking!,
                            ),
                          ],
                        ],
                      ),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      color: UiStyle.instance.glassComposer
                          ? AppColors.ink.withValues(alpha: AppColors.light ? 0.05 : 0.07)
                          : AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(26),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          child: widget.replyText == null
                              ? const SizedBox(width: double.infinity)
                              : Container(
                                  margin: const EdgeInsets.fromLTRB(
                                    10,
                                    10,
                                    10,
                                    0,
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    4,
                                    8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.ink.withValues(
                                      alpha: 0.05,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border(
                                      left: BorderSide(
                                        color: AppColors.textSecondary,
                                        width: 3,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.reply_rounded,
                                        size: 17,
                                        color: AppColors.textSecondary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Replying to plan',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textSecondary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            Text(
                                              widget.replyText!
                                                  .trim()
                                                  .split('\n')
                                                  .first
                                                  .replaceAll(
                                                    RegExp(r'^#+\s*'),
                                                    '',
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 17,
                                        ),
                                        onPressed: widget.onCancelReply,
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                        // Attachments scroll sideways inside the inner box:
                        // the same 12 px gutter on both sides and a rounded
                        // clip, so extra items never stick out past the edge.
                        if (widget.attachments.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: SizedBox(
                                height: 74,
                                child: ListView.separated(
                                  key: const ValueKey('composer-attachments'),
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.fromLTRB(0, 6, 6, 4),
                                  itemCount: widget.attachments.length,
                                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                                  itemBuilder: (context, i) {
                                    final a = widget.attachments[i];
                                    return _AttachmentThumb(
                                      attachment: a,
                                      onRemove: () => widget.onRemoveAttachment(a),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ListenableBuilder(
                          listenable: _voice,
                          builder: (context, _) {
                            if (_voice.isListening) {
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
                                child: Row(
                                  children: [
                                    _RoundBtn(
                                      tooltip: 'Cancel',
                                      background: AppColors.ink.withValues(alpha: 0.1),
                                      icon: Icon(Icons.close_rounded, size: 22, color: AppColors.textPrimary),
                                      onTap: _cancelVoice,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: SizedBox(
                                        height: 44,
                                        child: _Waveform(wave: _wave, level: _voice.level),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    _RoundBtn(
                                      tooltip: 'Done',
                                      background: Colors.white,
                                      icon: const Icon(Icons.check, size: 22, color: Color(0xFF0B0B0C)),
                                      onTap: _acceptVoice,
                                    ),
                                  ],
                                ),
                              );
                            }
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                        Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onKeyEvent: _onKey,
                          child: TextField(
                          controller: widget.controller,
                          focusNode: widget.focusNode,
                          minLines: 1,
                          maxLines: 6,
                          style: TextStyle(
                            fontSize: 16.5,
                            color: AppColors.textPrimary,
                            height: 1.35,
                          ),
                          textInputAction: TextInputAction.newline,
                          decoration: InputDecoration(
                            hintText: widget.compact
                                ? 'Message Mark'
                                : 'Assign a task or ask anything',
                            hintStyle: TextStyle(
                              fontSize: 16.5,
                              color: AppColors.textTertiary,
                            ),
                            filled: false,
                            isDense: true,
                            contentPadding: const EdgeInsets.fromLTRB(
                              20,
                              14,
                              20,
                              6,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 0, 8, 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 40,
                                height: 44,
                                child: IconButton(
                                  tooltip: 'Add',
                                  onPressed: widget.onPlus,
                                  icon: CrispPlus(
                                    size: 21,
                                    stroke: 1.5,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              _AccountsChip(onTap: widget.onConnectors),
                              const Spacer(),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                transitionBuilder: (c, a) => ScaleTransition(
                                  scale: a,
                                  child: FadeTransition(opacity: a, child: c),
                                ),
                                child: widget.runningAgents > 0
                                    ? _AgentsBadge(
                                        key: const ValueKey('agents'),
                                        count: widget.runningAgents,
                                        onTap: widget.onAgent,
                                      )
                                    : const SizedBox.shrink(
                                        key: ValueKey('none'),
                                      ),
                              ),
                              if (widget.onContext != null)
                                ContextRing(
                                    used: widget.contextUsed, limit: widget.contextLimit, onTap: widget.onContext!),
                              ListenableBuilder(
                                listenable: _voice,
                                builder: (context, _) => _MicButton(
                                  listening: _voice.isListening,
                                  level: _voice.level,
                                  onTap: _toggleVoice,
                                ),
                              ),
                              const SizedBox(width: 4),
                              ListenableBuilder(
                                listenable: Listenable.merge([widget.controller, ...widget.attachments]),
                                builder: (context, _) => _SendButton(
                                  busy: widget.busy,
                                  // Waits until every attachment is read or imported.
                                  enabled: widget.attachments.every((a) => a.isReady) &&
                                      (widget.controller.text.trim().isNotEmpty ||
                                          widget.attachments.isNotEmpty),
                                  onSend: () {
                                    if (_voice.isListening) _voice.stop();
                                    widget.onSend();
                                  },
                                  onStop: widget.onStop,
                                ),
                              ),
                            ],
                          ),
                        ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        ),
        )),
      ),
      ),
    );
  }
}
