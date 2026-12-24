import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/animated_mascot/mascot.dart';
import '../../core/widgets/mui_background.dart';
import '../../services/bootstrap_service.dart';

/// First-launch progress screen while proot + the Ubuntu rootfs are prepared.
class BootstrapGate extends StatefulWidget {
  final Widget child;
  const BootstrapGate({super.key, required this.child});

  @override
  State<BootstrapGate> createState() => _BootstrapGateState();
}

class _BootstrapGateState extends State<BootstrapGate> {
  // The proot/rootfs bootstrap is Android-only. On desktop the host is
  // already Linux, so open straight on the main screen.
  bool _ready = BootstrapService.current != null || kIsWeb || !Platform.isAndroid;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!_ready) _run();
  }

  Future<void> _run() async {
    setState(() => _error = null);
    try {
      await BootstrapService.bootstrap();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    return Scaffold(
      body: MuiBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Mascot(size: 112, state: _error == null ? MascotState.thinking : MascotState.error),
                const SizedBox(height: 28),
                Text(_error == null ? 'Setting up Mark' : 'Setup failed',
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
                const SizedBox(height: 10),
                if (_error == null) ...[
                  ValueListenableBuilder<String>(
                    valueListenable: BootstrapService.status,
                    builder: (_, s, _) => Text(s,
                        textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary, fontSize: 15)),
                  ),
                  const SizedBox(height: 24),
                  ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(4)),
                    child: LinearProgressIndicator(minHeight: 4, color: AppColors.accent, backgroundColor: AppColors.surfaceHigh),
                  ),
                  const SizedBox(height: 14),
                  Text('Preparing your Linux workspace. This happens only once and takes about a minute.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.textTertiary, fontSize: 13)),
                ] else ...[
                  Text(_error!,
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                  const SizedBox(height: 20),
                  FilledButton.icon(onPressed: _run, icon: const Icon(Icons.refresh_rounded), label: const Text('Retry')),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
