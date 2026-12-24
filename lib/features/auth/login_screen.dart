import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/mark_logo.dart';
import '../../core/widgets/mui_background.dart';
import '../../services/profile_store.dart';
import '../settings/about_screen.dart' show LegalDocScreen;
import 'auth_service.dart';

/// Sign-in: black at the top melting into the app's colours, the Mark
/// wordmark, and a glass panel with Continue with Google / GitHub.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();
  String? _busy; // 'google' | 'github'
  String? _error;

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  Future<void> _go(String which) async {
    if (_busy != null) return;
    setState(() {
      _busy = which;
      _error = null;
    });
    try {
      final user = which == 'google'
          ? await AuthService.instance.signInWithGoogle()
          : await AuthService.instance.signInWithGithub();
      final name = user?.displayName?.trim() ?? '';
      if (name.isNotEmpty && ProfileStore.instance.value.trim().isEmpty) {
        await ProfileStore.instance.setName(name.split(' ').first);
      }
    } on AuthCancelled {
      // closed the sheet: nothing to say
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _openDoc(String title, String name) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => LegalDocScreen(title: title, asset: 'assets/legal/$name.md'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final base = TextStyle(fontFamily: kAppFontFamily, color: AppColors.textPrimary, decoration: TextDecoration.none);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // The app's own colourful background.
          const MuiBackground(child: SizedBox.expand()),
          AnimatedBuilder(
            animation: _in,
            builder: (context, child) {
              final t = Curves.easeOutCubic.transform(_in.value);
              return Opacity(
                opacity: t,
                child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: child),
              );
            },
            child: Center(
              child: ConstrainedBox(
                // Desktop: a clean centered card column, not full-width stretch.
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, pad.top, 24, pad.bottom + 18),
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(flex: 5),
                  Center(child: MarkLogo(size: 72, color: AppColors.textPrimary)),
                  const SizedBox(height: 18),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Mark',
                          style: base.copyWith(fontSize: 52, fontWeight: FontWeight.w700, letterSpacing: -1.6),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your AI that builds.',
                    textAlign: TextAlign.center,
                    style: base.copyWith(fontSize: 15.5, color: AppColors.textSecondary),
                  ),
                  const Spacer(flex: 4),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _AuthButton(
                        dark: true,
                        logo: 'assets/logos/google-g.png',
                        label: 'Continue with Google',
                        busy: _busy == 'google',
                        onTap: () => _go('google'),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Row(
                          children: [
                            Expanded(child: Divider(color: AppColors.textPrimary.withValues(alpha: 0.14), height: 1)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              child: Text('or', style: base.copyWith(fontSize: 14, color: AppColors.textSecondary)),
                            ),
                            Expanded(child: Divider(color: AppColors.textPrimary.withValues(alpha: 0.14), height: 1)),
                          ],
                        ),
                      ),
                      _AuthButton(
                        dark: false,
                        logo: 'assets/logos/github-white.png',
                        label: 'Continue with GitHub',
                        busy: _busy == 'github',
                        onTap: () => _go('github'),
                      ),
                    ],
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    child: _error == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: base.copyWith(fontSize: 13.5, color: const Color(0xFFFF8A80)),
                            ),
                          ),
                  ),
                  const Spacer(flex: 3),
                  Text.rich(
                    TextSpan(
                      style: base.copyWith(fontSize: 13.5, height: 1.45, color: AppColors.textSecondary),
                      children: [
                        const TextSpan(text: 'By continuing, you agree to our '),
                        TextSpan(
                          text: 'Terms of Service',
                          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w500),
                          recognizer: TapGestureRecognizer()..onTap = () => _openDoc('Terms of Service', 'terms'),
                        ),
                        const TextSpan(text: ' and '),
                        TextSpan(
                          text: 'Privacy Policy',
                          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w500),
                          recognizer: TapGestureRecognizer()..onTap = () => _openDoc('Privacy Policy', 'privacy'),
                        ),
                        const TextSpan(text: '.'),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  ],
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

class _AuthButton extends StatelessWidget {
  final bool dark;
  final String logo;
  final String label;
  final bool busy;
  final VoidCallback onTap;
  const _AuthButton({
    required this.dark,
    required this.logo,
    required this.label,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.white : AppColors.textPrimary;
    final content = SizedBox(
      height: 60,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
          else
            Image.asset(logo, width: 22, height: 22, color: dark ? null : fg),
          const SizedBox(width: 14),
          Text(
            label,
            style: TextStyle(
              fontFamily: kAppFontFamily,
              fontSize: 17,
              fontWeight: FontWeight.w500,
              color: fg,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
    if (dark) {
      return Material(
        color: const Color(0xFF1C1C1E),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: busy ? null : onTap, child: content),
      );
    }
    // Frosted glass pill, like the rest of the app.
    return ClipRRect(
      borderRadius: BorderRadius.circular(40),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Material(
          color: (AppColors.light ? Colors.white : Colors.white).withValues(alpha: AppColors.light ? 0.38 : 0.10),
          shape: StadiumBorder(
            side: BorderSide(color: Colors.white.withValues(alpha: AppColors.light ? 0.5 : 0.14), width: 0.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: busy ? null : onTap, child: content),
        ),
      ),
    );
  }
}
