import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../../services/opencode/models/models.dart';

/// Where an attachment is on its way into the prompt.
enum AttachmentStatus { loading, ready, failed }

/// Something attached to the next prompt: inline data (images, small files)
/// sent as an OpenCode file part, or a file inside the workspace that is
/// referenced by its Linux path (imports, videos, large files).
///
/// An attachment starts [AttachmentStatus.loading] while its bytes are read or
/// it is copied into the workspace; [progress] (0..1) drives the composer's
/// ring. Listeners are told about every change.
class Attachment extends ChangeNotifier {
  final String name;
  String mime;
  Uint8List? bytes;
  String? guestPath;

  /// Host-side path of a workspace file, for previews (set once known).
  String? hostPath;
  int? size;
  Duration? duration;

  AttachmentStatus status;

  /// 0..1 while loading; null = not known yet (indeterminate ring).
  double? progress;
  String? error;

  Future<void> Function(Attachment a)? _job;
  bool _disposed = false;

  Attachment.inline({required this.name, required this.mime, required Uint8List this.bytes})
      : status = AttachmentStatus.ready,
        size = bytes.length;

  Attachment.workspace({required this.name, required String this.guestPath, String? mime, this.hostPath, this.size})
      : mime = mime ?? mimeFor(name),
        status = AttachmentStatus.ready;

  /// Still being read or imported; call [run] with the job that fills it in.
  Attachment.pending({required this.name, String? mime, this.size})
      : mime = mime ?? mimeFor(name),
        status = AttachmentStatus.loading;

  bool get isImage => mime.startsWith('image/');
  bool get isVideo => mime.startsWith('video/');
  bool get isInline => bytes != null;
  bool get isReady => status == AttachmentStatus.ready;
  bool get isFailed => status == AttachmentStatus.failed;
  bool get isLoading => status == AttachmentStatus.loading;
  bool get canRetry => _job != null;

  /// Runs [job] (which reads or imports the file and calls [setProgress]);
  /// marks the attachment ready, or failed with the error. Kept for [retry].
  Future<void> run(Future<void> Function(Attachment a) job) async {
    _job = job;
    status = AttachmentStatus.loading;
    progress = null;
    error = null;
    _notify();
    try {
      await job(this);
      status = AttachmentStatus.ready;
      progress = 1;
    } catch (e) {
      status = AttachmentStatus.failed;
      error = '$e';
    }
    _notify();
  }

  Future<void> retry() async {
    final j = _job;
    if (j != null) await run(j);
  }

  void setProgress(double? p) {
    progress = p?.clamp(0.0, 1.0);
    _notify();
  }

  /// Test / preview helper: sets a state directly.
  void debugSet(AttachmentStatus s, {double? progress, String? error}) {
    status = s;
    this.progress = progress;
    this.error = error;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// `FilePartInput` from the OpenCode SDK: `{type: file, mime, filename, url}`.
  Json toFilePart() => {
        'type': 'file',
        'mime': mime,
        'filename': name,
        'url': 'data:$mime;base64,${base64Encode(bytes!)}',
      };

  static const maxInlineBytes = 15 * 1024 * 1024;

  static String mimeFor(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    return switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'mp4' || 'm4v' => 'video/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      'mkv' => 'video/x-matroska',
      '3gp' => 'video/3gpp',
      'avi' => 'video/x-msvideo',
      'pdf' => 'application/pdf',
      'json' => 'application/json',
      'csv' => 'text/csv',
      'md' => 'text/markdown',
      'html' || 'htm' => 'text/html',
      'txt' || 'log' || 'dart' || 'js' || 'ts' || 'py' || 'kt' || 'java' || 'css' || 'yaml' || 'yml' || 'xml' || 'sh' =>
        'text/plain',
      _ => 'application/octet-stream',
    };
  }
}

/// Reads a byte stream fully, reporting progress against [total] when known.
Future<Uint8List> readWithProgress(Stream<List<int>> data, int? total, void Function(double? p) onProgress) async {
  final b = BytesBuilder(copy: false);
  var last = -1.0;
  await for (final chunk in data) {
    b.add(chunk);
    if (total != null && total > 0) {
      final p = b.length / total;
      if (p - last >= 0.01) {
        last = p;
        onProgress(p);
      }
    }
  }
  return b.takeBytes();
}
