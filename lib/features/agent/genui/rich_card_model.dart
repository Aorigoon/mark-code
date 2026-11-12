import 'dart:convert';

import '../../../services/opencode/models/models.dart';

/// A card the AI designs itself (`show_card` tool or a ```card fenced block).
/// See assets/opencode/show_card.ts for the fields.
enum RichLayout { auto, link, repo, hero, media, stats, list, compact, quote, code }

class RichStat {
  final String label, value;
  const RichStat(this.label, this.value);
}

class RichItem {
  final String title;
  final String? subtitle, trailing, icon, url;
  const RichItem({required this.title, this.subtitle, this.trailing, this.icon, this.url});
}

class RichButton {
  final String label;
  final String? url, copy;
  const RichButton({required this.label, this.url, this.copy});
}

class RichCardModel {
  final RichLayout layout;
  final String? url, title, subtitle, description, image, icon, site, badge, accent, code, language, footer;
  final List<RichStat> stats;
  final List<RichItem> items;
  final List<RichButton> buttons;

  const RichCardModel({
    this.layout = RichLayout.auto,
    this.url,
    this.title,
    this.subtitle,
    this.description,
    this.image,
    this.icon,
    this.site,
    this.badge,
    this.accent,
    this.code,
    this.language,
    this.footer,
    this.stats = const [],
    this.items = const [],
    this.buttons = const [],
  });

  static String? _s(Object? v) {
    final t = asStringOrNull(v)?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static List<Json> _list(Object? v) => v is List ? v.map(asJson).where((e) => e.isNotEmpty).toList() : const [];

  static RichCardModel? fromJson(Object? raw) {
    final j = asJson(raw);
    if (j.isEmpty) return null;
    final layout = RichLayout.values.where((l) => l.name == _s(j['layout'])).firstOrNull ?? RichLayout.auto;
    final card = RichCardModel(
      layout: layout,
      url: _s(j['url']),
      title: _s(j['title']),
      subtitle: _s(j['subtitle']),
      description: _s(j['description']),
      image: _s(j['image']),
      icon: _s(j['icon']),
      site: _s(j['site']),
      badge: _s(j['badge']),
      accent: _s(j['accent']),
      code: asStringOrNull(j['code']),
      language: _s(j['language']),
      footer: _s(j['footer']),
      stats: [
        for (final s in _list(j['stats']))
          if (_s(s['value']) != null) RichStat(_s(s['label']) ?? '', _s(s['value'])!),
      ],
      items: [
        for (final i in _list(j['items']))
          if (_s(i['title']) != null)
            RichItem(
              title: _s(i['title'])!,
              subtitle: _s(i['subtitle']),
              trailing: _s(i['trailing']),
              icon: _s(i['icon']),
              url: _s(i['url']),
            ),
      ],
      buttons: [
        for (final b in _list(j['buttons']).take(3))
          if (_s(b['label']) != null)
            RichButton(label: _s(b['label'])!, url: _s(b['url']), copy: asStringOrNull(b['copy'])),
      ],
    );
    return card.isEmpty ? null : card;
  }

  bool get isEmpty =>
      url == null &&
      title == null &&
      description == null &&
      image == null &&
      code == null &&
      stats.isEmpty &&
      items.isEmpty;

  static RichCardModel? fromToolPart(OcToolPart part) {
    if (part.status != ToolStatus.completed) return null;
    try {
      final c = fromJson(jsonDecode(part.output ?? ''));
      if (c != null) return c;
    } catch (_) {}
    return fromJson(part.input);
  }

  /// owner/repo when [url] is a GitHub repository page.
  (String, String)? get githubRepo => githubRepoOf(url);

  static (String, String)? githubRepoOf(String? url) {
    final u = Uri.tryParse(url ?? '');
    if (u == null || !(u.host == 'github.com' || u.host == 'www.github.com')) return null;
    final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
    if (seg.length < 2) return null;
    const reserved = {'orgs', 'settings', 'login', 'marketplace', 'features', 'topics', 'search', 'sponsors'};
    if (reserved.contains(seg[0])) return null;
    return (seg[0], seg[1].replaceFirst(RegExp(r'\.git$'), ''));
  }

  /// The layout to draw when the AI left it on auto.
  RichLayout get resolved {
    if (layout != RichLayout.auto) return layout;
    if (githubRepo != null) return RichLayout.repo;
    if (code != null && image == null && stats.isEmpty && items.isEmpty) return RichLayout.code;
    if (stats.isNotEmpty && image == null) return RichLayout.stats;
    if (items.isNotEmpty) return RichLayout.list;
    if (image != null && (title != null || description != null)) return RichLayout.media;
    if (url != null) return RichLayout.link;
    return RichLayout.compact;
  }

  // ---------------------------------------------------------------- fences

  static final _fence = RegExp(r'```card\s*\n([\s\S]*?)\n```');

  static bool hasFence(String text) => text.contains('```card');

  /// Splits markdown into text and ```card blocks.
  static List<({String text, RichCardModel? card})> splitFences(String text) {
    final out = <({String text, RichCardModel? card})>[];
    var last = 0;
    for (final m in _fence.allMatches(text)) {
      RichCardModel? card;
      try {
        card = fromJson(jsonDecode(m.group(1)!));
      } catch (_) {}
      if (card == null) continue;
      out.add((text: text.substring(last, m.start), card: null));
      out.add((text: '', card: card));
      last = m.end;
    }
    out.add((text: text.substring(last), card: null));
    return out.where((s) => s.card != null || s.text.isNotEmpty).toList();
  }
}
