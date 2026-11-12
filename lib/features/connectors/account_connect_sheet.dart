import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import 'connector_registry.dart';
import 'github_device_auth.dart';
import 'github_login_sheet.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;

/// Connect sheet for one account: logo, what it adds, one key field when the
/// service needs it, and a Connect button. Rises above the keyboard.
/// Returns true when the account was connected.
Future<bool> showAccountConnectSheet(BuildContext context, ConnectorInfo c) async {
  // Built-in accounts (Browser, Wikipedia) are always on: nothing to connect.
  if (c.kind == AccountKind.builtIn) return true;
  // GitHub signs in with a device code when the build has an OAuth Client ID;
  // the token field below stays as the fallback ("Use a token instead").
  if (c.id == 'github' && GithubDeviceAuth.available) {
    final r = await showGithubLoginSheet(context);
    if (r == GithubLoginResult.connected) return true;
    if (r != GithubLoginResult.useToken || !context.mounted) return false;
  }
  final ok = await showSmokedSheet<bool>(context, handle: false, builder: (_) => _AccountConnectSheet(info: c));
  return ok ?? false;
}

class _AccountConnectSheet extends StatefulWidget {
  final ConnectorInfo info;
  const _AccountConnectSheet({required this.info});

  @override
  State<_AccountConnectSheet> createState() => _AccountConnectSheetState();
}

class _AccountConnectSheetState extends State<_AccountConnectSheet> {
  final _key = TextEditingController();
  final _key2 = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  String? _error;
  String? _done;

  ConnectorInfo get c => widget.info;

  @override
  void dispose() {
    _key.dispose();
    _key2.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (c.needsKey && !c.keyOptional && _key.text.trim().isEmpty) {
      setState(() => _error = 'Paste your ${c.keyLabel.toLowerCase()} first.');
      return;
    }
    if (c.key2Label != null && _key2.text.trim().isEmpty) {
      setState(() => _error = 'Paste your ${c.key2Label!.toLowerCase()} too.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final who = await ConnectorRegistry.connect(c, _key.text, _key2.text);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _done = who == null || who.isEmpty ? 'Connected' : 'Connected as $who';
      });
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is String
              ? e
              : (c.needsKey && _key.text.trim().isNotEmpty
                  ? 'Could not connect. Check the key and your internet.'
                  : 'Could not connect. Check your internet and try again.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      // Surface comes from the smoked sheet frame.
      child: SizedBox(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 10, 22, 18 + safe),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 4),
              const SizedBox(height: 22),
              Center(child: AccountLogo(info: c, size: 64)),
              const SizedBox(height: 14),
              Text(
                c.name,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                c.description,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, color: AppColors.textSecondary),
              ),
              if (c.abilities.isNotEmpty) ...[
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: BoxDecoration(
                    color: SheetLook.card(context),
                    border: Border.all(color: SheetLook.hairline(), width: 0.7),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      for (final a in c.abilities)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Icon(Icons.check_rounded, size: 17, color: AppColors.success),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  a,
                                  style: TextStyle(fontSize: 14, color: AppColors.textPrimary, height: 1.3),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (c.needsKey) ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.keyLabel + (c.keyOptional ? ' (optional)' : ''),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                      ),
                    ),
                    if (c.keyHelpUrl != null)
                      GestureDetector(
                        onTap: () => launchUrl(Uri.parse(c.keyHelpUrl!), mode: LaunchMode.externalApplication),
                        child: Text(
                          'get one',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  height: 52,
                  padding: const EdgeInsets.only(left: 16, right: 4),
                  decoration: BoxDecoration(
                    color: SheetLook.card(context),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _error != null
                          ? AppColors.danger.withValues(alpha: 0.6)
                          : AppColors.ink.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _key,
                          obscureText: _hide,
                          autocorrect: false,
                          enableSuggestions: false,
                          onSubmitted: (_) => _connect(),
                          style: TextStyle(fontSize: 15, color: AppColors.textPrimary, fontFamily: 'monospace'),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: c.keyHint,
                            hintStyle: TextStyle(color: AppColors.textTertiary, fontFamily: kAppFontFamily),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          _hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                          size: 20,
                          color: AppColors.textTertiary,
                        ),
                        onPressed: () => setState(() => _hide = !_hide),
                      ),
                    ],
                  ),
                ),
                if (c.key2Label != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    c.key2Label!,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 52,
                    padding: const EdgeInsets.only(left: 16, right: 16),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: SheetLook.card(context),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.ink.withValues(alpha: 0.08)),
                    ),
                    child: TextField(
                      controller: _key2,
                      obscureText: _hide,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => _connect(),
                      style: TextStyle(fontSize: 15, color: AppColors.textPrimary, fontFamily: 'monospace'),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: c.key2Hint,
                        hintStyle: TextStyle(color: AppColors.textTertiary, fontFamily: kAppFontFamily),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 13, color: AppColors.textTertiary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Stored encrypted on this phone. Never shown in chat.',
                        style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
                      ),
                    ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(fontSize: 13.5, color: AppColors.danger)),
              ],
              const SizedBox(height: 22),
              SizedBox(
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _done != null ? AppColors.success : AppColors.accent,
                    foregroundColor: _done != null ? Colors.white : AppColors.onAccent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                  ),
                  onPressed: _busy || _done != null ? null : _connect,
                  child: _busy
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onAccent),
                        )
                      : Text(_done ?? 'Connect', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The account's logo on a rounded tile, or its icon when none is bundled.
class AccountLogo extends StatelessWidget {
  final ConnectorInfo info;
  final double size;
  const AccountLogo({super.key, required this.info, this.size = 42});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(size * 0.28);
    if (info.logo != null) {
      return ClipRRect(
        borderRadius: r,
        child: Image.asset(info.logo!, width: size, height: size, fit: BoxFit.cover),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: info.color.withValues(alpha: 0.16), borderRadius: r),
      child: Icon(info.icon, size: size * 0.52, color: info.color),
    );
  }
}
