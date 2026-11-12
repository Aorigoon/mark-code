import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/browser/live_browser_card.dart' show showBrowserSheet;
import '../features/preview/live_preview.dart' show showPreviewSheet;
import '../services/browser/browser_bridge.dart';

final _local = RegExp(r'^https?://(127\.0\.0\.1|localhost|0\.0\.0\.0)(:\d+)?', caseSensitive: false);

/// Opens a link from a chat. Web links open in Mark's own browser as a full
/// page, local servers in the full-page live preview; anything else (mailto,
/// tel, app links) goes to the system. Copies the link if nothing can open it.
Future<void> openUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return;
  final messenger = ScaffoldMessenger.of(context);
  if (uri.scheme == 'http' || uri.scheme == 'https') {
    try {
      if (_local.hasMatch(url)) {
        await showPreviewSheet(context, url);
        return;
      }
      final b = BrowserBridge.instance;
      if (!b.busy) {
        // Not while the AI drives the browser: its page must not be swapped.
        await b.openUrl(url);
      }
      if (context.mounted) await showBrowserSheet(context);
      return;
    } catch (_) {}
  }
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: url));
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the link. Link copied.')),
      );
    }
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: url));
    messenger.showSnackBar(SnackBar(content: Text('Copied: $url')));
  }
}
