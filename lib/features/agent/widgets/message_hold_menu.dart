import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/settings_ui.dart';
import 'markdown_text.dart';
import 'text_card.dart';

/// Like / dislike the user gave an AI reply, kept on the phone.
class MessageReactions extends ChangeNotifier {
  MessageReactions._();
  static final instance = MessageReactions._();
  static const _key = 'mark.reactions';
  final Map<String, int> _map = {};
  bool _loaded = false;

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) _map.addAll((jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', (v as num).toInt())));
    } catch (_) {}
  }

  int of(String id) => _map[id] ?? 0;

  Future<void> set(String id, int v) async {
    await _load();
    if (v == 0) {
      _map.remove(id);
    } else {
      _map[id] = v;
    }
    notifyListeners();
    (await SharedPreferences.getInstance()).setString(_key, jsonEncode(_map));
  }

  Future<void> ensureLoaded() => _load();
}

/// Long press on [child] (an AI reply or a text card): the chat blurs, the
/// message lifts a little and a menu opens under it with Like / Dislike,
/// Copy, Select text and Reply.
class MessageHoldMenu extends StatefulWidget {
  final Widget child;
  final String text;

  /// For likes; null hides the like row.
  final String? id;
  final ValueChanged<String>? onReply;
  const MessageHoldMenu({super.key, required this.child, required this.text, this.id, this.onReply});

  @override
  State<MessageHoldMenu> createState() => _MessageHoldMenuState();
}

class _MessageHoldMenuState extends State<MessageHoldMenu> {
  final _key = GlobalKey();

  Future<void> _open() async {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || widget.text.trim().isEmpty) return;
    HapticFeedback.mediumImpact();
    await MessageReactions.instance.ensureLoaded();
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (!mounted) return;
    final nav = Navigator.of(context);
    final action = await nav.push<String>(PageRouteBuilder(
      opaque: false,
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, anim, _) => _HoldOverlay(
        anim: anim,
        rect: rect,
        preview: widget.child,
        id: widget.id,
        canReply: widget.onReply != null,
      ),
    ));
    if (!mounted || action == null) return;
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: TextCard.flatten(widget.text).trim()));
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(content: Text('Copied'), duration: Duration(milliseconds: 1400)));
        }
      case 'select':
        nav.push(MaterialPageRoute(builder: (_) => SelectTextPage(text: widget.text)));
      case 'reply':
        widget.onReply?.call(widget.text);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: _key,
        behavior: HitTestBehavior.opaque,
        onLongPress: _open,
        child: widget.child,
      );
}

class _HoldOverlay extends StatelessWidget {
  final Animation<double> anim;
  final Rect rect;
  final Widget preview;
  final String? id;
  final bool canReply;
  const _HoldOverlay({required this.anim, required this.rect, required this.preview, required this.id, required this.canReply});

  static const _menuW = 236.0;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final menuH = (id == null ? 0.0 : 74.0) + (canReply ? 3 : 2) * 58.0 + 20;
    // Long replies show their last part; the menu always fits on screen.
    final maxPreview = size.height - pad.top - pad.bottom - menuH - 60;
    final previewH = rect.height.clamp(0.0, maxPreview);
    var top = rect.top + (rect.height - previewH) - 8; // lift a little
    final bottomLimit = size.height - pad.bottom - 16 - menuH - 12;
    if (top + previewH > bottomLimit) top = bottomLimit - previewH;
    if (top < pad.top + 12) top = pad.top + 12;
    final light = AppColors.light;
    return AnimatedBuilder(
      animation: anim,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(anim.value);
        final y = lerpDouble(rect.top + (rect.height - previewH), top, t)!;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18 * t, sigmaY: 18 * t),
                  child: ColoredBox(color: (light ? Colors.white : Colors.black).withValues(alpha: 0.28 * t)),
                ),
              ),
            ),
            Positioned(
              left: rect.left,
              width: rect.width,
              top: y,
              height: previewH,
              child: IgnorePointer(
                child: Transform.scale(
                  scale: 1 + 0.02 * t,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.bottomCenter,
                      minHeight: rect.height,
                      maxHeight: rect.height,
                      child: Material(type: MaterialType.transparency, child: preview),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: rect.left.clamp(16.0, size.width - _menuW - 16),
              top: y + previewH + 12,
              width: _menuW,
              child: Opacity(
                opacity: t,
                child: Transform.scale(
                  alignment: Alignment.topLeft,
                  scale: 0.9 + 0.1 * t,
                  child: _Menu(id: id, canReply: canReply),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Menu extends StatelessWidget {
  final String? id;
  final bool canReply;
  const _Menu({required this.id, required this.canReply});

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final fg = AppColors.textPrimary;
    Widget row(IconData icon, String label, String value) => InkWell(
          onTap: () => Navigator.pop(context, value),
          child: SizedBox(
            height: 58,
            child: Row(children: [
              const SizedBox(width: 22),
              Icon(icon, size: 23, color: fg),
              const SizedBox(width: 16),
              Text(label, style: TextStyle(fontFamily: kAppFontFamily, fontSize: 18, color: fg)),
            ]),
          ),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Material(
          color: light ? Colors.white.withValues(alpha: 0.78) : const Color(0xFF1E1F24).withValues(alpha: 0.92),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (id != null) ...[
                  ListenableBuilder(
                    listenable: MessageReactions.instance,
                    builder: (context, _) {
                      final r = MessageReactions.instance.of(id!);
                      Widget thumb(int v, IconData off, IconData on) => Expanded(
                            child: InkWell(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                MessageReactions.instance.set(id!, r == v ? 0 : v);
                              },
                              child: SizedBox(height: 54, child: Icon(r == v ? on : off, size: 25, color: fg)),
                            ),
                          );
                      return Row(children: [
                        thumb(1, Icons.thumb_up_outlined, Icons.thumb_up_rounded),
                        thumb(-1, Icons.thumb_down_outlined, Icons.thumb_down_rounded),
                      ]);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 4, 22, 6),
                    child: Divider(height: 1, color: fg.withValues(alpha: 0.10)),
                  ),
                ],
                row(Icons.copy_rounded, 'Copy', 'copy'),
                row(Icons.text_fields_rounded, 'Select text', 'select'),
                if (canReply) row(Icons.reply_rounded, 'Reply', 'reply'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A full page with the message, ready to select any part of it.
///
/// DESIGN RULE (user, 2026-10-15): this page always uses the app's own
/// background (MuiPage -> MuiBackground), never a plain black/white
/// Scaffold, until the user asks for something else. No Copy button here:
/// the user long-presses to select; "Copy" for the whole message lives in
/// the hold menu.
class SelectTextPage extends StatelessWidget {
  final String text;
  const SelectTextPage({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return MuiPage(
      title: 'Select text',
      subtitle: 'Long-press and drag to select any part',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
          child: SelectionArea(child: MarkdownText(text: TextCard.flatten(text), selectable: false)),
        ),
      ],
    );
  }
}
