import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/settings_ui.dart';
import '../../../services/opencode/opencode_server_manager.dart';
import '../../../services/engine_selector.dart';
import '../../agent/state/agent_controller.dart';
import '../../agent/widgets/text_prompt_dialog.dart';
import '../../logs/logs_screen.dart';

Color serverColor(EngineSupervisor s) => s.isRunning
    ? AppColors.success
    : s.hasError
    ? AppColors.danger
    : s.isBusy
    ? AppColors.warning
    : AppColors.textTertiary;

/// Engine status, controls and logs.
class ServerScreen extends StatelessWidget {
  const ServerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final server = EngineSupervisor.instance;
    final agent = AgentController.instance;
    return MuiPage(
      title: 'Server & logs',
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([server, agent.settings]),
          builder: (context, _) {
            final progress = server.downloadProgress;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: GlassCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            StatusDot(color: serverColor(server), size: 10),
                            const SizedBox(width: 10),
                            const Text('Mark engine', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SegmentedButton<EngineChoice>(
                          segments: const [
                            ButtonSegment(value: EngineChoice.mark, label: Text('Mark Engine')),
                            ButtonSegment(value: EngineChoice.openCode, label: Text('OpenCode')),
                          ],
                          selected: {server.choice},
                          // Mark Engine ki key Secrets me lagti hai:
                          // OPENROUTER_API_KEY naam se.
                          onSelectionChanged: server.isBusy
                              ? null
                              : (s) => server.setChoice(s.first),
                        ),
                        const SizedBox(height: 8),
                        Text(server.statusLabel, style: TextStyle(color: AppColors.textSecondary)),
                        const SizedBox(height: 2),
                        Text(
                          '${OpenCodeServerManager.host}:${OpenCodeServerManager.port}',
                          style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
                        ),
                        if (server.isBusy) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            value: progress,
                            color: AppColors.textPrimary,
                            backgroundColor: AppColors.ink.withValues(alpha: 0.10),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (!server.isRunning)
                              FilledButton.icon(
                                onPressed: server.isBusy ? null : server.start,
                                icon: Icon(
                                  server.hasError ? Icons.refresh_rounded : Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: Text(server.hasError ? 'Retry' : 'Start'),
                              ),
                            if (server.isRunning) ...[
                              FilledButton.tonal(onPressed: server.restart, child: const Text('Restart')),
                              OutlinedButton(onPressed: server.stop, child: const Text('Stop')),
                            ],
                            OutlinedButton(
                              onPressed: server.isBusy ? null : server.reinstall,
                              child: const Text('Reinstall engine'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SettingsGroup(
                  children: [
                    SettingsRow(
                      icon: Icons.receipt_long_outlined,
                      label: 'Logs',
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LogsScreen())),
                    ),
                    SettingsRow(
                      icon: Icons.link_rounded,
                      label: 'Server URL',
                      value: agent.settings.baseUrl.replaceFirst('http://', ''),
                      onTap: () async {
                        final v = await showTextPromptDialog(
                          context,
                          title: 'Engine URL',
                          initial: agent.settings.baseUrl,
                        );
                        if (v != null) await agent.setBaseUrl(v);
                      },
                    ),
                    SettingsRow(
                      icon: Icons.play_circle_outline_rounded,
                      label: 'Start engine when Mark opens',
                      trailing: Switch(value: agent.settings.autoStart, onChanged: agent.settings.setAutoStart),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
