import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../services/secrets/secret_store.dart';

/// GitHub sign-in with a device code (like `gh auth login`): the app shows a
/// short code, the user approves it on github.com, and the app gets a token.
/// No token to create or paste.
///
/// Needs the Client ID of an OAuth App with "Enable Device Flow" ticked
/// (github.com > Settings > Developer settings > OAuth Apps). It is not a
/// secret. Pass it at build time:
/// `flutter build apk --dart-define=GITHUB_OAUTH_CLIENT_ID=Ov23li...`
class GithubDeviceAuth {
  GithubDeviceAuth._();

  /// Your own OAuth App's Client ID when the build passes one; otherwise the
  /// public Client ID of GitHub CLI (`gh auth login`), which has Device Flow
  /// on, so device sign-in works in every build. GitHub's approval page then
  /// names "GitHub CLI".
  static const _ownClientId = String.fromEnvironment('GITHUB_OAUTH_CLIENT_ID');
  static const _ghCliClientId = '178c6fc778ccc68e1d6a';
  static const clientId = _ownClientId == '' ? _ghCliClientId : _ownClientId;

  /// False when the build has no Client ID: the token field is used instead.
  static bool get available => clientId.isNotEmpty;

  /// What the agent needs: push code, run Actions workflows, read orgs, gists.
  static const scopes = 'repo workflow read:org gist';

  static const _deviceUrl = 'https://github.com/login/device/code';
  static const _tokenUrl = 'https://github.com/login/oauth/access_token';
  static const _headers = {'Accept': 'application/json', 'User-Agent': 'Mark'};

  static Future<Map<String, dynamic>> _post(String url, Map<String, String> body) async {
    final http.Response r;
    try {
      r = await http.post(Uri.parse(url), headers: _headers, body: body).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const GithubAuthException('GitHub did not respond. Check your internet and try again.');
    } catch (_) {
      throw const GithubAuthException('Could not reach GitHub. Check your internet and try again.');
    }
    try {
      final d = jsonDecode(r.body);
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    throw GithubAuthException('GitHub returned an unexpected answer (${r.statusCode}).');
  }

  /// Step 1: ask GitHub for a device code and the short code the user types.
  static Future<GithubDeviceCode> start() async {
    if (!available) throw const GithubAuthException('GitHub sign-in is not set up in this build.');
    final j = await _post(_deviceUrl, {'client_id': clientId, 'scope': scopes});
    final device = j['device_code'], user = j['user_code'];
    if (device is! String || user is! String) {
      throw GithubAuthException(_friendly(j['error']?.toString()) ?? 'GitHub did not return a sign-in code.');
    }
    return GithubDeviceCode(
      deviceCode: device,
      userCode: user,
      verificationUri: (j['verification_uri'] as String?) ?? 'https://github.com/login/device',
      interval: (j['interval'] as num?)?.toInt() ?? 5,
      expiresIn: (j['expires_in'] as num?)?.toInt() ?? 900,
    );
  }

  /// Step 2: wait until the user approves; returns the access token, or null
  /// when [cancelled]. Honors `interval`, `slow_down` and expiry.
  static Future<String?> poll(GithubDeviceCode code, {required bool Function() cancelled}) async {
    var interval = code.interval < 1 ? 5 : code.interval;
    final deadline = DateTime.now().add(Duration(seconds: code.expiresIn));
    while (!cancelled()) {
      _wake = Completer<void>();
      await Future.any([Future.delayed(Duration(seconds: interval)), _wake!.future]);
      _wake = null;
      if (cancelled()) return null;
      if (DateTime.now().isAfter(deadline)) {
        throw const GithubAuthException('The code expired. Tap Try again for a new one.');
      }
      Map<String, dynamic> j;
      try {
        j = await _post(_tokenUrl, {
          'client_id': clientId,
          'device_code': code.deviceCode,
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        });
      } on GithubAuthException {
        continue; // a network hiccup: keep waiting until the code expires
      }
      final token = j['access_token'];
      if (token is String && token.isNotEmpty) return token;
      switch (j['error']) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval = (j['interval'] as num?)?.toInt() ?? interval + 5;
          continue;
        case final String e:
          throw GithubAuthException(_friendly(e) ?? 'GitHub sign-in failed ($e).');
        default:
          continue;
      }
    }
    return null;
  }

  static Completer<void>? _wake;

  /// Checks right away instead of waiting for the next tick (the user just
  /// came back from approving on github.com).
  static void pollNow() {
    final w = _wake;
    if (w != null && !w.isCompleted) w.complete();
  }

  static String? _friendly(String? e) => switch (e) {
    null => null,
    'expired_token' => 'The code expired. Tap Try again for a new one.',
    'access_denied' => 'Sign-in was cancelled on GitHub.',
    'device_flow_disabled' => 'Device sign-in is turned off for this OAuth App. Enable Device Flow in its settings.',
    'incorrect_client_credentials' => 'This build has a wrong GitHub Client ID.',
    _ => null,
  };

  /// Checks the saved token with GitHub. Tells apart a token that stopped
  /// working (expired or revoked: 401) from no token and from no internet.
  static Future<GithubTokenState> checkSaved() async {
    await SecretStore.instance.load();
    final token = SecretStore.instance.valueOf('GH_TOKEN');
    if (token == null || token.isEmpty) return GithubTokenState.missing;
    try {
      final r = await http
          .get(
            Uri.parse('https://api.github.com/user'),
            headers: {'Authorization': 'Bearer $token', 'Accept': 'application/vnd.github+json', 'User-Agent': 'Mark'},
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) return GithubTokenState.ok;
      if (r.statusCode == 401) return GithubTokenState.invalid;
      return GithubTokenState.unknown;
    } catch (_) {
      return GithubTokenState.offline;
    }
  }
}

enum GithubTokenState {
  ok,

  /// GitHub answered 401: the token expired or was revoked.
  invalid,
  missing,
  offline,
  unknown,
}

class GithubDeviceCode {
  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final int interval;
  final int expiresIn;
  const GithubDeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.interval,
    required this.expiresIn,
  });
}

class GithubAuthException implements Exception {
  final String message;
  const GithubAuthException(this.message);
  @override
  String toString() => message;
}
