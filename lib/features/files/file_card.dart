import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mui_background.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/workspace_service.dart';
import '../deploy/deploy_sheet.dart';

/// Public folder downloads go to: Download/Mui on the phone.
const muiDownloadDir = '/storage/emulated/0/Download/Mark';

/// Copies a guest file into Download/Mui. Falls back to the system save
/// dialog when the folder cannot be written. Returns where it went.
Future<String?> downloadGuestFile(String guestPath, String name) async {
  final src = File(await WorkspaceService.hostPath(guestPath));
  try {
    if (Platform.isAndroid) {
      final st = await Permission.storage.status;
      if (!st.isGranted) await Permission.storage.request();
    }
    final dir = Directory(muiDownloadDir);
    await dir.create(recursive: true);
    var target = File('$muiDownloadDir/$name');
    var n = 1;
    while (await target.exists()) {
      final dot = name.lastIndexOf('.');
      final base = dot < 0 ? name : name.substring(0, dot);
      final ext = dot < 0 ? '' : name.substring(dot);
      target = File('$muiDownloadDir/$base ($n)$ext');
      n++;
    }
    await src.copy(target.path);
    return 'Download/Mark/${target.uri.pathSegments.last}';
  } catch (_) {
    final out = await FilePicker.saveFile(dialogTitle: 'Save file', fileName: name, bytes: await src.readAsBytes());
    return out == null ? null : 'the folder you chose';
  }
}

/// A file the agent handed over with `send_file`: a small solid pill (white in
/// light, black in dark) as wide as its name. Tap opens a full-page preview;
/// long press blurs the chat and lifts the pill with a Download button under it.
class AgentFileCard extends StatefulWidget {
  final String guestPath;
  final String name;
  final int? size;
  const AgentFileCard({super.key, required this.guestPath, required this.name, this.size});

  @override
  State<AgentFileCard> createState() => _AgentFileCardState();
}

class _AgentFileCardState extends State<AgentFileCard> {
  final _key = GlobalKey();

  bool get _isSite => widget.name.toLowerCase() == 'index.html';
  String get _ext {
    final i = widget.name.lastIndexOf('.');
    return i < 0 ? '' : widget.name.substring(i + 1).toLowerCase();
  }

  bool get _isImage => FileViewerPage.imageExts.contains(_ext);
  bool get _isVideo => FileViewerPage.videoExts.contains(_ext);

  Widget _face() => _isImage || _isVideo
      ? MediaPreview(guestPath: widget.guestPath, name: widget.name, video: _isVideo)
      : FilePill(name: widget.name);

  void _open() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, a, _) => FileViewerPage(guestPath: widget.guestPath, name: widget.name),
      transitionsBuilder: (_, a, _, child) {
        final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: t,
          child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(t), child: child),
        );
      },
    ));
  }

  Future<void> _hold() async {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    HapticFeedback.mediumImpact();
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final m = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final pick = await nav.push<String>(PageRouteBuilder(
      opaque: false,
      barrierDismissible: true,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, anim, _) => _FileHoldOverlay(anim: anim, rect: rect, face: _face(), isSite: _isSite),
    ));
    if (!mounted || pick == null) return;
    try {
      if (pick == 'download') {
        final where = await downloadGuestFile(widget.guestPath, widget.name);
        if (where != null) m.showSnackBar(SnackBar(content: Text('Saved to $where')));
      } else if (pick == 'deploy' && mounted) {
        final g = widget.guestPath;
        final dir = g.substring(0, g.lastIndexOf('/'));
        await showDeploySheet(context, guestDir: dir.isEmpty ? '/' : dir);
      }
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text('Could not finish: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
            child: GestureDetector(
              key: _key,
              onLongPress: _hold,
              onTap: _isImage || _isVideo ? _open : null,
              child: _isImage || _isVideo
                  ? MediaPreview(guestPath: widget.guestPath, name: widget.name, video: _isVideo)
                  : FilePill(name: widget.name, onTap: _open),
            ),
          ),
        ),
      );
}

/// The pill itself: file icon + name, solid white/black, hairline edge.
class FilePill extends StatelessWidget {
  final String name;
  final VoidCallback? onTap;
  const FilePill({super.key, required this.name, this.onTap});

  @override
  Widget build(BuildContext context) => SolidCard(
        radius: 30,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 26, 18),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.insert_drive_file_outlined, size: 22, color: AppColors.textPrimary),
            const SizedBox(width: 14),
            Flexible(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16.5, color: AppColors.textPrimary)),
            ),
          ]),
        ),
      );
}

class _FileHoldOverlay extends StatelessWidget {
  final Animation<double> anim;
  final Rect rect;
  final Widget face;
  final bool isSite;
  const _FileHoldOverlay({required this.anim, required this.rect, required this.face, required this.isSite});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final menuH = (isSite ? 2 : 1) * 70.0 + 12;
    var top = rect.top - 8;
    final limit = size.height - pad.bottom - 24 - menuH - rect.height;
    if (top > limit) top = limit;
    if (top < pad.top + 12) top = pad.top + 12;
    final light = AppColors.light;
    return AnimatedBuilder(
      animation: anim,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(anim.value);
        final y = lerpDouble(rect.top, top, t)!;
        Widget action(IconData icon, String label, String value, int i) => Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: Material(
                color: light ? Colors.white.withValues(alpha: 0.82) : const Color(0xFF1E1F24).withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(30),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pop(context, value),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 40, 18),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(icon, size: 23, color: AppColors.textPrimary),
                      const SizedBox(width: 16),
                      Text(label, style: TextStyle(fontSize: 18, color: AppColors.textPrimary)),
                    ]),
                  ),
                ),
              ),
            );
        return Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18 * t, sigmaY: 18 * t),
                child: ColoredBox(color: (light ? Colors.white : Colors.black).withValues(alpha: 0.28 * t)),
              ),
            ),
          ),
          Positioned(
            left: rect.left,
            top: y,
            width: rect.width,
            height: rect.height,
            child: IgnorePointer(
              child: Transform.scale(
                scale: 1 + 0.02 * t,
                child: Material(type: MaterialType.transparency, child: face),
              ),
            ),
          ),
          Positioned(
            left: rect.left,
            top: y + rect.height + 12,
            child: Opacity(
              opacity: t,
              child: Transform.scale(
                alignment: Alignment.topLeft,
                scale: 0.9 + 0.1 * t,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  action(Icons.download_rounded, 'Download', 'download', 0),
                  if (isSite) action(Icons.cloud_upload_outlined, 'Deploy to Cloudflare Pages', 'deploy', 1),
                ]),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

/// Full-page preview of a file the agent sent: app background, round close
/// and share buttons, and a solid card with the name on top. Images and text
/// show inside; anything else says "Preview unavailable".
class FileViewerPage extends StatelessWidget {
  final String guestPath;
  final String name;
  const FileViewerPage({super.key, required this.guestPath, required this.name});

  static const imageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};
  static const videoExts = {'mp4', 'mov', 'webm', 'mkv', 'm4v'};
  static const _binary = {
    'zip', 'apk', 'aab', 'jar', 'gz', 'tgz', 'tar', 'rar', '7z', 'pdf', 'mp3', 'mp4', 'mov', 'wav', 'ogg',
    'so', 'bin', 'exe', 'dex', 'ttf', 'otf', 'woff', 'woff2', 'ico', 'psd', 'docx', 'xlsx', 'pptx',
  };

  String get _ext {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  Future<Object?> _load() async {
    try {
      final f = File(await WorkspaceService.hostPath(guestPath));
      if (!await f.exists()) return null;
      if (imageExts.contains(_ext)) return f;
      if (videoExts.contains(_ext)) return _Video(f);
      if (_binary.contains(_ext) || await f.length() > 512 * 1024) return null;
      return utf8.decode(await f.readAsBytes());
    } catch (_) {
      return null;
    }
  }

  Future<void> _share(BuildContext context) async {
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(await WorkspaceService.hostPath(guestPath), name: name)]));
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not share: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    Widget round(IconData icon, VoidCallback onTap) => Material(
          color: (light ? Colors.white : Colors.black).withValues(alpha: light ? 0.55 : 0.45),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 50, height: 50, child: Icon(icon, size: 24, color: AppColors.textPrimary)),
          ),
        );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MuiBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: Column(children: [
              Row(children: [
                round(Icons.close_rounded, () => Navigator.pop(context)),
                const Spacer(),
                round(Icons.download_rounded, () async {
                  final m = ScaffoldMessenger.of(context);
                  try {
                    final where = await downloadGuestFile(guestPath, name);
                    if (where != null) m.showSnackBar(SnackBar(content: Text('Saved to $where')));
                  } catch (e) {
                    m.showSnackBar(SnackBar(content: Text('Could not save: $e')));
                  }
                }),
                const SizedBox(width: 10),
                round(Icons.share_outlined, () => _share(context)),
              ]),
              const SizedBox(height: 26),
              Expanded(
                child: SolidCard(
                  radius: 32,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 24, 26, 12),
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 17, color: AppColors.textPrimary)),
                    ),
                    Expanded(
                      child: FutureBuilder<Object?>(
                        future: _load(),
                        builder: (context, snap) {
                          if (snap.connectionState != ConnectionState.done) {
                            return const Center(
                                child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
                          }
                          final d = snap.data;
                          if (d is File) {
                            return InteractiveViewer(maxScale: 6, child: Center(child: Image.file(d)));
                          }
                          if (d is _Video) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                              child: _VideoPlayerView(file: d.file),
                            );
                          }
                          if (d is String) {
                            return SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(26, 4, 26, 26),
                              child: SelectableText(d,
                                  style: TextStyle(
                                      fontFamily: 'monospace', fontSize: 12.5, height: 1.5, color: AppColors.textPrimary)),
                            );
                          }
                          return _unavailable();
                        },
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _unavailable() => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.insert_drive_file_outlined, size: 54, color: AppColors.textPrimary),
            const SizedBox(height: 18),
            Text('Preview unavailable',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            const SizedBox(height: 12),
            Text(name, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: AppColors.textPrimary)),
            if (_ext.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(_ext.toUpperCase(), style: TextStyle(fontSize: 15, color: AppColors.textTertiary)),
            ],
            const SizedBox(height: 12),
            Text('This file type cannot be previewed here.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, color: AppColors.textPrimary)),
          ]),
        ),
      );
}


class _Video {
  final File file;
  const _Video(this.file);
}

/// Inline preview in the chat for a picture or video the agent sent: a wide,
/// short rounded card. Tap opens the full viewer, long press offers Download.
class MediaPreview extends StatefulWidget {
  final String guestPath;
  final String name;
  final bool video;
  const MediaPreview({super.key, required this.guestPath, required this.name, required this.video});

  @override
  State<MediaPreview> createState() => _MediaPreviewState();
}

class _MediaPreviewState extends State<MediaPreview> {
  File? _file;
  VideoPlayerController? _vc;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final f = File(await WorkspaceService.hostPath(widget.guestPath));
      if (!await f.exists()) throw 'missing';
      if (widget.video) {
        final c = VideoPlayerController.file(f);
        await c.initialize();
        await c.setVolume(0);
        await c.seekTo(Duration(milliseconds: (c.value.duration.inMilliseconds * 0.1).round()));
        if (!mounted) {
          await c.dispose();
          return;
        }
        _vc = c;
      }
      if (mounted) setState(() => _file = f);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _vc?.dispose();
    super.dispose();
  }

  String _dur(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return FilePill(name: widget.name);
    final w = MediaQuery.sizeOf(context).width * 0.78;
    Widget inner;
    if (_file == null) {
      inner = const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    } else if (widget.video && _vc != null) {
      final v = _vc!.value;
      inner = Stack(fit: StackFit.expand, children: [
        FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge,
            child: SizedBox(width: v.size.width, height: v.size.height, child: VideoPlayer(_vc!))),
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(10)),
            child: Text(_dur(v.duration), style: const TextStyle(color: Colors.white, fontSize: 12.5)),
          ),
        ),
      ]);
    } else {
      inner = Image.file(_file!, fit: BoxFit.cover, cacheWidth: 900);
    }
    return SolidCard(
      radius: 26,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          child: SizedBox(width: w, height: w * 9 / 16, child: inner),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 11, 18, 13),
          child: Row(children: [
            Icon(widget.video ? Icons.movie_outlined : Icons.image_outlined, size: 19, color: AppColors.textPrimary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(widget.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: AppColors.textPrimary)),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Simple player for the full viewer: tap to play or pause, drag the bar to seek.
class _VideoPlayerView extends StatefulWidget {
  final File file;
  const _VideoPlayerView({required this.file});

  @override
  State<_VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<_VideoPlayerView> {
  late final VideoPlayerController _c = VideoPlayerController.file(widget.file);
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _c.play();
    });
    _c.addListener(_tick);
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c.removeListener(_tick);
    _c.dispose();
    super.dispose();
  }

  String _t(Duration d) {
    final m = d.inMinutes, s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final v = _c.value;
    return Column(children: [
      Expanded(
        child: GestureDetector(
          onTap: () => v.isPlaying ? _c.pause() : _c.play(),
          child: Stack(alignment: Alignment.center, children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c)),
              ),
            ),
            AnimatedOpacity(
              opacity: v.isPlaying ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              child: Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 42),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      VideoProgressIndicator(_c, allowScrubbing: true, padding: const EdgeInsets.symmetric(vertical: 8)),
      Row(children: [
        Text(_t(v.position), style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        const Spacer(),
        Text(_t(v.duration), style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
      ]),
    ]);
  }
}
