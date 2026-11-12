import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/widgets/back_icon.dart';

import '../../core/widgets/glass.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/simple_sheet.dart';
import '../../services/browser/browser_bridge.dart';

/// Chat card for the agent's browser: the live page with a glass cursor
/// that glides to what the agent clicks, and a chip saying what it does.
/// Tap opens it full screen, where the user can scroll and tap too.
/// Older replies show a slim row that reopens the page they left on.
class LiveBrowserCard extends StatefulWidget {
  /// Only the newest browser card hosts the live page.
  final bool live;
  final String? lastUrl;

  /// The chat this card is in; the live page shows only in the chat that
  /// is using the browser.
  final String? sessionId;
  /// Stable id of the reply that owns this card; its hidden state is kept
  /// under it so a hidden card stays hidden when the chat is reopened.
  final String? cardId;

  /// The AI is working in this chat right now.
  final bool busy;
  const LiveBrowserCard({super.key, this.live = true, this.lastUrl, this.sessionId, this.cardId, this.busy = false});

  @override
  State<LiveBrowserCard> createState() => _LiveBrowserCardState();
}

class _LiveBrowserCardState extends State<LiveBrowserCard> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.live;

  @override
  void initState() {
    super.initState();
    // Reopening a chat that is idle shows the card folded into its pill
    // (the page does not pop open again); a card the user hid stays hidden.
    final id = widget.cardId;
    _collapsed = (id != null && BrowserCardHidden.instance.isHidden(id)) || !widget.busy;
    // A WebView re-attached to a new card can come up blank; nudge it.
    if (widget.live) {
      _nudge();
      BrowserBridge.instance.sheetOpen.addListener(_onSheet);
    }
  }

  void _nudge() {
    for (final ms in [60, 200, 500, 900, 1800]) {
      Future.delayed(Duration(milliseconds: ms), BrowserBridge.instance.repaint);
    }
  }

  // When the full-screen sheet closes, the page comes back to this card and
  // has to be redrawn or it stays blank.
  void _onSheet() {
    if (!BrowserBridge.instance.sheetOpen.value && mounted) {
      // Keep the same WebView (a fresh one went black and took long to come
      // back). The card draws it at desktop size, so the size change itself
      // makes it paint again; the nudges cover the rest. A soft cover in the
      // card colour hides the first dark frames, then fades away.
      setState(() => _cover = true);
      _nudge();
      Future.delayed(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _cover = false);
      });
    }
  }

  @override
  void dispose() {
    BrowserBridge.instance.sheetOpen.removeListener(_onSheet);
    super.dispose();
  }

  Future<void> _open() async {
    final b = BrowserBridge.instance;
    final u = widget.lastUrl;
    if (!widget.live && u != null && u.isNotEmpty && u != b.url) await b.openUrl(u);
    if (mounted) await showBrowserSheet(context);
  }

  bool _collapsed = false;
  bool _cover = false;

  void _setCollapsed(bool v) {
    setState(() => _collapsed = v);
    final id = widget.cardId;
    if (id != null) BrowserCardHidden.instance.set(id, v);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final b = BrowserBridge.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([b, b.sheetOpen]),
      builder: (context, _) {
        final owner = b.ownerSession;
        final live = widget.live && (owner == null || widget.sessionId == null || owner == widget.sessionId);
        final pageUrl = live ? b.url : (widget.lastUrl ?? '');
        final host = Uri.tryParse(pageUrl)?.host.replaceFirst('www.', '') ?? '';
        final hasPage = live && b.url.isNotEmpty;
        final title = live && b.title.isNotEmpty ? b.title : (host.isEmpty ? 'Web page' : host);
        // Older replies: one slim row.
        if (!hasPage) {
          return _SlimRow(host: host, title: title, needsUser: live && b.needsUser, onTap: _open);
        }
        final status = b.needsUser
            ? 'Action Required'
            : b.busy
            ? (b.action ?? 'Working')
            : title;
        final light = AppColors.light;
        final frame = light ? Colors.white : const Color(0xFF161618);
        // Hidden: a small round button in the corner. The page keeps running
        // (and updating) behind it; tap brings the card back.
        // Hidden: one long pill saying what the AI is doing (like
        // "Starting computer..."). The page keeps running behind it; tap
        // brings the card back.
        final mini = Align(
          key: const ValueKey('mini'),
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: GestureDetector(
              onTap: () => _setCollapsed(false),
              child: _StatusPill(text: status, busy: b.busy, needsUser: b.needsUser, tall: true),
            ),
          ),
        );
        final card = Padding(
          key: const ValueKey('card'),
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: GestureDetector(
            onTap: _open,
            // A plain card, not Glass: a blur around the WebView leaves it blank.
            child: Container(
              // No frame: the page itself is the card.
              decoration: BoxDecoration(
                color: frame,
                borderRadius: BorderRadius.circular(26),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: b.sheetOpen.value
                            ? Container(
                                color: frame,
                                alignment: Alignment.center,
                                child: const Text(
                                  'Open in full screen',
                                  style: TextStyle(fontSize: 13, color: Color(0xFF8E8E95)),
                                ),
                              )
                            : const BrowserStage(key: ValueKey('stage'), interactive: false, compact: true),
                      ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: _cover ? 1 : 0,
                            duration: Duration(milliseconds: _cover ? 0 : 320),
                            curve: Curves.easeOutCubic,
                            child: ColoredBox(color: frame),
                          ),
                        ),
                      ),
                      // Status pill, full screen, and hide, over the page.
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: Row(
                          children: [
                            Expanded(child: _StatusPill(text: status, busy: b.busy, needsUser: b.needsUser)),
                            const SizedBox(width: 10),
                            _MiniRound(icon: Icons.open_in_full_rounded, tooltip: 'Full screen', onTap: _open),
                            const SizedBox(width: 10),
                            _MiniRound(
                              icon: Icons.close_rounded,
                              tooltip: 'Hide',
                              onTap: () => _setCollapsed(true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 380),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(alignment: Alignment.centerLeft, scale: anim, child: child),
          ),
          layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
          child: _collapsed ? mini : card,
        );
      },
    );
  }
}

/// Status pill over the page: dots while working, then the page title.
/// Black with light text in dark mode, white with black text in light.
class _StatusPill extends StatelessWidget {
  final String text;
  final bool busy;
  final bool needsUser;

  /// The hidden card: a taller pill as wide as its text needs.
  final bool tall;
  const _StatusPill({required this.text, required this.busy, required this.needsUser, this.tall = false});

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final bg = light ? Colors.white : const Color(0xFF1C1C1E);
    final fg = light ? const Color(0xFF141416) : Colors.white;
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: tall ? 18 : 15.5,
        fontWeight: FontWeight.w500,
        color: fg.withValues(alpha: 0.6),
      ),
    );
    return Container(
      height: tall ? 68 : 52,
      constraints: tall ? const BoxConstraints(maxWidth: 340) : null,
      padding: EdgeInsets.symmetric(horizontal: tall ? 24 : 18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(tall ? 34 : 26),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 12, offset: const Offset(0, 3))],
      ),
      child: Row(
        mainAxisSize: tall ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (needsUser)
            const Icon(Icons.warning_amber_rounded, size: 20, color: Color(0xFFF97316))
          else
            _Dots(color: fg),
          SizedBox(width: tall ? 16 : 12),
          tall ? Flexible(child: label) : Expanded(child: label),
        ],
      ),
    );
  }
}

/// Small round button drawn over the page in the chat card.
class _MiniRound extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final bool busy;
  const _MiniRound({required this.icon, required this.tooltip, required this.onTap, this.size = 52, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    final bg = light ? Colors.white : const Color(0xFF1C1C1E);
    final fg = light ? const Color(0xFF141416) : Colors.white;
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 12, offset: const Offset(0, 3))],
      ),
      child: Material(
        color: bg,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Still working while hidden: a thin spinning ring.
                if (busy)
                  SizedBox(
                    width: size - 6,
                    height: size - 6,
                    child: CircularProgressIndicator(strokeWidth: 2, color: fg.withValues(alpha: 0.5)),
                  ),
                Icon(icon, size: size * 0.4, color: fg, semanticLabel: tooltip),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The card folded to one row (older replies, or after ×).
class _SlimRow extends StatelessWidget {
  final String host;
  final String title;
  final bool needsUser;
  final VoidCallback onTap;
  final VoidCallback? onExpand;
  const _SlimRow({
    required this.host,
    required this.title,
    required this.needsUser,
    required this.onTap,
    this.onExpand,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Material(
      color: AppColors.ink.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Row(
            children: [
              needsUser
                  ? const Icon(Icons.warning_amber_rounded, size: 22, color: Color(0xFFF97316))
                  : _Favicon(host: host, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  needsUser ? 'Action Required · $title' : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                ),
              ),
              if (onExpand != null)
                IconButton(
                  onPressed: onExpand,
                  icon: Icon(Icons.expand_more_rounded, color: AppColors.textSecondary),
                  tooltip: 'Show preview',
                ),
              Icon(Icons.open_in_full_rounded, size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Three dots that drift while the agent works (the pill's activity icon).
class _Dots extends StatefulWidget {
  final Color color;
  const _Dots({this.color = const Color(0xFF141416)});

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 22,
    height: 22,
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) => CustomPaint(painter: _DotsPainter(_c.value, widget.color)),
    ),
  );
}

class _DotsPainter extends CustomPainter {
  final double t;
  final Color color;
  _DotsPainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var i = 0; i < 3; i++) {
      final phase = (t + i / 3) % 1.0;
      final r = 2.2 + 1.6 * (1 - (phase - 0.5).abs() * 2);
      final angle = (i / 3 + t * 0.35) * 6.283;
      final c = Offset(size.width / 2 + 5.5 * math.cos(angle), size.height / 2 + 5.5 * math.sin(angle));
      canvas.drawCircle(c, r, p);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.t != t;
}

class _Favicon extends StatelessWidget {
  final String host;
  final double size;
  const _Favicon({required this.host, this.size = 38});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
    clipBehavior: Clip.antiAlias,
    alignment: Alignment.center,
    child: host.isEmpty
        ? Icon(Icons.public_rounded, size: 20, color: AppColors.textSecondary)
        : Image.network(
            'https://www.google.com/s2/favicons?domain=$host&sz=64',
            width: size * 0.6,
            height: size * 0.6,
            errorBuilder: (_, _, _) => Icon(Icons.public_rounded, size: 20, color: AppColors.textSecondary),
          ),
  );
}

/// The page plus the cursor overlay and the action chip.
/// Screenshot tests only: stands in for the WebView.
@visibleForTesting
Widget? browserStageDebug;

/// Screenshot tests only: the full-page browser without the WebView.
@visibleForTesting
Widget debugBrowserPage({bool showMore = true}) => _BrowserSheet(showMore: showMore);

/// Width the chat card lays the page out at (a laptop-like 16:9 screen).
const double kBrowserCardDesktopWidth = 1024;

class BrowserStage extends StatelessWidget {
  final bool interactive;

  /// The small preview in the chat card: a bigger lens with more zoom, since
  /// the page itself is drawn small there.
  final bool compact;
  const BrowserStage({super.key, required this.interactive, this.compact = false});

  @override
  Widget build(BuildContext context) {
    if (browserStageDebug != null) return browserStageDebug!;
    final b = BrowserBridge.instance;
    return LayoutBuilder(
      builder: (context, c) {
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !interactive,
                // The chat card shows the page like a small desktop screen:
                // laid out 1024 px wide (16:9) and scaled down to fit.
                child: compact
                    ? ClipRect(
                        child: FittedBox(
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          child: SizedBox(
                            width: kBrowserCardDesktopWidth,
                            height: kBrowserCardDesktopWidth * 9 / 16,
                            child: WebViewWidget(controller: b.controller),
                          ),
                        ),
                      )
                    : WebViewWidget(controller: b.controller),
              ),
            ),
            ListenableBuilder(
              listenable: b,
              builder: (context, _) {
                final p = b.cursor;
                return Stack(
                  children: [
                    if (p != null)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 650),
                        curve: Curves.easeInOutCubic,
                        left: p.dx * c.maxWidth - (compact ? 112.0 : 96.0) / 2,
                        top: p.dy * c.maxHeight - (compact ? 112.0 : 96.0) / 2,
                        child: IgnorePointer(
                          child: _Lens(size: (compact ? 112.0 : 96.0), zoom: compact ? 2.0 : 1.6, pressing: b.pressing),
                        ),
                      ),
                    if (b.action != null && !compact)
                      Positioned(
                        left: 10,
                        bottom: 10,
                        right: 10,
                        child: IgnorePointer(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: BackdropFilter(
                                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                  color: Colors.black.withValues(alpha: 0.45),
                                  child: Text(
                                    b.action!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// The agent's cursor: a glass magnifier that glides over the page and
/// shows what is under it larger, with a dot in the middle that shrinks on a
/// click. Uses Flutter's RawMagnifier, which magnifies whatever is drawn
/// below it (the WebView renders as a texture, so it is included).
class _Lens extends StatelessWidget {
  final double size;
  final double zoom;
  final bool pressing;
  const _Lens({required this.size, required this.zoom, required this.pressing});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    // On a click the lens zooms in a little more, then settles back.
    tween: Tween(end: pressing ? 1 : 0),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    builder: (context, p, _) => Transform.scale(
      scale: 1 + 0.08 * p,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RawMagnifier(
              size: Size(size, size),
              magnificationScale: zoom + 0.5 * p,
              decoration: const MagnifierDecoration(shape: CircleBorder()),
            ),
            // Liquid glass: a bright top-left rim fading to a soft bottom
            // rim, an inner edge shadow, and a curved sheen.
            IgnorePointer(
              child: CustomPaint(size: Size(size, size), painter: _LiquidGlassPainter()),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: pressing ? 7 : 10,
              height: pressing ? 7 : 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF141416).withValues(alpha: 0.7),
                border: Border.all(color: Colors.white, width: 1.6),
                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LiquidGlassPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.width / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    // Soft shadow outside the lens only (never over the zoomed page).
    canvas.drawCircle(
      c.translate(0, 3),
      r + 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.black.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // Hairline so the glass edge reads on white pages too.
    canvas.drawCircle(
      c,
      r - 0.3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.black.withValues(alpha: 0.22),
    );
    // Inner edge shadow (thickness of the glass).
    canvas.drawCircle(
      c,
      r - 3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..shader = RadialGradient(
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.16)],
          stops: const [0.8, 1],
        ).createShader(rect)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    // Rim: bright at the top-left, softer at the bottom-right.
    canvas.drawCircle(
      c,
      r - 1.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.98),
            Colors.white.withValues(alpha: 0.35),
            Colors.white.withValues(alpha: 0.75),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
    // Curved sheen at the top.
    final sheen = Path()
      ..addArc(Rect.fromCircle(center: c, radius: r - 6), 3.6, 1.6)
      ..arcTo(Rect.fromCircle(center: c.translate(0, r * 0.18), radius: r - 10), 3.6 + 1.6, -1.6, false)
      ..close();
    canvas.drawPath(
      sheen,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.38), Colors.white.withValues(alpha: 0.0)],
        ).createShader(rect),
    );
    // Small glint at the bottom-right.
    canvas.drawCircle(
      c.translate(r * 0.52, r * 0.52),
      r * 0.07,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
  }

  @override
  bool shouldRepaint(_LiquidGlassPainter o) => false;
}

/// Full-screen browser: the user watches the agent, or browses themselves.
Future<void> showBrowserSheet(BuildContext context, {bool showMore = true}) async {
  final b = BrowserBridge.instance;
  b.sheetOpen.value = true;
  // A full page (not a sheet), so the site gets the whole screen.
  await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => Scaffold(
      backgroundColor: AppColors.background,
      // Only the status bar above the toolbar, no extra gap.
      body: SafeArea(bottom: false, child: _BrowserSheet(showMore: showMore)),
    ),
    transitionsBuilder: (_, anim, _, child) {
      final c = CurvedAnimation(parent: anim, curve: Curves.easeOutQuint, reverseCurve: Curves.easeInCubic);
      // Grows out of the chat card: scale up from a card-sized page with a fade.
      return FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: const Interval(0, 0.6, curve: Curves.easeOut)),
        child: ScaleTransition(
          alignment: const Alignment(0, 0.2),
          scale: Tween(begin: 0.82, end: 1.0).animate(c),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30 * (1 - c.value)),
            child: child,
          ),
        ),
      );
    },
  ));
  b.sheetOpen.value = false;
  Future.delayed(const Duration(milliseconds: 300), b.repaint);
}

class _BrowserSheet extends StatefulWidget {
  /// Off for the live preview: no ⋯ menu there.
  final bool showMore;
  const _BrowserSheet({this.showMore = true});

  @override
  State<_BrowserSheet> createState() => _BrowserSheetState();
}

class _BrowserSheetState extends State<_BrowserSheet> {
  final b = BrowserBridge.instance;
  final _address = TextEditingController();
  final _focus = FocusNode();
  bool _back = false;
  bool _forward = false;

  @override
  void initState() {
    super.initState();
    b.addListener(_sync);
    _focus.addListener(() => setState(() {}));
    _sync();
  }

  @override
  void dispose() {
    b.removeListener(_sync);
    _address.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _sync() async {
    if (!_focus.hasFocus) _address.text = b.url;
    if (browserStageDebug != null) return;
    final back = await b.controller.canGoBack();
    final fwd = await b.controller.canGoForward();
    if (mounted) {
      setState(() {
        _back = back;
        _forward = fwd;
      });
    }
  }

  void _toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  Future<void> _more() async {
    final desktopLabel = b.desktop ? 'Mobile site' : 'Desktop site';
    final r = await showSimpleSheet(
      context,
      rows: ['Copy link', 'Share link', 'Open in another browser', desktopLabel, 'Clear browsing data'],
    );
    if (!mounted || r == null) return;
    final u = Uri.tryParse(b.url);
    switch (r) {
      case 'Copy link':
        await Clipboard.setData(ClipboardData(text: b.url));
        _toast('Link copied');
      case 'Share link':
        if (u != null && b.url.isNotEmpty) await SharePlus.instance.share(ShareParams(uri: u));
      case 'Open in another browser':
        if (u != null && b.url.isNotEmpty) await launchUrl(u, mode: LaunchMode.externalApplication);
      case 'Clear browsing data':
        await b.controller.clearCache();
        await b.controller.clearLocalStorage();
        await WebViewCookieManager().clearCookies();
        _toast('Browsing data cleared');
      default:
        if (r == desktopLabel) await b.setDesktop(!b.desktop);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return SizedBox.expand(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            child: Row(
              children: [
                // Leaving the page only minimizes the browser: it keeps running
                // (and a handoff keeps waiting) behind the card in the chat.
                _CircleBtn(
                  icon: (b.busy || b.needsUser) ? Icons.keyboard_arrow_down_rounded : Icons.close_rounded,
                  tooltip: (b.busy || b.needsUser) ? 'Minimize' : 'Close',
                  onTap: () => Navigator.pop(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: SheetLook.card(context),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: SheetLook.hairline(), width: 0.7),
                      boxShadow: SheetLook.cardShadow(),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          b.url.startsWith('https') ? Icons.lock_rounded : Icons.public_rounded,
                          size: 15,
                          color: AppColors.textTertiary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _address,
                            focusNode: _focus,
                            keyboardType: TextInputType.url,
                            textInputAction: TextInputAction.go,
                            onTap: () =>
                                _address.selection = TextSelection(baseOffset: 0, extentOffset: _address.text.length),
                            onSubmitted: (v) {
                              _focus.unfocus();
                              b.openUrl(v);
                            },
                            style: TextStyle(fontSize: 14.5, color: AppColors.textPrimary),
                            decoration: InputDecoration(
                              isCollapsed: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintText: 'Search or type a link',
                              hintStyle: TextStyle(color: AppColors.textTertiary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (widget.showMore) ...[
                  const SizedBox(width: 8),
                  _CircleBtn(icon: Icons.more_horiz_rounded, tooltip: 'More', onTap: _more),
                ],
              ],
            ),
          ),
          if (b.loading)
            LinearProgressIndicator(minHeight: 2, color: AppColors.textPrimary, backgroundColor: Colors.transparent),
          Expanded(
            child: Stack(
              children: [
                const Positioned.fill(child: BrowserStage(interactive: true)),
                if (b.busy)
                  Positioned(
                    top: 10,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            color: Colors.black.withValues(alpha: 0.5),
                            child: const Text(
                              'Mark is using the browser',
                              style: TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w500),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // The AI handed a step to the user (log in, captcha, approve).
          if (b.needsUser) _HandoffBar(reason: b.handoffReason ?? ''),
          Container(
            padding: EdgeInsets.fromLTRB(18, 8, 18, 8 + bottom),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.ink.withValues(alpha: 0.06))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _BarBtn(
                  icon: Icons.arrow_back_ios_new_rounded,
                  enabled: _back,
                  onTap: () => b.controller.goBack(),
                  child: const MarkBackIcon(size: 21),
                ),
                _BarBtn(
                  icon: Icons.arrow_forward_ios_rounded,
                  enabled: _forward,
                  onTap: () => b.controller.goForward(),
                ),
                _BarBtn(
                  icon: b.loading ? Icons.close_rounded : Icons.refresh_rounded,
                  onTap: () => b.loading ? b.controller.runJavaScript('window.stop()') : b.controller.reload(),
                ),
                _BarBtn(
                  icon: Icons.ios_share_rounded,
                  enabled: b.url.isNotEmpty,
                  onTap: () => SharePlus.instance.share(ShareParams(uri: Uri.parse(b.url))),
                ),
                _BarBtn(
                  icon: b.desktop ? Icons.phone_android_rounded : Icons.desktop_windows_outlined,
                  onTap: () => b.setDesktop(!b.desktop),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Action required" while the AI waits for the user in the browser. It
/// starts as one slim chip (so the page stays usable): ⓘ opens what Mark
/// asks, in the user's own language; Done hands back. The chevron folds the
/// open bar back into the chip.
class _HandoffBar extends StatefulWidget {
  final String reason;
  const _HandoffBar({required this.reason});

  @override
  State<_HandoffBar> createState() => _HandoffBarState();
}

class _HandoffBarState extends State<_HandoffBar> {
  bool _min = true;
  bool _more = false;

  static const _orange = Color(0xFFF97316);

  @override
  Widget build(BuildContext context) {
    final b = BrowserBridge.instance;
    final reason = widget.reason.isEmpty ? 'Finish this step in the browser.' : widget.reason;
    final box = BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _orange.withValues(alpha: 0.45), width: 0.8),
    );
    final Widget child;
    if (_min) {
      child = GestureDetector(
        key: const ValueKey('min'),
        onTap: () => setState(() => _min = false),
        child: Container(
          height: 44,
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          padding: const EdgeInsets.only(left: 14, right: 6),
          decoration: box,
          child: Row(
            children: [
              const Icon(Icons.back_hand_rounded, size: 17, color: _orange),
              const SizedBox(width: 8),
              Text(
                'Action required',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              const SizedBox(width: 2),
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => _min = false),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(Icons.info_outline_rounded, size: 19, color: AppColors.textSecondary, semanticLabel: 'What to do'),
                ),
              ),
              const Spacer(),
              _DoneBtn(onTap: () => _done(context)),
            ],
          ),
        ),
      );
    } else {
      child = Container(
        key: const ValueKey('full'),
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 8),
        decoration: box,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.back_hand_rounded, size: 17, color: _orange),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _more = !_more),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Action required  ',
                            style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                          ),
                          TextSpan(text: reason),
                        ],
                      ),
                      maxLines: _more ? 8 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, height: 1.3, color: AppColors.textSecondary),
                    ),
                  ),
                ),
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _min = true),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.keyboard_arrow_down_rounded, size: 22, color: AppColors.textTertiary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(width: 25),
                Expanded(
                  child: Text(
                    'Mark does not see what you type.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => b.finishHandoff(done: false),
                  child: Text(
                    'Not now',
                    style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 4),
                _DoneBtn(onTap: () => _done(context)),
              ],
            ),
          ],
        ),
      );
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: child,
    );
  }

  void _done(BuildContext context) {
    BrowserBridge.instance.finishHandoff();
    Navigator.maybePop(context);
  }
}

class _DoneBtn extends StatelessWidget {
  final VoidCallback onTap;
  const _DoneBtn({required this.onTap});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    style: FilledButton.styleFrom(
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      minimumSize: const Size(0, 34),
    ),
    onPressed: onTap,
    icon: const Icon(Icons.check_rounded, size: 16),
    label: const Text('Done', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
  );
}

class _CircleBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _CircleBtn({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.ink.withValues(alpha: 0.07),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Icon(icon, size: 21, color: AppColors.textPrimary, semanticLabel: tooltip),
      ),
    ),
  );
}

class _BarBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool enabled;
  final Widget? child;
  const _BarBtn({required this.icon, required this.onTap, this.enabled = true, this.child});

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: enabled ? onTap : null,
    icon: child ?? Icon(icon, size: 21),
    color: AppColors.textPrimary,
    disabledColor: AppColors.textTertiary.withValues(alpha: 0.5),
  );
}


/// Browser cards the user hid, kept across app restarts (newest 80).
class BrowserCardHidden {
  BrowserCardHidden._();
  static final instance = BrowserCardHidden._();
  static const _key = 'browser.hiddenCards';
  final List<String> _ids = [];
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    _ids
      ..clear()
      ..addAll(p.getStringList(_key) ?? const []);
  }

  bool isHidden(String id) => _ids.contains(id);

  Future<void> set(String id, bool hidden) async {
    _ids.remove(id);
    if (hidden) _ids.add(id);
    while (_ids.length > 80) {
      _ids.removeAt(0);
    }
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_key, List.of(_ids));
  }
}

/// Screenshot tests only: the agent's glass cursor.
@visibleForTesting
Widget debugBrowserLens({double size = 112, double zoom = 2.0, bool pressing = false}) =>
    _Lens(size: size, zoom: zoom, pressing: pressing);

/// Goldens: the "Your turn" bar alone (the sheet's WebView can't render there).
Widget debugHandoffBar(String reason) => _HandoffBar(reason: reason);
