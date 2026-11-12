import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import '../../../utils/url_opener.dart';
import '../../preview/live_preview.dart';
import 'link_preview.dart';
import 'rich_card_model.dart';

/// A link card the AI sends (`show_card` tool or a ```card block).
/// One design for every card, like a shared-link preview: the page's picture
/// on top, the title, and the site with its icon. Whatever the AI leaves out
/// (title, picture, icon) comes from the page itself.
class RichCardView extends StatelessWidget {
  final RichCardModel card;
  const RichCardView({super.key, required this.card});

  /// Tests: skip network pictures.
  static bool debugNoImages = false;

  static Widget? fromToolPart(OcToolPart part) {
    final c = RichCardModel.fromToolPart(part);
    return c == null ? null : RichCardView(card: c);
  }

  @override
  Widget build(BuildContext context) {
    final url = card.url;
    if (url == null || LinkPreview.isLocal(url)) return _LinkCard(card: card, meta: null, loading: false);
    return FutureBuilder<LinkMeta?>(
      future: LinkPreview.of(url),
      builder: (context, snap) =>
          _LinkCard(card: card, meta: snap.data, loading: snap.connectionState != ConnectionState.done),
    );
  }
}

Future<void> openCardUrl(BuildContext context, String url) async {
  if (LinkPreview.isLocal(url)) {
    await showMobilePreviewSheet(context, url);
  } else {
    await openUrl(context, url);
  }
}

class _LinkCard extends StatelessWidget {
  final RichCardModel card;
  final LinkMeta? meta;
  final bool loading;
  const _LinkCard({required this.card, required this.meta, required this.loading});

  String? get _title {
    final repo = card.githubRepo;
    if (card.title == null && repo != null && meta != null) {
      final d = meta!.description;
      return 'GitHub - ${repo.$1}/${repo.$2}${d == null || d.isEmpty ? '' : ': $d'}';
    }
    return card.title ?? meta?.title;
  }

  String? get _image => card.image ?? meta?.image;
  String? get _icon => card.githubRepo != null && card.icon == null
      ? 'https://github.githubassets.com/favicons/favicon.png'
      : (card.icon?.startsWith('http') ?? false)
      ? card.icon
      : (meta?.icon ?? card.icon);
  String? get _desc => card.description ?? meta?.description;

  String? get _site {
    final site = card.site ?? meta?.siteName ?? Uri.tryParse(card.url ?? '')?.host.replaceFirst('www.', '');
    if (site == null || site.isEmpty) return null;
    final kind = card.subtitle ?? card.badge ?? (card.githubRepo != null ? 'Repo' : null);
    return kind == null ? site : '$site · $kind';
  }

  @override
  Widget build(BuildContext context) {
    final image = RichCardView.debugNoImages ? null : _image;
    final title = _title ?? (loading ? null : card.url);
    final url = card.url;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.light ? Colors.white : AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.ink.withValues(alpha: AppColors.light ? 0.06 : 0.08)),
        boxShadow: AppColors.light
            ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 18, offset: const Offset(0, 6))]
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: url == null ? null : () => openCardUrl(context, url),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (card.githubRepo != null && card.image == null)
                _RepoBanner(owner: card.githubRepo!.$1, name: card.githubRepo!.$2, meta: meta)
              else if (image != null)
                AspectRatio(
                  aspectRatio: 1.91,
                  child: CachedNetworkImage(
                    imageUrl: image,
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 200),
                    placeholder: (_, _) => Container(color: AppColors.ink.withValues(alpha: 0.05)),
                    errorWidget: (_, _, _) => Container(color: AppColors.ink.withValues(alpha: 0.05)),
                  ),
                )
              else if (loading)
                AspectRatio(aspectRatio: 1.91, child: Container(color: AppColors.ink.withValues(alpha: 0.05))),
              if (image != null || card.githubRepo != null)
                Divider(height: 1, thickness: 1, color: AppColors.ink.withValues(alpha: 0.06)),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: AppColors.textPrimary,
                        ),
                      )
                    else
                      _skeleton(),
                    // Without a picture the description fills the card a little.
                    if (image == null && card.githubRepo == null && !loading && _desc != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _desc!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.textSecondary),
                      ),
                    ],
                    if (_site != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _favicon(),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _site!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14.5, color: AppColors.textTertiary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _favicon() {
    const size = 20.0;
    final icon = _icon;
    final fallback = Icon(Icons.public_rounded, size: size, color: AppColors.textTertiary);
    if (icon == null || RichCardView.debugNoImages) return fallback;
    if (!icon.startsWith('http')) {
      return SizedBox(
        width: size,
        child: Text(icon, style: const TextStyle(fontSize: 17, height: 1.15)),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: CachedNetworkImage(
        imageUrl: icon,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => fallback,
      ),
    );
  }

  Widget _skeleton() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final w in [0.85, 0.5])
        FractionallySizedBox(
          widthFactor: w,
          child: Container(
            height: 14,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: AppColors.ink.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(7),
            ),
          ),
        ),
    ],
  );
}

Color _langColor(String? lang) => switch (lang?.toLowerCase()) {
  'python' => const Color(0xFF3572A5),
  'javascript' => const Color(0xFFF1E05A),
  'typescript' => const Color(0xFF3178C6),
  'dart' => const Color(0xFF00B4AB),
  'kotlin' => const Color(0xFFA97BFF),
  'java' => const Color(0xFFB07219),
  'html' => const Color(0xFFE34C26),
  'css' => const Color(0xFF663399),
  'go' => const Color(0xFF00ADD8),
  'rust' => const Color(0xFFDEA584),
  'swift' => const Color(0xFFF05138),
  'c++' => const Color(0xFFF34B7D),
  'shell' => const Color(0xFF89E051),
  _ => const Color(0xFF6E7681),
};

/// GitHub-style repo picture drawn in the app (crisp, no image download):
/// owner/**name**, description, the numbers row and the owner's avatar.
class _RepoBanner extends StatelessWidget {
  final String owner, name;
  final LinkMeta? meta;
  const _RepoBanner({required this.owner, required this.name, required this.meta});

  @override
  Widget build(BuildContext context) {
    final m = meta;
    final stats = <(IconData, int?, String)>[
      (Icons.people_outline_rounded, m?.contributors, (m?.contributors ?? 0) == 1 ? 'Contributor' : 'Contributors'),
      (Icons.adjust_rounded, m?.issues, 'Issues'),
      (Icons.star_border_rounded, m?.stars, 'Stars'),
      (Icons.call_split_rounded, m?.forks, 'Forks'),
    ];
    final ink = AppColors.textPrimary;
    final soft = AppColors.textTertiary;
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$owner/',
                            style: const TextStyle(fontWeight: FontWeight.w400),
                          ),
                          TextSpan(
                            text: name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 22, height: 1.2, letterSpacing: -0.3, color: ink),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 56,
                      height: 56,
                      color: AppColors.ink.withValues(alpha: 0.06),
                      child: m?.icon == null || RichCardView.debugNoImages
                          ? Icon(Icons.inventory_2_outlined, color: soft)
                          : CachedNetworkImage(imageUrl: m!.icon!, fit: BoxFit.cover),
                    ),
                  ),
                ],
              ),
              if (m?.description != null && m!.description!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  m.description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textSecondary),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  for (final s in stats)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(s.$1, size: 15, color: soft),
                              const SizedBox(width: 4),
                              Text(s.$2?.toString() ?? '–', style: TextStyle(fontSize: 13.5, color: ink)),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: soft),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        // GitHub's language-coloured strip along the bottom edge.
        Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 5, color: _langColor(m?.language))),
      ],
    );
  }
}
