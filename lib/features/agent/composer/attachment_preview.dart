import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/opencode/models/models.dart';
import '../../../services/workspace_service.dart';
import 'attachment.dart';

/// One file shown in a sent user message: inline bytes (a data URL part or a
/// pending attachment) or a workspace file shown from its host path.
class BubbleFile {
  final String name;
  final String mime;
  final Uint8List? bytes;
  final String? guestPath;
  final String? hostPath;

  /// The composer attachment this came from (pending message only).
  final Attachment? live;

  const BubbleFile({required this.name, required this.mime, this.bytes, this.guestPath, this.hostPath, this.live});

  factory BubbleFile.of(Attachment a) =>
      BubbleFile(name: a.name, mime: a.mime, bytes: a.bytes, guestPath: a.guestPath, hostPath: a.hostPath, live: a);

  bool get isImage => mime.startsWith('image/');
  bool get isVideo => mime.startsWith('video/');
  bool get isMedia => isImage || isVideo;
}

/// Where a sent message's files are on their way to the agent.
enum SendState { sent, sending, failed }

const _refsHeader = 'Attached workspace files:';
final _refsBlock = RegExp(r'\n*Attached workspace files:\n((?:- [^\n]+\n?)+)\s*$');

/// Splits the "Attached workspace files:" block Mui appends to a prompt off
/// the text, returning the shown text and the guest paths it listed.
(String, List<String>) splitWorkspaceRefs(String text) {
  if (!text.contains(_refsHeader)) return (text, const []);
  final m = _refsBlock.firstMatch(text);
  if (m == null) return (text, const []);
  final paths = [
    for (final l in m.group(1)!.split('\n'))
      if (l.startsWith('- ')) l.substring(2).trim(),
  ];
  return (text.substring(0, m.start).trimRight(), paths);
}

final _dataCache = <String, Uint8List>{};

/// Bytes of a `data:` URL (cached by [key] so rebuilds don't re-decode).
Uint8List? decodeDataUrl(String url, {String? key}) {
  if (!url.startsWith('data:')) return null;
  final k = key ?? '${url.length}:${url.hashCode}';
  final hit = _dataCache[k];
  if (hit != null) return hit;
  final comma = url.indexOf(',');
  if (comma < 0) return null;
  try {
    final meta = url.substring(5, comma);
    final body = url.substring(comma + 1);
    final bytes = meta.endsWith(';base64')
        ? base64Decode(body)
        : Uint8List.fromList(utf8.encode(Uri.decodeComponent(body)));
    if (_dataCache.length > 48) _dataCache.remove(_dataCache.keys.first);
    return _dataCache[k] = bytes;
  } catch (_) {
    return null;
  }
}

/// The files of a user message from the server: its `file` parts (data URLs
/// are decoded, `file://` URLs are guest paths) plus the workspace paths listed
/// in its text. Returns the text with that list removed.
(String, List<BubbleFile>) bubbleContentOf(OcMessageEntry e, String text) {
  final files = <BubbleFile>[];
  for (final p in e.parts) {
    if (p is! OcFilePart) continue;
    final name = p.filename ?? p.url.split('/').last;
    if (p.url.startsWith('data:')) {
      files.add(
        BubbleFile(
          name: name,
          mime: p.mime,
          bytes: decodeDataUrl(p.url, key: p.id),
        ),
      );
    } else if (p.url.startsWith('file://')) {
      final guest = Uri.tryParse(p.url)?.path ?? p.url.substring(7);
      files.add(BubbleFile(name: name, mime: p.mime, guestPath: guest));
    } else {
      files.add(BubbleFile(name: name, mime: p.mime));
    }
  }
  final (shown, refs) = splitWorkspaceRefs(text);
  for (final g in refs) {
    if (files.any((f) => f.guestPath == g)) continue;
    final name = g.split('/').last;
    files.add(BubbleFile(name: name, mime: Attachment.mimeFor(name), guestPath: g));
  }
  return (shown, files);
}

final _hostCache = <String, Future<String>>{};
Future<String> _hostFor(String guest) => _hostCache[guest] ??= WorkspaceService.hostPath(guest);

/// Image provider for a file: bytes, a known host path, or null.
ImageProvider? _providerOf(Uint8List? bytes, String? host) {
  if (bytes != null) return MemoryImage(bytes);
  if (host != null) return FileImage(File(host));
  return null;
}

// ------------------------------------------------------------------ overlays

/// Dimmed cover with a ring and "37%" while a file is read or imported.
class ProgressOverlay extends StatelessWidget {
  final double? progress;
  final bool showPercent;
  final double ring;
  const ProgressOverlay({super.key, required this.progress, this.showPercent = true, this.ring = 34});

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Container(
      color: Colors.black.withValues(alpha: 0.5),
      alignment: Alignment.center,
      child: SizedBox(
        width: ring,
        height: ring,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: p,
                strokeWidth: 2.4,
                strokeCap: StrokeCap.round,
                color: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.22),
              ),
            ),
            if (showPercent && p != null)
              Text(
                '${(p * 100).round()}%',
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white, height: 1),
              ),
          ],
        ),
      ),
    );
  }
}

/// Small corner ring on a sent thumbnail while it is still on its way.
class _CornerRing extends StatelessWidget {
  final double? progress;
  const _CornerRing({this.progress});

  @override
  Widget build(BuildContext context) => Container(
    width: 26,
    height: 26,
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
    child: CircularProgressIndicator(
      value: progress,
      strokeWidth: 2,
      strokeCap: StrokeCap.round,
      color: Colors.white,
      backgroundColor: Colors.white.withValues(alpha: 0.22),
    ),
  );
}

/// Dark tile for a video: play icon, duration when known, the file name.
class VideoTile extends StatelessWidget {
  final String name;
  final double width;
  final double height;
  final Duration? duration;
  final bool showName;
  final bool showPlay;
  final double radius;
  const VideoTile({
    super.key,
    required this.name,
    required this.width,
    required this.height,
    this.duration,
    this.showName = true,
    this.showPlay = true,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final big = height >= 100;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2A2A2E), Color(0xFF0E0E10)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Stack(
        children: [
          if (showPlay)
            Center(
              child: Container(
                width: big ? 44 : 26,
                height: big ? 44 : 26,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 0.8),
                ),
                child: Icon(Icons.play_arrow_rounded, size: big ? 28 : 18, color: Colors.white),
              ),
            ),
          if (duration != null)
            Positioned(
              left: big ? 10 : 6,
              top: big ? 8 : 5,
              child: Text(
                _fmt(duration!),
                style: TextStyle(fontSize: big ? 11.5 : 9.5, color: Colors.white, fontWeight: FontWeight.w600),
              ),
            ),
          if (showName)
            Positioned(
              left: big ? 10 : 5,
              right: big ? 10 : 5,
              bottom: big ? 8 : 4,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: big ? TextAlign.start : TextAlign.center,
                style: TextStyle(fontSize: big ? 12.5 : 9.5, color: Colors.white.withValues(alpha: 0.85)),
              ),
            ),
        ],
      ),
    );
  }

  static String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}

/// Full-screen image with fade + hero zoom; pinch to zoom, tap to close.
Future<void> openImageViewer(BuildContext context, ImageProvider image, String tag) => Navigator.of(context).push(
  PageRouteBuilder(
    opaque: false,
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, anim, _) => FadeTransition(
      opacity: anim,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => Navigator.pop(ctx),
                  onVerticalDragEnd: (_) => Navigator.pop(ctx),
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Center(
                      child: Hero(
                        tag: tag,
                        child: Image(image: image, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 8,
                top: 4,
                child: IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);

// ------------------------------------------------------------------ sent files

/// The files of a sent user message, right-aligned above its text: images as
/// rounded thumbnails (one large, several in a grid), videos as dark tiles,
/// other files as chips. While [state] is sending each shows a small ring;
/// failed shows "Failed · Retry".
class SentAttachments extends StatelessWidget {
  final List<BubbleFile> files;
  final SendState state;
  final VoidCallback? onRetry;
  const SentAttachments({super.key, required this.files, this.state = SendState.sent, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final media = files.where((f) => f.isMedia).toList();
    final others = files.where((f) => !f.isMedia).toList();
    final single = media.length == 1;
    // Photos size themselves once decoded; the chat re-pins to the bottom.
    return SizeChangedLayoutNotifier(child: _content(media, others, single));
  }

  Widget _content(List<BubbleFile> media, List<BubbleFile> others, bool single) {
    final images = media.where((f) => f.isImage).toList();
    final videos = media.where((f) => f.isVideo).toList();
    // Two or more photos: a scattered stack (2-3) or a swipe strip (4+).
    final grouped = images.length >= 2;
    final loose = grouped ? videos : media;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (grouped) _SentPhotoGroup(files: images, state: state),
        if (loose.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: grouped ? 6 : 0),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              runSpacing: 6,
              children: [for (final f in loose) _SentMedia(file: f, single: loose.length == 1, state: state)],
            ),
          ),
        for (final f in others)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _SentChip(file: f, state: state),
          ),
        if (state == SendState.failed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: FailedRetry(onRetry: onRetry),
          ),
      ],
    );
  }
}

/// "⚠ Failed · Retry" in small text.
class FailedRetry extends StatelessWidget {
  final VoidCallback? onRetry;
  final String label;
  const FailedRetry({super.key, this.onRetry, this.label = 'Failed'});

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(10),
    onTap: onRetry,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, size: 14, color: AppColors.textSecondary),
          const SizedBox(width: 5),
          Text('$label · ', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          Text(
            'Retry',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.textPrimary.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Ring shown on a sent item: live progress of a loading attachment, or an
/// indeterminate ring while the message itself is being sent.
Widget? _ringFor(BubbleFile f, SendState state) {
  final live = f.live;
  if (live != null && live.isLoading) return _CornerRing(progress: live.progress);
  if (state == SendState.sending) return const _CornerRing();
  return null;
}

class _SentMedia extends StatelessWidget {
  final BubbleFile file;
  final bool single;
  final SendState state;
  const _SentMedia({required this.file, required this.single, required this.state});

  @override
  Widget build(BuildContext context) {
    final f = file;
    final live = f.live;
    Widget build0(String? host) {
      final ring = _ringFor(f, state);
      final w = single ? 240.0 : 116.0;
      final h = single ? (f.isVideo ? 150.0 : 260.0) : 116.0;
      Widget body;
      final provider = f.isImage ? _providerOf(f.bytes, host) : null;
      if (f.isVideo) {
        body = VideoTile(
          name: f.name,
          width: single ? 220 : w,
          height: single ? 140 : h,
          radius: 18,
          duration: live?.duration,
        );
      } else if (provider != null) {
        final tag = 'sent-${identityHashCode(f.bytes ?? host)}-${f.name}';
        final img = Image(
          image: provider,
          fit: single ? BoxFit.contain : BoxFit.cover,
          width: single ? null : w,
          height: single ? null : h,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _Placeholder(name: f.name, w: single ? 160 : w, h: single ? 120 : h),
        );
        body = GestureDetector(
          onTap: () => openPhotoGallery(context, [provider], 0, tags: [tag], names: [f.name]),
          child: Hero(
            tag: tag,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: single
                  ? ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: w, maxHeight: h),
                      child: img,
                    )
                  : img,
            ),
          ),
        );
      } else {
        body = _Placeholder(name: f.name, w: single ? 160 : w, h: single ? 120 : h);
      }
      if (ring == null) return body;
      return Stack(
        children: [
          body,
          Positioned(right: 8, bottom: 8, child: ring),
        ],
      );
    }

    Widget content() {
      if (f.bytes != null || f.hostPath != null || f.guestPath == null || !f.isImage) return build0(f.hostPath);
      return FutureBuilder<String>(future: _hostFor(f.guestPath!), builder: (context, snap) => build0(snap.data));
    }

    if (live == null) return content();
    return ListenableBuilder(listenable: live, builder: (context, _) => content());
  }
}

class _Placeholder extends StatelessWidget {
  final String name;
  final double w;
  final double h;
  const _Placeholder({required this.name, required this.w, required this.h});

  @override
  Widget build(BuildContext context) => Container(
    width: w,
    height: h,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(18)),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.image_outlined, size: 26, color: AppColors.textTertiary),
        const SizedBox(height: 6),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
        ),
      ],
    ),
  );
}

IconData fileIconFor(String name, String mime) {
  if (mime == 'application/pdf') return Icons.picture_as_pdf_outlined;
  if (mime.startsWith('text/') || mime == 'application/json') return Icons.description_outlined;
  if (name.endsWith('.zip') || name.endsWith('.tar') || name.endsWith('.gz')) return Icons.folder_zip_outlined;
  return Icons.insert_drive_file_outlined;
}

class _SentChip extends StatelessWidget {
  final BubbleFile file;
  final SendState state;
  const _SentChip({required this.file, required this.state});

  @override
  Widget build(BuildContext context) {
    Widget chip() {
      final ring = _ringFor(file, state);
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.ink.withValues(alpha: 0.06)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: AppColors.surfaceHigher, borderRadius: BorderRadius.circular(10)),
              child: ring == null
                  ? Icon(fileIconFor(file.name, file.mime), size: 18, color: AppColors.textSecondary)
                  : Padding(
                      padding: const EdgeInsets.all(7),
                      child: CircularProgressIndicator(
                        value: file.live?.isLoading == true ? file.live!.progress : null,
                        strokeWidth: 2,
                        color: AppColors.textPrimary,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                  ),
                  Text(
                    _kindLabel(file),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final live = file.live;
    return live == null ? chip() : ListenableBuilder(listenable: live, builder: (_, __) => chip());
  }
}

String _kindLabel(BubbleFile f) {
  final ext = f.name.contains('.') ? f.name.split('.').last.toUpperCase() : 'File';
  if (f.guestPath != null) return '$ext · in workspace';
  return ext;
}

/// Size as "2.4 MB".
String formatBytes(int? n) {
  if (n == null) return '';
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(0)} KB';
  return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
}

// ------------------------------------------------------------------ photo groups

final _aspects = <ImageProvider, double>{};

/// Width / height of [p] once decoded (cached); calls [done] when known.
void _resolveAspect(ImageProvider p, ImageConfiguration cfg, void Function(double) done) {
  final hit = _aspects[p];
  if (hit != null) return done(hit);
  final stream = p.resolve(cfg);
  late ImageStreamListener l;
  l = ImageStreamListener((info, _) {
    final a = info.image.width / info.image.height;
    if (_aspects.length > 200) _aspects.remove(_aspects.keys.first);
    _aspects[p] = a;
    stream.removeListener(l);
    done(a);
  }, onError: (_, __) => stream.removeListener(l));
  stream.addListener(l);
}

/// Resolves every photo's provider (workspace files need a host path) and
/// shows them as a scattered stack (2-3) or a horizontal swipe strip (4+).
class _SentPhotoGroup extends StatelessWidget {
  final List<BubbleFile> files;
  final SendState state;
  const _SentPhotoGroup({required this.files, required this.state});

  Future<List<ImageProvider?>> _providers() => Future.wait([
    for (final f in files)
      if (f.bytes != null || f.hostPath != null || f.guestPath == null)
        Future.value(_providerOf(f.bytes, f.hostPath))
      else
        _hostFor(f.guestPath!).then((h) => _providerOf(null, h), onError: (_) => null),
  ]);

  @override
  Widget build(BuildContext context) {
    final lives = [for (final f in files) if (f.live != null) f.live!];
    Widget body() => FutureBuilder<List<ImageProvider?>>(
      key: ValueKey(Object.hashAll([for (final f in files) f.bytes ?? f.hostPath ?? f.guestPath])),
      future: _providers(),
      builder: (context, snap) {
        final ps = snap.data ?? List<ImageProvider?>.filled(files.length, null);
        final rings = [for (final f in files) _ringFor(f, state)];
        return files.length <= 3
            ? _ScatterStack(files: files, providers: ps, rings: rings)
            : _SwipeDeck(files: files, providers: ps, rings: rings);
      },
    );
    if (lives.isEmpty) return body();
    return ListenableBuilder(listenable: Listenable.merge(lives), builder: (_, __) => body());
  }
}

String _tagOf(BubbleFile f, int i) => 'photo-${identityHashCode(f.bytes ?? f.hostPath ?? f.guestPath)}-$i-${f.name}';

void _openAt(BuildContext context, List<BubbleFile> files, List<ImageProvider?> ps, int i) {
  final idx = <int>[for (var k = 0; k < ps.length; k++) if (ps[k] != null) k];
  if (!idx.contains(i)) return;
  openPhotoGallery(
    context,
    [for (final k in idx) ps[k]!],
    idx.indexOf(i),
    tags: [for (final k in idx) _tagOf(files[k], k)],
    names: [for (final k in idx) files[k].name],
  );
}

/// One rounded photo card with a soft shadow; placeholder until it loads.
class _PhotoCard extends StatelessWidget {
  final ImageProvider? provider;
  final String name;
  final String tag;
  final double width;
  final double height;
  final Widget? ring;
  final VoidCallback? onTap;
  const _PhotoCard({
    required this.provider,
    required this.name,
    required this.tag,
    required this.width,
    required this.height,
    this.ring,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(math.min(22, width * 0.12));
    final p = provider;
    Widget img = p == null
        ? _Placeholder(name: name, w: width, h: height)
        : Image(
            image: ResizeImage(p, width: (width * MediaQuery.devicePixelRatioOf(context) * 1.5).round()),
            width: width,
            height: height,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _Placeholder(name: name, w: width, h: height),
          );
    img = Hero(tag: tag, child: ClipRRect(borderRadius: r, child: img));
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Stack(
          children: [
            img,
            if (ring != null) Positioned(right: 8, bottom: 8, child: ring!),
          ],
        ),
      ),
    );
  }
}

/// Mixin: learns each provider's aspect ratio and rebuilds when it does.
mixin _AspectsState<T extends StatefulWidget> on State<T> {
  List<ImageProvider?> get aspectProviders;
  final _seen = <ImageProvider>{};

  double aspectOf(int i, {double fallback = 0.75}) {
    final p = aspectProviders[i];
    return p == null ? fallback : (_aspects[p] ?? fallback);
  }

  void learnAspects() {
    final cfg = createLocalImageConfiguration(context);
    for (final p in aspectProviders) {
      if (p == null || !_seen.add(p)) continue;
      _resolveAspect(p, cfg, (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    learnAspects();
  }
}

/// 2-3 photos tossed on the table: tilted, overlapping, newest on top.
class _ScatterStack extends StatefulWidget {
  final List<BubbleFile> files;
  final List<ImageProvider?> providers;
  final List<Widget?> rings;
  const _ScatterStack({required this.files, required this.providers, required this.rings});

  @override
  State<_ScatterStack> createState() => _ScatterStackState();
}

class _ScatterStackState extends State<_ScatterStack> with _AspectsState {
  @override
  List<ImageProvider?> get aspectProviders => widget.providers;

  @override
  void didUpdateWidget(covariant _ScatterStack old) {
    super.didUpdateWidget(old);
    learnAspects();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final n = widget.files.length;
      final W = math.min(c.maxWidth.isFinite ? c.maxWidth : 320.0, 330.0);
      final w = W * (n == 2 ? 0.56 : 0.44);
      double h(int i) => (w / aspectOf(i)).clamp(w * 0.62, w * 1.75);
      // [left, top, angle] per card, in paint order (last is on top).
      final List<(int, double, double, double)> spots;
      if (n == 2) {
        spots = [(0, 6, 4, -0.09), (1, W - w - 6, h(0) * 0.36 + 4, 0.06)];
      } else {
        spots = [
          (0, 4, h(1) * 0.16 + 6, -0.10),
          (2, W - w - 4, h(1) * 0.26 + 6, 0.09),
          (1, (W - w) / 2, 4, 0.0),
        ];
      }
      var height = 0.0;
      for (final s in spots) {
        height = math.max(height, s.$3 + h(s.$1));
      }
      return SizedBox(
        width: W,
        height: height + 14,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final s in spots)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: s.$2,
                top: s.$3,
                child: Transform.rotate(
                  angle: s.$4,
                  child: _PhotoCard(
                    provider: widget.providers[s.$1],
                    name: widget.files[s.$1].name,
                    tag: _tagOf(widget.files[s.$1], s.$1),
                    width: w,
                    height: h(s.$1),
                    ring: widget.rings[s.$1],
                    onTap: () => _openAt(context, widget.files, widget.providers, s.$1),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// 4+ photos: a small fanned deck. Swipe the top photo sideways to see the
/// next one; the round button beside it opens them all in a grid.
class _SwipeDeck extends StatefulWidget {
  final List<BubbleFile> files;
  final List<ImageProvider?> providers;
  final List<Widget?> rings;
  const _SwipeDeck({required this.files, required this.providers, required this.rings});

  @override
  State<_SwipeDeck> createState() => _SwipeDeckState();
}

class _SwipeDeckState extends State<_SwipeDeck> with _AspectsState, SingleTickerProviderStateMixin {
  static const _h = 220.0;
  late final _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  int _top = 0;
  double _dx = 0;
  double _from = 0;
  double _to = 0;

  @override
  List<ImageProvider?> get aspectProviders => widget.providers;

  @override
  void didUpdateWidget(covariant _SwipeDeck old) {
    super.didUpdateWidget(old);
    learnAspects();
  }

  @override
  void initState() {
    super.initState();
    _fly.addListener(() => setState(() => _dx = _from + (_to - _from) * Curves.easeOutCubic.transform(_fly.value)));
  }

  @override
  void dispose() {
    _fly.dispose();
    super.dispose();
  }

  int get _n => widget.files.length;
  double _w(int i) => (_h * aspectOf(i, fallback: 0.6)).clamp(_h * 0.46, _h * 0.95);

  Future<void> _release(DragEndDetails d) async {
    final v = d.primaryVelocity ?? 0;
    final out = _dx.abs() > 56 || v.abs() > 650;
    _from = _dx;
    _to = out ? (_dx + v * 0.05).sign * 260 : 0;
    if (_to == 0 && out) _to = 260;
    await _fly.forward(from: 0);
    if (!mounted) return;
    setState(() {
      if (out) _top = (_top + 1) % _n;
      _dx = 0;
    });
  }

  Widget _card(int i, {required double angle, required Offset shift, bool front = false}) => Transform.translate(
    offset: shift,
    child: Transform.rotate(
      angle: angle,
      child: _PhotoCard(
        provider: widget.providers[i],
        name: widget.files[i].name,
        tag: _tagOf(widget.files[i], i),
        width: _w(i),
        height: _h,
        ring: widget.rings[i],
        onTap: front ? () => _openAt(context, widget.files, widget.providers, i) : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final a = _top, b = (_top + 1) % _n, c = (_top + 2) % _n;
    final t = (_dx.abs() / 140).clamp(0.0, 1.0); // how far the top card is pulled
    final deck = SizedBox(
      width: 200,
      height: _h + 24,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          _card(c, angle: 0.11 - 0.04 * t, shift: Offset(22 - 6 * t, 6)),
          _card(b, angle: -0.10 + 0.10 * t, shift: Offset(-20 + 20 * t, 4 - 4 * t)),
          GestureDetector(
            onHorizontalDragUpdate: (d) => setState(() => _dx += d.delta.dx),
            onHorizontalDragEnd: _release,
            child: Opacity(
              opacity: (1 - (_dx.abs() - 120).clamp(0, 140) / 140).toDouble(),
              child: _card(a, angle: _dx / 900, shift: Offset(_dx, 0), front: true),
            ),
          ),
        ],
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        deck,
        const SizedBox(width: 14),
        _ExpandDisc(onTap: () => openPhotoGrid(context, widget.files, widget.providers)),
      ],
    );
  }
}

/// Round glass button with corner brackets: opens all photos in a grid.
class _ExpandDisc extends StatelessWidget {
  final VoidCallback onTap;
  const _ExpandDisc({required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Show all',
    child: GestureDetector(
      onTap: onTap,
      child: ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: AppColors.light ? 0.55 : 0.16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 0.8),
            ),
            child: Center(
              child: SizedBox.square(dimension: 20, child: CustomPaint(painter: _CornersPainter(AppColors.textPrimary))),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Two opposite corner brackets (top-left, bottom-right): "expand".
class _CornersPainter extends CustomPainter {
  final Color color;
  _CornersPainter(this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * 0.13
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = s.width, r = w * 0.18;
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.08, w * 0.5)
        ..lineTo(w * 0.08, w * 0.08 + r)
        ..quadraticBezierTo(w * 0.08, w * 0.08, w * 0.08 + r, w * 0.08)
        ..lineTo(w * 0.5, w * 0.08),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.92, w * 0.5)
        ..lineTo(w * 0.92, w * 0.92 - r)
        ..quadraticBezierTo(w * 0.92, w * 0.92, w * 0.92 - r, w * 0.92)
        ..lineTo(w * 0.5, w * 0.92),
      p,
    );
  }

  @override
  bool shouldRepaint(_CornersPainter old) => old.color != color;
}

/// All photos of a message in a two-column grid over the blurred chat.
Future<void> openPhotoGrid(BuildContext context, List<BubbleFile> files, List<ImageProvider?> providers) =>
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (ctx, anim, _) => Material(
          type: MaterialType.transparency,
          child: _PhotoGrid(anim: anim, files: files, providers: providers),
        ),
      ),
    );

class _PhotoGrid extends StatelessWidget {
  final Animation<double> anim;
  final List<BubbleFile> files;
  final List<ImageProvider?> providers;
  const _PhotoGrid({required this.anim, required this.files, required this.providers});

  @override
  Widget build(BuildContext context) {
    final fade = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
    final idx = <int>[for (var k = 0; k < providers.length; k++) if (providers[k] != null) k];
    String tag(int k) => 'grid-${_tagOf(files[k], k)}';
    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: fade,
            builder: (_, __) => BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 30 * fade.value, sigmaY: 30 * fade.value),
              child: Container(color: Colors.black.withValues(alpha: 0.35 * fade.value)),
            ),
          ),
        ),
        FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(fade),
            child: SafeArea(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 76, 16, 24),
                physics: const BouncingScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.56,
                ),
                itemCount: idx.length,
                itemBuilder: (context, j) {
                  final k = idx[j];
                  return LayoutBuilder(
                    builder: (context, c) => _PhotoCard(
                      provider: providers[k],
                      name: files[k].name,
                      tag: tag(k),
                      width: c.maxWidth,
                      height: c.maxHeight,
                      onTap: () => openPhotoGallery(
                        context,
                        [for (final i in idx) providers[i]!],
                        j,
                        tags: [for (final i in idx) tag(i)],
                        names: [for (final i in idx) files[i].name],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        SafeArea(
          child: FadeTransition(
            opacity: fade,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _GlassRoundButton(icon: Icons.close_rounded, tip: 'Close', onTap: () => Navigator.pop(context)),
            ),
          ),
        ),
      ],
    );
  }
}

/// 44 px frosted circle used on the photo grid and viewer.
class _GlassRoundButton extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _GlassRoundButton({required this.icon, required this.tip, required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: GestureDetector(
      onTap: onTap,
      child: ClipOval(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.2),
              border: Border.all(color: Colors.white.withValues(alpha: 0.28), width: 0.8),
            ),
            child: Icon(icon, size: 21, color: Colors.white),
          ),
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------------ viewer

/// Full-screen photo viewer over a blurred chat: rounded photo, close at top
/// left, share at top right, swipe sideways between photos, swipe down or
/// tap the dim area to close, pinch to zoom.
Future<void> openPhotoGallery(
  BuildContext context,
  List<ImageProvider> photos,
  int index, {
  required List<String> tags,
  List<String>? names,
}) => Navigator.of(context).push(
  PageRouteBuilder(
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, anim, _) => Material(
      type: MaterialType.transparency,
      child: _PhotoGallery(anim: anim, photos: photos, index: index, tags: tags, names: names),
    ),
  ),
);

class _PhotoGallery extends StatefulWidget {
  final Animation<double> anim;
  final List<ImageProvider> photos;
  final int index;
  final List<String> tags;
  final List<String>? names;
  const _PhotoGallery({required this.anim, required this.photos, required this.index, required this.tags, this.names});

  @override
  State<_PhotoGallery> createState() => _PhotoGalleryState();
}

class _PhotoGalleryState extends State<_PhotoGallery> {
  late final _pages = PageController(initialPage: widget.index);
  late int _at = widget.index;
  double _drag = 0;
  bool _zoomed = false;

  Future<void> _share() async {
    final p = widget.photos[_at];
    String? path;
    if (p is FileImage) {
      path = p.file.path;
    } else if (p is MemoryImage) {
      final dir = await getTemporaryDirectory();
      final name = widget.names?[_at] ?? 'photo.jpg';
      final f = File('${dir.path}/share_${DateTime.now().millisecondsSinceEpoch}_$name');
      await f.writeAsBytes(p.bytes);
      path = f.path;
    }
    if (path == null) return;
    await SharePlus.instance.share(ShareParams(files: [XFile(path)]));
  }

  Widget _circle(IconData icon, String tip, VoidCallback onTap) => _GlassRoundButton(icon: icon, tip: tip, onTap: onTap);

  @override
  Widget build(BuildContext context) {
    final fade = CurvedAnimation(parent: widget.anim, curve: Curves.easeOutCubic);
    final pull = (1 - (_drag.abs() / 400)).clamp(0.4, 1.0);
    return Stack(
      children: [
        // Blurred, dimmed chat behind.
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: AnimatedBuilder(
              animation: fade,
              builder: (_, __) => BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 28 * fade.value, sigmaY: 28 * fade.value),
                child: Container(color: Colors.black.withValues(alpha: 0.42 * fade.value * pull)),
              ),
            ),
          ),
        ),
        SafeArea(
          child: GestureDetector(
            onVerticalDragUpdate: _zoomed ? null : (d) => setState(() => _drag += d.delta.dy),
            onVerticalDragEnd: _zoomed
                ? null
                : (d) {
                    if (_drag.abs() > 110 || (d.primaryVelocity ?? 0).abs() > 900) {
                      Navigator.pop(context);
                    } else {
                      setState(() => _drag = 0);
                    }
                  },
            child: Transform.translate(
              offset: Offset(0, _drag),
              child: PageView.builder(
                controller: _pages,
                physics: _zoomed ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
                itemCount: widget.photos.length,
                onPageChanged: (i) => setState(() => _at = i),
                itemBuilder: (context, i) => _GalleryPage(
                  photo: widget.photos[i],
                  tag: widget.tags[i],
                  onZoom: (z) {
                    if (z != _zoomed) setState(() => _zoomed = z);
                  },
                  onTapOutside: () => Navigator.pop(context),
                ),
              ),
            ),
          ),
        ),
        // Close and share.
        SafeArea(
          child: FadeTransition(
            opacity: fade,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  _circle(Icons.close_rounded, 'Close', () => Navigator.pop(context)),
                  const Spacer(),
                  if (widget.photos.length > 1)
                    Text(
                      '${_at + 1} / ${widget.photos.length}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9)),
                    ),
                  const Spacer(),
                  _circle(Icons.ios_share_rounded, 'Share', _share),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GalleryPage extends StatefulWidget {
  final ImageProvider photo;
  final String tag;
  final ValueChanged<bool> onZoom;
  final VoidCallback onTapOutside;
  const _GalleryPage({required this.photo, required this.tag, required this.onZoom, required this.onTapOutside});

  @override
  State<_GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<_GalleryPage> {
  final _tc = TransformationController();
  double? _aspect;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _aspect = _aspects[widget.photo];
    if (_aspect == null) {
      _resolveAspect(widget.photo, createLocalImageConfiguration(context), (a) {
        if (mounted) setState(() => _aspect = a);
      });
    }
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final maxW = c.maxWidth - 40;
      final maxH = c.maxHeight - 150;
      final a = _aspect ?? 0.75;
      var w = maxW;
      var h = w / a;
      if (h > maxH) {
        h = maxH;
        w = h * a;
      }
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTapOutside,
        child: InteractiveViewer(
          transformationController: _tc,
          maxScale: 5,
          onInteractionEnd: (_) => widget.onZoom(_tc.value.getMaxScaleOnAxis() > 1.02),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 56, bottom: 24),
              child: GestureDetector(
                onTap: () {}, // taps on the photo don't close
                child: Hero(
                  tag: widget.tag,
                  child: Container(
                    width: w,
                    height: h,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 30, offset: const Offset(0, 10))],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Image(image: widget.photo, fit: BoxFit.cover, gaplessPlayback: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
