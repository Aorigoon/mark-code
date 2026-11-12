part of 'composer.dart';

// Attachment thumbnails and file chips shown in the composer.

/// Composer preview of one attachment: an image thumbnail, a dark video tile
/// or a file chip. While it loads it is dimmed under a ring with "37%"; on
/// failure it shows "Failed" with Retry. The × removes it.
class _AttachmentThumb extends StatelessWidget {
  final Attachment attachment;
  final VoidCallback onRemove;
  const _AttachmentThumb({required this.attachment, required this.onRemove});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: attachment, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final a = attachment;
    final tag = 'att-${identityHashCode(a)}';
    final isChip = !a.isImage && !a.isVideo;
    final provider = a.isImage
        ? (a.bytes != null ? MemoryImage(a.bytes!) : (a.hostPath != null ? FileImage(File(a.hostPath!)) : null))
        : null;
    final Widget base;
    if (a.isVideo) {
      base = VideoTile(name: a.name, width: 64, height: 64, duration: a.duration, showPlay: !a.isLoading);
    } else if (provider != null) {
      base = GestureDetector(
        onTap: a.isReady ? () => openImageViewer(context, provider as ImageProvider, tag) : null,
        child: Hero(
          tag: tag,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image(image: provider as ImageProvider, width: 64, height: 64, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        ),
      );
    } else if (a.isImage) {
      base = Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(color: AppColors.surfaceHigher, borderRadius: BorderRadius.circular(14)),
        child: Icon(Icons.image_outlined, size: 22, color: AppColors.textTertiary),
      );
    } else {
      base = _FileChipTile(attachment: a);
    }
    Widget body = base;
    if (a.isLoading || a.isFailed) {
      body = SizedBox(
        width: isChip ? null : 64,
        height: 64,
        child: Stack(children: [
          isChip ? base : Positioned.fill(child: base),
          if (!isChip)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: a.isLoading ? ProgressOverlay(progress: a.progress) : _FailedCover(onRetry: a.canRetry ? a.retry : null),
              ),
            ),
        ]),
      );
    }
    return Semantics(
      label: a.isLoading
          ? '${a.name}, ${a.progress == null ? 'loading' : '${(a.progress! * 100).round()}%'}'
          : (a.isFailed ? '${a.name}, failed' : a.name),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          body,
          Positioned(
            right: -4,
            top: -4,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: Colors.black87,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white24),
                ),
                child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dimmed cover with "Failed" and a Retry tap, over a thumbnail.
class _FailedCover extends StatelessWidget {
  final VoidCallback? onRetry;
  const _FailedCover({this.onRetry});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onRetry,
        child: Container(
          color: Colors.black.withValues(alpha: 0.62),
          alignment: Alignment.center,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(onRetry == null ? Icons.error_outline_rounded : Icons.refresh_rounded, size: 18, color: Colors.white),
            const SizedBox(height: 2),
            Text(onRetry == null ? 'Failed' : 'Retry',
                style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

/// A non-media attachment in the composer: icon, name, then size, progress
/// ("Importing 37%") or "Failed · Retry".
class _FileChipTile extends StatelessWidget {
  final Attachment attachment;
  const _FileChipTile({required this.attachment});

  @override
  Widget build(BuildContext context) {
    final a = attachment;
    final ext = a.name.contains('.') ? a.name.split('.').last.toUpperCase() : 'File';
    final p = a.progress;
    return Container(
      height: 64,
      constraints: const BoxConstraints(maxWidth: 190, minWidth: 140),
      padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigher,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: a.isLoading ? Colors.black.withValues(alpha: 0.45) : AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: Alignment.center,
          child: a.isLoading
              ? SizedBox(
                  width: 34,
                  height: 34,
                  child: Stack(alignment: Alignment.center, children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: p,
                        strokeWidth: 2.2,
                        strokeCap: StrokeCap.round,
                        color: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.2),
                      ),
                    ),
                    if (p != null)
                      Text('${(p * 100).round()}%',
                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: Colors.white, height: 1)),
                  ]),
                )
              : Icon(a.isFailed ? Icons.error_outline_rounded : fileIconFor(a.name, a.mime),
                  size: 20, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
            const SizedBox(height: 2),
            if (a.isFailed)
              GestureDetector(
                onTap: a.canRetry ? a.retry : null,
                child: Text(a.canRetry ? 'Failed · Retry' : 'Failed',
                    style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
              )
            else
              Text(
                a.isLoading
                    ? (a.size == null ? 'Copying…' : 'Copying · ${formatBytes(a.size)}')
                    : [ext, if (a.size != null) formatBytes(a.size), if (a.guestPath != null) 'workspace'].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
              ),
          ]),
        ),
      ]),
    );
  }
}
