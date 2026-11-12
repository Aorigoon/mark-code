import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local flags per chat: pinned, favorite, archived (OpenCode has no such fields).
class ChatMeta extends ChangeNotifier {
  ChatMeta._();
  static final instance = ChatMeta._();
  static const _key = 'mui.chat_meta.v1';

  final Set<String> pinned = {};
  final Set<String> favorites = {};
  final Set<String> archived = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      pinned.addAll(List<String>.from(j['pinned'] ?? const []));
      favorites.addAll(List<String>.from(j['favorites'] ?? const []));
      archived.addAll(List<String>.from(j['archived'] ?? const []));
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _save() async {
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _key, jsonEncode({'pinned': pinned.toList(), 'favorites': favorites.toList(), 'archived': archived.toList()}));
  }

  Future<void> toggle(Set<String> set, String id) {
    set.contains(id) ? set.remove(id) : set.add(id);
    return _save();
  }

  Future<void> forget(String id) {
    pinned.remove(id);
    favorites.remove(id);
    archived.remove(id);
    return _save();
  }
}
