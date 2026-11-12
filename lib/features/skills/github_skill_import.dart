import 'dart:convert';

import 'package:http/http.dart' as http;

import 'skill_repository.dart';

/// Fetches SKILL.md files from GitHub and saves them as global skills.
///
/// Accepts:
///  - a file link  github.com/o/r/blob/BRANCH/path/SKILL.md (or raw link)
///  - a folder     github.com/o/r/tree/BRANCH/path   (that folder's SKILL.md,
///                 or every sub-folder with a SKILL.md)
///  - a repo       github.com/o/r  (root SKILL.md, else skills/*/SKILL.md)
class GithubSkillImport {
  GithubSkillImport._();

  static const _headers = {'Accept': 'application/vnd.github+json', 'User-Agent': 'Mark-app'};

  /// True for a link to one SKILL.md file (blob or raw).
  static bool isSingleFile(String input) {
    final t = input.trim().toLowerCase();
    return t.endsWith('.md') && (t.contains('/blob/') || t.contains('raw.githubusercontent.com'));
  }

  /// The chat message that makes Mark clone a repo and install its skills.
  static String agentPrompt(String link) {
    var url = link.trim();
    if (!url.startsWith('http')) url = 'https://$url';
    return 'Add the skills from this GitHub repository: $url\n\n'
        'Steps:\n'
        '1. git clone --depth 1 the repository into /tmp (if the link points to a folder, use that folder).\n'
        '2. Find every folder that has a SKILL.md (any depth).\n'
        '3. Copy each of those folders, with all their files, into ~/.config/opencode/skills/<skill-name>/ '
        '(skill-name in lowercase-with-dashes; do not overwrite an existing skill with the same name, add -2).\n'
        '4. Make sure each SKILL.md starts with a front matter block that has name and description.\n'
        '5. If a skill ships helper scripts or clearly needs repeatable helpers, save them as tools with '
        '`mark_tools` create (tool-maker skill; group = the skill name, skill = the skill name) so they show '
        'in Settings > Tools and are reused next time.\n'
        '6. Delete the clone from /tmp.\n'
        '7. Reply with a short list of the skills (and any tools) you added and one line on what each does.';
  }

  /// Returns the names of the imported skills.
  static Future<List<String>> import(String input) async {
    var url = input.trim();
    if (url.isEmpty) throw 'Paste a GitHub link';
    if (!url.startsWith('http')) url = 'https://$url';
    final uri = Uri.parse(url);

    if (uri.host == 'raw.githubusercontent.com') {
      return [await _saveFrom(uri.toString(), _dirName(uri.pathSegments))];
    }
    if (uri.host != 'github.com') throw 'Use a github.com link';
    final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (seg.length < 2) throw 'Link must include the owner and the repository';
    final owner = seg[0], repo = seg[1].replaceAll('.git', '');

    if (seg.length >= 5 && seg[2] == 'blob') {
      final branch = seg[3];
      final path = seg.sublist(4).join('/');
      final raw = 'https://raw.githubusercontent.com/$owner/$repo/$branch/$path';
      return [await _saveFrom(raw, _dirName(seg))];
    }

    String? branch;
    var path = '';
    if (seg.length >= 4 && seg[2] == 'tree') {
      branch = seg[3];
      path = seg.sublist(4).join('/');
    }
    branch ??= await _defaultBranch(owner, repo);

    // The folder itself holds a SKILL.md?
    final direct = await _get('https://raw.githubusercontent.com/$owner/$repo/$branch/${path.isEmpty ? '' : '$path/'}SKILL.md');
    if (direct != null) {
      final name = path.isEmpty ? repo : path.split('/').last;
      return [await _save(direct, name)];
    }

    // Otherwise every sub-folder with a SKILL.md (repo root falls back to skills/).
    final folders = <String>[path];
    if (path.isEmpty) folders.add('skills');
    final out = <String>[];
    for (final f in folders) {
      final list = await _list(owner, repo, branch, f);
      for (final d in list) {
        final text = await _get('https://raw.githubusercontent.com/$owner/$repo/$branch/$d/SKILL.md');
        if (text != null) out.add(await _save(text, d.split('/').last));
      }
      if (out.isNotEmpty) break;
    }
    if (out.isEmpty) throw 'No SKILL.md found at that link';
    return out;
  }

  static String _dirName(List<String> seg) {
    final s = seg.where((x) => x.isNotEmpty).toList();
    return s.length >= 2 ? s[s.length - 2] : 'imported-skill';
  }

  static Future<String> _defaultBranch(String owner, String repo) async {
    try {
      final r = await http.get(Uri.parse('https://api.github.com/repos/$owner/$repo'), headers: _headers);
      if (r.statusCode == 200) return (jsonDecode(r.body)['default_branch'] as String?) ?? 'main';
    } catch (_) {}
    return 'main';
  }

  static Future<List<String>> _list(String owner, String repo, String branch, String path) async {
    final r = await http.get(
        Uri.parse('https://api.github.com/repos/$owner/$repo/contents/$path?ref=$branch'),
        headers: _headers);
    if (r.statusCode != 200) return const [];
    final j = jsonDecode(r.body);
    if (j is! List) return const [];
    return [for (final e in j) if (e is Map && e['type'] == 'dir') e['path'] as String];
  }

  static Future<String?> _get(String url) async {
    try {
      final r = await http.get(Uri.parse(url), headers: {'User-Agent': 'Mark-app'});
      return r.statusCode == 200 ? r.body : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String> _saveFrom(String url, String fallbackName) async {
    final text = await _get(url);
    if (text == null) throw 'Could not download $url';
    return _save(text, fallbackName);
  }

  static Future<String> _save(String text, String fallbackName) async {
    final fm = SkillRepository.parseFrontmatter(text);
    var name = (fm['name'] ?? fallbackName).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    name = name.replaceAll(RegExp(r'^-+|-+$'), '');
    if (name.isEmpty) name = 'imported-skill';
    final content = fm.isEmpty
        ? SkillRepository.buildSkill(name, 'Imported from GitHub', text)
        : text;
    await SkillRepository.save(await SkillRepository.pathFor(SkillKind.skill, name), content);
    return name;
  }
}
