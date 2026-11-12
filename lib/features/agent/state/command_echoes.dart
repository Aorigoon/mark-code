import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// What the user typed for each slash command they ran (`/review src/`), so
/// the chat can show that short form instead of the command's expanded
/// template, also after the app restarts. OpenCode stores only the expanded
/// text in the user message.
class CommandEchoes {
  CommandEchoes._();

  static const _key = 'mark.commandEchoes';
  static const _max = 300;
  static final List<({String sid, String name, String args, int at})> _list = [];
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return;
      for (final e in jsonDecode(raw) as List) {
        final m = e as Map;
        _list.add((sid: '${m['s']}', name: '${m['c']}', args: '${m['a'] ?? ''}', at: (m['t'] as num).toInt()));
      }
    } catch (_) {}
  }

  static Future<void> add(String sid, String name, String args) async {
    _list.add((sid: sid, name: name, args: args, at: DateTime.now().millisecondsSinceEpoch));
    while (_list.length > _max) {
      _list.removeAt(0);
    }
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          _key, jsonEncode([for (final e in _list) {'s': e.sid, 'c': e.name, 'a': e.args, 't': e.at}]));
    } catch (_) {}
  }

  /// Arguments typed for [name] in [sid], the run closest to [created].
  static String argsFor(String sid, String name, DateTime? created) {
    final runs = _list.where((e) => e.sid == sid && e.name == name).toList();
    if (runs.isEmpty) return '';
    if (created == null) return runs.last.args;
    final t = created.millisecondsSinceEpoch;
    runs.sort((a, b) => (a.at - t).abs().compareTo((b.at - t).abs()));
    return (runs.first.at - t).abs() < const Duration(minutes: 5).inMilliseconds ? runs.first.args : '';
  }
}

String _norm(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Whether [text] (a user message) is the expansion of a command [template]:
/// it starts with the template's fixed text before the first placeholder.
bool isCommandExpansion(String template, String text) {
  final tpl = _norm(template);
  if (tpl.isEmpty) return false;
  var cut = tpl.length;
  for (final mark in [r'$', '!`']) {
    final i = tpl.indexOf(mark);
    if (i >= 0 && i < cut) cut = i;
  }
  final t = _norm(text);
  if (cut == tpl.length && tpl.length < 12) return t == tpl;
  var prefix = tpl.substring(0, cut).trim();
  if (cut < tpl.length && prefix.length < 12) return false;
  if (prefix.length > 160) prefix = prefix.substring(0, 160);
  return prefix.isNotEmpty && t.startsWith(prefix);
}
