import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/animated_mascot/mascot.dart';
import '../../../services/engine_selector.dart';
import '../../../services/opencode/opencode_server_manager.dart';
import '../../logs/logs_screen.dart';

/// Friendly inline card shown in the chat while the engine is being set up
/// ("Setting up Mui… downloading engine 42%"), or when it failed (Retry).
class EngineCard extends StatelessWidget {
  const EngineCard({super.key});

  @override
  Widget build(BuildContext context) {
    final server = EngineSupervisor.instance;
    return ListenableBuilder(
      listenable: server,
      builder: (context, _) {
        if (server.isRunning) return const SizedBox.shrink();
        final error = server.hasError;
        final progress = server.downloadProgress;
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: error ? AppColors.danger.withValues(alpha: 0.4) : AppColors.border, width: 0.8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Mascot(size: 34, state: error ? MascotState.error : MascotState.thinking),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(error ? 'Mark could not start' : 'Setting up Mark…',
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    error
                        ? server.statusLabel
                        : server.status == ServerStatus.stopped
                            ? 'Getting ready…'
                            : server.statusLabel,
                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                ]),
              ),
            ]),
            if (!error) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  color: AppColors.accent,
                  backgroundColor: AppColors.surfaceHigh,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                  server.isMark
                      ? 'Mark Engine is starting inside the app. Your message will be sent when it is ready.'
                      : 'First setup downloads the engine (about 60 MB). Your message will be sent when it is ready.',
                  style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
            ] else ...[
              const SizedBox(height: 12),
              Row(children: [
                FilledButton.icon(
                  onPressed: server.isBusy ? null : server.start,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LogsScreen())),
                  child: const Text('View logs'),
                ),
              ]),
            ],
          ]),
        );
      },
    );
  }
}
