/// Sessions ki disk copy — ek JSON file.
///
/// Mark Engine ke sessions pehle sirf memory me rehte the: app ya engine
/// restart hote hi saari chats gayab ho jati thin (2026-11-13 wala "chat
/// save nahi ho rahi" bug). Ab har mutation ke baad sessions is file me
/// save hote hain aur server start hote hi wapas load hote hain.
///
/// Ye file sirf JSON maps rakhti hai — EngineSession me badalna
/// compat_server ka kaam hai, taake yahan engine types ka pata na ho.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class SessionFileStore {
  SessionFileStore(this.filePath);

  final String filePath;

  /// Save calls ek ke baad ek chalti hain (chain) — do writes kabhi
  /// overlap nahi karti, is liye file aadhi likhi nahi rehti.
  Future<void> _chain = Future.value();

  /// File se sessions parho — file na ho ya kharab ho to khaali list
  /// (server phir bhi start hota hai, purani chats bas nahi dikhti).
  Future<List<Map<String, Object?>>> load() async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) return [];
      final list = decoded['sessions'];
      if (list is! List) return [];
      return list.whereType<Map<String, Object?>>().toList();
    } catch (_) {
      return [];
    }
  }

  /// Sessions save karo — pehle string banao (sync, taake beech me koi
  /// mutation snapshot na bigaare), phir chain me temp file likh kar
  /// rename karo (crash bhi ho to purani file salamat rehti hai).
  Future<void> save(List<Map<String, Object?>> sessions) {
    final text = jsonEncode({'version': 1, 'sessions': sessions});
    final run = _chain.then((_) => _write(text));
    // Chain kabhi tooti hui na rahe — error is future par jaane do,
    // agle save ke liye chain saaf rakho.
    _chain = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _write(String text) async {
    final file = File(filePath);
    await file.parent.create(recursive: true);
    final tmp = File('$filePath.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(filePath);
  }
}
