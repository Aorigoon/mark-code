import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/widgets/glass.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/brand_logos.dart';
import '../../../core/widgets/sheet_ui.dart';
import '../../agent/state/agent_controller.dart';
import 'disabled_providers.dart';

/// GitHub Copilot sign-in via GitHub's OAuth device flow, the same flow as
/// OpenCode's own copilot auth plugin (sst/opencode-copilot-auth): the
/// resulting GitHub token is saved as `{type: oauth, refresh: TOKEN,
/// access: "", expires: 0}` under `github-copilot`; OpenCode exchanges it for
/// a short-lived Copilot token on first use.
const copilotProviderId = 'github-copilot';

bool isCopilotProvider(String id) => id == copilotProviderId;

class CopilotDeviceCode {
  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final int interval;
  final int expiresIn;
  const CopilotDeviceCode(this.deviceCode, this.userCode, this.verificationUri, this.interval, this.expiresIn);
}

class CopilotAuthException implements Exception {
  final String message;
  const CopilotAuthException(this.message);
  @override
  String toString() => message;
}

class CopilotAuth {
  static const clientId = 'Iv1.b507a08c87ecfe98';
  static const _deviceUrl = 'https://github.com/login/device/code';
  static const _tokenUrl = 'https://github.com/login/oauth/access_token';
  static const _headers = {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'User-Agent': 'GitHubCopilotChat/0.35.0',
  };

  static Future<Map<String, dynamic>> _post(String url, Map<String, String> body) async {
    final http.Response r;
    try {
      r = await http
          .post(Uri.parse(url), headers: _headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const CopilotAuthException('GitHub did not respond. Check your connection and try again.');
    } catch (_) {
      throw const CopilotAuthException('Could not reach GitHub. Check your connection and try again.');
    }
    Map<String, dynamic>? json;
    try {
      final d = jsonDecode(r.body);
      if (d is Map<String, dynamic>) json = d;
    } catch (_) {}
    if (r.statusCode >= 400 && (json == null || json['error'] == null)) {
      throw CopilotAuthException('GitHub returned an error (${r.statusCode}). Try again in a moment.');
    }
    return json ?? const {};
  }

  /// Step 1: ask GitHub for a device + user code.
  static Future<CopilotDeviceCode> start() async {
    final j = await _post(_deviceUrl, {'client_id': clientId, 'scope': 'read:user'});
    final device = j['device_code'], user = j['user_code'];
    if (device is! String || user is! String) {
      throw CopilotAuthException(_friendly(j['error']?.toString()) ?? 'GitHub did not return a sign-in code.');
    }
    return CopilotDeviceCode(
      device,
      user,
      (j['verification_uri'] as String?) ?? 'https://github.com/login/device',
      (j['interval'] as num?)?.toInt() ?? 5,
      (j['expires_in'] as num?)?.toInt() ?? 900,
    );
  }

  /// Step 2: poll until the user approves; returns the GitHub access token.
  /// Honors `interval`, `slow_down` (+5s) and expiry. Stops when [cancelled].
  static Future<String?> poll(CopilotDeviceCode code, {required bool Function() cancelled}) async {
    var interval = code.interval < 1 ? 5 : code.interval;
    final deadline = DateTime.now().add(Duration(seconds: code.expiresIn));
    while (!cancelled()) {
      await Future.delayed(Duration(seconds: interval));
      if (cancelled()) return null;
      if (DateTime.now().isAfter(deadline)) {
        throw const CopilotAuthException('The code expired. Start again to get a new one.');
      }
      Map<String, dynamic> j;
      try {
        j = await _post(_tokenUrl, {
          'client_id': clientId,
          'device_code': code.deviceCode,
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        });
      } on CopilotAuthException {
        continue; // transient network hiccup: keep polling until expiry
      }
      final token = j['access_token'];
      if (token is String && token.isNotEmpty) return token;
      switch (j['error']) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval = ((j['interval'] as num?)?.toInt() ?? interval + 5);
          continue;
        case final String e:
          throw CopilotAuthException(_friendly(e) ?? 'GitHub sign-in failed ($e).');
        default:
          continue;
      }
    }
    return null;
  }

  static String? _friendly(String? e) => switch (e) {
    null => null,
    'expired_token' => 'The code expired. Start again to get a new one.',
    'access_denied' => 'Sign-in was cancelled on GitHub.',
    'incorrect_client_credentials' ||
    'unsupported_grant_type' ||
    'incorrect_device_code' => 'GitHub rejected the sign-in request. Start again.',
    'device_flow_disabled' => 'Device sign-in is turned off for this GitHub app.',
    _ => null,
  };

  /// Saves the token in OpenCode's auth store and refreshes the model list.
  static Future<void> save(String token) async {
    final agent = AgentController.instance;
    try {
      await agent.client.setOAuth(copilotProviderId, refresh: token);
    } catch (_) {
      throw const CopilotAuthException('Signed in, but Mark could not save it. Make sure the engine is running.');
    }
    await agent.refreshCatalog();
    if (DisabledProviders.ids.value.contains(copilotProviderId)) {
      await DisabledProviders.set(copilotProviderId, true);
    }
  }
}

/// Opens the GitHub Copilot sign-in sheet; true when signed in and saved.
Future<bool> showCopilotLoginSheet(BuildContext context) async {
  // The shared sheet surface; the sheet lays out its own top, the grab bar sits over it.
  final ok = await showSmokedSheet<bool>(context, handle: false, builder: (_) => const _CopilotLoginSheet());
  return ok ?? false;
}

enum _Phase { starting, waiting, saving, done, failed }

class _CopilotLoginSheet extends StatefulWidget {
  const _CopilotLoginSheet();

  @override
  State<_CopilotLoginSheet> createState() => _CopilotLoginSheetState();
}

class _CopilotLoginSheetState extends State<_CopilotLoginSheet> {
  _Phase _phase = _Phase.starting;
  CopilotDeviceCode? _code;
  String? _error;
  bool _copied = false;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void dispose() {
    _run++; // stops polling
    super.dispose();
  }

  Future<void> _begin() async {
    final run = ++_run;
    bool stale() => !mounted || run != _run;
    setState(() {
      _phase = _Phase.starting;
      _error = null;
      _code = null;
      _copied = false;
    });
    try {
      final code = await CopilotAuth.start();
      if (stale()) return;
      setState(() {
        _code = code;
        _phase = _Phase.waiting;
      });
      final token = await CopilotAuth.poll(code, cancelled: stale);
      if (token == null || stale()) return;
      setState(() => _phase = _Phase.saving);
      await CopilotAuth.save(token);
      if (stale()) return;
      HapticFeedback.selectionClick();
      setState(() => _phase = _Phase.done);
      await Future.delayed(const Duration(milliseconds: 700));
      if (!stale() && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (stale()) return;
      setState(() {
        _phase = _Phase.failed;
        _error = e is CopilotAuthException ? e.message : 'Something went wrong. Try again.';
      });
    }
  }

  Future<void> _copy() async {
    final c = _code;
    if (c == null) return;
    await Clipboard.setData(ClipboardData(text: c.userCode));
    HapticFeedback.selectionClick();
    if (mounted) setState(() => _copied = true);
  }

  Future<void> _open() async {
    final c = _code;
    if (c == null) return;
    if (!_copied) await _copy();
    await launchUrl(Uri.parse(c.verificationUri), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context).bottom;
    final code = _code;
    final status = switch (_phase) {
      _Phase.starting => 'Getting a sign-in code…',
      _Phase.waiting => 'Waiting for you to approve on GitHub…',
      _Phase.saving => 'Signing in…',
      _Phase.done => 'Connected',
      _Phase.failed => _error ?? 'Sign-in failed.',
    };
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 10, 22, 18 + safe),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 4),
          const SizedBox(height: 22),
          Center(
            child: Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: SheetLook.card(context),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: SheetLook.hairline(), width: 0.7),
                boxShadow: SheetLook.cardShadow(),
              ),
              child: LetterLogo('GitHub Copilot', size: 42, asset: brandLogo(copilotProviderId)),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'GitHub Copilot',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            'Sign in with the GitHub account that has Copilot. Copy the code, open GitHub and paste it there.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, height: 1.4, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 22),
          // The code, big, tap to copy.
          Material(
            color: SheetLook.card(context),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: code == null ? null : _copy,
              child: Container(
                height: 84,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.ink.withValues(alpha: 0.10)),
                ),
                child: code == null
                    ? Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: _phase == _Phase.failed
                              ? Icon(Icons.close_rounded, size: 20, color: AppColors.textTertiary)
                              : CircularProgressIndicator(strokeWidth: 2, color: AppColors.textSecondary),
                        ),
                      )
                    : Row(
                        children: [
                          const SizedBox(width: 32),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                code.userCode,
                                style: TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 4,
                                  fontFamily: 'monospace',
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 12),
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            code == null ? ' ' : (_copied ? 'Copied' : 'Tap to copy'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_phase == _Phase.waiting || _phase == _Phase.starting || _phase == _Phase.saving) ...[
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: AppColors.textTertiary),
                ),
                const SizedBox(width: 8),
              ],
              if (_phase == _Phase.done) ...[
                Icon(Icons.check_circle_rounded, size: 16, color: AppColors.textPrimary),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  status,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: _phase == _Phase.failed ? AppColors.danger : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: _phase == _Phase.failed
                ? FilledButton(onPressed: _begin, child: const Text('Try again'))
                : FilledButton.icon(
                    onPressed: code == null || _phase != _Phase.waiting ? null : _open,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open GitHub'),
                  ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.pop(context, _phase == _Phase.done),
            child: Text(_phase == _Phase.done ? 'Done' : 'Cancel'),
          ),
        ],
      ),
    );
  }
}
