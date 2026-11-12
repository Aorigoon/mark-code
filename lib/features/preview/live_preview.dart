import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/back_icon.dart';
import '../../core/widgets/glass.dart';
import '../../services/bootstrap_service.dart';
import '../../services/browser/browser_bridge.dart';
import '../browser/live_browser_card.dart' show showBrowserSheet;
import '../../services/opencode/models/models.dart';
import '../../services/proot_runner.dart';

final _urlRe = RegExp(r'https?://(?:127\.0\.0\.1|localhost|0\.0\.0\.0):(\d{2,5})[^\s)"`\]]*');

/// Latest local preview URL the agent started in these messages, or null.
/// Looks at `start_server` results, `ui_card open_preview` calls and
/// "Preview: http://127.0.0.1:5173" lines in the reply.
String? findPreviewUrl(List<OcMessageEntry> entries) {
  String? found;
  for (final e in entries) {
    if (e.info.isUser) continue;
    for (final p in e.parts) {
      if (p is OcToolPart) {
        if (p.tool.contains('start_server') && p.output != null) {
          try {
            final j = jsonDecode(p.output!);
            if (j is Map && j['url'] is String && j['responding'] != false) found = j['url'] as String;
          } catch (_) {
            final m = _urlRe.firstMatch(p.output!);
            if (m != null) found = m.group(0);
          }
        } else if (p.tool.contains('ui_card')) {
          final u = p.input['url'];
          if (u is String && _urlRe.hasMatch(u)) found = u;
        }
      } else if (p is OcTextPart) {
        final m = _urlRe.allMatches(p.text).lastOrNull;
        if (m != null) found = m.group(0);
      }
    }
  }
  return found?.replaceFirst('0.0.0.0', '127.0.0.1').replaceFirst('localhost', '127.0.0.1');
}

/// Previews the user stopped this run (hidden from the chat).
final ValueNotifier<Set<String>> stoppedPreviews = ValueNotifier(<String>{});

int? _port(String url) => int.tryParse(_urlRe.firstMatch(url)?.group(1) ?? '');

/// Stops whatever listens on the preview's port inside Linux.
Future<void> stopPreview(String url) async {
  stoppedPreviews.value = {...stoppedPreviews.value, url};
  final port = _port(url);
  if (port == null) return;
  try {
    final env = await BootstrapService.bootstrap();
    await ProotRunner.run(env,
        'fuser -k $port/tcp 2>/dev/null; pkill -f ":$port" 2>/dev/null; pkill -f "port $port" 2>/dev/null; true',
        timeout: const Duration(seconds: 15));
  } catch (_) {}
}

const _desktopUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36';

WebViewController _controller(String url, {bool desktop = false, double? fitWidth, VoidCallback? onError}) {
  final c = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(Colors.white);
  if (onError != null) {
    c.setNavigationDelegate(NavigationDelegate(onWebResourceError: (e) {
      if (e.isForMainFrame ?? true) onError();
    }));
  }
  if (desktop) {
    c.setUserAgent(_desktopUa);
    final scale = fitWidth == null ? 'screen.width/1280' : (fitWidth / 1280).toStringAsFixed(4);
    c.setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
      // Render at a 1280px desktop viewport, scaled to fit the frame.
      c.runJavaScript("""
        (function(){var m=document.querySelector('meta[name=viewport]');
        if(!m){m=document.createElement('meta');m.name='viewport';document.head.appendChild(m);}
        m.content='width=1280, initial-scale='+($scale)+', user-scalable=yes';})();""");
    }));
  }
  c.loadRequest(Uri.parse(url));
  return c;
}

/// Glass card in the chat (same style as the plan card): a live glimpse of
/// the site. Tap opens the preview sheet; ⋯ there has Mobile, Desktop, Stop.
class LivePreviewCard extends StatefulWidget {
  final String url;
  const LivePreviewCard({super.key, required this.url});

  @override
  State<LivePreviewCard> createState() => _LivePreviewCardState();
}

class _LivePreviewCardState extends State<LivePreviewCard> {
  WebViewController? _thumb;
  bool _offline = false;

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    return ValueListenableBuilder<Set<String>>(
      valueListenable: stoppedPreviews,
      builder: (context, stopped, _) {
        final isStopped = stopped.contains(url);
        if (!isStopped && _thumb == null) {
          _thumb = _controller(url, onError: () {
            if (mounted && !_offline) setState(() => _offline = true);
          });
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: GestureDetector(
            onTap: isStopped ? null : () => showPreviewSheet(context, url),
            child: GlassTitledCard(
              title: isStopped ? 'Preview stopped' : 'Live preview',
              titleSize: 21,
              innerPadding: EdgeInsets.zero,
              trailing: isStopped
                  ? TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () => stoppedPreviews.value = {...stoppedPreviews.value}..remove(url),
                      child: const Text('Show again'),
                    )
                  : Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const _LiveDot(),
                        const SizedBox(width: 12),
                        Icon(Icons.open_in_full_rounded, size: 17, color: AppColors.textTertiary),
                      ]),
                    ),
              child: isStopped
                  ? const SizedBox(height: 0)
                  : SizedBox(
                      height: 150,
                      child: _offline
                          ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Text('The preview is not running',
                                  style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                              TextButton(
                                onPressed: () {
                                  setState(() => _offline = false);
                                  _thumb?.loadRequest(Uri.parse(url));
                                },
                                child: const Text('Try again'),
                              ),
                            ])
                          : IgnorePointer(child: WebViewWidget(controller: _thumb!)),
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 0.35, end: 1.0).animate(_c),
        child: Container(
          width: 7,
          height: 7,
          decoration: const BoxDecoration(color: AppColors.success, shape: BoxShape.circle),
        ),
      );
}

/// Kept for older callers: opens the preview sheet in the given view.
Future<void> showMobilePreviewSheet(BuildContext context, String url) => showPreviewSheet(context, url, desktop: false);
Future<void> openDesktopPreview(BuildContext context, String url) => showPreviewSheet(context, url, desktop: true);

/// The preview sheet (same as the plan sheet): collapse / full screen, title,
/// ⋯ capsule (Mobile, Desktop, Refresh, Stop) and a close button. The site
/// sits centered in a desktop window or a phone frame.
Future<void> showPreviewSheet(BuildContext context, String url, {bool desktop = false}) async {
  // Mark's own browser, full page, without the ⋯ menu. While the AI is
  // driving that browser, a separate full page shows the preview instead.
  final b = BrowserBridge.instance;
  if (!b.busy) {
    try {
      await b.openUrl(url);
      if (desktop != b.desktop) await b.setDesktop(desktop);
      if (context.mounted) await showBrowserSheet(context, showMore: false);
      return;
    } catch (_) {}
  }
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => _PreviewPage(url: url, desktop: desktop),
      transitionsBuilder: (_, anim, _, child) {
        final c = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(c), child: child),
        );
      },
    ));
}

/// Full-page live preview: the site fills the screen (mobile) or sits in a
/// desktop window; ⋯ has Mobile, Desktop, Refresh, Stop.
@visibleForTesting
Widget debugPreviewPage(String url) => _PreviewPage(url: url, desktop: false);

class _PreviewPage extends StatefulWidget {
  final String url;
  final bool desktop;
  const _PreviewPage({required this.url, required this.desktop});

  @override
  State<_PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<_PreviewPage> {
  late bool _desktop = widget.desktop;
  int _reload = 0;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final host = Uri.tryParse(widget.url);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(children: [
        Padding(
          padding: EdgeInsets.fromLTRB(10, top + 8, 10, 10),
          child: Row(children: [
            IconButton(
              tooltip: 'Back',
              onPressed: () => Navigator.maybePop(context),
              icon: MarkBackIcon(color: AppColors.textPrimary),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Live preview',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                if (host != null)
                  Text('${host.host}${host.hasPort ? ':${host.port}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
              ]),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: Icon(Icons.close_rounded, color: AppColors.textPrimary),
            ),
          ]),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: _desktop
                ? Padding(
                    key: ValueKey('d$_reload'),
                    padding: EdgeInsets.fromLTRB(12, 0, 12, bottom + 12),
                    child: Center(child: _DesktopFrame(url: widget.url)),
                  )
                : Padding(
                    key: ValueKey('m$_reload'),
                    padding: EdgeInsets.only(bottom: bottom),
                    child: _FullFrame(url: widget.url),
                  ),
          ),
        ),
      ]),
    );
  }
}

/// The site edge to edge, as on a phone.
class _FullFrame extends StatefulWidget {
  final String url;
  const _FullFrame({required this.url});
  @override
  State<_FullFrame> createState() => _FullFrameState();
}

/// Screenshot tests only: stands in for the WebView.
@visibleForTesting
Widget? previewFrameDebug;

class _FullFrameState extends State<_FullFrame> {
  WebViewController? _web;
  @override
  Widget build(BuildContext context) {
    if (previewFrameDebug != null) return previewFrameDebug!;
    return WebViewWidget(controller: _web ??= _controller(widget.url));
  }
}

class _DesktopFrame extends StatefulWidget {
  final String url;
  const _DesktopFrame({super.key, required this.url});

  @override
  State<_DesktopFrame> createState() => _DesktopFrameState();
}

class _DesktopFrameState extends State<_DesktopFrame> {
  WebViewController? _web;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final h = (w * 10 / 16 + 30).clamp(0.0, c.maxHeight);
        _web ??= _controller(widget.url, desktop: true, fitWidth: w);
        return Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E21),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.ink.withValues(alpha: 0.12)),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Container(
              height: 30,
              color: const Color(0xFF2A2A2E),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                Icon(Icons.language_rounded, size: 13, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(widget.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                ),
                Icon(Icons.minimize_rounded, size: 14, color: AppColors.textSecondary),
                const SizedBox(width: 12),
                Icon(Icons.crop_square_rounded, size: 13, color: AppColors.textSecondary),
                const SizedBox(width: 12),
                Icon(Icons.close_rounded, size: 14, color: AppColors.textSecondary),
              ]),
            ),
            Expanded(child: WebViewWidget(controller: _web!)),
          ]),
        );
      });
}

class _PhoneFrame extends StatefulWidget {
  final String url;
  const _PhoneFrame({super.key, required this.url});

  @override
  State<_PhoneFrame> createState() => _PhoneFrameState();
}

class _PhoneFrameState extends State<_PhoneFrame> {
  late final WebViewController _web = _controller(widget.url);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final h = c.maxHeight;
        final w = (h * 9 / 19.5).clamp(0.0, c.maxWidth);
        return Container(
          width: w,
          height: h,
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1D),
            borderRadius: BorderRadius.circular(34),
            border: Border.all(color: AppColors.ink.withValues(alpha: 0.14), width: 1.2),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))],
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(28), child: WebViewWidget(controller: _web)),
        );
      });
}
