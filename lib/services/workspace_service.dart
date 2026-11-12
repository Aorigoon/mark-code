import 'dart:io';

import 'bootstrap_service.dart';
import 'proot_runner.dart';

/// Files and folders inside the rootfs that the chat works with.
class WorkspaceService {
  WorkspaceService._();

  static const homeWorkspace = '/root/workspace';
  static const projectsRoot = '/root/projects';

  static Future<LinuxEnvironment> _env() => BootstrapService.bootstrap();

  /// Guest folder the agent works in for a chat scope.
  static String guestDirFor(String? projectDir) => projectDir ?? homeWorkspace;

  /// Tests: maps guest paths under this host folder instead of the rootfs.
  static String? debugHostRoot;

  static Future<String> hostPath(String guestPath) async {
    final root = debugHostRoot;
    if (root != null) return '$root$guestPath';
    return ProotRunner.hostPath(await _env(), guestPath);
  }

  /// Writes a picked file into `<scope>/uploads/` and returns its guest path.
  /// [onProgress] gets bytes copied / [totalBytes] (0..1) as the copy runs,
  /// or null when the size is unknown.
  static Future<String> importStream(Stream<List<int>> data, String name,
      {String? projectDir, int? totalBytes, void Function(double? progress)? onProgress}) async {
    final guestDir = '${guestDirFor(projectDir)}/uploads';
    final hostDir = Directory(await hostPath(guestDir));
    await hostDir.create(recursive: true);
    var target = File('${hostDir.path}/$name');
    var i = 1;
    while (await target.exists()) {
      final dot = name.lastIndexOf('.');
      final stem = dot > 0 ? name.substring(0, dot) : name;
      final ext = dot > 0 ? name.substring(dot) : '';
      target = File('${hostDir.path}/$stem-$i$ext');
      i++;
    }
    final sink = target.openWrite();
    try {
      var copied = 0;
      var last = -1.0;
      onProgress?.call(totalBytes == null || totalBytes <= 0 ? null : 0);
      await for (final chunk in data) {
        sink.add(chunk);
        copied += chunk.length;
        if (onProgress != null && totalBytes != null && totalBytes > 0) {
          final p = copied / totalBytes;
          if (p - last >= 0.01) {
            last = p;
            onProgress(p.clamp(0.0, 1.0));
            // Let the frame with the new percentage paint.
            await sink.flush();
          }
        }
      }
      await sink.close();
    } catch (_) {
      await sink.close().catchError((_) {});
      if (await target.exists()) await target.delete().catchError((_) => target);
      rethrow;
    }
    return '$guestDir/${target.path.split('/').last}';
  }

  /// Files under the scope folder (two levels deep, newest first).
  static Future<List<String>> listFiles({String? projectDir, int limit = 200}) async {
    final guestRoot = guestDirFor(projectDir);
    final root = Directory(await hostPath(guestRoot));
    if (!await root.exists()) return const [];
    final out = <(String, DateTime)>[];
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = e.path.substring(root.path.length + 1);
      if (rel.split('/').length > 3 || rel.contains('node_modules/') || rel.startsWith('.')) continue;
      out.add(('$guestRoot/$rel', (await e.stat()).modified));
      if (out.length >= limit) break;
    }
    out.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final e in out) e.$1];
  }
}
