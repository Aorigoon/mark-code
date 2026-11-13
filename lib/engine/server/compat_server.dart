/// OpenCode-compatible HTTP+SSE server — "apne aap ko OpenCode banana".
///
/// mark-app ka Flutter client pehle se OpenCode ki API se baat karta hai
/// (GET /global/health, POST /session, POST /session/:id/prompt_async,
/// GET /event SSE...). Ye server wahi endpoints Dart me implement karta
/// hai, taake client ko pata bhi na chale ke peeche OpenCode nahi,
/// Mark Engine hai. Koi UI change nahi chahiye.
///
/// Ye OpenCode ka protocol implement karta hai (MIT open-source spec),
/// OpenCode ki free-tier service ka istemal NAHI karta — requests user
/// ki apni key se uske apne provider ko jati hain (BYOK).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../engine_config.dart';
import '../loop/agent_loop.dart';
import '../loop/strict_rules.dart';
import '../memory/engine_memory.dart';
import '../providers/model_listing.dart';
import '../providers/provider.dart';
import '../providers/registry.dart';
import '../tools/builtin_tools.dart';
import '../tools/tool.dart';

class EngineSession {
  final String id;
  final String directory;
  String title;
  final List<ChatMessage> messages = [];
  final DateTime createdAt = DateTime.now();
  DateTime updatedAt = DateTime.now();

  EngineSession({
    required this.id,
    required this.directory,
    required this.title,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'projectID': 'mark-code',
        'directory': directory,
        'title': title,
        'version': '0.1.0',
        'time': {
          'created': createdAt.millisecondsSinceEpoch,
          'updated': updatedAt.millisecondsSinceEpoch,
        },
      };
}

/// Ek provider ki cached model list + fetch ka waqt.
class _CachedModels {
  final Map<String, Object?> models;
  final DateTime fetchedAt;
  const _CachedModels(this.models, this.fetchedAt);
}

/// Mark Engine ka local server.
class MarkEngineServer {
  static const defaultHost = '127.0.0.1';
  static const defaultPort = 4096;

  final EngineConfig config;
  final Future<String?> Function(String providerId) keyProvider;

  /// PUT /auth/:id se aane wali key ko save karta hai. Production me
  /// SecretStore se wired hota hai (Android Keystore-encrypted); null ho
  /// to key sirf memory me rehti hai (tests ke liye).
  final Future<void> Function(String providerId, String key)? keySaver;

  /// Async hai kyunki mobile par workspace (guest path) ko host path me
  /// badalne ke liye proot env chahiye jo bootstrap par milta hai.
  final Future<ToolContext> Function(String workspaceDir) contextFactory;
  final EngineMemory? memory;

  /// Models lane ka tareeqa — null ho to asal [fetchProviderModels]
  /// (live /models + fallback). Tests fake dete hain.
  final ModelFetcher? modelFetcher;

  HttpServer? _server;
  final Map<String, EngineSession> _sessions = {};
  final List<StreamController<String>> _sseClients = [];

  /// keySaver null ho to PUT /auth ki keys yahan rehti hain.
  final Map<String, String> _memoryKeys = {};

  /// Provider models ki cache (30 min TTL) + in-flight fetches, taake
  /// GET /provider har dafa network par na jaye.
  final Map<String, _CachedModels> _modelCache = {};
  final Map<String, Future<Map<String, Object?>>> _modelFetches = {};
  int _seq = 0;

  bool get isRunning => _server != null;
  int get port => _server?.port ?? defaultPort;

  MarkEngineServer({
    required this.config,
    required this.keyProvider,
    required this.contextFactory,
    this.keySaver,
    this.memory,
    this.modelFetcher,
  });

  Future<void> start({
    String host = defaultHost,
    int port = defaultPort,
  }) async {
    if (_server != null) return;
    _server = await HttpServer.bind(host, port);
    _server!.listen(_handle);
  }

  Future<void> stop() async {
    for (final c in _sseClients) {
      await c.close();
    }
    _sseClients.clear();
    await _server?.close(force: true);
    _server = null;
  }

  String _nextId(String prefix) => '${prefix}_${++_seq}_'
      '${DateTime.now().millisecondsSinceEpoch}';

  void _emit(String type, Map<String, Object?> data) {
    final line = 'data: ${jsonEncode({'type': type, ...data})}\n\n';
    for (final c in List.of(_sseClients)) {
      if (!c.isClosed) c.add(line);
    }
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type');
    if (req.method == 'OPTIONS') {
      res.statusCode = 200;
      await res.close();
      return;
    }
    try {
      final segments = req.uri.pathSegments;
      if (req.method == 'GET' && req.uri.path == '/global/health') {
        return await _json(res, {
          'healthy': true,
          'version': 'mark-engine/0.1.0',
        });
      }
      if (req.method == 'GET' && req.uri.path == '/event') {
        return await _handleSse(req);
      }
      if (req.method == 'GET' && req.uri.path == '/config') {
        return await _json(res, {
          'providers': ProviderCatalog.all
              .map((p) => {
                    'id': p.id,
                    'name': p.label,
                    'available': p.availableNow,
                  })
              .toList(),
        });
      }
      if (req.method == 'GET' && req.uri.path == '/provider') {
        return await _json(res, await _providerCatalogJson());
      }
      if (req.method == 'GET' && req.uri.path == '/config/providers') {
        return await _json(res, await _providerCatalogJson());
      }
      if (segments.isNotEmpty && segments[0] == 'auth') {
        return await _handleAuth(req, segments);
      }
      if (segments.isNotEmpty && segments[0] == 'session') {
        return await _handleSession(req, segments);
      }
      res.statusCode = 404;
      return await _json(res, {'error': 'Unknown route: ${req.uri.path}'});
    } catch (e) {
      res.statusCode = 500;
      return await _json(res, {'error': e.toString()});
    }
  }

  /// GET /provider aur GET /config/providers ka jawab — OpenCode wali
  /// shakal (`all`/`providers`, `default`, `connected`). `connected` me
  /// wahi provider aate hain jin ki key save hai, taake Providers screen
  /// "Connected" dikhaye aur MarkBrain wiring kaam kare. `models` live
  /// fetch hote hain (parallel, 10s cap) — baghair is ke model picker
  /// khaali rehta hai.
  Future<Map<String, Object?>> _providerCatalogJson() async {
    final connected = <String>[];
    final entries = <({ProviderInfo info, String? key, bool isConnected})>[];
    for (final p in ProviderCatalog.all) {
      final key = await keyProvider(p.id);
      final isConnected =
          (key != null && key.isNotEmpty) || _memoryKeys.containsKey(p.id);
      if (isConnected) connected.add(p.id);
      entries.add((info: p, key: key, isConnected: isConnected));
    }
    final modelsList = await Future.wait(
      entries.map((e) => _modelsFor(e.info, e.key, e.isConnected)),
    );
    final all = <Map<String, Object?>>[];
    for (var i = 0; i < entries.length; i++) {
      final p = entries[i].info;
      all.add({
        'id': p.id,
        'name': p.label,
        'env': ['${p.id.toUpperCase()}_API_KEY'],
        'models': modelsList[i],
      });
    }
    return {
      'all': all,
      'providers': all,
      'default': <String, Object?>{},
      'connected': connected,
    };
  }

  /// Ek provider ke models — cache, warna live fetch (ya fallback).
  /// Sirf connected providers ke liye fetch hota hai, siwa OpenRouter
  /// ke (us ka /models public hai, baghair key ke bhi list milti hai) —
  /// baaqi ke liye network call fazool hai.
  Future<Map<String, Object?>> _modelsFor(
    ProviderInfo info,
    String? key,
    bool connected,
  ) async {
    if (!connected && info.id != 'openrouter') return {};
    final cached = _modelCache[info.id];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) <
            const Duration(minutes: 30)) {
      return cached.models;
    }
    final inFlight = _modelFetches[info.id];
    if (inFlight != null) return inFlight;
    final fut = (modelFetcher ?? fetchProviderModels)(info, apiKey: key);
    _modelFetches[info.id] = fut;
    try {
      final models = await fut;
      _modelCache[info.id] = _CachedModels(models, DateTime.now());
      return models;
    } catch (_) {
      // Fetcher phat gaya to bhi /provider 500 nahi hoga — fallback dikhega.
      return fallbackModels(info.id);
    } finally {
      _modelFetches.remove(info.id);
    }
  }

  Future<void> _handleAuth(HttpRequest req, List<String> segments) async {
    final res = req.response;
    // GET /auth — save ki hui keys ki list.
    if (req.method == 'GET' && segments.length == 1) {
      final list = <Map<String, Object?>>[];
      for (final p in ProviderCatalog.all) {
        final key = await keyProvider(p.id);
        if ((key != null && key.isNotEmpty) ||
            _memoryKeys.containsKey(p.id)) {
          list.add({'type': 'api', 'providerID': p.id});
        }
      }
      return _json(res, list);
    }
    if (segments.length < 2) {
      res.statusCode = 404;
      return _json(res, {'error': 'Provider id chahiye.'});
    }
    final providerId = segments[1];
    // PUT /auth/:id — key save karo (BYOK). App ka Providers screen isi
    // se key bhejta hai; is route ke baghair "Unknown route" 404 aata tha.
    if (req.method == 'PUT' && segments.length == 2) {
      final body = await _readJson(req);
      final type = (body['type'] as String?) ?? 'api';
      String key = '';
      if (type == 'oauth') {
        // OAuth: access token ho to wahi key hai, warna refresh token.
        key = (body['access'] as String?) ?? '';
        if (key.isEmpty) key = (body['refresh'] as String?) ?? '';
      } else {
        key = (body['key'] as String?) ?? '';
      }
      if (key.isEmpty) {
        res.statusCode = 400;
        return _json(res, {'error': 'Key khaali hai.'});
      }
      if (keySaver != null) {
        await keySaver!(providerId, key);
      } else {
        _memoryKeys[providerId] = key;
      }
      // Nayi key = models dobara fetch hon (purani cache bekaar hai).
      _modelCache.remove(providerId);
      return _json(res, {'type': type, 'providerID': providerId});
    }
    res.statusCode = 404;
    return _json(res, {'error': 'Unknown auth route.'});
  }

  Future<void> _handleSse(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Content-Type', 'text/event-stream');
    res.headers.set('Cache-Control', 'no-cache');
    res.headers.set('Connection', 'keep-alive');
    final controller = StreamController<String>();
    _sseClients.add(controller);
    controller.stream.listen(
      res.write,
      onDone: () async => await res.close(),
    );
    controller.add(': connected\n\n');
    await res.done.then((_) {
      _sseClients.remove(controller);
      controller.close();
    });
  }

  Future<void> _handleSession(HttpRequest req, List<String> segments) async {
    final res = req.response;
    // POST /session — nayi session.
    if (req.method == 'POST' && segments.length == 1) {
      final body = await _readJson(req);
      final session = EngineSession(
        id: _nextId('ses'),
        directory: (body['directory'] as String?) ?? config.workspaceDir,
        title: (body['title'] as String?) ?? 'New session',
      );
      _sessions[session.id] = session;
      _emit('session.created', {'session': session.toJson()});
      res.statusCode = 201;
      return _json(res, session.toJson());
    }
    // GET /session — list (optional ?directory= filter).
    if (req.method == 'GET' && segments.length == 1) {
      final dir = req.uri.queryParameters['directory'];
      final list = _sessions.values
          .where((s) => dir == null || s.directory == dir)
          .map((s) => s.toJson())
          .toList();
      return _json(res, list);
    }
    if (segments.length < 2) {
      res.statusCode = 404;
      return _json(res, {'error': 'Session id chahiye.'});
    }
    final session = _sessions[segments[1]];
    if (session == null) {
      res.statusCode = 404;
      return _json(res, {'error': 'Session nahi mili.'});
    }
    // GET /session/:id
    if (req.method == 'GET' && segments.length == 2) {
      return _json(res, session.toJson());
    }
    // DELETE /session/:id
    if (req.method == 'DELETE' && segments.length == 2) {
      _sessions.remove(session.id);
      _emit('session.deleted', {'sessionID': session.id});
      return _json(res, {'deleted': true});
    }
    // GET /session/:id/message
    if (req.method == 'GET' &&
        segments.length == 3 &&
        segments[2] == 'message') {
      return _json(res, {
        'messages': session.messages
            .asMap()
            .entries
            .map((e) => {
                  'id': 'msg_${e.key}',
                  'sessionID': session.id,
                  'role': e.value.role,
                  'time': {'created': 0, 'updated': 0},
                  'parts': [
                    {
                      'id': 'prt_${e.key}',
                      'type': 'text',
                      'text': e.value.content ?? '',
                    },
                  ],
                })
            .toList(),
      });
    }
    // POST /session/:id/prompt_async — turant jawab, kaam background me.
    if (req.method == 'POST' &&
        segments.length == 3 &&
        segments[2] == 'prompt_async') {
      final body = await _readJson(req);
      final text = _extractPromptText(body);
      final messageId = _nextId('msg');
      session.messages.add(ChatMessage.user(text));
      session.updatedAt = DateTime.now();
      _emit('message.created', {
        'message': {
          'id': messageId,
          'sessionID': session.id,
          'role': 'user',
          'time': {'created': 0, 'updated': 0},
        },
      });
      // Background run — response turant.
      unawaited(_runPrompt(session, text, body));
      res.statusCode = 201;
      return _json(res, {
        'id': messageId,
        'sessionID': session.id,
        'role': 'user',
      });
    }
    res.statusCode = 404;
    return _json(res, {'error': 'Unknown session route.'});
  }

  Future<void> _runPrompt(
    EngineSession session,
    String text,
    Map<String, Object?> body,
  ) async {
    final messageId = _nextId('msg');
    final partId = _nextId('prt');
    _emit('message.created', {
      'message': {
        'id': messageId,
        'sessionID': session.id,
        'role': 'assistant',
        'time': {'created': 0, 'updated': 0},
      },
    });
    final apiKey = await keyProvider(config.providerId);
    if (apiKey == null || apiKey.isEmpty) {
      _emit('message.part.updated', {
        'part': {
          'id': partId,
          'sessionID': session.id,
          'messageID': messageId,
          'type': 'text',
          'text': 'API key nahi mili. Settings me ${config.providerId} '
              'ki key lagao (BYOK).',
        },
      });
      _emit('session.idle', {'sessionID': session.id});
      return;
    }
    ChatProvider provider;
    try {
      provider = ProviderRegistry.build(
        providerId: config.providerId,
        apiKey: apiKey,
      );
    } catch (e) {
      _emit('message.part.updated', {
        'part': {
          'id': partId,
          'sessionID': session.id,
          'messageID': messageId,
          'type': 'text',
          'text': e.toString(),
        },
      });
      _emit('session.idle', {'sessionID': session.id});
      return;
    }
    final model = (body['model'] as String?) ?? config.model;
    final ctx = await contextFactory(session.directory);
    final loop = AgentLoop(
      provider: provider,
      model: model,
      tools: defaultTools(),
      toolContext: ctx,
      maxSteps: config.maxSteps,
      contextBudgetTokens: config.contextBudgetTokens,
    );
    final buf = StringBuffer();
    final result = await loop.run(
      systemPrompt: Constitution.buildSystemPrompt(
        agentIdentity: 'You are Mark, a helpful AI coding agent inside '
            'the Mark Code app. You work in the project at '
            '${session.directory}.',
        projectMemory: memory?.buildBlock(),
      ),
      history: List.of(session.messages),
      onEvent: (event) {
        if (event is AgentTextEvent) {
          buf.write(event.text);
          _emit('message.part.updated', {
            'part': {
              'id': partId,
              'sessionID': session.id,
              'messageID': messageId,
              'type': 'text',
              'text': buf.toString(),
            },
          });
        } else if (event is AgentToolCallEvent) {
          _emit('message.part.updated', {
            'part': {
              'id': _nextId('prt'),
              'sessionID': session.id,
              'messageID': messageId,
              'type': 'tool',
              'tool': event.call.name,
              'state': {'status': 'running'},
            },
          });
        }
      },
    );
    session.messages.add(ChatMessage.assistant(result.text));
    session.updatedAt = DateTime.now();
    _emit('message.updated', {
      'message': {
        'id': messageId,
        'sessionID': session.id,
        'role': 'assistant',
        'finish': result.finishReason,
      },
    });
    _emit('session.idle', {'sessionID': session.id});
  }

  String _extractPromptText(Map<String, Object?> body) {
    final parts = body['parts'] as List?;
    if (parts != null) {
      final texts = <String>[];
      for (final p in parts) {
        if (p is Map<String, Object?> && p['type'] == 'text') {
          texts.add((p['text'] as String?) ?? '');
        }
      }
      if (texts.isNotEmpty) return texts.join('\n');
    }
    return (body['text'] as String?) ?? '';
  }

  Future<Map<String, Object?>> _readJson(HttpRequest req) async {
    try {
      final text = await utf8.decoder.bind(req).join();
      if (text.isEmpty) return {};
      final decoded = jsonDecode(text);
      return decoded is Map<String, Object?> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _json(HttpResponse res, Object data) async {
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(data));
    await res.close();
  }
}
