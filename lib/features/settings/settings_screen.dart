import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../media/media_generation_screen.dart';
import '../tools/tools_screen.dart';
import '../secrets/secrets_screen.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/engine_selector.dart';
import '../../services/profile_store.dart';
import '../auth/auth_service.dart';
import '../automations/automations_screen.dart';
import '../home_widgets/widgets_screen.dart';
import '../connectors/connectors_screen.dart';
import '../shell/terminal_host.dart';
import '../skills/skills_screen.dart';
import '../schedule/schedule_screen.dart';
import '../schedule/safety_alarms_screen.dart';
import '../servers/servers_screen.dart';
import 'pages/agents_screen.dart';
import '../system_monitor/system_monitor_screen.dart';
import 'about_screen.dart';
import 'pages/memory_screen.dart';
import 'pages/models_screen.dart';
import 'pages/server_screen.dart';
import 'pages/theme_settings_screen.dart';
import 'profile_screen.dart';
import 'providers/providers_screen.dart';

/// Settings in the Manus style: profile card, then grouped rows that each
/// open their own page.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  void _push(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final server = EngineSupervisor.instance;
    return MuiPage(
      title: 'Settings',
      children: [
        SettingsGroup(
          solid: true,
          children: [
            SettingsRow(
              icon: Icons.person_outline_rounded,
              label: 'Profile',
              onTap: () => _push(context, const ProfileScreen()),
            ),
            SettingsRow(
              icon: Icons.hub_outlined,
              label: 'Providers',
              onTap: () => _push(context, const ProvidersScreen()),
            ),
            SettingsRow(
              icon: Icons.memory_rounded,
              label: 'Models',
              onTap: () => _push(context, const ModelsScreen()),
            ),
            SettingsRow(
              icon: Icons.lock_outline_rounded,
              label: 'Secrets',
              onTap: () => _push(context, const SecretsScreen()),
            ),
            SettingsRow(
              icon: Icons.account_circle_outlined,
              label: 'Accounts',
              onTap: () => _push(context, const ConnectorsScreen()),
            ),
          ],
        ),
        SettingsGroup(
          solid: true,
          children: [
            SettingsRow(
              icon: Icons.smart_toy_outlined,
              label: 'Agents',
              onTap: () => _push(context, const AgentsScreen()),
            ),
            SettingsRow(
              icon: Icons.auto_awesome_outlined,
              label: 'Skills',
              onTap: () => _push(context, const SkillsScreen()),
            ),
            SettingsRow(
              icon: Icons.handyman_outlined,
              label: 'Tools',
              onTap: () => _push(context, const ToolsScreen()),
            ),
            SettingsRow(
              icon: Icons.movie_filter_outlined,
              label: 'Media generation',
              onTap: () => _push(context, const MediaGenerationScreen()),
            ),
          ],
        ),
        SettingsGroup(
          solid: true,
          children: [
            SettingsRow(
              icon: Icons.account_tree_outlined,
              label: 'Automations',
              onTap: () => _push(context, const AutomationsScreen()),
            ),
            SettingsRow(
              icon: Icons.schedule_rounded,
              label: 'Scheduled tasks',
              onTap: () => _push(context, const ScheduleScreen()),
            ),
            SettingsRow(
              icon: Icons.alarm_rounded,
              label: 'Safety alarms',
              onTap: () => _push(context, const SafetyAlarmsScreen()),
            ),
            SettingsRow(
              icon: Icons.dns_outlined,
              label: 'Servers',
              onTap: () => _push(context, const ServersScreen()),
            ),
            SettingsRow(
              icon: Icons.psychology_outlined,
              label: 'Memory',
              onTap: () => _push(context, const MemoryScreen()),
            ),
          ],
        ),
        SettingsGroup(
          solid: true,
          children: [
            SettingsRow(
              icon: Icons.terminal_rounded,
              label: 'Terminal',
              onTap: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                TerminalHost.instance.open(fromSettings: true);
              },
            ),
            SettingsRow(
              icon: Icons.monitor_heart_outlined,
              label: 'System monitor',
              onTap: () => _push(context, const SystemMonitorScreen()),
            ),
            ListenableBuilder(
              listenable: server,
              builder: (context, _) => SettingsRow(
                icon: Icons.dns_rounded,
                label: 'Server & logs',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    StatusDot(color: serverColor(server)),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
                onTap: () => _push(context, const ServerScreen()),
              ),
            ),
          ],
        ),
        SettingsGroup(
          solid: true,
          children: [
            ValueListenableBuilder<ThemeMode>(
              valueListenable: ThemeController.instance,
              builder: (context, mode, _) => SettingsRow(
                icon: Icons.contrast_rounded,
                label: 'Appearance',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      switch (mode) {
                        ThemeMode.light => 'Light',
                        ThemeMode.dark => 'Dark',
                        _ => 'System',
                      },
                      style: TextStyle(
                        fontSize: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
                onTap: () => showAppearanceSheet(context),
              ),
            ),
            SettingsRow(
              icon: Icons.format_paint_outlined,
              label: 'Theme settings',
              onTap: () => _push(context, const ThemeSettingsScreen()),
            ),
            SettingsRow(
              icon: Icons.widgets_outlined,
              label: 'Widgets',
              onTap: () => _push(context, const WidgetsScreen()),
            ),
            SettingsRow(
              icon: Icons.info_outline_rounded,
              label: 'About',
              onTap: () => _push(context, const AboutScreen()),
            ),
          ],
        ),
        const _SignOutButton(),
        const _VersionLabel(),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Settings ke neeche asal app version — pehle "Mark 1.42.1" hardcoded
/// tha (purani mark-app se), is liye naya APK bhi purana version dikhata
/// tha. Ab pubspec se aata hai, har release par khud update hota hai.
class _VersionLabel extends StatelessWidget {
  const _VersionLabel();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (context, snap) {
          final info = snap.data;
          final label = info == null
              ? 'Mark'
              : 'Mark ${info.version} (${info.buildNumber})';
          return Text(
            label,
            style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
          );
        },
      ),
    );
  }
}

/// Full-width "Sign out" at the bottom of Settings, asks first.
class _SignOutButton extends StatelessWidget {
  const _SignOutButton();

  Future<void> _signOut(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your chats, projects and Linux files stay on this phone. Sign in again to keep using Mark.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Sign out',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await AuthService.instance.signOut();
  }

  @override
  Widget build(BuildContext context) => Padding(
    // Narrower than the cards above, centred, on glass.
    padding: const EdgeInsets.fromLTRB(56, 4, 56, 18),
    child: GlassCard(
      onTap: () => _signOut(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.logout_rounded, size: 21, color: AppColors.textPrimary),
            const SizedBox(width: 10),
            Text(
              'Sign out',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Rounded-square avatar: the user's photo when set, else the initial.
class ProfileAvatar extends StatelessWidget {
  final double size;
  final String name;

  /// Round everywhere; rounded square only on the Profile page.
  final bool square;
  const ProfileAvatar({
    super.key,
    required this.size,
    required this.name,
    this.square = false,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? 'U' : name.trim()[0].toUpperCase();
    final radius = BorderRadius.circular(square ? size * 0.3 : size / 2);
    return ValueListenableBuilder<String?>(
      valueListenable: ProfileStore.instance.avatar,
      builder: (context, path, _) {
        if (path != null) {
          return ClipRRect(
            borderRadius: radius,
            child: Image.file(
              File(path),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              gaplessPlayback: true,
            ),
          );
        }
        return Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: const Color(0xFF6A9F3A),
          ),
          child: Text(
            initial,
            style: TextStyle(
              fontSize: size * 0.42,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
        );
      },
    );
  }
}

/// System / Light / Dark picker.
Future<void> showAppearanceSheet(BuildContext context) => showMuiSheet<void>(
  context,
  maxHeightFactor: 0.5,
  builder: (ctx) => ValueListenableBuilder<ThemeMode>(
    valueListenable: ThemeController.instance,
    builder: (ctx, mode, _) {
      Widget row(ThemeMode m, IconData icon, String label) => SheetRow(
        leading: Icon(icon, size: 22, color: AppColors.textPrimary),
        title: label,
        selected: mode == m,
        trailing: mode == m
            ? Icon(Icons.check_rounded, color: AppColors.textPrimary)
            : null,
        onTap: () {
          ThemeController.instance.set(m);
          Navigator.pop(ctx);
        },
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetLabel('Appearance'),
              SheetCard(
                children: [
                  row(
                    ThemeMode.system,
                    Icons.brightness_auto_outlined,
                    'System',
                  ),
                  row(ThemeMode.light, Icons.light_mode_outlined, 'Light'),
                  row(ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
                ],
              ),
            ],
          ),
        ),
      );
    },
  ),
);
