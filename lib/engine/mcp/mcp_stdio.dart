/// MCP local (stdio) transport — server process chala kar us ke
/// stdin/stdout par newline-delimited JSON-RPC.
///
/// Phone par process proot Linux ke andar chalta hai (app layer
/// [McpProcessStarter] inject karti hai — wahan node/npx/python jo
/// install ho, wahi chalega). Desktop/tests par seedha OS process.
///
/// Server ki taraf se aane wale requests: `ping` ka jawab milta hai,
/// `roots/list` par khaali list, baaqi (sampling/elicitation) par
/// method-not-found — hum wo capabilities advertise hi nahi karte.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'mcp_client.dart';

/// Local MCP server process shuru karo. [command] argv hai,
/// [environment] config ke (resolve hue) env vars.
typedef McpProcessStarter =
    Future<Process> Function(
      List<String> command,
      Map<String, String> environment,
    );

/// Desktop default — seedha OS process, maujooda env ke upar config env.
Future<Process> nativeMcpProcessStarter(
  List<String> command,
  Map<String, String> environment,
) => Process.start(
  command.first,
  command.skip(1).toList(),
  environment: {...Platform.environment, ...environment},
);

/// Shell command string ko argv me toro (quotes respect karke).
/// Config me command list bhi ho sakti hai aur ek string bhi
/// (add_mcp string likhta hai) — dono yahan ek shakal me aate hain.
List<String> splitShellCommand(String command) {
  final out = <String>[];
  final buf = StringBuffer();
  String? quote;
  var escaped = false;
  for (var i = 0; i < command.length; i++) {
    final c = command[i];
    if (escaped) {
      buf.write(c);
      escaped = false;
    } else if (c == r'\' && quote != "'") {
      escaped = true;
    } else if (quote != null) {
      if (c == quote) {
        quote = null;
      } else {
        buf.write(c);
      }
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == ' ' || c == '\t') {
      if (buf.isNotEmpty) {
        out.add(buf.toString());
        buf.clear();
      }
    } else {
      buf.write(c);
    }
  }
  if (buf.isNotEmpty) out.add(buf.toString());
  return out;
}

/// Config command (list ya ek string) → argv.
List<String> mcpCommandArgv(List<String> command) {
  if (command.length == 1) return splitShellCommand(command.first);
  return command;
}

class McpStdioClient implements McpConnection {
  final McpServerConfig config;
  final McpProcessStarter _starter;

  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  final _pending = <int, Completer<Map<String, Object?>>>{};
  final _stderrTail = <String>[];
  int _id = 0;
  bool _initialized = false;
  bool _closed = false;
  int? _exitCode;

  McpStdioClient(this.config, {McpProcessStarter? starter})
    : _starter = starter ?? nativeMcpProcessStarter;

  @override
  bool get isInitialized => _initialized;

  @override
  Future<void> initialize() async {
    final argv = mcpCommandArgv(config.command);
    if (argv.isEmpty) {
      throw McpException('Server "${config.name}" ka command khaali hai.');
    }
    final Process proc;
    try {
      proc = await _starter(argv, config.environment);
    } catch (e) {
      throw McpException(
        'Local MCP server "${config.name}" start nahi hua '
        '(${argv.first}): $e',
      );
    }
    _process = proc;
    _stdoutSub = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(_onLine, onError: (_) {});
    _stderrSub = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
          _stderrTail.add(line);
          if (_stderrTail.length > 20) _stderrTail.removeAt(0);
        }, onError: (_) {});
    unawaited(
      proc.exitCode.then((code) {
        _exitCode = code;
        _failAll(
          'Local MCP server "${config.name}" band ho gaya (exit $code)'
          '${_stderrTail.isEmpty ? '' : ': ${_stderrTail.last}'}',
        );
      }),
    );
    await _rpc('initialize', {
      'protocolVersion': '2025-03-26',
      'capabilities': {},
      'clientInfo': {'name': 'Mark', 'version': '1.0.0'},
    });
    _send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
    _initialized = true;
  }

  @override
  Future<List<McpToolDef>> listTools() async {
    final res = await _rpc('tools/list', {});
    final tools = (res['tools'] as List?) ?? const [];
    return tools.whereType<Map>().map(McpToolDef.fromJson).toList();
  }

  @override
  Future<String> callTool(String name, Map<String, Object?> args) async {
    final res = await _rpc('tools/call', {'name': name, 'arguments': args});
    return mcpToolResultText(res);
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _failAll('MCP connection band kar di gayi.');
    unawaited(_stdoutSub?.cancel());
    unawaited(_stderrSub?.cancel());
    final proc = _process;
    if (proc != null) {
      // Pehle stdin band (server khud band ho jaye), phir kill.
      unawaited(proc.stdin.close().catchError((_) {}));
      proc.kill();
    }
  }

  void _failAll(String message) {
    final pending = _pending.values.toList();
    _pending.clear();
    for (final c in pending) {
      if (!c.isCompleted) c.completeError(McpException(message));
    }
  }

  void _send(Map<String, Object?> message) {
    final proc = _process;
    if (proc == null || _closed) return;
    try {
      proc.stdin.writeln(jsonEncode(message));
    } catch (_) {
      // Process mar gaya — exitCode handler pending fail kar dega.
    }
  }

  Future<Map<String, Object?>> _rpc(
    String method,
    Map<String, Object?> params,
  ) {
    if (_exitCode != null) {
      return Future.error(
        McpException(
          'Local MCP server "${config.name}" band hai (exit $_exitCode)'
          '${_stderrTail.isEmpty ? '' : ': ${_stderrTail.last}'}. '
          'Engine reload par dobara start hoga.',
        ),
      );
    }
    final id = ++_id;
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    _send({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params});
    return completer.future.timeout(
      config.timeout,
      onTimeout: () {
        _pending.remove(id);
        throw McpException(
          'Local MCP server "${config.name}" ne $method ka jawab '
          '${config.timeout.inSeconds}s me nahi diya.',
        );
      },
    );
  }

  void _onLine(String line) {
    final t = line.trim();
    if (t.isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(t);
    } catch (_) {
      return; // Server ne stdout par log likh diya — ignore.
    }
    if (decoded is! Map) return;
    final msg = decoded.cast<String, Object?>();
    final id = msg['id'];
    final method = msg['method'];
    if (method is String && id != null) {
      // Server → client request.
      _answerServerRequest(id, method);
      return;
    }
    if (id is! int) return; // Notification — kuch nahi karna.
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    final error = msg['error'];
    if (error is Map) {
      completer.completeError(
        McpException((error['message'] ?? 'Unknown MCP error').toString()),
      );
      return;
    }
    final result = msg['result'];
    completer.complete(
      result is Map ? result.cast<String, Object?>() : const {},
    );
  }

  void _answerServerRequest(Object id, String method) {
    switch (method) {
      case 'ping':
        _send({'jsonrpc': '2.0', 'id': id, 'result': {}});
      case 'roots/list':
        _send({
          'jsonrpc': '2.0',
          'id': id,
          'result': {'roots': []},
        });
      default:
        _send({
          'jsonrpc': '2.0',
          'id': id,
          'error': {'code': -32601, 'message': 'Method not supported: $method'},
        });
    }
  }
}
