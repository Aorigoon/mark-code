import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/diagnostics/startup_diagnostics.dart';
import '../../services/bootstrap_service.dart';
import 'onboarding_flow.dart';
import 'onboarding_prefs.dart';

/// Shows the first-launch questions once, after sign-in.
class OnboardingGate extends StatefulWidget {
  final Widget child;
  const OnboardingGate({super.key, required this.child});

  @override
  State<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<OnboardingGate> {
  bool? _done;

  @override
  void initState() {
    super.initState();
    // Linux setup runs in the background while the questions are answered,
    // so the "Setting up Mark" screen is (mostly) never seen.
    if (BootstrapService.current == null) {
      BootstrapService.bootstrap().catchError((Object e, StackTrace s) {
        StartupDiagnostics.record(e, s);
        return Future<Never>.error(e);
      }).ignore();
    }
    OnboardingPrefs.instance.isDone().timeout(const Duration(seconds: 8)).then((v) {
      if (mounted) setState(() => _done = v);
    }, onError: (Object e, StackTrace s) {
      StartupDiagnostics.record(e, s);
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_done == null) return const StartupWait(stage: 'onboarding check');
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: _done!
          ? KeyedSubtree(key: const ValueKey('app'), child: widget.child)
          : OnboardingFlow(
              key: const ValueKey('onb'),
              suggestedName: FirebaseAuth.instance.currentUser?.displayName ?? '',
              onFinished: () => setState(() => _done = true),
            ),
    );
  }
}
