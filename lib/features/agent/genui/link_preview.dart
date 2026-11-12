import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../services/secrets/secret_store.dart';
import 'rich_card_model.dart';

/// What a page says about itself (Open Graph / Twitter / <title> / icon),
/// plus repo numbers for GitHub. Fetched once per URL per app run.
class LinkMeta {
  final String? title, description, image, icon, siteName;
  final int? stars, forks, issues, contributors;
  final String? language;
  const LinkMeta({
    this.title,
    this.description,
    this.image,
    this.icon,
    this.siteName,
    this.stars,
    this.forks,
    this.issues,
    this.contributors,
    this.language,
  });
}

class LinkPreview {
  LinkPreview._();

  static final _cache = <String, Future<LinkMeta?>>{};
  static const _ua =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36';

  /// Tests: preset what a URL resolves to.
  static void debugSeed(String url, LinkMeta meta) => _cache[url] = Future.value(meta);

  static Future<LinkMeta?> of(String url) => _cache.putIfAbsent(url, () => _load(url));

  /// Local servers (live previews) have nothing to fetch from the phone side.
  static bool isLocal(String url) {
    final h = Uri.tryParse(url)?.host ?? '';
    return h == 'localhost' || h == '127.0.0.1' || h == '0.0.0.0' || h.startsWith('192.168.') || h.startsWith('10.');
  }

  static Future<LinkMeta?> _load(String url) async {
    if (isLocal(url)) return null;
    final repo = RichCardModel.githubRepoOf(url);
    if (repo != null) {
      final r = await _github(repo.$1, repo.$2);
      if (r != null) return r;
    }
    return _page(url);
  }

  static Future<LinkMeta?> _github(String owner, String name) async {
    final token = SecretStore.instance.valueOf('GH_TOKEN');
    final headers = {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'Mark',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    try {
      final r = await http
          .get(Uri.parse('https://api.github.com/repos/$owner/$name'), headers: headers)
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      int? contributors;
      try {
        final c = await http
            .get(
              Uri.parse('https://api.github.com/repos/$owner/$name/contributors?per_page=1&anon=1'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 8));
        if (c.statusCode == 200) {
          final last = RegExp(r'[?&]page=(\d+)>; rel="last"').firstMatch(c.headers['link'] ?? '');
          contributors = last != null ? int.parse(last.group(1)!) : (jsonDecode(c.body) as List).length;
        }
      } catch (_) {}
      return LinkMeta(
        title: '$owner/$name',
        description: j['description'] as String?,
        // GitHub's own social card for the repo (same picture github.com shares).
        image: 'https://opengraph.githubassets.com/1/$owner/$name',
        icon: (j['owner'] as Map?)?['avatar_url'] as String?,
        siteName: 'GitHub',
        stars: j['stargazers_count'] as int?,
        forks: j['forks_count'] as int?,
        issues: j['open_issues_count'] as int?,
        contributors: contributors,
        language: j['language'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<LinkMeta?> _page(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;
    try {
      final r = await http
          .get(uri, headers: {'User-Agent': _ua, 'Accept': 'text/html'})
          .timeout(const Duration(seconds: 12));
      if (r.statusCode >= 400) return null;
      final html = r.body.length > 400000 ? r.body.substring(0, 400000) : r.body;
      String? meta(List<String> keys) {
        for (final k in keys) {
          final re1 = RegExp(
            '<meta[^>]+(?:property|name)=["\']$k["\'][^>]*content=["\']([^"\']*)["\']',
            caseSensitive: false,
          );
          final re2 = RegExp(
            '<meta[^>]+content=["\']([^"\']*)["\'][^>]*(?:property|name)=["\']$k["\']',
            caseSensitive: false,
          );
          final m = re1.firstMatch(html) ?? re2.firstMatch(html);
          final v = m?.group(1)?.trim();
          if (v != null && v.isNotEmpty) return _unescape(v);
        }
        return null;
      }

      String? abs(String? u) {
        if (u == null || u.isEmpty) return null;
        try {
          return r.request!.url.resolve(u).toString();
        } catch (_) {
          return u;
        }
      }

      final titleTag = RegExp(
        r'<title[^>]*>([\s\S]*?)</title>',
        caseSensitive: false,
      ).firstMatch(html)?.group(1)?.trim();
      final iconHref = RegExp(
        r'''<link[^>]+rel=["'][^"']*(?:apple-touch-icon|icon)[^"']*["'][^>]*href=["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(html)?.group(1);
      return LinkMeta(
        title: meta(['og:title', 'twitter:title']) ?? (titleTag == null ? null : _unescape(titleTag)),
        description: meta(['og:description', 'twitter:description', 'description']),
        image: abs(meta(['og:image', 'og:image:url', 'twitter:image', 'twitter:image:src'])),
        icon: abs(iconHref) ?? '${uri.scheme}://${uri.host}/favicon.ico',
        siteName: meta(['og:site_name', 'application-name']) ?? uri.host.replaceFirst('www.', ''),
      );
    } catch (_) {
      return null;
    }
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');
}
