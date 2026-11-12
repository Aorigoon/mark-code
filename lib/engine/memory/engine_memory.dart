/// Engine memory — user aur project ke facts jo har run me yaad rehte hain.
///
/// Muse jaisa behavior: user ko dobara wahi baat batani na pare.
/// Memory teen hisse: user facts, project facts, decisions.
/// Storage alag interface hai — app SharedPreferences/secure storage
/// deti hai, tests file store istemal karte hain.
library;

import 'dart:convert';
import 'dart:io';

abstract class MemoryStore {
  Future<Map<String, Object?>> load();
  Future<void> save(Map<String, Object?> data);
}

/// JSON file store — desktop/tests ke liye.
class FileMemoryStore implements MemoryStore {
  final String path;
  const FileMemoryStore(this.path);

  @override
  Future<Map<String, Object?>> load() async {
    final file = File(path);
    if (!await file.exists()) return {};
    try {
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, Object?> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> save(Map<String, Object?> data) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(data));
  }
}

/// In-memory store — tests ke liye.
class InMemoryStore implements MemoryStore {
  Map<String, Object?> _data = {};
  @override
  Future<Map<String, Object?>> load() async => Map.of(_data);
  @override
  Future<void> save(Map<String, Object?> data) async => _data = Map.of(data);
}

class EngineMemory {
  final MemoryStore store;
  final List<String> userFacts = [];
  final List<String> projectFacts = [];
  final List<String> decisions = [];

  EngineMemory(this.store);

  Future<void> load() async {
    final data = await store.load();
    userFacts
      ..clear()
      ..addAll(_asStrings(data['userFacts']));
    projectFacts
      ..clear()
      ..addAll(_asStrings(data['projectFacts']));
    decisions
      ..clear()
      ..addAll(_asStrings(data['decisions']));
  }

  Future<void> save() async {
    await store.save({
      'userFacts': userFacts,
      'projectFacts': projectFacts,
      'decisions': decisions,
    });
  }

  void addUserFact(String fact) => _addUnique(userFacts, fact);
  void addProjectFact(String fact) => _addUnique(projectFacts, fact);
  void addDecision(String decision) => _addUnique(decisions, decision);

  void _addUnique(List<String> list, String item) {
    final trimmed = item.trim();
    if (trimmed.isEmpty || list.contains(trimmed)) return;
    list.add(trimmed);
  }

  bool get isEmpty =>
      userFacts.isEmpty && projectFacts.isEmpty && decisions.isEmpty;

  /// System prompt me lagne wala block.
  String buildBlock() {
    if (isEmpty) return '';
    final b = StringBuffer();
    if (userFacts.isNotEmpty) {
      b.writeln('User:');
      for (final f in userFacts) {
        b.writeln('- $f');
      }
    }
    if (projectFacts.isNotEmpty) {
      b.writeln('Project:');
      for (final f in projectFacts) {
        b.writeln('- $f');
      }
    }
    if (decisions.isNotEmpty) {
      b.writeln('Decisions (inko dobara mat poochho):');
      for (final d in decisions) {
        b.writeln('- $d');
      }
    }
    return b.toString();
  }

  static List<String> _asStrings(Object? value) {
    if (value is! List) return [];
    return value.whereType<String>().toList();
  }
}
