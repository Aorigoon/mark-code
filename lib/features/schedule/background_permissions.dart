import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../services/foreground_service.dart';
import '../../services/native_bridge.dart';
import 'schedule_store.dart';

/// Vendors whose battery savers kill background apps unless autostart is on.
const _autostartVendors = [
  'xiaomi',
  'redmi',
  'poco',
  'oppo',
  'realme',
  'oneplus',
  'vivo',
  'iqoo',
  'huawei',
  'honor',
  'letv',
];

/// Current state of everything scheduled tasks need to run while Mark is closed.
class BackgroundStatus {
  final bool batteryUnrestricted;
  final bool exactAlarms;
  final bool notifications;
  final bool autostartVendor;

  /// Android has no API to read the vendor autostart switch, so it counts as
  /// done once the user opened its settings from the Allow button.
  final bool autostartDone;
  const BackgroundStatus(
    this.batteryUnrestricted,
    this.exactAlarms,
    this.notifications,
    this.autostartVendor, [
    this.autostartDone = false,
  ]);

  bool get autostartOk => !autostartVendor || autostartDone;
  bool get allGood => batteryUnrestricted && exactAlarms && notifications;

  /// Everything Schedules asks for before it shows the list.
  bool get ready => allGood && autostartOk;

  static const kAutostartDone = 'mui.schedule.autostartDone';

  /// Tests: a fixed status instead of the platform's.
  static BackgroundStatus? debugOverride;

  static Future<BackgroundStatus> read() async {
    if (debugOverride != null) return debugOverride!;
    final maker = (await NativeBridge.manufacturer()).toLowerCase();
    bool notif;
    try {
      notif = await Permission.notification.isGranted;
    } catch (_) {
      notif = true;
    }
    final prefs = await SharedPreferences.getInstance();
    return BackgroundStatus(
      await NativeBridge.isIgnoringBattery(),
      await NativeBridge.canScheduleExact(),
      notif,
      _autostartVendors.any(maker.contains),
      prefs.getBool(kAutostartDone) ?? false,
    );
  }
}

/// Shown once when the first scheduled task is created (and from Schedule):
/// explains why, then asks for battery, exact alarms, notifications, autostart.
Future<void> showBackgroundPermissionsSheet(BuildContext context, {bool onlyOnce = false}) async {
  final prefs = await SharedPreferences.getInstance();
  if (onlyOnce && (prefs.getBool(ScheduleStore.kBatteryAsked) ?? false)) return;
  await prefs.setBool(ScheduleStore.kBatteryAsked, true);
  if (!context.mounted) return;
  await showMuiSheet<void>(context, maxHeightFactor: 0.85, builder: (_) => const _PermissionsSheet());
}

class _PermissionsSheet extends StatelessWidget {
  const _PermissionsSheet();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Run tasks while Mark is closed',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 8),
          Text(
            'Scheduled tasks start Linux and the agent in the background at the time you pick. '
            'Android stops apps it thinks are idle, so Mark needs to be allowed to run in the background '
            'and to wake up on time. Mark only runs when a task is due, then stops again.',
            style: TextStyle(fontSize: 14.5, height: 1.4, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          const BackgroundPermissionsCard(showHeader: false),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ],
      ),
    ),
  );
}

/// Tidy card with one row per background permission: an icon, the name, its
/// status and an Allow button (a check once granted). Glass on settings
/// pages, a grey card inside sheets. Re-reads when the app comes back from
/// a system settings screen.
class BackgroundPermissionsCard extends StatefulWidget {
  final bool showHeader;
  final ValueChanged<BackgroundStatus>? onChanged;

  /// Header title and line; defaults suit Settings.
  final String title;
  final String subtitle;
  const BackgroundPermissionsCard({
    super.key,
    this.showHeader = true,
    this.onChanged,
    this.title = 'Run in the background',
    this.subtitle = 'So tasks run while Mark is closed',
  });

  @override
  State<BackgroundPermissionsCard> createState() => _BackgroundPermissionsCardState();
}

class _BackgroundPermissionsCardState extends State<BackgroundPermissionsCard> with WidgetsBindingObserver {
  BackgroundStatus? _st;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from a system settings screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    BackgroundStatus s;
    try {
      s = await BackgroundStatus.read();
    } catch (_) {
      // No native side (tests, odd devices): show the rows with Allow.
      s = const BackgroundStatus(false, false, false, false);
    }
    if (!mounted) return;
    setState(() => _st = s);
    widget.onChanged?.call(s);
  }

  Future<void> _battery() async {
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
    await _refresh();
  }

  Future<void> _exact() async {
    try {
      await NativeBridge.requestExactAlarm();
    } catch (_) {}
    await _refresh();
  }

  Future<void> _notifications() async {
    await NotifGate.markAsked();
    try {
      final r = await Permission.notification.request();
      if (r.isPermanentlyDenied) await openAppSettings();
    } catch (_) {}
    await _refresh();
  }

  Future<void> _autostart() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    bool opened = false;
    try {
      opened = await NativeBridge.openAutostart();
    } catch (_) {}
    try {
      (await SharedPreferences.getInstance()).setBool(BackgroundStatus.kAutostartDone, true);
    } catch (_) {}
    await _refresh();
    if (!opened) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Find "Autostart" or "Background activity" in the app settings and turn it on.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _st;
    final glass = GlassScope.of(context);
    final divider = Divider(height: 1, indent: 66, endIndent: 16, color: AppColors.ink.withValues(alpha: 0.07));
    final Widget body;
    if (st == null) {
      body = const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.showHeader) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 3),
                        Text(widget.subtitle, style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.ink.withValues(alpha: 0.07)),
          ],
          _PermissionRow(
            icon: Icons.battery_charging_full_rounded,
            title: 'Battery optimization',
            status: st.batteryUnrestricted ? 'Unrestricted' : 'Restricted, Android may stop tasks',
            ok: st.batteryUnrestricted,
            onAllow: _battery,
          ),
          divider,
          _PermissionRow(
            icon: Icons.restart_alt_rounded,
            title: 'Autostart',
            status: !st.autostartVendor
                ? 'Not needed on this phone'
                : (st.autostartDone ? 'Opened, keep it switched on' : 'Turn on in system settings'),
            ok: st.autostartOk,
            okIcon: st.autostartVendor ? Icons.check_rounded : Icons.remove_rounded,
            onAllow: _autostart,
          ),
          divider,
          _PermissionRow(
            icon: Icons.alarm_rounded,
            title: 'Exact alarms',
            status: st.exactAlarms ? 'Allowed, tasks start on time' : 'Off, tasks may start late',
            ok: st.exactAlarms,
            onAllow: _exact,
          ),
          divider,
          _PermissionRow(
            icon: Icons.notifications_none_rounded,
            title: 'Notifications',
            status: st.notifications ? 'Allowed, results arrive here' : 'Off, you will not see results',
            ok: st.notifications,
            onAllow: _notifications,
          ),
        ],
      );
    }
    if (glass) return GlassCard(child: body);
    return SheetCard(children: [body]);
  }
}


class _PermissionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String status;
  final bool ok;
  final IconData okIcon;
  final VoidCallback onAllow;
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.status,
    required this.ok,
    required this.onAllow,
    this.okIcon = Icons.check_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final light = AppColors.light;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.ink.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: AppColors.textPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    color: ok ? AppColors.textTertiary : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (ok)
            SizedBox(
              width: 72,
              child: Center(child: Icon(okIcon, size: 21, color: AppColors.textSecondary)),
            )
          else
            Material(
              color: light ? const Color(0xFF141416) : const Color(0xFFF4F4F6),
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onAllow,
                child: Container(
                  width: 72,
                  height: 34,
                  alignment: Alignment.center,
                  child: Text(
                    'Allow',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: light ? Colors.white : const Color(0xFF111114),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
