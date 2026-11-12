import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'workspace_service.dart';

/// One topic of the memory summary (`## Title` + its text).
class MemoryTopic {
  final String title;
  final String body;
  const MemoryTopic(this.title, this.body);
}

/// What Mark remembers about the user across every chat.
///
/// The memory is a topic summary in `~/.mui/memory.md` (`## Topic` headings,
/// full sentences under each), so the AI can rewrite it as it learns. A copy
/// sits in prefs for when Linux is not up yet. A `<!-- mark-memory -->`
/// section in the global AGENTS.md carries it, and the rules for updating it,
/// into every chat. Text pasted from ChatGPT, Gemini or Claude is merged by
/// topic; anything without topics lands under "Imported" and the AI files it
/// into the right topics in the next chat.
class MemoryStore extends ChangeNotifier {
  MemoryStore._();
  static final instance = MemoryStore._();

  static const _textKey = 'memory.text';
  static const _updatedKey = 'memory.updated';
  static const _autoKey = 'memory.enabled';
  static const _sensitiveKey = 'memory.sensitive';
  static const _skipKey = 'memory.skip';
  static const fileGuest = '/root/.mui/memory.md';
  static const importedTitle = 'Imported';
  static const _open = '<!-- mark-memory -->';
  static const _close = '<!-- /mark-memory -->';

  String _text = '';
  DateTime? _updated;
  bool _auto = true;
  bool _sensitive = false;
  List<String> _skip = [];

  /// Topics the user never wants saved ("Health", "my ex", "salary").
  List<String> get skipTopics => List.unmodifiable(_skip);

  String get text => _text;
  DateTime? get updated => _updated;
  bool get autoGenerate => _auto;
  bool get sensitive => _sensitive;
  bool get isEmpty => topics.isEmpty;

  /// The summary split into topics, in file order.
  List<MemoryTopic> get topics => parseTopics(_text);

  static List<MemoryTopic> parseTopics(String text) {
    final out = <MemoryTopic>[];
    String? title;
    final body = StringBuffer();
    void flush() {
      final b = body.toString().trim();
      if (title != null || b.isNotEmpty) out.add(MemoryTopic(title ?? 'Notes', b));
      body.clear();
    }

    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trimRight();
      if (line.startsWith('# ') || line.startsWith('<!--')) continue;
      final h = RegExp(r'^#{2,4}\s+(.+)$').firstMatch(line.trim());
      if (h != null) {
        flush();
        title = h.group(1)!.replaceAll('**', '').trim();
        continue;
      }
      body.writeln(line);
    }
    flush();
    return out.where((t) => t.body.isNotEmpty).toList();
  }

  static String joinTopics(List<MemoryTopic> topics) =>
      ['# Mark memory', for (final t in topics) '\n## ${t.title}\n${t.body.trim()}', ''].join('\n');

  Future<File?> _file() async {
    try {
      return File(await WorkspaceService.hostPath(fileGuest).timeout(const Duration(seconds: 3)));
    } catch (_) {
      return null;
    }
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _text = p.getString(_textKey) ?? _fromOldList(p.getStringList('memory.items'));
    final ms = p.getInt(_updatedKey);
    _updated = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    _auto = p.getBool(_autoKey) ?? true;
    _sensitive = p.getBool(_sensitiveKey) ?? false;
    _skip = p.getStringList(_skipKey) ?? [];
    // The file wins: the AI may have rewritten it since.
    try {
      final f = await _file();
      if (f != null && await f.exists()) {
        final t = await f.readAsString();
        if (t.trim().isNotEmpty || _text.isEmpty) {
          _text = t;
          _updated = await f.lastModified();
          await p.setString(_textKey, _text);
          await p.setInt(_updatedKey, _updated!.millisecondsSinceEpoch);
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  /// v1.38 kept one fact per line; fold those into one topic.
  static String _fromOldList(List<String>? items) {
    if (items == null || items.isEmpty) return '';
    return joinTopics([MemoryTopic('Overview', items.map((i) => '- $i').join('\n'))]);
  }

  Future<void> setText(String text) async {
    _text = text.trim().isEmpty ? '' : text;
    await _save();
  }

  /// Merges text from another AI. Topics with the same name are joined, new
  /// ones are added; text without topics goes under [importedTitle].
  /// Returns how many topics were touched.
  Future<int> importText(String pasted, {String? from}) async {
    var clean = pasted.replaceAll(RegExp(r'^```[a-z]*\s*$', multiLine: true), '').trim();
    if (clean.isEmpty) return 0;
    final hasTopics = RegExp(r'^#{2,4}\s+\S', multiLine: true).hasMatch(clean);
    final incoming = hasTopics
        ? parseTopics(clean)
        : [MemoryTopic(importedTitle, from == null ? clean : '$clean\n(from $from)')];
    final current = topics.toList();
    bool skipped(MemoryTopic t) =>
        _skip.any((k) => t.title.toLowerCase().contains(k.toLowerCase()));
    for (final t in incoming.where((t) => !skipped(t))) {
      final i = current.indexWhere((c) => c.title.toLowerCase() == t.title.toLowerCase());
      if (i >= 0) {
        current[i] = MemoryTopic(current[i].title, '${current[i].body.trim()}\n\n${t.body.trim()}');
      } else {
        current.add(t);
      }
    }
    _text = joinTopics(current);
    await _save();
    return incoming.length;
  }

  Future<void> clear() => setText('');

  Future<void> setAutoGenerate(bool on) async {
    _auto = on;
    (await SharedPreferences.getInstance()).setBool(_autoKey, on);
    notifyListeners();
    await writeForAgent();
  }

  Future<void> addSkip(String topic) async {
    final t = topic.trim();
    if (t.isEmpty || _skip.any((k) => k.toLowerCase() == t.toLowerCase())) return;
    _skip.add(t);
    await _saveSkip();
  }

  Future<void> removeSkip(String topic) async {
    _skip.remove(topic);
    await _saveSkip();
  }

  Future<void> _saveSkip() async {
    (await SharedPreferences.getInstance()).setStringList(_skipKey, _skip);
    notifyListeners();
    await writeForAgent();
  }

  Future<void> setSensitive(bool on) async {
    _sensitive = on;
    (await SharedPreferences.getInstance()).setBool(_sensitiveKey, on);
    notifyListeners();
    await writeForAgent();
  }

  Future<void> _save() async {
    _updated = DateTime.now();
    final p = await SharedPreferences.getInstance();
    await p.setString(_textKey, _text);
    await p.setInt(_updatedKey, _updated!.millisecondsSinceEpoch);
    notifyListeners();
    try {
      final f = await _file();
      if (f != null) {
        await f.parent.create(recursive: true);
        await f.writeAsString(_text);
      }
    } catch (_) {}
    await writeForAgent();
  }

  String agentSection() {
    final body = _text.trim().isEmpty ? '(empty)' : _text.replaceFirst(RegExp(r'^# Mark memory\s*'), '').trim();
    return [
      '## Memory of the user (Mark memory)',
      'The user\'s memory file is $fileGuest. Its current contents:',
      '',
      body,
      '',
      '- Use it quietly when it helps; never recite it unasked.',
      if (_auto) ...[
        '- Keep it current on your own: when you learn something lasting about the user (who they are, work,',
        '  projects, preferences, people, places, goals, how they like answers), rewrite the matching',
        '  `## Topic` in $fileGuest with full detail in plain sentences, or add a new topic. Keep one',
        '  `# Mark memory` title, short topic names, and replace facts that changed instead of repeating them.',
        '- If the file has a `## $importedTitle` topic, move its facts into the right topics and delete it.',
      ] else
        '- Only change the file when the user asks you to remember or forget something.',
      if (_skip.isNotEmpty)
        '- The user asked you NEVER to save anything about: ${_skip.join('; ')}. Do not write these to the file, and remove them if they are there.',
      if (!_sensitive)
        '- Do not store sensitive topics (health, religion, politics, sexuality, finances) unless the user asks.',
      '- Never store passwords, keys, card numbers or other secrets in it. Do not mention memory updates unless asked.',
    ].join('\n');
  }

  /// Refreshes the AGENTS.md section. Never throws.
  Future<void> writeForAgent() async {
    try {
      final agents = File(await WorkspaceService.hostPath('/root/.config/opencode/AGENTS.md'));
      if (!await agents.exists()) return;
      var t = await agents.readAsString();
      final a = t.indexOf(_open);
      final b = t.indexOf(_close);
      if (a >= 0 && b > a) t = t.substring(0, a).trimRight() + t.substring(b + _close.length);
      t = '${t.trimRight()}\n\n$_open\n${agentSection()}\n$_close\n';
      await agents.writeAsString(t);
    } catch (e) {
      debugPrint('memory → AGENTS.md failed: $e');
    }
  }
}

/// "Updated 2 min. ago".
String memoryUpdatedLabel(DateTime? t) {
  if (t == null) return 'Not updated yet';
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'Updated just now';
  if (d.inMinutes < 60) return 'Updated ${d.inMinutes} min. ago';
  if (d.inHours < 24) return 'Updated ${d.inHours} h ago';
  if (d.inDays < 30) return 'Updated ${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
  return 'Updated ${t.day}/${t.month}/${t.year}';
}
