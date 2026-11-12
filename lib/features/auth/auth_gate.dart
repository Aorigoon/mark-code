import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/bootstrap_service.dart';
import '../../core/diagnostics/startup_diagnostics.dart';
import 'auth_service.dart';
import 'login_screen.dart';

/// Shows the login until the user signs in. The Linux environment starts
/// setting up underneath right away, so it is (nearly) ready after sign-in.
class AuthGate extends StatefulWidget {
  final Widget child;
  const AuthGate({super.key, required this.child});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _auth = AuthService.instance;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_changed);
    _auth.init();
    unawaited(BootstrapService.bootstrap().then((_) {}, onError: (_) {}));
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _auth.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_auth.ready) return const StartupWait(stage: 'sign-in check');
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: _auth.signedIn ? KeyedSubtree(key: const ValueKey('app'), child: widget.child) : const LoginScreen(),
    );
  }
}
