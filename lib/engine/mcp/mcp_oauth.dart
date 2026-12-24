/// MCP remote OAuth — authorization code + PKCE (S256) flow.
///
/// MCP auth spec ke mutabiq: server 401 ke saath
/// `WWW-Authenticate: Bearer resource_metadata="…"` bhejta hai; wahan
/// se authorization server milta hai (RFC 9728), us ki metadata
/// (RFC 8414), zaroorat ho to dynamic client registration
/// (RFC 7591), phir browser me login aur loopback
/// `http://127.0.0.1:<port>/callback` par code wapas. Tokens secure
/// storage me rehte hain (app layer callbacks deti hai) — config file
/// me kabhi nahi. Refresh token se naya access token khud ban jata
/// hai.
///
/// Had: browser kholna app layer ka kaam hai ([openBrowser] callback);
/// engine khud UI nahi kholta. Callback na ho to flow nahi chalta aur
/// server `needs_auth` status me rehta hai.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'mcp_client.dart';

/// Browser me authorize URL kholo (app layer url_launcher use karti hai).
typedef McpOpenBrowser = Future<void> Function(Uri url);

class McpOAuthTokens {
  final String accessToken;
  final String? refreshToken;

  /// Epoch milliseconds — null = expiry maloom nahi (server par chhoro).
  final int? expiresAtMs;
  final String tokenEndpoint;
  final String clientId;
  final String? clientSecret;
  final String? scope;

  /// RFC 8707 resource indicator (MCP server URL).
  final String resource;

  const McpOAuthTokens({
    required this.accessToken,
    this.refreshToken,
    this.expiresAtMs,
    required this.tokenEndpoint,
    required this.clientId,
    this.clientSecret,
    this.scope,
    required this.resource,
  });

  bool get isExpired {
    final at = expiresAtMs;
    if (at == null) return false;
    // 60s pehle hi expire samjho taake beech request me na mare.
    return DateTime.now().millisecondsSinceEpoch > at - 60000;
  }

  String toJsonString() => jsonEncode({
    'accessToken': accessToken,
    if (refreshToken != null) 'refreshToken': refreshToken,
    if (expiresAtMs != null) 'expiresAtMs': expiresAtMs,
    'tokenEndpoint': tokenEndpoint,
    'clientId': clientId,
    if (clientSecret != null) 'clientSecret': clientSecret,
    if (scope != null) 'scope': scope,
    'resource': resource,
  });

  static McpOAuthTokens? fromJsonString(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      final j = jsonDecode(s);
      if (j is! Map) return null;
      final access = j['accessToken'];
      final endpoint = j['tokenEndpoint'];
      final clientId = j['clientId'];
      if (access is! String || endpoint is! String || clientId is! String) {
        return null;
      }
      return McpOAuthTokens(
        accessToken: access,
        refreshToken: j['refreshToken'] as String?,
        expiresAtMs: (j['expiresAtMs'] as num?)?.toInt(),
        tokenEndpoint: endpoint,
        clientId: clientId,
        clientSecret: j['clientSecret'] as String?,
        scope: j['scope'] as String?,
        resource: (j['resource'] as String?) ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

/// Ek remote server ka OAuth — tokens load/save callbacks secure
/// storage se judte hain (manager naam tay karta hai).
class McpOAuth {
  final McpServerConfig config;
  final Future<String?> Function() _loadRaw;
  final Future<void> Function(String? json) _saveRaw;
  final McpOpenBrowser? openBrowser;

  /// Browser login ka intezar — test chhota kar sakta hai.
  final Duration callbackTimeout;

  McpOAuthTokens? _tokens;
  bool _loaded = false;

  McpOAuth(
    this.config, {
    required Future<String?> Function() loadTokens,
    required Future<void> Function(String? json) saveTokens,
    this.openBrowser,
    this.callbackTimeout = const Duration(minutes: 5),
  }) : _loadRaw = loadTokens,
       _saveRaw = saveTokens;

  Future<McpOAuthTokens?> tokens() async {
    if (!_loaded) {
      _tokens = McpOAuthTokens.fromJsonString(await _loadRaw());
      _loaded = true;
    }
    return _tokens;
  }

  Future<void> _store(McpOAuthTokens? t) async {
    _tokens = t;
    _loaded = true;
    await _saveRaw(t?.toJsonString());
  }

  Future<void> clear() => _store(null);

  /// Chal raha access token do — expire ho to refresh karo. Token hi
  /// na ho ya refresh fail ho to null (caller needs_auth dikhata hai).
  Future<String?> validAccessToken() async {
    final t = await tokens();
    if (t == null) return null;
    if (!t.isExpired) return t.accessToken;
    try {
      final refreshed = await _refresh(t);
      await _store(refreshed);
      return refreshed.accessToken;
    } catch (_) {
      return null;
    }
  }

  /// 401 ke baad: pehle refresh try karo, na ho to poora browser flow
  /// (agar [allowBrowser]). Naya access token ya null.
  Future<String?> reauthorize({
    String? wwwAuthenticate,
    bool allowBrowser = true,
  }) async {
    final t = await tokens();
    if (t?.refreshToken != null) {
      try {
        final refreshed = await _refresh(t!);
        await _store(refreshed);
        return refreshed.accessToken;
      } catch (_) {
        // Refresh mar gaya — browser flow par gir jao.
      }
    }
    if (!allowBrowser) return null;
    final fresh = await authorize(wwwAuthenticate: wwwAuthenticate);
    return fresh.accessToken;
  }

  /// Poora flow: discovery → registration → browser → code → tokens.
  Future<McpOAuthTokens> authorize({String? wwwAuthenticate}) async {
    final open = openBrowser;
    if (open == null) {
      throw McpException(
        'Server "${config.name}" ko OAuth login chahiye lekin browser '
        'kholne wala callback set nahi hai.',
      );
    }
    final serverUrl = config.url!;
    final challenge = _parseChallenge(wwwAuthenticate);
    final discovered = await _discover(serverUrl, challenge);
    final redirect = await _LoopbackCallback.bind();
    try {
      var clientId = config.oauthClientId;
      var clientSecret = config.oauthClientSecret;
      if (clientId == null || clientId.isEmpty) {
        final reg = await _register(discovered, redirect.uri);
        clientId = reg.$1;
        clientSecret = reg.$2;
      }
      final verifier = _randomUrlSafe(48);
      final state = _randomUrlSafe(24);
      final scope = challenge.scope ?? config.oauthScope ?? discovered.scope;
      final authUrl = Uri.parse(discovered.authorizationEndpoint).replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'redirect_uri': redirect.uri,
          if (scope != null && scope.isNotEmpty) 'scope': scope,
          'state': state,
          'code_challenge': _pkceChallenge(verifier),
          'code_challenge_method': 'S256',
          'resource': serverUrl,
        },
      );
      // State pehle set karo — browser tez ho to callback open() ke
      // return se pehle bhi aa sakta hai.
      redirect.expectState(state);
      await open(authUrl);
      final code = await redirect.waitForCode(callbackTimeout);
      final tokens = await _exchangeCode(
        discovered.tokenEndpoint,
        code: code,
        redirectUri: redirect.uri,
        clientId: clientId,
        clientSecret: clientSecret,
        verifier: verifier,
        resource: serverUrl,
      );
      await _store(tokens);
      return tokens;
    } finally {
      await redirect.close();
    }
  }

  // --- discovery ---

  Future<_Discovered> _discover(String serverUrl, _Challenge ch) async {
    final serverUri = Uri.parse(serverUrl);
    final origin = '${serverUri.scheme}://${serverUri.authority}';
    // Protected resource metadata: header wala URL pehle, phir
    // well-known (path ke saath aur baghair).
    final prmUrls = <String>[
      if (ch.resourceMetadata != null) ch.resourceMetadata!,
      '$origin/.well-known/oauth-protected-resource${serverUri.path}',
      '$origin/.well-known/oauth-protected-resource',
    ];
    String? issuer;
    String? scope;
    for (final url in prmUrls.toSet()) {
      final j = await _getJson(url);
      if (j == null) continue;
      final servers = j['authorization_servers'];
      if (servers is List && servers.isNotEmpty) {
        issuer = servers.first.toString();
      }
      final scopes = j['scopes_supported'];
      if (scopes is List && scopes.isNotEmpty) {
        scope = scopes.map((s) => s.toString()).join(' ');
      }
      if (issuer != null) break;
    }
    // PRM na mile to server origin hi authorization server samjho.
    issuer ??= origin;
    final issuerUri = Uri.parse(issuer);
    final issuerOrigin = '${issuerUri.scheme}://${issuerUri.authority}';
    final asUrls = <String>{
      '$issuerOrigin/.well-known/oauth-authorization-server${issuerUri.path}',
      '$issuer/.well-known/oauth-authorization-server',
      '$issuerOrigin/.well-known/openid-configuration${issuerUri.path}',
      '$issuer/.well-known/openid-configuration',
    };
    for (final url in asUrls) {
      final j = await _getJson(url);
      if (j == null) continue;
      final auth = j['authorization_endpoint'];
      final token = j['token_endpoint'];
      if (auth is String && token is String) {
        return _Discovered(
          authorizationEndpoint: auth,
          tokenEndpoint: token,
          registrationEndpoint: j['registration_endpoint'] as String?,
          scope: scope,
        );
      }
    }
    throw McpException(
      'Server "${config.name}" ke OAuth endpoints nahi mile '
      '(discovery fail: $issuer).',
    );
  }

  Future<(String, String?)> _register(_Discovered d, String redirectUri) async {
    final endpoint = d.registrationEndpoint;
    if (endpoint == null || endpoint.isEmpty) {
      throw McpException(
        'Server "${config.name}" dynamic client registration nahi deta '
        '— config me oauth.clientId do.',
      );
    }
    final j = await _postJson(endpoint, {
      'client_name': 'Mark',
      'redirect_uris': [redirectUri],
      'grant_types': ['authorization_code', 'refresh_token'],
      'response_types': ['code'],
      'token_endpoint_auth_method': 'none',
    });
    final id = j['client_id'];
    if (id is! String || id.isEmpty) {
      throw McpException('Client registration fail: client_id nahi mila.');
    }
    return (id, j['client_secret'] as String?);
  }

  // --- token endpoint ---

  Future<McpOAuthTokens> _exchangeCode(
    String tokenEndpoint, {
    required String code,
    required String redirectUri,
    required String clientId,
    String? clientSecret,
    required String verifier,
    required String resource,
  }) async {
    final j = await _postForm(tokenEndpoint, {
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirectUri,
      'client_id': clientId,
      'code_verifier': verifier,
      'resource': resource,
      if (clientSecret != null && clientSecret.isNotEmpty)
        'client_secret': clientSecret,
    });
    return _tokensFromResponse(
      j,
      tokenEndpoint: tokenEndpoint,
      clientId: clientId,
      clientSecret: clientSecret,
      resource: resource,
    );
  }

  Future<McpOAuthTokens> _refresh(McpOAuthTokens t) async {
    final j = await _postForm(t.tokenEndpoint, {
      'grant_type': 'refresh_token',
      'refresh_token': t.refreshToken!,
      'client_id': t.clientId,
      if (t.resource.isNotEmpty) 'resource': t.resource,
      if (t.clientSecret != null && t.clientSecret!.isNotEmpty)
        'client_secret': t.clientSecret!,
    });
    final fresh = _tokensFromResponse(
      j,
      tokenEndpoint: t.tokenEndpoint,
      clientId: t.clientId,
      clientSecret: t.clientSecret,
      resource: t.resource,
    );
    // Naya refresh token na aaye to purana hi chalta rehta hai.
    if (fresh.refreshToken == null && t.refreshToken != null) {
      return McpOAuthTokens(
        accessToken: fresh.accessToken,
        refreshToken: t.refreshToken,
        expiresAtMs: fresh.expiresAtMs,
        tokenEndpoint: fresh.tokenEndpoint,
        clientId: fresh.clientId,
        clientSecret: fresh.clientSecret,
        scope: fresh.scope ?? t.scope,
        resource: fresh.resource,
      );
    }
    return fresh;
  }

  McpOAuthTokens _tokensFromResponse(
    Map<String, Object?> j, {
    required String tokenEndpoint,
    required String clientId,
    String? clientSecret,
    required String resource,
  }) {
    final access = j['access_token'];
    if (access is! String || access.isEmpty) {
      final err =
          j['error_description'] ?? j['error'] ?? 'access_token nahi mila';
      throw McpException('OAuth token fail: $err');
    }
    final expiresIn = (j['expires_in'] as num?)?.toInt();
    return McpOAuthTokens(
      accessToken: access,
      refreshToken: j['refresh_token'] as String?,
      expiresAtMs: expiresIn == null
          ? null
          : DateTime.now().millisecondsSinceEpoch + expiresIn * 1000,
      tokenEndpoint: tokenEndpoint,
      clientId: clientId,
      clientSecret: clientSecret,
      scope: j['scope'] as String?,
      resource: resource,
    );
  }

  // --- http helpers ---

  Future<Map<String, Object?>?> _getJson(String url) async {
    final client = HttpClient()..connectionTimeout = config.timeout;
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('Accept', 'application/json');
      final res = await req.close().timeout(config.timeout);
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final j = jsonDecode(text);
      return j is Map ? j.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _postJson(
    String url,
    Map<String, Object?> body,
  ) async {
    final client = HttpClient()..connectionTimeout = config.timeout;
    try {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.headers.set('Accept', 'application/json');
      req.write(jsonEncode(body));
      final res = await req.close().timeout(config.timeout);
      final text = await res.transform(utf8.decoder).join();
      final j = text.isEmpty ? null : jsonDecode(text);
      if (res.statusCode < 200 || res.statusCode >= 300 || j is! Map) {
        throw McpException(
          'OAuth registration HTTP ${res.statusCode}: '
          '${text.length > 200 ? text.substring(0, 200) : text}',
        );
      }
      return j.cast<String, Object?>();
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _postForm(
    String url,
    Map<String, String> form,
  ) async {
    final client = HttpClient()..connectionTimeout = config.timeout;
    try {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      req.headers.set('Accept', 'application/json');
      req.write(
        form.entries
            .map(
              (e) =>
                  '${Uri.encodeQueryComponent(e.key)}='
                  '${Uri.encodeQueryComponent(e.value)}',
            )
            .join('&'),
      );
      final res = await req.close().timeout(config.timeout);
      final text = await res.transform(utf8.decoder).join();
      final j = text.isEmpty ? null : jsonDecode(text);
      if (j is Map) return j.cast<String, Object?>();
      throw McpException(
        'OAuth token endpoint HTTP ${res.statusCode}: '
        '${text.length > 200 ? text.substring(0, 200) : text}',
      );
    } finally {
      client.close(force: true);
    }
  }

  static _Challenge _parseChallenge(String? header) {
    if (header == null) return const _Challenge();
    String? grab(String key) {
      final m = RegExp('$key="([^"]*)"').firstMatch(header);
      return m?.group(1);
    }

    return _Challenge(
      resourceMetadata: grab('resource_metadata'),
      scope: grab('scope'),
    );
  }

  static String _randomUrlSafe(int bytes) {
    final rnd = Random.secure();
    final data = List<int>.generate(bytes, (_) => rnd.nextInt(256));
    return base64Url.encode(data).replaceAll('=', '');
  }

  static String _pkceChallenge(String verifier) => base64Url
      .encode(sha256.convert(utf8.encode(verifier)).bytes)
      .replaceAll('=', '');
}

class _Challenge {
  final String? resourceMetadata;
  final String? scope;
  const _Challenge({this.resourceMetadata, this.scope});
}

class _Discovered {
  final String authorizationEndpoint;
  final String tokenEndpoint;
  final String? registrationEndpoint;
  final String? scope;
  const _Discovered({
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    this.registrationEndpoint,
    this.scope,
  });
}

/// Loopback callback server — browser login ke baad code yahan aata hai.
class _LoopbackCallback {
  final HttpServer _server;
  final _code = Completer<String>();
  String? _expectedState;

  _LoopbackCallback(this._server) {
    _server.listen((req) async {
      final q = req.uri.queryParameters;
      final res = req.response;
      res.headers.contentType = ContentType.html;
      final error = q['error'];
      if (error != null) {
        res.write('<h2>Login fail: $error</h2><p>Mark app par wapas jao.</p>');
        if (!_code.isCompleted) {
          _code.completeError(
            McpException(
              'OAuth login fail: ${q['error_description'] ?? error}',
            ),
          );
        }
      } else if (q['state'] != _expectedState) {
        res.statusCode = 400;
        res.write('<h2>State match nahi hua.</h2>');
        if (!_code.isCompleted) {
          _code.completeError(
            McpException('OAuth state match nahi hua — dobara try karo.'),
          );
        }
      } else if ((q['code'] ?? '').isEmpty) {
        res.statusCode = 400;
        res.write('<h2>Code nahi mila.</h2>');
        if (!_code.isCompleted) {
          _code.completeError(McpException('OAuth code nahi mila.'));
        }
      } else {
        res.write(
          '<h2>Ho gaya!</h2><p>Ye tab band karke Mark app par wapas jao.</p>',
        );
        if (!_code.isCompleted) _code.complete(q['code']);
      }
      await res.close();
    });
  }

  static Future<_LoopbackCallback> bind() async =>
      _LoopbackCallback(await HttpServer.bind('127.0.0.1', 0));

  String get uri => 'http://127.0.0.1:${_server.port}/callback';

  void expectState(String state) => _expectedState = state;

  Future<String> waitForCode(Duration timeout) {
    return _code.future.timeout(
      timeout,
      onTimeout: () => throw McpException(
        'OAuth login ka intezar khatam (${timeout.inMinutes} min) — '
        'browser me login poora nahi hua.',
      ),
    );
  }

  Future<void> close() => _server.close(force: true);
}
