import 'dart:async';
import 'dart:io';

import 'native_bridge.dart';
import 'workspace_service.dart';

/// One "Share to Mui" from another app: text/links for the composer and files
/// already imported into `/root/workspace/uploads`.
class SharedPayload {
  final String text;
  final List<SharedUpload> files;
  const SharedPayload(this.text, this.files);
  bool get isEmpty => text.trim().isEmpty && files.isEmpty;
}

class SharedUpload {
  final String name;
  final String guestPath;
  final String? mime;

  /// Host copy of the file, for inline image attachments.
  final String hostPath;
  const SharedUpload(this.name, this.guestPath, this.mime, this.hostPath);
  bool get isImage => (mime ?? '').startsWith('image/');
}

/// Turns ACTION_SEND / SEND_MULTIPLE intents into [SharedPayload]s.
/// HomeShell (or AppHooks on its behalf) listens to [stream]; a payload that
/// arrives before anyone listens stays in [pending] until [take] is called.
class ShareIntake {
  ShareIntake._();
  static final instance = ShareIntake._();

  final _ctrl = StreamController<SharedPayload>.broadcast();
  SharedPayload? pending;
  StreamSubscription<MuiIntent>? _sub;

  Stream<SharedPayload> get stream => _ctrl.stream;

  /// Returns and clears the payload nobody consumed yet.
  SharedPayload? take() {
    final p = pending;
    pending = null;
    return p;
  }

  void start() {
    _sub ??= NativeBridge.intents.where((i) => i.type == 'share').listen(_onShare);
  }

  Future<void> _onShare(MuiIntent i) async {
    final subject = i.subject?.trim() ?? '';
    final body = i.text?.trim() ?? '';
    final text = subject.isNotEmpty && !body.contains(subject) ? '$subject\n$body'.trim() : body;
    final files = <SharedUpload>[];
    for (final f in i.files) {
      try {
        final src = File(f.path);
        final guest = await WorkspaceService.importStream(src.openRead(), f.name);
        final host = await WorkspaceService.hostPath(guest);
        files.add(SharedUpload(f.name, guest, f.mime, host));
        await src.delete();
      } catch (_) {
        // Linux not ready or file unreadable: skip this file.
      }
    }
    final payload = SharedPayload(text, files);
    if (payload.isEmpty) return;
    pending = payload;
    _ctrl.add(payload);
  }
}
