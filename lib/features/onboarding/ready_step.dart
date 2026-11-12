import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../services/foreground_service.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/cat_pet.dart';
import '../../services/native_bridge.dart';
import 'onboarding_ui.dart';

/// Last step: meet the cat, turn on "tell me when it is done" and put the
/// cat widget on the home screen. Both are optional; LET'S GO always works.
class ReadyStep extends StatefulWidget {
  final String name;
  final int step;
  final int steps;
  final VoidCallback onDone;
  const ReadyStep({super.key, required this.name, required this.step, required this.steps, required this.onDone});

  @override
  State<ReadyStep> createState() => _ReadyStepState();
}

class _ReadyStepState extends State<ReadyStep> with WidgetsBindingObserver {
  bool _notif = false;
  bool _widget = false;
  CatMood _mood = CatMood.work;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Permission.notification.isGranted.then((v) {
        if (mounted) setState(() => _notif = v);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Permission.notification.isGranted.then((v) {
      if (mounted) setState(() => _notif = v);
    }).catchError((_) {});
    NativeBridge.widgetCount().then((n) {
      if (mounted && n > 0) setState(() => _widget = true);
    });
  }

  Future<void> _askNotif() async {
    HapticFeedback.selectionClick();
    await NotifGate.markAsked();
    try {
      var r = await Permission.notification.request();
      // targetSdk 28: Android shows no popup, so open Mark's notification
      // settings and re-check when the user comes back.
      if (!r.isGranted) {
        await openAppSettings();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        r = await Permission.notification.status;
      }
      if (mounted) setState(() => _notif = r.isGranted);
    } catch (_) {}
  }

  Future<void> _addWidget() async {
    HapticFeedback.selectionClick();
    final ok = await NativeBridge.pinWidget();
    if (mounted) {
      setState(() {
        _widget = ok;
        _mood = CatMood.done;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    final first = widget.name.trim().split(RegExp(r'\s+')).first;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OnbHeading(title: 'Ready', question: first.isEmpty ? 'Meet your little helper.' : 'Meet your little helper, $first.'),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            GestureDetector(
              onTap: () => setState(() => _mood = CatMood.values[(_mood.index + 1) % CatMood.values.length]),
              child: CatPet(mood: _mood, size: 168),
            ),
            const SizedBox(height: 6),
            Text('She naps when Mark rests and dances when your task is done.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.4, color: fg.withValues(alpha: 0.7))),
            const SizedBox(height: 22),
            _Row(
              icon: Icons.notifications_active_outlined,
              label: 'Tell me when a task is done',
              done: _notif,
              onTap: _notif ? null : _askNotif,
            ),
            const SizedBox(height: 10),
            _Row(
              icon: Icons.widgets_outlined,
              label: 'Put the cat on my home screen',
              done: _widget,
              onTap: _widget ? null : _addWidget,
            ),
          ]),
        ),
      ),
      OnbCard(
        step: widget.step,
        steps: widget.steps,
        message: _notif && _widget ? 'All set, let\'s build something!' : 'You can change these later in Settings',
        enabled: true,
        label: "LET'S GO",
        onConfirm: widget.onDone,
      ),
    ]);
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool done;
  final VoidCallback? onTap;
  const _Row({required this.icon, required this.label, required this.done, this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: fg.withValues(alpha: done ? 0.16 : 0.07),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                style: TextStyle(fontFamily: kAppFontFamily, fontSize: 15, fontWeight: FontWeight.w700, color: fg)),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: done
                ? Icon(Icons.check_circle_rounded, key: const ValueKey(1), size: 22, color: fg)
                : Container(
                    key: const ValueKey(0),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(20)),
                    child: Text('Turn on',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.onAccent)),
                  ),
          ),
        ]),
      ),
    );
  }
}
