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

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/engine_config.dart';
import '../engine/server/compat_server.dart';
import '../engine/tools/tool.dart';
import 'bootstrap_service.dart';
import 'log_hub.dart';
import 'opencode/opencode_client.dart';
import 'opencode/opencode_server_manager.dart';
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
  String get label =>
      this == EngineChoice.mark ? 'Mark Engine' : 'OpenCode';
}

/// Dono engines ka supervisor — UI sirf is se baat karta hai.
/// OpenCodeServerManager jaisa surface hai, taake maujooda screens
/// (agent_controller, server_screen, engine_card...) bina badle kaam karein.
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
    await p.setString(
      _kChoice,
      c == EngineChoice.mark ? 'mark' : 'openCode',
    );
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
        ServerStatus.preparing => 'Preparing Linux…',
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
    _setMark(ServerStatus.preparing);
    try {
      final config = const EngineConfig(workspaceDir: '/root/projects');
      final server = MarkEngineServer(
        config: config,
        keyProvider: (providerId) async {
          await SecretStore.instance.load();
          return SecretStore.instance
              .valueOf('${providerId.toUpperCase()}_API_KEY');
        },
        contextFactory: (guestDir) async {
          final env = await BootstrapService.bootstrap();
          final hostDir = ProotRunner.hostPath(env, guestDir);
          return ToolContext(
            workspaceDir: hostDir,
            runner: ProotCommandRunner(),
          );
        },
      );
      _setMark(ServerStatus.starting);
      await server.start(host: host, port: port);
      _markServer = server;
      _setMark(ServerStatus.running);
    } catch (e) {
      _markServer = null;
      _setMark(ServerStatus.error, error: 'Mark Engine start nahi hua: $e');
    }
  }
}
