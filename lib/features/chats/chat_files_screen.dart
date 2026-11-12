import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../services/workspace_service.dart';
import 'chat_stats.dart';

/// Every file the agent created or edited in this chat, with a preview.
class ChatFilesScreen extends StatelessWidget {
  final String sessionId;
  const ChatFilesScreen({super.key, required this.sessionId});

  @override
  Widget build(BuildContext context) {
    final s = ChatStats.of(sessionId);
    final files = s.files;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background, title: const Text('All files')),
      body: files.isEmpty
          ? Center(
              child: Text('No files in this chat yet', style: TextStyle(color: AppColors.textTertiary, fontSize: 15)),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: files.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final f = files[i];
                final name = f.split('/').last;
                final isNew = s.created.contains(f);
                return Material(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => FilePreviewScreen(guestPath: f))),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: AppColors.surfaceHigher, borderRadius: BorderRadius.circular(12)),
                          child: Icon(_iconFor(name), size: 20, color: AppColors.textPrimary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5)),
                            const SizedBox(height: 2),
                            Text(f,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        Text(isNew ? 'Created' : 'Edited',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ]),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

IconData _iconFor(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'png' || 'jpg' || 'jpeg' || 'gif' || 'webp' || 'svg' => Icons.image_outlined,
    'html' || 'htm' => Icons.language_rounded,
    'css' => Icons.palette_outlined,
    'js' || 'ts' || 'jsx' || 'tsx' || 'dart' || 'py' || 'java' || 'kt' => Icons.code_rounded,
    'md' || 'txt' => Icons.description_outlined,
    'json' || 'yaml' || 'yml' || 'toml' => Icons.data_object_rounded,
    _ => Icons.insert_drive_file_outlined,
  };
}

/// Read-only preview of one workspace file (text or image).
class FilePreviewScreen extends StatelessWidget {
  final String guestPath;
  const FilePreviewScreen({super.key, required this.guestPath});

  static const _images = {'png', 'jpg', 'jpeg', 'gif', 'webp'};

  Future<Object> _load() async {
    final host = File(await WorkspaceService.hostPath(guestPath));
    if (!await host.exists()) return 'This file no longer exists.';
    final ext = guestPath.split('.').last.toLowerCase();
    if (_images.contains(ext)) return host;
    final len = await host.length();
    if (len > 512 * 1024) return 'File is too large to preview (${(len / 1024).round()} KB).';
    try {
      return await host.readAsString();
    } catch (_) {
      return 'Binary file, no preview.';
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Object>(
        future: _load(),
        builder: (context, snap) {
          final data = snap.data;
          return Scaffold(
            backgroundColor: AppColors.background,
            appBar: AppBar(
              backgroundColor: AppColors.background,
              title: Text(guestPath.split('/').last),
              actions: [
                if (data is String)
                  IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy_rounded, size: 20),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: data));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
                    },
                  ),
              ],
            ),
            body: data == null
                ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                : data is File
                    ? InteractiveViewer(child: Center(child: Image.file(data)))
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        scrollDirection: Axis.vertical,
                        child: SelectableText(data as String,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.45)),
                      ),
          );
        },
      );
}
