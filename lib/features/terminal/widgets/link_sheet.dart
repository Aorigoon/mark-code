import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../utils/url_opener.dart';
import '../../../core/widgets/glass.dart' show showSmokedSheet;

/// Bottom sheet listing links found in the terminal, with an optional "copy full page" row.
Future<void> showLinkSheet(
  BuildContext context, {
  required List<String> links,
  required bool showFullPageOption,
  required String Function() fullPageText,
}) {
  final messenger = ScaffoldMessenger.of(context);
  return showSmokedSheet(
    context,
    useSafeArea: false,
    useRootNavigator: false,
    handle: false,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 4),
          const SizedBox(height: 14),
          if (links.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Column(
                children: [
                  Icon(Icons.link_off, color: Colors.white30, size: 36),
                  SizedBox(height: 10),
                  Text('No links found in the terminal', style: TextStyle(color: Colors.white54)),
                ],
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Links (${links.length})',
                  style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: links.length,
                itemBuilder: (_, i) => _LinkTile(
                  url: links[i],
                  onOpen: () {
                    Navigator.pop(ctx);
                    openUrl(context, links[i]);
                  },
                  onCopy: () async {
                    await Clipboard.setData(ClipboardData(text: links[i]));
                    if (ctx.mounted) Navigator.pop(ctx);
                    messenger.showSnackBar(const SnackBar(content: Text('Link copied!')));
                  },
                ),
              ),
            ),
          ],
          if (showFullPageOption) ...[
            const Divider(color: Colors.white10, height: 20),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const _RoundIcon(icon: Icons.copy_all, color: Colors.white54),
              title: const Text('Copy the whole page', style: TextStyle(color: Colors.white70, fontSize: 14)),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: fullPageText()));
                if (ctx.mounted) Navigator.pop(ctx);
                messenger.showSnackBar(const SnackBar(content: Text('Full page copied!')));
              },
            ),
          ],
        ],
      ),
    ),
  );
}

class _LinkTile extends StatelessWidget {
  final String url;
  final VoidCallback onOpen;
  final VoidCallback onCopy;

  const _LinkTile({required this.url, required this.onOpen, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: const _RoundIcon(icon: Icons.open_in_browser, color: Colors.blueAccent, tinted: true),
      title: Text(
        url,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        overflow: TextOverflow.ellipsis,
        maxLines: 2,
      ),
      subtitle: const Text('Tap to open in the browser', style: TextStyle(color: Colors.white38, fontSize: 11)),
      onTap: onOpen,
      trailing: GestureDetector(
        onTap: onCopy,
        child: const _RoundIcon(icon: Icons.copy, color: Colors.white54, size: 16),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final bool tinted;
  final double size;

  const _RoundIcon({required this.icon, required this.color, this.tinted = false, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: tinted ? color.withValues(alpha: 0.15) : AppColors.ink.withValues(alpha: 0.07),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: color, size: size),
    );
  }
}
