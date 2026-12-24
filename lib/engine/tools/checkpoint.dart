/// Session checkpoint — file badalne se pehle snapshot, phir undo.
///
/// ZCode se seekha tareeqa (code apna hai): mutating tool chalne se
/// pehle jin files ko wo chhooega un ki copy `.mark/checkpoints/`
/// me save kar lo; kuch bigad jaye to restore se wahi haalat wapas
/// (nayi bani file delete, badli hui file purani copy se).
///
/// shortcut: sirf file tools (write/edit/apply_patch) ke target
/// snapshot hote hain — run_command kya badlega pehle se pata nahi
/// hota, poora workspace copy karna phone par mehenga hai. Shell
/// tabdeeli ka undo tab aayega jab sasta tareeqa (git stash jaisa)
/// har workspace me maujood ho.
library;

import 'dart:convert';
import 'dart:io';

import '../providers/provider.dart';
import 'tool.dart';

class CheckpointInfo {
  final String id;
  final String label;
  final DateTime createdAt;
  final List<String> files;

  const CheckpointInfo({
    required this.id,
    required this.label,
    required this.createdAt,
    required this.files,
  });
}

class CheckpointStore {
  final String workspaceDir;
  CheckpointStore(this.workspaceDir);

  /// Ek file ki zyada se zyada snapshot size — is se bari file
  /// (video, model) copy karna phone storage khata hai.
  static const maxFileBytes = 10 * 1024 * 1024;

  /// Kitne checkpoint rakho — purane khud saaf (ring).
  static const maxCheckpoints = 50;

  static var _seq = 0;

  Directory get _root => Directory('$workspaceDir/.mark/checkpoints');

  /// [relPaths] ka snapshot banao. `.mark/` ke andar ki files aur
  /// workspace se bahar ke paths chhor diye jate hain. Koi file
  /// snapshot ke qabil na ho to null.
  Future<CheckpointInfo?> create(String label, List<String> relPaths) async {
    final entries = <Map<String, Object?>>[];
    final clean = <String>[];
    for (final rel in relPaths.toSet()) {
      final norm = rel.replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '');
      if (norm.isEmpty ||
          norm.startsWith('.mark/') ||
          norm.split('/').contains('..') ||
          norm.startsWith('/')) {
        continue;
      }
      clean.add(norm);
    }
    if (clean.isEmpty) return null;

    final id = '${DateTime.now().microsecondsSinceEpoch}-${_seq++}';
    final dir = Directory('${_root.path}/$id');
    final filesDir = Directory('${dir.path}/files');
    await filesDir.create(recursive: true);
    var index = 0;
    for (final rel in clean) {
      final file = File('$workspaceDir/$rel');
      final exists = await file.exists();
      var stored = false;
      if (exists) {
        final size = await file.length();
        if (size <= maxFileBytes) {
          await file.copy('${filesDir.path}/$index');
          stored = true;
        }
      }
      entries.add({'path': rel, 'existed': exists, 'stored': stored});
      index++;
    }
    final now = DateTime.now();
    await File('${dir.path}/manifest.json').writeAsString(
      jsonEncode({
        'id': id,
        'label': label,
        'createdAt': now.toIso8601String(),
        'entries': entries,
      }),
    );
    await _prune();
    return CheckpointInfo(id: id, label: label, createdAt: now, files: clean);
  }

  Future<List<CheckpointInfo>> list() async {
    final out = <CheckpointInfo>[];
    try {
      if (!await _root.exists()) return out;
      await for (final e in _root.list()) {
        if (e is! Directory) continue;
        final info = await _readManifest(e);
        if (info != null) out.add(info);
      }
    } catch (_) {}
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  Future<CheckpointInfo?> _readManifest(Directory dir) async {
    try {
      final j = jsonDecode(
        await File('${dir.path}/manifest.json').readAsString(),
      );
      if (j is! Map) return null;
      final entries = (j['entries'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      return CheckpointInfo(
        id: j['id']?.toString() ?? dir.path.split('/').last,
        label: j['label']?.toString() ?? '',
        createdAt:
            DateTime.tryParse(j['createdAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        files: [for (final e in entries) e['path']?.toString() ?? ''],
      );
    } catch (_) {
      return null;
    }
  }

  /// Checkpoint wali haalat wapas lao. Kitni files restore huin.
  /// Bari file (stored=false) chhor di jati hai — us ki copy hai hi
  /// nahi, jhoot nahi bolna.
  Future<int> restore(String id) async {
    // Id sirf apni banayi shakal ka ho — path traversal nahi.
    if (!RegExp(r'^[0-9]+-[0-9]+$').hasMatch(id)) {
      throw ArgumentError('Ghalat checkpoint id: $id');
    }
    final dir = Directory('${_root.path}/$id');
    final manifest = File('${dir.path}/manifest.json');
    if (!await manifest.exists()) {
      throw ArgumentError('Checkpoint nahi mila: $id');
    }
    final j = jsonDecode(await manifest.readAsString()) as Map;
    final entries = (j['entries'] as List).whereType<Map>().toList();
    var restored = 0;
    for (var i = 0; i < entries.length; i++) {
      final rel = entries[i]['path']?.toString() ?? '';
      if (rel.isEmpty ||
          rel.split('/').contains('..') ||
          rel.startsWith('.mark/') ||
          rel.startsWith('/')) {
        continue;
      }
      final target = File('$workspaceDir/$rel');
      if (entries[i]['existed'] == true) {
        if (entries[i]['stored'] != true) continue;
        await target.parent.create(recursive: true);
        await File('${dir.path}/files/$i').copy(target.path);
        restored++;
      } else {
        if (await target.exists()) await target.delete();
        restored++;
      }
    }
    return restored;
  }

  Future<void> _prune() async {
    final all = await list();
    for (final old in all.skip(maxCheckpoints)) {
      try {
        await Directory('${_root.path}/${old.id}').delete(recursive: true);
      } catch (_) {}
    }
  }
}

/// Model ke liye checkpoint tool — list dekho, restore (undo) karo.
/// Snapshot engine khud banata hai (mutating tool se pehle); model
/// sirf wapas ja sakta hai, snapshot banana us ke ikhtiyar me nahi.
class CheckpointTool extends Tool {
  @override
  bool get mutatesWorkspace => true;

  @override
  ToolDefinition get definition => const ToolDefinition(
    name: 'checkpoint',
    description:
        'Undo file changes. The engine snapshots files before every write/edit/patch. action "list" shows checkpoints (newest first, with id, time, tool and files). action "restore" with an id returns those files to the snapshot state (files created after are deleted). Use when an edit broke something and you want the previous state back instead of fixing forward.',
    parameters: {
      'type': 'object',
      'properties': {
        'action': {'type': 'string', 'description': 'list ya restore.'},
        'id': {
          'type': 'string',
          'description': 'Restore ke liye checkpoint id.',
        },
      },
      'required': ['action'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    final store = CheckpointStore(ctx.workspaceDir);
    try {
      switch (args['action']) {
        case 'list':
          final all = await store.list();
          if (all.isEmpty) return ToolResult.ok('Koi checkpoint nahi hai.');
          final lines = all
              .take(20)
              .map(
                (c) =>
                    '${c.id}  ${c.createdAt.toIso8601String()}  ${c.label}  '
                    '[${c.files.join(', ')}]',
              );
          return ToolResult.ok(lines.join('\n'));
        case 'restore':
          final id = args['id']?.toString() ?? '';
          if (id.isEmpty) return ToolResult.fail('restore ke liye id chahiye.');
          final n = await store.restore(id);
          return ToolResult.ok(
            'Checkpoint $id restore ho gaya — $n file(s) wapas.',
          );
        default:
          return ToolResult.fail('action list ya restore hona chahiye.');
      }
    } catch (e) {
      return ToolResult.fail(e.toString());
    }
  }
}
