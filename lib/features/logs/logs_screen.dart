import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/log_hub.dart';
import 'log_view.dart';

/// Tabs: OpenCode server log, dev servers, builds.
/// Dev/build tabs mirror completed agent `bash` calls that look like dev
/// servers or builds (see AgentController._mirrorToolLogs).
class LogsScreen extends StatelessWidget {
  const LogsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final hub = LogHub.instance;
    return DefaultTabController(
      length: 3,
      child: MuiPage(
        title: 'Logs',
        body: Column(children: [
          TabBar(
            dividerColor: AppColors.ink.withValues(alpha: 0.08),
            indicatorColor: AppColors.textPrimary,
            labelColor: AppColors.textPrimary,
            unselectedLabelColor: AppColors.textTertiary,
            tabs: const [Tab(text: 'Server'), Tab(text: 'Dev servers'), Tab(text: 'Builds')],
          ),
          Expanded(
            child: TabBarView(children: [
              LogView(buffer: hub.server),
              LogView(buffer: hub.dev),
              LogView(buffer: hub.build),
            ]),
          ),
        ]),
      ),
    );
  }
}
