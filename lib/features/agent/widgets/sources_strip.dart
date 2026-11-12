import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/input_card.dart' show SiteIcon;
import '../../../services/opencode/models/models.dart';
import '../../../utils/url_opener.dart';

/// Perplexity-style "Sources" row under a Deep search answer: one small
/// card per page the AI read (favicon, site, title), numbered in the order
/// it read them. Tap opens the page in Mark's browser.
class SourcesStrip extends StatelessWidget {
  final List<({String url, String title})> sources;
  const SourcesStrip({super.key, required this.sources});

  /// The pages read with webfetch in these tool calls, without repeats.
  static List<({String url, String title})> fromTools(Iterable<OcToolPart> tools) {
    final seen = <String>{};
    final out = <({String url, String title})>[];
    for (final t in tools) {
      if (!(t.tool == 'webfetch' || t.tool.endsWith('_webfetch'))) continue;
      if (t.status == ToolStatus.error) continue;
      final url = (t.input['url'] ?? '').toString().trim();
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) continue;
      final k = '${uri.host}${uri.path}';
      if (!seen.add(k)) continue;
      var title = (t.title ?? '').trim();
      if (title.isEmpty || title == url) title = uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? uri.host;
      out.add((url: url, title: title));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    final muted = AppColors.textPrimary.withValues(alpha: 0.55);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_stories_rounded, size: 17, color: muted),
              const SizedBox(width: 6),
              Text(
                'Sources · ${sources.length}',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 78,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.zero,
              itemCount: sources.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => _SourceTile(n: i + 1, url: sources[i].url, title: sources[i].title),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  final int n;
  final String url;
  final String title;
  const _SourceTile({required this.n, required this.url, required this.title});

  @override
  Widget build(BuildContext context) {
    final host = (Uri.tryParse(url)?.host ?? '').replaceFirst('www.', '');
    final ink = AppColors.textPrimary;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => openUrl(context, url),
        child: Container(
          width: 168,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ink.withValues(alpha: 0.08), width: 0.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w600, color: ink),
              ),
              Row(
                children: [
                  SiteIcon(domain: host, name: host, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: ink.withValues(alpha: 0.55)),
                    ),
                  ),
                  Text('$n', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: ink.withValues(alpha: 0.45))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
