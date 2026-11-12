import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';

import 'project_service.dart';

/// "+" > Upload a ZIP file: picks a .zip, makes a project named after it and
/// extracts it there. A ZIP whose files all sit in one top folder
/// (`myapp/...`, as GitHub downloads are) is unpacked without that folder.
class ZipImport {
  ZipImport._();

  /// Returns the new project, or null when the user cancelled the picker.
  static Future<Project?> pickAndImport() async {
    final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['zip']);
    if (res.isEmpty) return null;
    final f = res.first;
    if (f.path != null) return importZip(File(f.path!), name: f.name);
    // Content URI: copy it to a temp file first.
    final tmp = File('${Directory.systemTemp.path}/mark-import-${DateTime.now().millisecondsSinceEpoch}.zip');
    final sink = tmp.openWrite();
    await sink.addStream(f.xFile.openRead());
    await sink.close();
    try {
      return await importZip(tmp, name: f.name);
    } finally {
      tmp.delete().ignore();
    }
  }

  static Future<Project> importZip(File zip, {String? name}) async {
    name = (name ?? zip.uri.pathSegments.last).replaceFirst(RegExp(r'\.zip$', caseSensitive: false), '');
    final archive = ZipDecoder().decodeBuffer(InputFileStream(zip.path));
    final entries = archive.files.where((f) => !_junk(f.name)).toList();
    if (entries.isEmpty) throw 'This ZIP file is empty.';

    // One shared top folder? Then strip it.
    String? top;
    for (final f in entries) {
      final first = f.name.split('/').first;
      final isDirOnly = !f.name.contains('/') && !f.isFile;
      if (!f.name.contains('/') && f.isFile) {
        top = null;
        break;
      }
      if (isDirOnly) continue;
      top ??= first;
      if (top != first) {
        top = null;
        break;
      }
    }

    final project = await ProjectService.createUnique(top ?? name);
    final dest = await ProjectService.hostDir(project);
    final root = Directory(dest).absolute.path;
    for (final f in entries) {
      var rel = f.name;
      if (top != null) {
        if (!rel.startsWith('$top/')) continue;
        rel = rel.substring(top.length + 1);
      }
      if (rel.isEmpty) continue;
      final out = File('$root/$rel').absolute;
      // Never write outside the project ("../" entries).
      if (!out.path.startsWith('$root/')) continue;
      if (f.isFile) {
        await out.parent.create(recursive: true);
        final os = OutputFileStream(out.path);
        f.writeContent(os);
        await os.close();
        // Keep executable scripts executable (gradlew, *.sh).
        if ((f.mode & 0x49) != 0) {
          await Process.run('chmod', ['+x', out.path]).catchError((_) => ProcessResult(0, 0, '', ''));
        }
      } else {
        await Directory(out.path).create(recursive: true);
      }
    }
    archive.clearSync();
    await ProjectService.refresh();
    return project;
  }

  static bool _junk(String n) => n.startsWith('__MACOSX/') || n.endsWith('.DS_Store');
}
