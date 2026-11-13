/// Local preview server — banayi hui web app ko phone ke browser/WebView
/// me dikhane ke liye. Ek workspace directory ki static files serve
/// karta hai (ephemeral localhost port).
///
/// Client is ka URL `start_server` tool ke output se uthata hai aur live
/// preview card (WebView) dikhata hai (`findPreviewUrl`).
library;

import 'dart:io';

class PreviewServer {
  static final Map<String, HttpServer> _servers = {};
  static final Map<String, String> _urls = {};

  /// [directory] ke liye preview server shuru karo (pehle se chal raha
  /// ho to wahi URL wapas). URL `http://127.0.0.1` + ephemeral port.
  static Future<String> start(String directory) async {
    final root = Directory(directory).absolute;
    final rootPath = _normalized(root.path);
    final existing = _urls[rootPath];
    if (existing != null && _servers.containsKey(rootPath)) return existing;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final url = 'http://127.0.0.1:${server.port}/';
    _servers[rootPath] = server;
    _urls[rootPath] = url;
    server.listen((req) => _serve(req, rootPath));
    return url;
  }

  static String _normalized(String path) =>
      Uri.file(path).normalizePath().toFilePath();

  /// Request path ko root ke andar resolve karo — bahar nikle to null
  /// (traversal guard). HttpServer khud bhi normalize karta hai, ye
  /// defense-in-depth hai.
  static String? resolve(String rootPath, String requestPath) {
    var path = requestPath;
    if (path == '/' || path.isEmpty) path = '/index.html';
    final resolved = _normalized('$rootPath$path');
    if (resolved != rootPath && !resolved.startsWith('$rootPath/')) {
      return null;
    }
    return resolved;
  }

  static Future<void> _serve(HttpRequest req, String rootPath) async {
    final res = req.response;
    try {
      final resolved = resolve(
        rootPath,
        Uri.decodeComponent(req.uri.path),
      );
      if (resolved == null) {
        res.statusCode = 403;
        await res.close();
        return;
      }
      final file = File(resolved);
      if (!await file.exists()) {
        res.statusCode = 404;
        await res.close();
        return;
      }
      res.headers.contentType = _contentType(resolved);
      await res.addStream(file.openRead());
      await res.close();
    } catch (_) {
      try {
        res.statusCode = 500;
        await res.close();
      } catch (_) {}
    }
  }

  static ContentType _contentType(String path) {
    if (path.endsWith('.html')) return ContentType.html;
    if (path.endsWith('.css')) return ContentType('text', 'css');
    if (path.endsWith('.js')) return ContentType('text', 'javascript');
    if (path.endsWith('.json')) return ContentType.json;
    if (path.endsWith('.png')) return ContentType('image', 'png');
    if (path.endsWith('.jpg') || path.endsWith('.jpeg')) {
      return ContentType('image', 'jpeg');
    }
    if (path.endsWith('.svg')) return ContentType('image', 'svg+xml');
    if (path.endsWith('.ico')) return ContentType('image', 'x-icon');
    if (path.endsWith('.webp')) return ContentType('image', 'webp');
    return ContentType.binary;
  }

  /// Saare preview server band karo (tests / app band hone par).
  static Future<void> stopAll() async {
    for (final s in _servers.values) {
      await s.close(force: true);
    }
    _servers.clear();
    _urls.clear();
  }
}
