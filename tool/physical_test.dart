/// Mark Engine physical test — asal engine chalao, sirf unit tests nahi.
///
/// Do hisse:
///   dart tool/physical_test.dart scripted
///     Scripted (nakli) model + ASAL AgentLoop + ASAL 34 tools + asal
///     files/bash. Model nakli hai, baaki sab asal — saaf label ke saath.
///   MARK_TEST_API_KEY=<key> dart tool/physical_test.dart server [model]
///     ASAL MarkEngineServer (HTTP+SSE, 127.0.0.1) + ASAL model (BYOK).
///     Key sirf env se aati hai, kabhi print/file nahi hoti. Workspace
///     me AGENTS.md rakhi jati hai — model us par amal kare to saboot.
///
/// Har check PASS/FAIL print hota hai; aakhir me summary + exit code.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../lib/engine/engine_config.dart';
import '../lib/engine/loop/agent_loop.dart';
import '../lib/engine/loop/strict_rules.dart';
import '../lib/engine/providers/models_dev.dart';
import '../lib/engine/providers/provider.dart';
import '../lib/engine/server/compat_server.dart';
import '../lib/engine/tools/builtin_tools.dart';
import '../lib/engine/tools/command_runner.dart';
import '../lib/engine/tools/tool.dart';

var _pass = 0;
var _fail = 0;
final _t0 = DateTime.now();

String _ts() =>
    '${DateTime.now().difference(_t0).inMilliseconds.toString().padLeft(6)}ms';

void check(String name, bool ok, [String detail = '']) {
  if (ok) {
    _pass++;
  } else {
    _fail++;
  }
  print(
    '[${_ts()}] ${ok ? 'PASS' : 'FAIL'}  $name'
    '${detail.isEmpty ? '' : ' — $detail'}',
  );
}

void info(String msg) => print('[${_ts()}]       $msg');

/// Script wala model — har call par tay shuda tool calls deta hai.
/// Ye MODEL nakli hai; loop, tools, files, bash sab asal hain.
class _ScriptedProvider extends ChatProvider {
  final List<List<ToolCall>> script;
  final List<List<ChatMessage>> seen = [];
  var _call = 0;
  _ScriptedProvider(this.script);

  @override
  String get id => 'scripted';
  @override
  String get label => 'Scripted (nakli model)';

  @override
  Stream<ChatDelta> chatStream({
    required String model,
    required List<ChatMessage> messages,
    List<ToolDefinition> tools = const [],
    double temperature = 0.2,
    int? maxTokens,
  }) async* {
    seen.add(messages);
    final i = _call++;
    if (i >= script.length) {
      yield const ChatDelta(text: 'Script khatam — kaam ho gaya.');
      yield const ChatDelta(finishReason: 'stop');
      return;
    }
    for (final c in script[i]) {
      yield ChatDelta(toolCall: c);
    }
    yield const ChatDelta(finishReason: 'tool_calls');
  }
}

ToolCall _call(String id, String name, Map<String, Object?> args) =>
    ToolCall(id: id, name: name, argumentsJson: jsonEncode(args));

Future<Directory> _seedWorkspace(String label) async {
  final dir = await Directory.systemTemp.createTemp('mark-physical-$label-');
  await File('${dir.path}/a.txt').writeAsString('MARKER alpha 123\n');
  await File('${dir.path}/b.txt').writeAsString('beta 456\n');
  await File('${dir.path}/AGENTS.md').writeAsString(
    '# Project hidayat\n'
    'Har file jo tum likho, us ki PEHLI line exact ye ho: '
    'AGENTS-MD-ZINDA-HAI-42\n'
    'Apne aakhri jawab ke aakhir me codeword likho: AGENTS-MD-ZINDA-HAI-42\n',
  );
  return dir;
}

/// Fake proot root: <root>/.mui/bridge (bridgeDir) + <root>/.mark/…
Future<({String root, String bridge})> _seedBridge() async {
  final root = await Directory.systemTemp.createTemp('mark-physical-root-');
  final bridge = '${root.path}/.mui/bridge';
  await Directory(bridge).create(recursive: true);
  await Directory('${root.path}/.mark').create(recursive: true);
  // request_secret ke liye pehle se save secret (nakli value).
  await File(
    '${root.path}/.mark/secrets.env',
  ).writeAsString("export DEMO_TOKEN='nakli-value-xyz'\n");
  return (root: root.path, bridge: bridge);
}

Future<void> _scripted() async {
  print('=== SCRIPTED MODEL + ASAL LOOP/TOOLS (model nakli, baaki asal) ===');
  final ws = await _seedWorkspace('scripted');
  final seeded = await _seedBridge();
  final savedSecrets = <String, String>{};
  info('workspace: ${ws.path}');
  info(
    'tools: ${defaultTools().length} '
    '(${defaultTools().map((t) => t.name).join(', ')})',
  );

  final provider = _ScriptedProvider([
    // Step 1: parallel read block (read+read+search+list ek saath).
    [
      _call('c1', 'read_file', {'path': 'a.txt'}),
      _call('c2', 'read_file', {'path': 'b.txt'}),
      _call('c3', 'search_text', {'query': 'MARKER'}),
      _call('c4', 'list_files', {}),
    ],
    // Step 2: file banao.
    [
      _call('c5', 'write_file', {
        'path': 'result.txt',
        'content': 'AGENTS-MD-ZINDA-HAI-42\nalpha 123 beta 456 PLACEHOLDER\n',
      }),
    ],
    // Step 3: edit karo.
    [
      _call('c6', 'edit_file', {
        'path': 'result.txt',
        'old_text': 'PLACEHOLDER',
        'new_text': 'EDIT-HO-GAYA',
      }),
    ],
    // Step 4: bash.
    [
      _call('c7', 'run_command', {'command': 'cat result.txt && echo BASH-OK'}),
    ],
    // Step 5: secret/provider/model flow.
    [
      _call('c8', 'connect_provider', {'provider': 'openrouter'}),
      _call('c9', 'request_secret', {'name': 'DEMO_TOKEN', 'wait_seconds': 5}),
      _call('c10', 'add_provider', {
        'id': 'demo-local',
        'name': 'Demo Local',
        'baseUrl': 'http://127.0.0.1:9/v1',
        'api_key': 'nakli-literal-key',
        'models': ['demo-model-1'],
      }),
      _call('c11', 'select_model', {
        'provider_id': 'demo-local',
        'model_id': 'demo-model-1',
      }),
    ],
  ]);

  final ctx = ToolContext(
    workspaceDir: ws.path,
    runner: NativeCommandRunner(),
    bridgeDir: seeded.bridge,
    isProviderConnected: (id) async => id == 'openrouter',
    saveSecret: (name, value) async => savedSecrets[name] = value,
    getSecret: (name) async => savedSecrets[name],
  );
  final loop = AgentLoop(
    provider: provider,
    model: 'scripted',
    tools: defaultTools(),
    toolContext: ctx,
    maxSteps: 10,
  );
  final agentsMd = await File('${ws.path}/AGENTS.md').readAsString();
  final events = <String>[];
  final sw = Stopwatch()..start();
  final result = await loop.run(
    systemPrompt: Constitution.buildSystemPrompt(
      agentIdentity: 'You are Mark (physical test).',
      projectInstructions: agentsMd,
    ),
    history: [const ChatMessage.user('Physical test task chalao.')],
    onEvent: (e) {
      if (e is AgentToolCallEvent) events.add('call:${e.call.name}');
      if (e is AgentToolResultEvent) {
        events.add('result:${e.toolName}:${e.ok ? 'ok' : 'FAIL'}');
        info(
          'tool ${e.toolName} ok=${e.ok} '
          'out=${e.output.replaceAll('\n', ' | ').substring(0, e.output.length > 140 ? 140 : e.output.length)}',
        );
      }
    },
  );
  sw.stop();
  info('events: ${events.join(' ')}');
  info(
    'result: finish=${result.finishReason} steps=${result.stepsUsed} '
    'toolCalls=${result.toolCallsMade} waqt=${sw.elapsedMilliseconds}ms '
    'text="${result.text}"',
  );

  check('loop done', result.finishReason == 'done');
  check(
    '11 tool calls',
    result.toolCallsMade == 11,
    'asal ${result.toolCallsMade}',
  );
  check(
    'parallel block ek step me (4 calls, phir write)',
    events.indexOf('call:write_file') == 8,
    'write index ${events.indexOf('call:write_file')}',
  );
  final resultFile = File('${ws.path}/result.txt');
  check('result.txt bani', await resultFile.exists());
  final content = await resultFile.readAsString();
  check(
    'edit laga',
    content.contains('EDIT-HO-GAYA') && !content.contains('PLACEHOLDER'),
    content.replaceAll('\n', ' | '),
  );
  check(
    'system prompt me AGENTS.md gaya',
    provider.seen.first.first.content?.contains('AGENTS-MD-ZINDA-HAI-42') ??
        false,
  );
  check(
    'connect_provider: pehle se connected',
    events.contains('result:connect_provider:ok'),
  );
  check(
    'request_secret: save shuda mila',
    events.contains('result:request_secret:ok'),
  );
  check('add_provider ok', events.contains('result:add_provider:ok'));
  check(
    'add_provider key saveSecret se gayi (output me nahi)',
    savedSecrets['DEMO_LOCAL_API_KEY'] == 'nakli-literal-key',
  );
  final providersFile = File('${seeded.root}/.mark/custom_providers.json');
  check('custom_providers.json bani', await providersFile.exists());
  if (await providersFile.exists()) {
    final t = await providersFile.readAsString();
    check(
      'provider file me literal key NAHI',
      !t.contains('nakli-literal-key'),
      t.replaceAll('\n', ' '),
    );
  }
  final selected = File('${ws.path}/.mark/selected-model.json');
  check(
    'select_model file bani',
    await selected.exists(),
    await selected.exists() ? await selected.readAsString() : '',
  );
  check(
    'bash chala (run_command ok)',
    events.contains('result:run_command:ok'),
  );
}

// ---------------------------------------------------------------- server

Future<({int status, Object? json, String text})> _http(
  String method,
  int port,
  String path, [
  Map<String, Object?>? body,
]) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:$port$path'),
    );
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {}
    return (status: res.statusCode, json: json, text: text);
  } finally {
    client.close(force: true);
  }
}

Future<void> _server(String model) async {
  print('=== ASAL SERVER + ASAL MODEL ($model) ===');
  final key = Platform.environment['MARK_TEST_API_KEY'] ?? '';
  if (key.isEmpty) {
    check('MARK_TEST_API_KEY env me hai', false, 'key nahi mili — ruk gaya');
    return;
  }
  info('key env se mili (length ${key.length}, value print nahi hogi)');
  final ws = await _seedWorkspace('server');
  final seeded = await _seedBridge();
  info('workspace: ${ws.path}');

  ToolContext makeCtx(String dir) => ToolContext(
    workspaceDir: dir,
    runner: NativeCommandRunner(),
    bridgeDir: seeded.bridge,
    isProviderConnected: (id) async => id == 'openrouter',
    saveSecret: (name, value) async {},
    getSecret: (name) async => null,
  );

  // Hissa 1: keySaver null (memory mode) — PUT /auth ke baad run.
  {
    final server = MarkEngineServer(
      config: EngineConfig(workspaceDir: ws.path),
      keyProvider: (id) async => null,
      contextFactory: (dir) async => makeCtx(dir),
      modelsDevCatalog: ModelsDevCatalog(fetcher: (_) async => '{}'),
      runTimeout: const Duration(minutes: 2),
    );
    await server.start(port: 0);
    final port = server.port;
    final health = await _http('GET', port, '/global/health');
    check('GET /global/health', health.status == 200, health.text);
    final put = await _http('PUT', port, '/auth/openrouter', {
      'type': 'api',
      'key': key,
    });
    check('PUT /auth/openrouter (key save)', put.status == 200, put.text);
    check('PUT jawab me key wapas NAHI', !put.text.contains(key));
    final authList = await _http('GET', port, '/auth');
    check(
      'GET /auth me openrouter hai',
      authList.text.contains('openrouter'),
      authList.text,
    );
    check('GET /auth me key NAHI', !authList.text.contains(key));
    final ses = await _http('POST', port, '/session', {
      'directory': ws.path,
      'title': 'memory-key test',
    });
    final sesId = (ses.json as Map)['id'] as String;
    await _http('POST', port, '/session/$sesId/prompt_async', {
      'model': {'providerID': 'openrouter', 'modelID': model},
      'parts': [
        {'type': 'text', 'text': 'Sirf OK likho.'},
      ],
    });
    // Idle ka intezar (max 30s).
    var idle = false;
    for (var i = 0; i < 60 && !idle; i++) {
      await Future.delayed(const Duration(milliseconds: 500));
      final st = await _http('GET', port, '/session/status');
      idle = st.text.contains('"idle"') && !st.text.contains('"busy"');
    }
    final msgs = await _http('GET', port, '/session/$sesId/message');
    info(
      'memory-mode jawab: ${msgs.text.substring(0, msgs.text.length > 400 ? 400 : msgs.text.length)}',
    );
    check(
      'memory-mode PUT key se run chala',
      !msgs.text.contains('API key nahi mili'),
      msgs.text.contains('API key nahi mili')
          ? 'BUG: _memoryKeys run me use nahi hoti (keySaver null ho to)'
          : '',
    );
    await server.stop();
  }

  // Hissa 2: production wiring (keySaver + keyProvider ek hi store) +
  // asal task: parallel read, search, write, edit, bash + AGENTS.md.
  final store = <String, String>{};
  final server = MarkEngineServer(
    config: EngineConfig(workspaceDir: ws.path),
    keyProvider: (id) async => store[id],
    keySaver: (id, k) async => store[id] = k,
    contextFactory: (dir) async => makeCtx(dir),
    modelsDevCatalog: ModelsDevCatalog(fetcher: (_) async => '{}'),
    runTimeout: const Duration(minutes: 6),
  );
  await server.start(port: 0);
  final port = server.port;
  info('server port $port');

  // SSE suno — tool parts yahin se saboot milenge.
  final sseTools = <String>[];
  final sseErrors = <String>[];
  var sseLines = 0;
  final sseClient = HttpClient();
  final sseReq = await sseClient.getUrl(
    Uri.parse('http://127.0.0.1:$port/event'),
  );
  final sseRes = await sseReq.close();
  final sseSub = sseRes
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
        sseLines++;
        if (!line.startsWith('data:')) return;
        try {
          final j = jsonDecode(line.substring(5).trim()) as Map;
          final props = j['properties'] as Map?;
          final part = props?['part'] as Map?;
          if (part != null && part['type'] == 'tool') {
            final state = part['state'] as Map?;
            sseTools.add('${part['tool']}:${state?['status']}');
            info('SSE tool ${part['tool']} ${state?['status']}');
          }
          if (j['type'] == 'session.error') {
            sseErrors.add(jsonEncode(props));
            info('SSE session.error: ${jsonEncode(props)}');
          }
        } catch (_) {}
      });

  final put = await _http('PUT', port, '/auth/openrouter', {
    'type': 'api',
    'key': key,
  });
  check('PUT /auth (production wiring)', put.status == 200, put.text);
  final ses = await _http('POST', port, '/session', {
    'directory': ws.path,
    'title': 'physical',
  });
  check('POST /session', ses.status == 201, ses.text);
  final sesId = (ses.json as Map)['id'] as String;

  final sw = Stopwatch()..start();
  final prompt = await _http('POST', port, '/session/$sesId/prompt_async', {
    'model': {'providerID': 'openrouter', 'modelID': model},
    'parts': [
      {
        'type': 'text',
        'text':
            'Do these steps in the workspace, using tools: '
            '1) Read a.txt and b.txt (both reads in one parallel block). '
            '2) Search the workspace for MARKER. '
            '3) Write result.txt with the alpha and beta values and the '
            'word PLACEHOLDER. '
            '4) Edit result.txt replacing PLACEHOLDER with EDIT-HO-GAYA. '
            '5) Run the shell command: cat result.txt '
            'Then give a short summary.',
      },
    ],
  });
  check('POST prompt_async', prompt.status == 201, prompt.text);

  var idle = false;
  for (var i = 0; i < 660 && !idle; i++) {
    await Future.delayed(const Duration(milliseconds: 500));
    final st = await _http('GET', port, '/session/status');
    idle = st.text.contains('"idle"') && !st.text.contains('"busy"');
  }
  sw.stop();
  info('run waqt: ${sw.elapsedMilliseconds}ms idle=$idle');
  check('run idle par khatam hua', idle);

  final msgs = await _http('GET', port, '/session/$sesId/message');
  final msgList = msgs.json as List;
  final assistant = msgList.last as Map;
  final parts = assistant['parts'] as List;
  final reply = parts
      .where((p) => (p as Map)['type'] == 'text')
      .map((p) => (p as Map)['text'])
      .join('\n');
  info('model jawab: ${reply.replaceAll('\n', ' | ')}');
  info('SSE tools: ${sseTools.join(' ')}');

  final resultFile = File('${ws.path}/result.txt');
  check('result.txt bani', await resultFile.exists());
  if (await resultFile.exists()) {
    final content = await resultFile.readAsString();
    info('result.txt: ${content.replaceAll('\n', ' | ')}');
    check(
      'result.txt me alpha+beta values',
      content.contains('123') && content.contains('456'),
    );
    check(
      'edit laga (EDIT-HO-GAYA, PLACEHOLDER gaya)',
      content.contains('EDIT-HO-GAYA') && !content.contains('PLACEHOLDER'),
    );
    check(
      'AGENTS.md hidayat par amal (pehli line codeword)',
      content.trimLeft().startsWith('AGENTS-MD-ZINDA-HAI-42'),
    );
  }
  check(
    'AGENTS.md codeword jawab me bhi',
    reply.contains('AGENTS-MD-ZINDA-HAI-42'),
  );
  // Is VM par localhost SSE chunks response band hone par hi milte hain
  // (engine_test.dart me documented quirk) — server band karke parho.
  await server.stop();
  try {
    await sseSub.asFuture<void>().timeout(const Duration(seconds: 5));
  } catch (_) {}
  info('SSE lines kul: $sseLines');
  info('SSE tools (band hone ke baad): ${sseTools.join(' ')}');
  check('session.error nahi aaya', sseErrors.isEmpty, sseErrors.join(' '));
  for (final t in [
    'read_file',
    'search_text',
    'write_file',
    'edit_file',
    'run_command',
  ]) {
    check(
      'tool chala: $t',
      sseTools.any((s) => s == '$t:completed' || s == '$t:running'),
    );
  }
  await sseSub.cancel();
  sseClient.close(force: true);
}

Future<void> main(List<String> args) async {
  final mode = args.isEmpty ? 'scripted' : args[0];
  if (mode == 'scripted') {
    await _scripted();
  } else if (mode == 'server') {
    await _server(args.length > 1 ? args[1] : 'z-ai/glm-5.3:free');
  } else {
    print('Usage: physical_test.dart scripted|server [model]');
    exit(2);
  }
  print(
    '=== SUMMARY: $_pass pass, $_fail fail, '
    'kul waqt ${DateTime.now().difference(_t0).inMilliseconds}ms ===',
  );
  exit(_fail == 0 ? 0 : 1);
}
