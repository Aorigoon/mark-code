/// Engine selector — Mark Engine ya OpenCode, ek hi switch.
///
/// Mark Code me default apna engine hai (Mark Engine). OpenCode fallback
/// ke tor par maujood hai — Server screen se ek tap me badal sakte hain.
/// Dono ek hi port (127.0.0.1:4096) aur ek hi protocol (OpenCode-compatible)
/// par chalte hain, is liye baaqi app ko farq nahi parta.
///
/// Keys: SecretStore se aati hain (Android Keystore-encrypted).
/// Convention: provider `openrouter` ki key ka naam `OPENROUTER_API_KEY`,
/// `groq` ki `GROQ_API_KEY` — Settings > Secrets me save karo.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/engine_config.dart';
import '../engine/tools/command_runner.dart';
import '../engine/server/compat_server.dart';
import '../engine/tools/tool.dart';
import 'bootstrap_service.dart';
import 'log_hub.dart';
import 'opencode/opencode_client.dart';
import 'opencode/opencode_server_manager.dart';
import 'opencode/opencode_settings.dart';
import 'proot_command_runner.dart';
import 'proot_runner.dart';
import 'secrets/secret_store.dart';

enum EngineChoice {
  /// Apna Dart engine (default).
  mark,

  /// OpenCode binary (proot me) — fallback.
  openCode,
}

extension EngineChoiceLabel on EngineChoice {
  String get label => this == EngineChoice.mark ? 'Mark Engine' : 'OpenCode';
}

/// Dono engines ka supervisor — UI sirf is se baat karta hai.
/// OpenCodeServerManager jaisa surface hai, taake maujooda screens
/// (agent_controller, server_screen, engine_card...) bina badle kaam karein.

/// Shell ke liye ek argument quote karo.
String _shQuote(String a) => "'${a.replaceAll("'", "'\\''")}'";

/// Desktop par asal workspace: ~/Mark (projects us ke andar). Android
/// par proot guest paths chalte hain; desktop par koi farzi /root
/// nahi — agent ko asal directory milti hai.
bool get _isDesktop => !Platform.isAndroid;
String get _desktopHome =>
    '${Platform.environment['HOME'] ?? Directory.current.path}/Mark';

/// Session directory ko desktop ki asal directory me badlo. Purani
/// chats ke guest paths (/root, /root/projects/<name>) bhi yahin
/// map hote hain taake purani chat desktop par bhi khule.
String _desktopDir(String dir) {
  if (dir == '/root' || dir.isEmpty) return _desktopHome;
  if (dir.startsWith('/root/projects/')) {
    return '$_desktopHome/projects/${dir.substring('/root/projects/'.length)}';
  }
  if (dir == '/root/projects') return '$_desktopHome/projects';
  if (dir.startsWith('/root/')) return '$_desktopHome/${dir.substring(6)}';
  return dir;
}

/// Lamba chalne wala process proot Linux ke andar (local MCP stdio
/// servers, LSP servers). Env vars process environment se jate hain —
/// command line par nahi, taake secrets ps me na dikhen.
Future<Process> _prootProcess(
  List<String> command, {
  String? cwd,
  Map<String, String>? env,
}) async {
  final linuxEnv = await BootstrapService.bootstrap();
  final quoted = command.map(_shQuote).join(' ');
  // Desktop par guest cwd ('/root/...') asal HOME path me badlo.
  final realCwd = (cwd == null || cwd.isEmpty)
      ? cwd
      : ProotRunner.hostPath(linuxEnv, cwd);
  final full = (realCwd == null || realCwd.isEmpty)
      ? 'exec $quoted'
      : 'cd ${_shQuote(realCwd)} && exec $quoted';
  return ProotRunner.start(linuxEnv, full, extraEnv: env);
}

/// MCP OAuth token ka SecretStore naam.
String _mcpOAuthSecretName(String server) =>
    'MCP_OAUTH_${server.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_]'), '_')}';

class EngineSupervisor extends ChangeNotifier {
  EngineSupervisor._() {
    _oc.addListener(_forwardOc);
  }
  static final instance = EngineSupervisor._();

  static const host = '127.0.0.1';
  static const port = 4096;
  static const _kChoice = 'mark.engineChoice';

  final _oc = OpenCodeServerManager.instance;
  final _healthClient = OpenCodeClient();
  MarkEngineServer? _markServer;

  EngineChoice _choice = EngineChoice.mark;
  bool _loaded = false;
  ServerStatus _markStatus = ServerStatus.stopped;
  String? _markError;
  Future<void>? _busy;

  EngineChoice get choice => _choice;
  bool get isMark => _choice == EngineChoice.mark;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    final v = p.getString(_kChoice);
    _choice = v == 'openCode' ? EngineChoice.openCode : EngineChoice.mark;
    notifyListeners();
  }

  /// Engine badlo — chal raha engine pehle band hota hai.
  Future<void> setChoice(EngineChoice c) async {
    if (c == _choice) return;
    await stop();
    _choice = c;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kChoice, c == EngineChoice.mark ? 'mark' : 'openCode');
    notifyListeners();
  }

  void _forwardOc() {
    if (!isMark) notifyListeners();
  }

  // ---- OpenCodeServerManager jaisa surface ----

  ServerStatus get status => isMark ? _markStatus : _oc.status;

  String get statusLabel => isMark ? _markStatusLabel : _oc.statusLabel;

  String get _markStatusLabel => switch (_markStatus) {
    ServerStatus.stopped => 'Mark Engine stopped',
    ServerStatus.preparing =>
        BootstrapService.isDesktopPlatform ? 'Starting Mark Engine…' : 'Preparing Linux…',
    ServerStatus.downloading => 'Starting Mark Engine…',
    ServerStatus.installing => 'Starting Mark Engine…',
    ServerStatus.starting => 'Starting Mark Engine…',
    ServerStatus.running => 'Mark Engine ready · v0.1.0',
    ServerStatus.error => _markError ?? 'Something went wrong',
  };

  bool get isRunning => status == ServerStatus.running;
  bool get isBusy => _busy != null || (!isMark && _oc.isBusy);
  bool get hasError => status == ServerStatus.error;
  double? get downloadProgress => isMark ? null : _oc.downloadProgress;
  String? get lastError => isMark ? _markError : _oc.lastError;
  String? get version =>
      isMark ? (isRunning ? 'mark-engine/0.1.0' : null) : _oc.version;
  LogBuffer get log => LogHub.instance.server;

  Future<void> start() {
    if (isMark) return _startMark();
    return _oc.start();
  }

  /// App khulte hi engine khud start ho — "Start engine when Mark opens"
  /// on ho (default on hai) aur baseUrl local default ho. main.dart se
  /// fire-and-forget call hota hai; dobara call safe hai (start
  /// idempotent hai, aur agent_controller ka auto-start backup rehta hai).
  Future<void> autoStartIfEnabled() async {
    await load();
    final settings = OpenCodeSettings.instance;
    await settings.load();
    if (!settings.autoStart) return;
    if (settings.baseUrl != OpenCodeClient.defaultBaseUrl) return;
    await start();
  }

  Future<void> stop() async {
    if (isMark) {
      await _markServer?.stop();
      _markServer = null;
      _setMark(ServerStatus.stopped);
    } else {
      await _oc.stop();
    }
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  Future<void> reinstall() async {
    // Mark Engine ka koi binary nahi — reinstall ka matlab restart.
    if (isMark) return restart();
    await _oc.reinstall();
  }

  /// Puts the supervisor in a given state (screenshot tests only).
  @visibleForTesting
  void debugSet(ServerStatus s, {int done = 0, int total = 0, String? error}) {
    if (isMark) {
      _setMark(s, error: error);
    } else {
      // ignore: invalid_use_of_visible_for_testing_member
      _oc.debugSet(s, done: done, total: total, error: error);
    }
  }

  Future<bool> checkHealth() async {
    try {
      final v = await _healthClient.health();
      final healthy = v != null;
      if (isMark) {
        if (healthy && _markStatus != ServerStatus.running) {
          _setMark(ServerStatus.running);
        }
        if (!healthy && _markStatus == ServerStatus.running) {
          _setMark(ServerStatus.stopped);
        }
      }
      return healthy;
    } catch (_) {
      return false;
    }
  }

  // ---- Mark Engine internals ----

  void _setMark(ServerStatus s, {String? error}) {
    _markStatus = s;
    _markError = error;
    notifyListeners();
  }

  Future<void> _startMark() {
    if (_busy != null) return _busy!;
    final fut = _startMarkInner();
    _busy = fut;
    return fut.whenComplete(() {
      _busy = null;
      notifyListeners();
    });
  }

  Future<void> _startMarkInner() async {
    // Pehle se chal raha ho to dobara start nahi karna — naya bind
    // "Address already in use" (errno 98) par fail hota hai aur purana
    // server orphan ho jata hai: UI error dikhata hai jab ke purana
    // server 4096 par zinda rehta hai (yehi 01:19 wala bug tha).
    if (_markServer?.isRunning == true) {
      _setMark(ServerStatus.running);
      return;
    }
    // Adhoora purana server ho to pehle band karo, phir naya banao.
    await _markServer?.stop();
    _markServer = null;
    _setMark(ServerStatus.preparing);
    try {
      // Sessions ki disk file — is ke baghair app restart par saari
      // chats gayab ho jati hain (server sirf memory me rakhta tha).
      String? sessionsFile;
      try {
        final dir = await getApplicationSupportDirectory();
        sessionsFile = '${dir.path}/mark-engine/sessions.json';
      } catch (_) {
        // Support dir na mile to purana behaviour (memory only).
      }
      final config = EngineConfig(
        workspaceDir: _isDesktop ? '$_desktopHome/projects' : '/root/projects',
      );
      // Custom providers ki file ka host path — bootstrap single-flight
      // hai, is liye yahan pehle se karna sasta hai.
      String? customProvidersPath;
      String? mcpConfigPath;
      String? agentsDir;
      String? hooksFile;
      String? pluginsDir;
      if (_isDesktop) {
        customProvidersPath = '$_desktopHome/.mark/custom_providers.json';
        mcpConfigPath = '$_desktopHome/.config/opencode/opencode.json';
        agentsDir = '$_desktopHome/.config/opencode/agents';
        hooksFile = '$_desktopHome/.config/opencode/hooks.json';
        pluginsDir = '$_desktopHome/.config/opencode/plugins';
        await Directory('$_desktopHome/projects').create(recursive: true);
      } else
        try {
          final env = await BootstrapService.bootstrap();
          customProvidersPath = ProotRunner.hostPath(
            env,
            '/root/.mark/custom_providers.json',
          );
          mcpConfigPath = ProotRunner.hostPath(
            env,
            '/root/.config/opencode/opencode.json',
          );
          agentsDir = ProotRunner.hostPath(
            env,
            '/root/.config/opencode/agents',
          );
          hooksFile = ProotRunner.hostPath(
            env,
            '/root/.config/opencode/hooks.json',
          );
          pluginsDir = ProotRunner.hostPath(
            env,
            '/root/.config/opencode/plugins',
          );
        } catch (_) {}
      final server = MarkEngineServer(
        config: config,
        sessionsFile: sessionsFile,
        customProvidersPath: customProvidersPath,
        mcpConfigPath: mcpConfigPath,
        agentsDir: agentsDir,
        hooksFile: hooksFile,
        pluginsDir: pluginsDir,
        // MCP: secrets SecretStore (Keystore) se, local servers proot
        // ke andar, OAuth browser se + tokens browser-only secrets
        // (secrets.env me nahi jate).
        mcpSecretResolver: (name) async {
          await SecretStore.instance.load();
          return SecretStore.instance.valueOf(name);
        },
        mcpSecretSaver: (name, value) async {
          await SecretStore.instance.load();
          await SecretStore.instance.save(name, value);
        },
        mcpProcessStarter: (command, environment) => _isDesktop
            ? Process.start(
                command.first,
                command.skip(1).toList(),
                environment: environment,
              )
            : _prootProcess(command, env: environment),
        mcpOpenBrowser: (url) async {
          await launchUrl(url, mode: LaunchMode.externalApplication);
        },
        mcpOAuthTokenLoad: (server) async {
          await SecretStore.instance.load();
          return SecretStore.instance.valueOf(_mcpOAuthSecretName(server));
        },
        mcpOAuthTokenSave: (server, json) async {
          await SecretStore.instance.load();
          if (json == null) {
            await SecretStore.instance.delete(_mcpOAuthSecretName(server));
          } else {
            await SecretStore.instance.save(
              _mcpOAuthSecretName(server),
              json,
              browserOnly: true,
            );
          }
        },
        keyProvider: (providerId) async {
          await SecretStore.instance.load();
          return SecretStore.instance.valueOf(
            '${providerId.toUpperCase()}_API_KEY',
          );
        },
        keySaver: (providerId, key) async {
          await SecretStore.instance.load();
          await SecretStore.instance.save(
            '${providerId.toUpperCase()}_API_KEY',
            key,
          );
        },
        contextFactory: (guestDir) async {
          if (_isDesktop) {
            final hostDir = _desktopDir(guestDir);
            await Directory(hostDir).create(recursive: true);
            return ToolContext(
              workspaceDir: hostDir,
              runner: NativeCommandRunner(),
              bridgeDir: '$_desktopHome/.mui/bridge',
              isProviderConnected: (providerId) async {
                await SecretStore.instance.load();
                final key = SecretStore.instance.valueOf(
                  '${providerId.toUpperCase()}_API_KEY',
                );
                return key != null && key.isNotEmpty;
              },
              saveSecret: (name, value) async {
                await SecretStore.instance.load();
                await SecretStore.instance.save(name, value);
              },
              getSecret: (name) async {
                await SecretStore.instance.load();
                return SecretStore.instance.valueOf(name);
              },
            );
          }
          final env = await BootstrapService.bootstrap();
          final hostDir = ProotRunner.hostPath(env, guestDir);
          // Workspace pehle se bana do — warna list_files/read pehle hi
          // call par "Directory nahi mili" deta hai aur model andaze
          // lagata phirta hai.
          await Directory(hostDir).create(recursive: true);
          return ToolContext(
            workspaceDir: hostDir,
            guestWorkspaceDir: guestDir,
            runner: env.isDesktop ? NativeCommandRunner() : ProotCommandRunner(),
            bridgeDir: ProotRunner.hostPath(env, '/root/.mui/bridge'),
            isProviderConnected: (providerId) async {
              await SecretStore.instance.load();
              final key = SecretStore.instance.valueOf(
                '${providerId.toUpperCase()}_API_KEY',
              );
              return key != null && key.isNotEmpty;
            },
            saveSecret: (name, value) async {
              await SecretStore.instance.load();
              await SecretStore.instance.save(name, value);
            },
            getSecret: (name) async {
              await SecretStore.instance.load();
              return SecretStore.instance.valueOf(name);
            },
            processStarter: (command, {cwd, env}) =>
                _prootProcess(command, cwd: cwd, env: env),
          );
        },
      );
      _setMark(ServerStatus.starting);
      await server.start(host: host, port: port);
      _markServer = server;
      _setMark(ServerStatus.running);
      // Android par Linux (proot + rootfs) pehle se warm kar lo, taake
      // pehle prompt par wait na karna pare. Desktop par bootstrap
      // sirf ~/projects banata hai — koi environment nahi banta.
      unawaited(BootstrapService.bootstrap().then((_) {}, onError: (_) {}));
    } on SocketException catch (e) {
      // Port pehle se kisi ke paas hai (purana Mark Engine, OpenCode, ya
      // purani Mark app). Agar wo healthy Mark Engine hai to use apna lo,
      // warna saaf error do — dobara start karne se kuch nahi hoga.
      final version = await _healthClient.health().catchError((_) => null);
      if (version != null && version.startsWith('mark-engine/')) {
        _setMark(ServerStatus.running);
        return;
      }
      _setMark(
        ServerStatus.error,
        error:
            'Port 4096 pehle se kisi aur ke paas hai ($e). '
            'Purani Mark app band karo ya phone restart karo, phir Retry dabao.',
      );
    } catch (e) {
      _markServer = null;
      _setMark(ServerStatus.error, error: 'Mark Engine start nahi hua: $e');
    }
  }
}
