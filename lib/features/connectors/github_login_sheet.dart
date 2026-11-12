import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;
import 'account_connect_sheet.dart' show AccountLogo;
import 'connector_actions.dart';
import 'connector_registry.dart';
import 'github_device_auth.dart';

enum GithubLoginResult { connected, cancelled, useToken }

/// GitHub sign-in sheet: shows the device code, opens github.com/login/device,
/// waits for the approval and saves the token (git push, API, MCP tools).
/// Also says plainly when the saved token stopped working.
Future<GithubLoginResult> showGithubLoginSheet(BuildContext context) async {
  final r = await showSmokedSheet<GithubLoginResult>(
    context,
    handle: false,
    isDismissible: false,
    builder: (_) => const _GithubLoginSheet(),
  );
  return r ?? GithubLoginResult.cancelled;
}

class _GithubLoginSheet extends StatefulWidget {
  const _GithubLoginSheet();

  @override
  State<_GithubLoginSheet> createState() => _GithubLoginSheetState();
}

class _GithubLoginSheetState extends State<_GithubLoginSheet> with WidgetsBindingObserver {
  GithubDeviceCode? _code;
  GithubTokenState? _saved;
  String? _error;
  String? _done;
  bool _cancelled = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GithubDeviceAuth.checkSaved().then((s) {
      if (mounted) setState(() => _saved = s);
    });
    _start();
  }

  @override
  void dispose() {
    _cancelled = true;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from github.com: verify at once, then keep checking every 2 s for
  /// a few seconds so the sheet flips to Connected in real time.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _code == null || _done != null) return;
    GithubDeviceAuth.pollNow();
    for (var i = 1; i <= 4; i++) {
      Future.delayed(Duration(seconds: 2 * i), () {
        if (mounted && _done == null) GithubDeviceAuth.pollNow();
      });
    }
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _code = null;
      _copied = false;
    });
    try {
      final code = await GithubDeviceAuth.start();
      if (!mounted) return;
      setState(() => _code = code);
      final token = await GithubDeviceAuth.poll(code, cancelled: () => _cancelled || !mounted);
      if (token == null || !mounted) return;
      final who = await ConnectorActions.connectGithubToken(token);
      if (!mounted) return;
      setState(() => _done = who == null || who.isEmpty ? 'Connected' : 'Connected as $who');
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.pop(context, GithubLoginResult.connected);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _openGithub() async {
    final code = _code;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code.userCode));
    setState(() => _copied = true);
    await launchUrl(Uri.parse(code.verificationUri), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context).bottom;
    final info = ConnectorRegistry.byId('github')!;
    final code = _code;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 26, 22, 18 + safe),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(child: AccountLogo(info: info, size: 64)),
          const SizedBox(height: 14),
          Text(
            'Sign in to GitHub',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            'Approve this phone on github.com. No token to create or paste.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, color: AppColors.textSecondary),
          ),
          if (_saved == GithubTokenState.invalid) ...[
            const SizedBox(height: 16),
            _Note(
              icon: Icons.error_outline_rounded,
              color: AppColors.warning,
              text: 'Your saved GitHub token no longer works: it expired or was revoked. Sign in again to fix push.',
            ),
          ] else if (_saved == GithubTokenState.ok) ...[
            const SizedBox(height: 16),
            _Note(
              icon: Icons.check_circle_outline_rounded,
              color: AppColors.success,
              text: 'Your saved GitHub token still works. Signing in again replaces it.',
            ),
          ],
          const SizedBox(height: 22),
          if (_done != null)
            _Note(icon: Icons.check_rounded, color: AppColors.success, text: _done!)
          else if (_error != null) ...[
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: AppColors.danger),
            ),
            const SizedBox(height: 14),
            _Primary(label: 'Try again', onTap: _start),
          ] else if (code == null)
            const Center(
              child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else ...[
            Text(
              'Your code',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: code.userCode));
                if (mounted) setState(() => _copied = true);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: SheetLook.card(context),
                  border: Border.all(color: SheetLook.hairline(), width: 0.7),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  code.userCode,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 30,
                    letterSpacing: 4,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _copied ? 'Copied. Paste it on the GitHub page.' : 'Tap the code to copy it.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
            ),
            const SizedBox(height: 16),
            _Primary(label: 'Open GitHub', onTap: _openGithub),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6)),
                const SizedBox(width: 8),
                Text('Waiting for approval on GitHub…', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context, GithubLoginResult.useToken),
                child: Text('Use a token instead', style: TextStyle(color: AppColors.textSecondary)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, GithubLoginResult.cancelled),
                child: Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _Note({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary, height: 1.3)),
        ),
      ],
    ),
  );
}

class _Primary extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _Primary({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.onAccent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
      onPressed: onTap,
      child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
    ),
  );
}
