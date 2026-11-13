import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'mark_brain.dart';
import 'models/models.dart';

class OpenCodeException implements Exception {
  final int? statusCode;
  final String message;
  const OpenCodeException(this.message, {this.statusCode});

  @override
  String toString() =>
      statusCode == null ? message : 'HTTP $statusCode: $message';
}

/// Typed HTTP client for `opencode serve`.
///
/// Every endpoint here is taken from https://opencode.ai/docs/server/ and the
/// SDK types (packages/sdk/js/src/gen/types.gen.ts). Nothing is invented.
class OpenCodeClient {
  static const defaultBaseUrl = 'http://127.0.0.1:4096';

  String baseUrl;

  /// Project directory inside the rootfs that every request is scoped to
  /// (OpenCode's `directory` query parameter). Null = the server's cwd (/root).
  String? directory;
  final http.Client _http;

  OpenCodeClient({this.baseUrl = defaultBaseUrl, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  void close() => _http.close();

  Uri uri(String path, [Map<String, String>? query]) {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final q = {
      if (directory != null && !path.startsWith('/global'))
        'directory': directory!,
      ...?query,
    };
    return Uri.parse(
      '$base$path',
    ).replace(queryParameters: q.isEmpty ? null : q);
  }

  Uri get eventUri => uri('/event');

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final req = http.Request(method, uri(path, query))
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response res;
    try {
      res = await http.Response.fromStream(
        await _http.send(req).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw OpenCodeException('$method $path timed out');
    } catch (e) {
      throw OpenCodeException('Could not reach the engine: $e');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw OpenCodeException(_errorText(res.body), statusCode: res.statusCode);
    }
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return res.body;
    }
  }

  String _errorText(String body) {
    try {
      final j = asJson(jsonDecode(body));
      return asString(
        asJson(j['data'])['message'],
        asString(j['message'], body),
      );
    } catch (_) {
      return body.isEmpty ? 'Request failed' : body;
    }
  }

  // ---- Global ----
  /// GET /global/health → `{healthy, version}`
  Future<String?> health({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final j = asJson(await _send('GET', '/global/health', timeout: timeout));
    return asBool(j['healthy']) ? asString(j['version'], '?') : null;
  }

  // ---- Sessions ----
  Future<List<OcSession>> listSessions() async =>
      asList(await _send('GET', '/session')).map(OcSession.fromJson).toList();

  Future<OcSession> createSession({String? title, String? parentId}) async =>
      OcSession.fromJson(
        await _send(
          'POST',
          '/session',
          body: {'title': ?title, 'parentID': ?parentId},
        ),
      );

  Future<OcSession> getSession(String id) async =>
      OcSession.fromJson(await _send('GET', '/session/$id'));

  Future<OcSession> renameSession(String id, String title) async =>
      OcSession.fromJson(
        await _send('PATCH', '/session/$id', body: {'title': title}),
      );

  /// [inDirectory] = the chat's own project folder, so a project chat is
  /// deleted there even when the app is scoped to another folder.
  Future<void> deleteSession(String id, {String? inDirectory}) => _send(
    'DELETE',
    '/session/$id',
    query: inDirectory == null || inDirectory.isEmpty
        ? null
        : {'directory': inDirectory},
  );

  Future<List<OcSession>> children(String id) async => asList(
    await _send('GET', '/session/$id/children'),
  ).map(OcSession.fromJson).toList();

  /// GET /session/status → `{ [sessionID]: SessionStatus }`
  Future<Map<String, OcSessionStatus>> sessionStatus() async => asJson(
    await _send('GET', '/session/status'),
  ).map((k, v) => MapEntry(k, OcSessionStatus.fromJson(v)));

  Future<void> abort(String id) => _send('POST', '/session/$id/abort');

  Future<void> summarize(
    String id, {
    required String providerId,
    required String modelId,
  }) => _send(
    'POST',
    '/session/$id/summarize',
    body: {'providerID': providerId, 'modelID': modelId},
    timeout: const Duration(minutes: 5),
  );

  Future<OcSession> fork(String id, {String? messageId}) async =>
      OcSession.fromJson(
        await _send(
          'POST',
          '/session/$id/fork',
          body: {'messageID': ?messageId},
        ),
      );

  Future<void> revert(String id, {required String messageId, String? partId}) =>
      _send(
        'POST',
        '/session/$id/revert',
        body: {'messageID': messageId, 'partID': ?partId},
      );

  Future<void> unrevert(String id) => _send('POST', '/session/$id/unrevert');

  Future<List<OcFileDiff>> diff(String id, {String? messageId}) async => asList(
    await _send('GET', '/session/$id/diff', query: {'messageID': ?messageId}),
  ).map(OcFileDiff.fromJson).toList();

  /// POST /session/:id/permissions/:permissionID — response: once | always | reject
  Future<void> respondPermission(
    String sessionId,
    String permissionId,
    String response,
  ) => _send(
    'POST',
    '/session/$sessionId/permissions/$permissionId',
    body: {'response': response},
  );

  // ---- Messages ----
  Future<List<OcMessageEntry>> messages(String id, {int? limit}) async =>
      asList(
        await _send(
          'GET',
          '/session/$id/message',
          query: {'limit': ?limit?.toString()},
        ),
      ).map(OcMessageEntry.fromJson).toList();

  /// POST /session/:id/prompt_async — returns immediately; output streams
  /// over /event. Mark Engine 201 par banaya hua user message (`info`)
  /// wapas deta hai taake bheja hua message SSE event kho jane par bhi
  /// foran dikhe; OpenCode 204 deta hai (khaali map).
  Future<Json> promptAsync(
    String id, {
    required String text,
    String? providerId,
    String? modelId,
    String? agent,
    String? variant,
    String? system,
    bool noReply = false,
    List<Json> files = const [],
    Map<String, bool>? tools,
  }) async => asJson(
    await _send(
      'POST',
      '/session/$id/prompt_async',
      body: {
        'parts': [
          if (text.isNotEmpty) {'type': 'text', 'text': text},
          ...files,
        ],
        if (providerId != null && modelId != null)
          'model': {'providerID': providerId, 'modelID': modelId},
        'agent': ?agent,
        'variant': ?variant,
        'system': ?system,
        if (noReply) 'noReply': true,
        if (tools != null && tools.isNotEmpty) 'tools': tools,
      },
    ),
  );

  /// POST /session/:id/command — body `{command, arguments, agent?, model?}` (model is "provider/model").
  Future<void> runCommand(
    String id, {
    required String command,
    String arguments = '',
    String? agent,
    String? model,
  }) => _send(
    'POST',
    '/session/$id/command',
    body: {
      'command': command,
      'arguments': arguments,
      'agent': ?agent,
      'model': ?model,
    },
    timeout: const Duration(minutes: 30),
  );

  // ---- Files ----
  Future<List<dynamic>> listFiles(String path) async =>
      asList(await _send('GET', '/file', query: {'path': path}));

  Future<Json> readFile(String path) async =>
      asJson(await _send('GET', '/file/content', query: {'path': path}));

  Future<List<String>> findFiles(String query) async => asList(
    await _send('GET', '/find/file', query: {'query': query}),
  ).map((e) => e.toString()).toList();

  Future<List<dynamic>> findText(String pattern) async =>
      asList(await _send('GET', '/find', query: {'pattern': pattern}));

  // ---- Config / providers / auth ----
  Future<Json> getConfig() async => asJson(await _send('GET', '/config'));

  Future<Json> patchConfig(Json patch) async =>
      asJson(await _send('PATCH', '/config', body: patch));

  /// GET /config/providers — configured providers + default model per provider.
  Future<OcProviderCatalog> configProviders() async =>
      OcProviderCatalog.fromJson(
        await _send(
          'GET',
          '/config/providers',
          timeout: const Duration(seconds: 90),
        ),
      );

  /// GET /provider — every known provider + which ones are connected.
  /// Raw `GET /provider` JSON (cached by the Providers screen).
  Future<Object?> allProvidersRaw() => _send('GET', '/provider');

  Future<OcProviderCatalog> allProviders() async =>
      OcProviderCatalog.fromJson(await _send('GET', '/provider'));

  /// PUT /auth/:id with an `ApiAuth` body (BYOK).
  Future<void> setApiKey(String providerId, String key) async {
    await _send('PUT', '/auth/$providerId', body: {'type': 'api', 'key': key});
    unawaited(MarkBrain.wireLater(this));
  }

  /// PUT /auth/:id with an `OAuth` body (`{type: oauth, refresh, access, expires}`),
  /// e.g. GitHub Copilot's device-flow token, stored in OpenCode's auth.json.
  Future<void> setOAuth(
    String providerId, {
    required String refresh,
    String access = '',
    int expires = 0,
  }) async {
    await _send(
      'PUT',
      '/auth/$providerId',
      body: {
        'type': 'oauth',
        'refresh': refresh,
        'access': access,
        'expires': expires,
      },
    );
    unawaited(MarkBrain.wireLater(this));
  }

  // ---- MCP / agents / commands ----
  Future<List<OcMcpServer>> mcpStatus() async => asJson(
    await _send('GET', '/mcp'),
  ).entries.map((e) => OcMcpServer.fromEntry(e.key, e.value)).toList();

  /// POST /mcp — body `{name, config: McpLocalConfig | McpRemoteConfig}`.
  /// Returns the live status map (`{name: {status, error}}`).
  Future<dynamic> addMcp(String name, Json config) => _send(
    'POST',
    '/mcp',
    body: {'name': name, 'config': config},
    timeout: const Duration(seconds: 60),
  );

  /// POST /mcp/:name/disconnect — drops a live server (it shows as disabled).
  Future<void> disconnectMcp(String name) => _send(
    'POST',
    '/mcp/${Uri.encodeComponent(name)}/disconnect',
    timeout: const Duration(seconds: 10),
  );

  /// POST /instance/dispose — reloads config (used after editing opencode.json on disk).
  Future<void> disposeInstance() => _send('POST', '/instance/dispose');

  Future<List<OcAgent>> agents() async =>
      asList(await _send('GET', '/agent')).map(OcAgent.fromJson).toList();

  Future<List<OcCommand>> commands() async =>
      asList(await _send('GET', '/command')).map(OcCommand.fromJson).toList();
}
