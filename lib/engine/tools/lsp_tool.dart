/// LSP tool — language server se definition, references, hover,
/// symbols aur call hierarchy.
///
/// Har language ka server proot ke andar chalta hai (jo install ho):
/// Dart ke liye `dart language-server`, TypeScript ke liye
/// `typescript-language-server`, Python ke liye `pyright-langserver`
/// waghera. Server na mile to error me install command aata hai.
/// Client workspace+language par cache hota hai — pehli call server
/// start karti hai, baaqi wahi process use karti hain.
///
/// Had: diagnostics operation nahi hai (server publishDiagnostics
/// bhejta hai, wo ignore hota hai — analyze/test verify loop ka kaam
/// hai). Rename/formatting bhi nahi — edit_file/apply_patch hain.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../providers/provider.dart';
import 'tool.dart';

class _LangServer {
  final String languageId;

  /// Try karne wale commands, pehla jo chal jaye.
  final List<List<String>> candidates;

  /// Server na mile to user/agent ko install ka tareeqa.
  final String installHint;

  const _LangServer(this.languageId, this.candidates, this.installHint);
}

const _servers = <String, _LangServer>{
  'dart': _LangServer('dart', [
    ['dart', 'language-server'],
  ], 'Dart SDK ke saath aata hai — `which dart` check karo.'),
  'ts': _LangServer('typescript', [
    ['typescript-language-server', '--stdio'],
  ], 'npm i -g typescript-language-server typescript'),
  'tsx': _LangServer('typescriptreact', [
    ['typescript-language-server', '--stdio'],
  ], 'npm i -g typescript-language-server typescript'),
  'js': _LangServer('javascript', [
    ['typescript-language-server', '--stdio'],
  ], 'npm i -g typescript-language-server typescript'),
  'jsx': _LangServer('javascriptreact', [
    ['typescript-language-server', '--stdio'],
  ], 'npm i -g typescript-language-server typescript'),
  'mjs': _LangServer('javascript', [
    ['typescript-language-server', '--stdio'],
  ], 'npm i -g typescript-language-server typescript'),
  'cjs': _LangServer('javascript', [
    ['typescript-language-server', '--stdio'],
  ], 'npm i -g typescript-language-server typescript'),
  'py': _LangServer('python', [
    ['pyright-langserver', '--stdio'],
    ['pylsp'],
  ], 'npm i -g pyright  (ya pip install python-lsp-server)'),
  'go': _LangServer('go', [
    ['gopls'],
  ], 'go install golang.org/x/tools/gopls@latest'),
  'rs': _LangServer('rust', [
    ['rust-analyzer'],
  ], 'rustup component add rust-analyzer'),
  'c': _LangServer('c', [
    ['clangd'],
  ], 'apt-get install -y clangd'),
  'h': _LangServer('c', [
    ['clangd'],
  ], 'apt-get install -y clangd'),
  'cpp': _LangServer('cpp', [
    ['clangd'],
  ], 'apt-get install -y clangd'),
  'hpp': _LangServer('cpp', [
    ['clangd'],
  ], 'apt-get install -y clangd'),
  'cc': _LangServer('cpp', [
    ['clangd'],
  ], 'apt-get install -y clangd'),
  'java': _LangServer('java', [
    ['jdtls'],
  ], 'apt-get install -y jdtls (ya Eclipse JDT LS manually)'),
  'kt': _LangServer('kotlin', [
    ['kotlin-language-server'],
  ], 'kotlin-language-server GitHub releases se install karo.'),
  'kts': _LangServer('kotlin', [
    ['kotlin-language-server'],
  ], 'kotlin-language-server GitHub releases se install karo.'),
  'swift': _LangServer('swift', [
    ['sourcekit-lsp'],
  ], 'Swift toolchain ke saath aata hai.'),
  'rb': _LangServer('ruby', [
    ['ruby-lsp'],
    ['solargraph', 'stdio'],
  ], 'gem install ruby-lsp'),
  'php': _LangServer('php', [
    ['intelephense', '--stdio'],
  ], 'npm i -g intelephense'),
  'lua': _LangServer('lua', [
    ['lua-language-server'],
  ], 'apt-get install -y lua-language-server'),
  'sh': _LangServer('shellscript', [
    ['bash-language-server', 'start'],
  ], 'npm i -g bash-language-server'),
  'bash': _LangServer('shellscript', [
    ['bash-language-server', 'start'],
  ], 'npm i -g bash-language-server'),
  'html': _LangServer('html', [
    ['vscode-html-language-server', '--stdio'],
  ], 'npm i -g vscode-langservers-extracted'),
  'css': _LangServer('css', [
    ['vscode-css-language-server', '--stdio'],
  ], 'npm i -g vscode-langservers-extracted'),
  'json': _LangServer('json', [
    ['vscode-json-language-server', '--stdio'],
  ], 'npm i -g vscode-langservers-extracted'),
  'yaml': _LangServer('yaml', [
    ['yaml-language-server', '--stdio'],
  ], 'npm i -g yaml-language-server'),
  'yml': _LangServer('yaml', [
    ['yaml-language-server', '--stdio'],
  ], 'npm i -g yaml-language-server'),
  'md': _LangServer('markdown', [
    ['marksman', 'server'],
  ], 'marksman GitHub releases se install karo.'),
};

const _symbolKinds = {
  1: 'File',
  2: 'Module',
  3: 'Namespace',
  4: 'Package',
  5: 'Class',
  6: 'Method',
  7: 'Property',
  8: 'Field',
  9: 'Constructor',
  10: 'Enum',
  11: 'Interface',
  12: 'Function',
  13: 'Variable',
  14: 'Constant',
  15: 'String',
  16: 'Number',
  17: 'Boolean',
  18: 'Array',
  19: 'Object',
  20: 'Key',
  21: 'Null',
  22: 'EnumMember',
  23: 'Struct',
  24: 'Event',
  25: 'Operator',
  26: 'TypeParameter',
};

class LspTool extends Tool {
  @override
  bool get isReadOnly => true;

  /// workspace+language → chalta hua client (process dobara start
  /// karna mehenga hai, khaas kar pehli indexing).
  static final _clients = <String, Future<_LspClient>>{};

  /// Engine band hote waqt saare language servers band karo.
  static Future<void> closeAll() async {
    final clients = _clients.values.toList();
    _clients.clear();
    for (final f in clients) {
      try {
        (await f).close();
      } catch (_) {}
    }
  }

  @override
  Duration? get timeoutOverride => const Duration(minutes: 3);

  @override
  ToolDefinition get definition => const ToolDefinition(
    name: 'lsp',
    description:
        'Language server queries: goToDefinition, findReferences, '
        'hover, documentSymbol, workspaceSymbol, goToImplementation, '
        'prepareCallHierarchy, incomingCalls, outgoingCalls. line and '
        'character are 1-based. Prefer this over search_text for '
        'symbol navigation when a language server is installed.',
    parameters: {
      'type': 'object',
      'properties': {
        'operation': {
          'type': 'string',
          'description':
              'goToDefinition | findReferences | hover | '
              'documentSymbol | workspaceSymbol | goToImplementation | '
              'prepareCallHierarchy | incomingCalls | outgoingCalls',
        },
        'file_path': {
          'type': 'string',
          'description': 'Workspace-relative file path.',
        },
        'line': {'type': 'integer', 'description': '1-based line.'},
        'character': {
          'type': 'integer',
          'description': '1-based character (column).',
        },
        'query': {
          'type': 'string',
          'description': 'workspaceSymbol ke liye symbol naam.',
        },
      },
      'required': ['operation'],
    },
  );

  @override
  Future<ToolResult> execute(Map<String, Object?> args, ToolContext ctx) async {
    try {
      final op = ((args['operation'] as String?) ?? '').trim();
      const ops = {
        'goToDefinition',
        'findReferences',
        'hover',
        'documentSymbol',
        'workspaceSymbol',
        'goToImplementation',
        'prepareCallHierarchy',
        'incomingCalls',
        'outgoingCalls',
      };
      if (!ops.contains(op)) {
        return ToolResult.fail('operation in me se ek ho: ${ops.join(', ')}');
      }
      final filePath = ((args['file_path'] as String?) ?? '').trim();
      if (op != 'workspaceSymbol' && filePath.isEmpty) {
        return const ToolResult.fail('file_path chahiye.');
      }
      final rel = filePath.isEmpty ? '' : _relative(ctx, filePath);
      final ext = rel.contains('.') ? rel.split('.').last.toLowerCase() : '';
      // workspaceSymbol ke liye file na ho to Dart server default —
      // workspace me jo language hai us ki file_path dena behtar hai.
      final server =
          _servers[ext] ?? (op == 'workspaceSymbol' ? _servers['dart']! : null);
      if (server == null) {
        return ToolResult.fail(
          '.$ext files ke liye koi language server configured nahi hai. '
          'search_text use karo.',
        );
      }
      final rootGuest = ctx.guestWorkspaceDir ?? ctx.workspaceDir;
      final rootUri = Uri.file(rootGuest).toString();
      final key = '$rootUri|${server.languageId}';
      var clientFuture = _clients[key];
      if (clientFuture == null) {
        clientFuture = _startClient(ctx, server, rootUri, rootGuest);
        _clients[key] = clientFuture;
        // Fail ho to cache se hatao taake install ke baad retry chale.
        // Block body zaroori hai — remove() wahi errored future
        // wapas karta hai, arrow se wo unhandled error ban jata.
        unawaited(
          clientFuture.then(
            (_) {},
            onError: (Object _) {
              _clients.remove(key);
            },
          ),
        );
      }
      final client = await clientFuture;

      String? uri;
      if (rel.isNotEmpty) {
        uri = Uri.file('$rootGuest/$rel').toString();
        final hostFile = File('${ctx.workspaceDir}/$rel');
        if (!await hostFile.exists()) {
          return ToolResult.fail('File nahi mili: $filePath');
        }
        await client.syncDocument(
          uri,
          server.languageId,
          await hostFile.readAsString(),
        );
      }
      final line = ((args['line'] as num?)?.toInt() ?? 1) - 1;
      final character = ((args['character'] as num?)?.toInt() ?? 1) - 1;
      Map<String, Object?> positionParams() => {
        'textDocument': {'uri': uri},
        'position': {
          'line': line < 0 ? 0 : line,
          'character': character < 0 ? 0 : character,
        },
      };

      switch (op) {
        case 'goToDefinition':
          return ToolResult.ok(
            _formatLocations(
              await client.request('textDocument/definition', positionParams()),
              rootUri,
            ),
          );
        case 'goToImplementation':
          return ToolResult.ok(
            _formatLocations(
              await client.request(
                'textDocument/implementation',
                positionParams(),
              ),
              rootUri,
            ),
          );
        case 'findReferences':
          final params = positionParams()
            ..['context'] = {'includeDeclaration': true};
          return ToolResult.ok(
            _formatLocations(
              await client.request('textDocument/references', params),
              rootUri,
            ),
          );
        case 'hover':
          final res = await client.request(
            'textDocument/hover',
            positionParams(),
          );
          return ToolResult.ok(_formatHover(res));
        case 'documentSymbol':
          final res = await client.request('textDocument/documentSymbol', {
            'textDocument': {'uri': uri},
          });
          return ToolResult.ok(_formatSymbols(res, rootUri));
        case 'workspaceSymbol':
          final query = ((args['query'] as String?) ?? '').trim();
          if (query.isEmpty) {
            return const ToolResult.fail(
              'workspaceSymbol ke liye query chahiye.',
            );
          }
          final res = await client.request('workspace/symbol', {
            'query': query,
          });
          return ToolResult.ok(_formatSymbols(res, rootUri));
        case 'prepareCallHierarchy':
          final res = await client.request(
            'textDocument/prepareCallHierarchy',
            positionParams(),
          );
          return ToolResult.ok(_formatCallItems(res, rootUri));
        case 'incomingCalls':
        case 'outgoingCalls':
          final prepared = await client.request(
            'textDocument/prepareCallHierarchy',
            positionParams(),
          );
          final items = prepared is List ? prepared : const [];
          if (items.isEmpty || items.first is! Map) {
            return const ToolResult.ok('Call hierarchy item nahi mila.');
          }
          final method = op == 'incomingCalls'
              ? 'callHierarchy/incomingCalls'
              : 'callHierarchy/outgoingCalls';
          final res = await client.request(method, {
            'item': (items.first as Map).cast<String, Object?>(),
          });
          return ToolResult.ok(
            _formatCalls(res, rootUri, incoming: op == 'incomingCalls'),
          );
        default:
          return ToolResult.fail('operation samajh nahi aaya: $op');
      }
    } catch (e) {
      return ToolResult.fail('LSP fail: $e');
    }
  }

  Future<_LspClient> _startClient(
    ToolContext ctx,
    _LangServer server,
    String rootUri,
    String rootGuest,
  ) async {
    Object? lastError;
    for (final command in server.candidates) {
      final client = _LspClient(command);
      try {
        await client.start(ctx, rootUri, rootGuest);
        return client;
      } catch (e) {
        lastError = e;
        client.close();
      }
    }
    throw StateError(
      '${server.languageId} language server nahi chala '
      '(${server.candidates.map((c) => c.first).join(' / ')}). '
      'Install: ${server.installHint} '
      'Asal error: $lastError',
    );
  }

  /// Model wala path (relative / guest-absolute / host-absolute) →
  /// workspace-relative.
  static String _relative(ToolContext ctx, String path) {
    var p = path.trim();
    final guest = ctx.guestWorkspaceDir;
    if (guest != null && p.startsWith('$guest/')) {
      p = p.substring(guest.length + 1);
    } else if (p.startsWith('${ctx.workspaceDir}/')) {
      p = p.substring(ctx.workspaceDir.length + 1);
    } else if (p.startsWith('/')) {
      throw ArgumentError('Path workspace ke bahar hai: $path');
    }
    if (p.split('/').contains('..')) {
      throw ArgumentError('Path workspace ke bahar hai: $path');
    }
    return p;
  }

  static String _relUri(String uri, String rootUri) {
    var u = uri;
    if (u.startsWith('$rootUri/')) u = u.substring(rootUri.length + 1);
    return Uri.decodeComponent(u);
  }

  static String _formatLocations(Object? res, String rootUri) {
    final list = res is List ? res : (res == null ? const [] : [res]);
    if (list.isEmpty) return 'Kuch nahi mila.';
    final out = <String>[];
    for (final item in list) {
      if (item is! Map) continue;
      // Location {uri, range} ya LocationLink {targetUri, targetRange}.
      final uri = (item['uri'] ?? item['targetUri'] ?? '').toString();
      final range =
          (item['range'] ?? item['targetSelectionRange'] ?? item['targetRange'])
              as Map?;
      final start = range?['start'] as Map?;
      final line = ((start?['line'] as num?)?.toInt() ?? 0) + 1;
      final character = ((start?['character'] as num?)?.toInt() ?? 0) + 1;
      out.add('${_relUri(uri, rootUri)}:$line:$character');
      if (out.length >= 100) break;
    }
    return out.isEmpty ? 'Kuch nahi mila.' : out.join('\n');
  }

  static String _formatHover(Object? res) {
    if (res is! Map) return 'Hover info nahi mili.';
    final contents = res['contents'];
    String textOf(Object? c) {
      if (c is String) return c;
      if (c is Map) {
        final v = c['value'];
        if (v is String) return v;
      }
      if (c is List) return c.map(textOf).where((s) => s.isNotEmpty).join('\n');
      return '';
    }

    final text = textOf(contents).trim();
    return text.isEmpty ? 'Hover info nahi mili.' : truncateOutput(text, 4000);
  }

  static String _formatSymbols(Object? res, String rootUri) {
    final list = res is List ? res : const [];
    if (list.isEmpty) return 'Koi symbol nahi mila.';
    final out = <String>[];
    void walk(Map item, int depth) {
      if (out.length >= 200) return;
      final name = (item['name'] ?? '').toString();
      final kind = _symbolKinds[(item['kind'] as num?)?.toInt()] ?? 'Symbol';
      // DocumentSymbol: range; SymbolInformation: location.
      final location = item['location'] as Map?;
      final range =
          (item['selectionRange'] ?? item['range'] ?? location?['range'])
              as Map?;
      final start = range?['start'] as Map?;
      final line = ((start?['line'] as num?)?.toInt() ?? 0) + 1;
      final uri = location?['uri']?.toString();
      final where = uri != null
          ? '${_relUri(uri, rootUri)}:$line'
          : 'line $line';
      out.add('${'  ' * depth}$kind $name ($where)');
      final children = item['children'];
      if (children is List) {
        for (final c in children.whereType<Map>()) {
          walk(c, depth + 1);
        }
      }
    }

    for (final item in list.whereType<Map>()) {
      walk(item, 0);
    }
    return out.isEmpty ? 'Koi symbol nahi mila.' : out.join('\n');
  }

  static String _formatCallItems(Object? res, String rootUri) {
    final list = res is List ? res : const [];
    if (list.isEmpty) return 'Call hierarchy item nahi mila.';
    return list
        .whereType<Map>()
        .map((item) {
          final range = item['selectionRange'] as Map?;
          final start = range?['start'] as Map?;
          final line = ((start?['line'] as num?)?.toInt() ?? 0) + 1;
          return '${item['name']} '
              '(${_relUri((item['uri'] ?? '').toString(), rootUri)}:$line)';
        })
        .join('\n');
  }

  static String _formatCalls(
    Object? res,
    String rootUri, {
    required bool incoming,
  }) {
    final list = res is List ? res : const [];
    if (list.isEmpty) {
      return incoming ? 'Koi caller nahi mila.' : 'Koi callee nahi mila.';
    }
    final out = <String>[];
    for (final entry in list.whereType<Map>()) {
      final item = (incoming ? entry['from'] : entry['to']) as Map?;
      if (item == null) continue;
      final range = item['selectionRange'] as Map?;
      final start = range?['start'] as Map?;
      final line = ((start?['line'] as num?)?.toInt() ?? 0) + 1;
      out.add(
        '${item['name']} '
        '(${_relUri((item['uri'] ?? '').toString(), rootUri)}:$line)',
      );
      if (out.length >= 100) break;
    }
    return out.join('\n');
  }
}

/// Ek language server process se Content-Length framed JSON-RPC.
class _LspClient {
  final List<String> command;
  Process? _process;
  final _pending = <int, Completer<Object?>>{};
  final _openDocs = <String, String>{}; // uri → aakhri bheja content
  final _docVersions = <String, int>{};
  final _stderrTail = <String>[];
  List<int> _buffer = [];
  int _id = 0;
  bool _closed = false;
  int? _exitCode;

  _LspClient(this.command);

  Future<void> start(ToolContext ctx, String rootUri, String rootGuest) async {
    final starter = ctx.processStarter;
    final Process proc;
    if (starter != null) {
      proc = await starter(command, cwd: rootGuest);
    } else {
      proc = await Process.start(
        command.first,
        command.skip(1).toList(),
        workingDirectory: ctx.workspaceDir,
      );
    }
    _process = proc;
    proc.stdout.listen(_onBytes, onError: (_) {});
    proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
          _stderrTail.add(line);
          if (_stderrTail.length > 20) _stderrTail.removeAt(0);
        }, onError: (_) {});
    unawaited(
      proc.exitCode.then((code) {
        _exitCode = code;
        final pending = _pending.values.toList();
        _pending.clear();
        for (final c in pending) {
          if (!c.isCompleted) {
            c.completeError(
              StateError(
                'Language server band ho gaya (exit $code)'
                '${_stderrTail.isEmpty ? '' : ': ${_stderrTail.last}'}',
              ),
            );
          }
        }
      }),
    );
    await request('initialize', {
      'processId': null,
      'rootUri': rootUri,
      'capabilities': {
        'textDocument': {
          'synchronization': {'didSave': false},
          'definition': {},
          'implementation': {},
          'references': {},
          'hover': {
            'contentFormat': ['markdown', 'plaintext'],
          },
          'documentSymbol': {'hierarchicalDocumentSymbolSupport': true},
          'callHierarchy': {},
        },
        'workspace': {'symbol': {}, 'configuration': true},
      },
      'workspaceFolders': [
        {'uri': rootUri, 'name': 'workspace'},
      ],
    }, timeout: const Duration(seconds: 60));
    notify('initialized', {});
  }

  /// File server ko do (didOpen) ya badli ho to didChange (full text).
  Future<void> syncDocument(String uri, String languageId, String text) async {
    if (_openDocs[uri] == text) return;
    final version = (_docVersions[uri] ?? 0) + 1;
    _docVersions[uri] = version;
    if (!_openDocs.containsKey(uri)) {
      notify('textDocument/didOpen', {
        'textDocument': {
          'uri': uri,
          'languageId': languageId,
          'version': version,
          'text': text,
        },
      });
    } else {
      notify('textDocument/didChange', {
        'textDocument': {'uri': uri, 'version': version},
        'contentChanges': [
          {'text': text},
        ],
      });
    }
    _openDocs[uri] = text;
  }

  Future<Object?> request(
    String method,
    Map<String, Object?> params, {
    Duration timeout = const Duration(seconds: 30),
  }) {
    if (_exitCode != null) {
      return Future.error(
        StateError(
          'Language server band hai (exit $_exitCode)'
          '${_stderrTail.isEmpty ? '' : ': ${_stderrTail.last}'}',
        ),
      );
    }
    final id = ++_id;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _send({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params});
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw StateError(
          'Language server ne $method ka jawab ${timeout.inSeconds}s '
          'me nahi diya.',
        );
      },
    );
  }

  void notify(String method, Map<String, Object?> params) {
    _send({'jsonrpc': '2.0', 'method': method, 'params': params});
  }

  void close() {
    if (_closed) return;
    _closed = true;
    final proc = _process;
    if (proc == null) return;
    try {
      _send({'jsonrpc': '2.0', 'id': ++_id, 'method': 'shutdown'});
      notify('exit', {});
    } catch (_) {}
    unawaited(proc.stdin.close().catchError((_) {}));
    proc.kill();
  }

  void _send(Map<String, Object?> message) {
    final proc = _process;
    if (proc == null) return;
    if (_closed &&
        message['method'] != 'exit' &&
        message['method'] != 'shutdown') {
      return;
    }
    final body = utf8.encode(jsonEncode(message));
    try {
      proc.stdin.add(utf8.encode('Content-Length: ${body.length}\r\n\r\n'));
      proc.stdin.add(body);
    } catch (_) {}
  }

  void _onBytes(List<int> chunk) {
    _buffer = [..._buffer, ...chunk];
    while (true) {
      final headerEnd = _findHeaderEnd(_buffer);
      if (headerEnd < 0) return;
      final header = utf8.decode(_buffer.sublist(0, headerEnd));
      final m = RegExp(r'Content-Length:\s*(\d+)').firstMatch(header);
      if (m == null) {
        _buffer = _buffer.sublist(headerEnd + 4);
        continue;
      }
      final length = int.parse(m.group(1)!);
      final bodyStart = headerEnd + 4;
      if (_buffer.length < bodyStart + length) return;
      final body = utf8.decode(_buffer.sublist(bodyStart, bodyStart + length));
      _buffer = _buffer.sublist(bodyStart + length);
      _onMessage(body);
    }
  }

  static int _findHeaderEnd(List<int> b) {
    for (var i = 0; i + 3 < b.length; i++) {
      if (b[i] == 13 && b[i + 1] == 10 && b[i + 2] == 13 && b[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  void _onMessage(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final msg = decoded.cast<String, Object?>();
    final id = msg['id'];
    final method = msg['method'];
    if (method is String && id != null) {
      _answerServerRequest(id, method, msg['params']);
      return;
    }
    if (id is! int) return; // Notification (diagnostics waghera) ignore.
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    final error = msg['error'];
    if (error is Map) {
      completer.completeError(
        StateError((error['message'] ?? 'LSP error').toString()),
      );
      return;
    }
    completer.complete(msg['result']);
  }

  void _answerServerRequest(Object id, String method, Object? params) {
    Object? result;
    switch (method) {
      case 'workspace/configuration':
        final items = params is Map ? params['items'] : null;
        result = List.filled(items is List ? items.length : 0, null);
      case 'window/workDoneProgress/create':
      case 'client/registerCapability':
      case 'client/unregisterCapability':
        result = null;
      default:
        _send({
          'jsonrpc': '2.0',
          'id': id,
          'error': {'code': -32601, 'message': 'Method not supported: $method'},
        });
        return;
    }
    _send({'jsonrpc': '2.0', 'id': id, 'result': result});
  }
}
