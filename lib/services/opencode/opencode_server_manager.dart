import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../bootstrap_service.dart';
import '../log_hub.dart';
import '../proot_runner.dart';
import '../../features/mcp/mcp_service.dart';
import '../../features/skills/skill_repository.dart';
import '../../features/system_monitor/device_status_writer.dart';
import 'mark_commands.dart';
import 'mark_brain.dart';
import 'mui_agents.dart';
import 'engine_environment.dart';
import '../profile_details.dart';
import '../memory_store.dart';
import 'opencode_client.dart';
import '../../features/tools/tool_repository.dart' show kBuiltInYoutubeTools;

enum ServerStatus { stopped, preparing, downloading, installing, starting, running, error }

/// Downloads, verifies, starts and supervises `opencode serve` inside the
/// proot Ubuntu rootfs.
///
/// The engine binary is downloaded from Dart (no curl/apt inside Linux), so a
/// held apt lock or a missing curl can never break the install. Every step is
/// attempted once; on failure the manager goes to [ServerStatus.error] and
/// waits for the user to press Retry.
class OpenCodeServerManager extends ChangeNotifier {
  OpenCodeServerManager._();
  static final instance = OpenCodeServerManager._();

  static const port = 4096;
  static const host = '127.0.0.1';

  /// Guest path of the engine binary.
  static const binaryPath = '/usr/local/bin/opencode';
  static const _releaseBase = 'https://github.com/anomalyco/opencode/releases/latest/download';
  static const _glibcAsset = 'opencode-linux-arm64.tar.gz';
  static const _muslAsset = 'opencode-linux-arm64-musl.tar.gz';

  /// Asset templates copied into the rootfs before every start.
  /// Docs: global custom tools live in `~/.config/opencode/tools/`.
  static const _templates = {
    'assets/opencode/ui_card.ts': '.config/opencode/tools/ui_card.ts',
    'assets/opencode/show_card.ts': '.config/opencode/tools/show_card.ts',
    'assets/opencode/start_server.ts': '.config/opencode/tools/start_server.ts',
    'assets/opencode/request_secret.ts': '.config/opencode/tools/request_secret.ts',
    'assets/opencode/ask_user.ts': '.config/opencode/tools/ask_user.ts',
    'assets/opencode/verify_prompt.ts': '.config/opencode/tools/verify_prompt.ts',
    'assets/opencode/browser.ts': '.config/opencode/tools/browser.ts',
    'assets/opencode/send_file.ts': '.config/opencode/tools/send_file.ts',
    'assets/opencode/connect_provider.ts': '.config/opencode/tools/connect_provider.ts',
    'assets/opencode/schedule_task.ts': '.config/opencode/tools/schedule_task.ts',
    'assets/opencode/wake_alarms.ts': '.config/opencode/tools/wake_alarms.ts',
    'assets/opencode/chats.ts': '.config/opencode/tools/chats.ts',
    'assets/opencode/create_automation.ts': '.config/opencode/tools/create_automation.ts',
    'assets/opencode/add_mcp.ts': '.config/opencode/tools/add_mcp.ts',
    'assets/opencode/add_provider.ts': '.config/opencode/tools/add_provider.ts',
    'assets/opencode/set_watchdog.ts': '.config/opencode/tools/set_watchdog.ts',
    // Built-in Wikipedia search (public API, no key).
    'assets/opencode/wikipedia.ts': '.config/opencode/tools/wikipedia.ts',
    // YouTube pack: 11 yt-* skills (MIT, Jake Schincariol) + our yt-channel data tool.
    // Storage cleanup skill (caches, temp, unused packages with the user's OK).
    'assets/opencode/skills/mark-clean/SKILL.md': '.config/opencode/skills/mark-clean/SKILL.md',
    'assets/opencode/skills/mark-clean/mark_clean.py': '.config/opencode/skills/mark-clean/mark_clean.py',
    // Built-in YouTube tools (Settings > Tools), managed by the `youtube` skill.
    'assets/opencode/tools/youtube/LICENSE-yt-skills': '.config/opencode/mark-tools/youtube/LICENSE-yt-skills',
    'assets/opencode/tools/youtube/voice_template.md': '.config/opencode/mark-tools/youtube/voice_template.md',
    'assets/opencode/tools/youtube/yt-audit/TOOL.md': '.config/opencode/mark-tools/youtube/yt-audit/TOOL.md',
    'assets/opencode/tools/youtube/yt-banner/TOOL.md': '.config/opencode/mark-tools/youtube/yt-banner/TOOL.md',
    'assets/opencode/tools/youtube/yt-banner/yt_banner.py': '.config/opencode/mark-tools/youtube/yt-banner/yt_banner.py',
    'assets/opencode/tools/youtube/yt-channel/TOOL.md': '.config/opencode/mark-tools/youtube/yt-channel/TOOL.md',
    'assets/opencode/tools/youtube/yt-channel/yt_channel.py': '.config/opencode/mark-tools/youtube/yt-channel/yt_channel.py',
    'assets/opencode/tools/youtube/yt-chapters/TOOL.md': '.config/opencode/mark-tools/youtube/yt-chapters/TOOL.md',
    'assets/opencode/tools/youtube/yt-chapters/chapters.py': '.config/opencode/mark-tools/youtube/yt-chapters/chapters.py',
    'assets/opencode/tools/youtube/yt-comment/TOOL.md': '.config/opencode/mark-tools/youtube/yt-comment/TOOL.md',
    'assets/opencode/tools/youtube/yt-edit/TOOL.md': '.config/opencode/mark-tools/youtube/yt-edit/TOOL.md',
    'assets/opencode/tools/youtube/yt-edit/deadair.py': '.config/opencode/mark-tools/youtube/yt-edit/deadair.py',
    'assets/opencode/tools/youtube/yt-package/TOOL.md': '.config/opencode/mark-tools/youtube/yt-package/TOOL.md',
    'assets/opencode/tools/youtube/yt-package/title.py': '.config/opencode/mark-tools/youtube/yt-package/title.py',
    'assets/opencode/tools/youtube/yt-plan/TOOL.md': '.config/opencode/mark-tools/youtube/yt-plan/TOOL.md',
    'assets/opencode/tools/youtube/yt-policy/TOOL.md': '.config/opencode/mark-tools/youtube/yt-policy/TOOL.md',
    'assets/opencode/tools/youtube/yt-policy/yt_policy.py': '.config/opencode/mark-tools/youtube/yt-policy/yt_policy.py',
    'assets/opencode/tools/youtube/yt-retention/TOOL.md': '.config/opencode/mark-tools/youtube/yt-retention/TOOL.md',
    'assets/opencode/tools/youtube/yt-retention/retention.py': '.config/opencode/mark-tools/youtube/yt-retention/retention.py',
    'assets/opencode/tools/youtube/yt-script/TOOL.md': '.config/opencode/mark-tools/youtube/yt-script/TOOL.md',
    'assets/opencode/tools/youtube/yt-script/hooks.json': '.config/opencode/mark-tools/youtube/yt-script/hooks.json',
    'assets/opencode/tools/youtube/yt-script/hookscore.py': '.config/opencode/mark-tools/youtube/yt-script/hookscore.py',
    'assets/opencode/tools/youtube/yt-seo/TOOL.md': '.config/opencode/mark-tools/youtube/yt-seo/TOOL.md',
    'assets/opencode/tools/youtube/yt-shorts/TOOL.md': '.config/opencode/mark-tools/youtube/yt-shorts/TOOL.md',
    'assets/opencode/tools/youtube/yt-upload/TOOL.md': '.config/opencode/mark-tools/youtube/yt-upload/TOOL.md',
    'assets/opencode/tools/youtube/yt-upload/yt_upload.py': '.config/opencode/mark-tools/youtube/yt-upload/yt_upload.py',
    'assets/opencode/tools/youtube/yt-viral/TOOL.md': '.config/opencode/mark-tools/youtube/yt-viral/TOOL.md',
    'assets/opencode/tools/youtube/yt-viral/swipe.py': '.config/opencode/mark-tools/youtube/yt-viral/swipe.py',
    'assets/opencode/skills/youtube/SKILL.md': '.config/opencode/skills/youtube/SKILL.md',
    'assets/opencode/skills/tool-maker/SKILL.md': '.config/opencode/skills/tool-maker/SKILL.md',
    'assets/opencode/skills/mcp-server/SKILL.md': '.config/opencode/skills/mcp-server/SKILL.md',
    'assets/opencode/skills/mcp-server/template_server.py': '.config/opencode/skills/mcp-server/template_server.py',
    'assets/opencode/tools/builtin.json': '.config/opencode/mark-tools/.builtin.json',
    'assets/opencode/mark_tools.ts': '.config/opencode/tools/mark_tools.ts',
    // Media generation engine (Media generation mode): storyboard JSON -> MP4.
    'assets/opencode/markvideo.py': '.config/opencode/media/markvideo.py',
    // Video helpers used by the markvideo scenes and the built-in Video tools.
    'assets/opencode/media/markmap.py': '.config/opencode/media/markmap.py',
    // Source .bin hai (.gz nahi) — Flutter 3.50 .gz assets ko build me
    // gunzip kar deta hai. Destination .json.gz hi rehta hai (markmap.py
    // gzip.open se parhta hai), bytes wohi gzipped hain.
    'assets/opencode/media/markmap_world.json.bin': '.config/opencode/media/markmap_world.json.gz',
    'assets/opencode/media/markmap_cities.json.bin': '.config/opencode/media/markmap_cities.json.gz',
    'assets/opencode/media/markarticle.py': '.config/opencode/media/markarticle.py',
    'assets/opencode/media/markplan.py': '.config/opencode/media/markplan.py',
    'assets/opencode/media/markremote.py': '.config/opencode/media/markremote.py',
    'assets/opencode/tools/video/kaggle-render/TOOL.md': '.config/opencode/mark-tools/video/kaggle-render/TOOL.md',
    'assets/opencode/tools/video/map/TOOL.md': '.config/opencode/mark-tools/video/map/TOOL.md',
    'assets/opencode/tools/video/article-card/TOOL.md': '.config/opencode/mark-tools/video/article-card/TOOL.md',
    'assets/opencode/tools/video/real-photo/TOOL.md': '.config/opencode/mark-tools/video/real-photo/TOOL.md',
    'assets/opencode/tools/video/meme-maker/TOOL.md': '.config/opencode/mark-tools/video/meme-maker/TOOL.md',
    'assets/opencode/tools/video/meme-fx/TOOL.md': '.config/opencode/mark-tools/video/meme-fx/TOOL.md',
    'assets/opencode/tools/video/script-plan/TOOL.md': '.config/opencode/mark-tools/video/script-plan/TOOL.md',
    'assets/opencode/tools/video/transitions/TOOL.md': '.config/opencode/mark-tools/video/transitions/TOOL.md',
    // Hides saved secrets from the AI (blocks reading them, masks output).
    'assets/opencode/mark_guard.ts': '.config/opencode/plugins/mark_guard.ts',
    // Global rules: never run servers in the foreground, always pass timeouts.
    'assets/opencode/AGENTS.md': '.config/opencode/AGENTS.md',
  };

  final LogBuffer log = LogHub.instance.server;
  final _healthClient = OpenCodeClient(baseUrl: 'http://$host:$port');

  ServerStatus _status = ServerStatus.stopped;
  String? version;
  String? lastError;
  Process? _process;
  Future<void>? _startFuture;

  /// Download progress of the engine archive.
  int downloadedBytes = 0;
  int totalBytes = 0;

  ServerStatus get status => _status;
  bool get isRunning => _status == ServerStatus.running;
  bool get isBusy => _startFuture != null;
  bool get hasError => _status == ServerStatus.error;

  /// 0..1 while downloading with a known size, otherwise null.
  double? get downloadProgress =>
      _status == ServerStatus.downloading && totalBytes > 0 ? (downloadedBytes / totalBytes).clamp(0.0, 1.0) : null;

  /// Short, friendly description of the current step.
  String get statusLabel => switch (_status) {
        ServerStatus.stopped => 'Engine stopped',
        ServerStatus.preparing => 'Preparing Linux…',
        ServerStatus.downloading => downloadProgress == null
            ? 'Downloading engine… ${_mb(downloadedBytes)}'
            : 'Downloading engine ${(downloadProgress! * 100).round()}% · ${_mb(downloadedBytes)} of ${_mb(totalBytes)}',
        ServerStatus.installing => 'Installing engine…',
        ServerStatus.starting => 'Starting engine…',
        ServerStatus.running => 'Engine ready${version == null ? '' : ' · v$version'}',
        ServerStatus.error => lastError ?? 'Something went wrong',
      };

  static String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  void _set(ServerStatus s, {String? error}) {
    _status = s;
    lastError = error;
    notifyListeners();
  }

  /// Puts the manager in a given state (screenshot tests only).
  @visibleForTesting
  void debugSet(ServerStatus s, {int done = 0, int total = 0, String? error}) {
    downloadedBytes = done;
    totalBytes = total;
    _set(s, error: error);
  }

  Future<bool> checkHealth() async {
    try {
      version = await _healthClient.health();
    } catch (_) {
      version = null;
    }
    final healthy = version != null;
    if (healthy && _status != ServerStatus.running) _set(ServerStatus.running);
    if (!healthy && _status == ServerStatus.running) _set(ServerStatus.stopped);
    return healthy;
  }

  Future<LinuxEnvironment> _env() async {
    _set(ServerStatus.preparing);
    return BootstrapService.bootstrap(onStatus: log.add);
  }

  /// Runs `opencode --version`; returns the version or null.
  Future<String?> _verify(LinuxEnvironment env) async {
    if (!await File(ProotRunner.hostPath(env, binaryPath)).exists()) return null;
    final r = await ProotRunner.run(env, '$binaryPath --version', timeout: const Duration(seconds: 90));
    if (!r.ok) {
      log.add('opencode --version failed (exit ${r.exitCode}): ${r.output.trim()}');
      return null;
    }
    final v = r.output.trim().split('\n').where((l) => l.trim().isNotEmpty).lastOrNull?.trim();
    return (v == null || v.isEmpty) ? '?' : v;
  }

  /// Deletes the installed engine and downloads it again (Settings → Server).
  Future<void> reinstall() async {
    if (_startFuture != null) return _startFuture;
    await stop();
    try {
      final env = await _env();
      final f = File(ProotRunner.hostPath(env, binaryPath));
      if (await f.exists()) await f.delete();
      log.add('Removed $binaryPath, reinstalling.');
    } catch (e) {
      log.add('Could not remove old engine: $e');
    }
    return start();
  }

  /// Kept for older callers; same as [reinstall].
  Future<void> install() => reinstall();

  /// Ensures the engine is installed, then launches the server and waits for
  /// health. Concurrent calls share one attempt. Never retries on its own.
  Future<void> start() {
    if (isRunning) return Future.value();
    return _startFuture ??= _start().whenComplete(() {
      _startFuture = null;
      notifyListeners();
    });
  }

  Future<void> _start() async {
    DeviceStatusWriter.start();
    var mcpFixed = false;
    try {
      mcpFixed = await McpService.sanitize();
    } catch (_) {}
    if (await checkHealth()) {
      // A server that survived from an older build: reload its config.
      if (mcpFixed) {
        try {
          await _healthClient.disposeInstance();
        } catch (_) {}
      }
      log.add('Server already running (v$version) on $host:$port');
      unawaited(MarkBrain.wireLater(_healthClient));
      return;
    }
    try {
      final env = await _env();
      await _copyTemplates(env);
      if (!await _ensureInstalled(env)) return;
      await _launch(env);
    } catch (e) {
      log.add('Start failed: $e');
      _set(ServerStatus.error, error: 'Could not start the engine: $e');
    }
  }

  // ---------------------------------------------------------------- install

  Future<bool> _ensureInstalled(LinuxEnvironment env) async {
    final existing = await _verify(env);
    if (existing != null) {
      log.add('opencode $existing found at $binaryPath');
      return true;
    }
    for (final asset in [_glibcAsset, _muslAsset]) {
      final ok = await _installAsset(env, asset);
      if (ok == null) return false; // download/extract error: already reported
      if (ok) return true;
      log.add('$asset does not run on this device${asset == _glibcAsset ? ', trying the musl build' : ''}.');
    }
    _set(ServerStatus.error, error: 'The engine was installed but does not run on this device. See Server logs.');
    return false;
  }

  /// true = installed and verified, false = installed but `--version` failed,
  /// null = download or extraction failed (error state already set).
  Future<bool?> _installAsset(LinuxEnvironment env, String asset) async {
    final archive = File(ProotRunner.hostPath(env, '/tmp/$asset'));
    final part = File('${archive.path}.part');
    try {
      await archive.parent.create(recursive: true);
      if (!await archive.exists()) {
        await _download('$_releaseBase/$asset', part);
        await part.rename(archive.path);
      } else {
        log.add('Using previously downloaded ${archive.path.split('/').last}');
      }
    } catch (e) {
      log.add('Download failed: $e');
      _set(ServerStatus.error, error: 'Engine download failed. Check your internet connection and tap Retry.');
      return null;
    }

    _set(ServerStatus.installing);
    log.add('Extracting $asset → $binaryPath');
    final cmd = 'set -e; rm -rf /tmp/oc-extract; mkdir -p /tmp/oc-extract /usr/local/bin; '
        'tar -xzf /tmp/$asset -C /tmp/oc-extract; '
        'f=\$(find /tmp/oc-extract -type f -name opencode | head -n 1); '
        '[ -n "\$f" ] || { echo "opencode binary not found in archive"; exit 3; }; '
        'mv -f "\$f" $binaryPath; chmod 755 $binaryPath; rm -rf /tmp/oc-extract';
    final r = await ProotRunner.run(env, cmd, onLine: log.add, timeout: const Duration(minutes: 10));
    // The archive is only useful again if extraction failed because it was corrupt.
    try {
      await archive.delete();
    } catch (_) {}
    if (!r.ok) {
      _set(ServerStatus.error, error: 'Could not unpack the engine (exit ${r.exitCode}). Tap Retry.');
      return null;
    }
    final v = await _verify(env);
    if (v == null) return false;
    log.add('opencode $v installed and verified.');
    return true;
  }

  /// Streams [url] into [target], resuming a partial file with a Range request
  /// and following redirects by hand so the Range header survives them.
  Future<void> _download(String url, File target) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30)
      ..idleTimeout = const Duration(seconds: 30);
    try {
      var offset = await target.exists() ? await target.length() : 0;
      _set(ServerStatus.downloading);
      downloadedBytes = offset;
      totalBytes = 0;
      log.add(offset > 0 ? 'Resuming download at ${_mb(offset)}: $url' : 'Downloading $url');

      var uri = Uri.parse(url);
      HttpClientResponse? res;
      for (var hop = 0; hop < 8; hop++) {
        final req = await client.getUrl(uri);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, 'Mark-Android');
        if (offset > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
        final r = await req.close();
        if (r.isRedirect || (r.statusCode >= 300 && r.statusCode < 400)) {
          final loc = r.headers.value(HttpHeaders.locationHeader);
          await r.drain<void>();
          if (loc == null) throw const HttpException('Redirect without location');
          uri = uri.resolve(loc);
          continue;
        }
        res = r;
        break;
      }
      if (res == null) throw const HttpException('Too many redirects');

      if (res.statusCode == 416 && offset > 0) {
        // Partial file is already complete (or invalid): start over once.
        await res.drain<void>();
        await target.delete();
        return await _download(url, target);
      }
      if (res.statusCode != 200 && res.statusCode != 206) {
        await res.drain<void>();
        throw HttpException('HTTP ${res.statusCode}');
      }
      if (res.statusCode == 200) offset = 0; // server ignored Range
      final len = res.contentLength;
      totalBytes = len > 0 ? len + offset : 0;
      downloadedBytes = offset;
      notifyListeners();

      final sink = target.openWrite(mode: offset > 0 ? FileMode.append : FileMode.write);
      var lastLogged = -1;
      var lastNotify = DateTime.now();
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 45))) {
          sink.add(chunk);
          downloadedBytes += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastNotify).inMilliseconds > 150) {
            lastNotify = now;
            notifyListeners();
          }
          if (totalBytes > 0) {
            final pct = downloadedBytes * 100 ~/ totalBytes;
            if (pct ~/ 10 != lastLogged) {
              lastLogged = pct ~/ 10;
              log.add('Downloaded $pct% (${_mb(downloadedBytes)} of ${_mb(totalBytes)})');
            }
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (totalBytes > 0 && downloadedBytes < totalBytes) {
        throw HttpException('Connection closed early (${_mb(downloadedBytes)} of ${_mb(totalBytes)})');
      }
      log.add('Download complete (${_mb(downloadedBytes)}).');
      notifyListeners();
    } finally {
      client.close(force: true);
    }
  }

  // ---------------------------------------------------------------- launch

  Future<void> _launch(LinuxEnvironment env) async {
    _set(ServerStatus.starting);
    final cmd = '$binaryPath serve --port $port --hostname $host';
    log.add('Running Mark engine on $host:$port');
    final process = await ProotRunner.start(env, cmd, extraEnv: {
      'HOME': '/root',
      // Enables the built-in `websearch` tool for every provider.
      'OPENCODE_ENABLE_EXA': '1',
      // Secrets the user added in Mui, exported for every non-interactive bash.
      'BASH_ENV': '/root/.mark/secrets.env',
      // No command may wait for input that never comes (git prompts, apt, ssh).
      ...EngineEnvironment.nonInteractive,
    });
    _process = process;
    final tail = <String>[];
    for (final s in [process.stdout, process.stderr]) {
      s.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen((line) {
        log.add(line);
        tail.add(line);
        if (tail.length > 6) tail.removeAt(0);
      });
    }
    unawaited(process.exitCode.then((code) {
      if (_process != process) return;
      _process = null;
      version = null;
      log.add('opencode exited with code $code');
      _set(code == 0 ? ServerStatus.stopped : ServerStatus.error,
          error: code == 0 ? null : 'The engine stopped unexpectedly (exit $code). Tap Retry.');
    }));
    final deadline = DateTime.now().add(const Duration(seconds: 150));
    while (DateTime.now().isBefore(deadline) && _process == process) {
      if (await checkHealth()) {
        log.add('Server ready (v$version)');
        unawaited(MarkBrain.wire(env.homePath, _healthClient));
        return;
      }
      await Future.delayed(const Duration(milliseconds: 800));
    }
    if (_process == process) {
      log.add('Health check timed out. Last output: ${tail.join(' | ')}');
      _set(ServerStatus.error, error: 'The engine did not respond in time. Tap Retry.');
    }
  }

  Future<void> stop() async {
    final p = _process;
    _process = null;
    if (p != null) {
      p.kill(ProcessSignal.sigterm);
      await p.exitCode.timeout(const Duration(seconds: 5), onTimeout: () {
        p.kill(ProcessSignal.sigkill);
        return -1;
      });
      log.add('Server stopped');
    }
    version = null;
    _set(ServerStatus.stopped);
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  /// v1.42.63: the YouTube pack moved from skills to tools
  /// (~/.config/opencode/mark-tools/youtube, managed by the `youtube` skill).
  /// Removes the old yt-* skill folders and keeps the user's voice profile.
  Future<void> _migrateYoutubeTools(String home) async {
    try {
      final skills = Directory('$home/.config/opencode/skills');
      if (await skills.exists()) {
        await for (final e in skills.list()) {
          final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
          if (e is Directory && name.startsWith('yt-') && kBuiltInYoutubeTools.contains(name)) {
            await e.delete(recursive: true);
          }
        }
      }
      final old = Directory('$home/.config/opencode/youtube');
      if (await old.exists()) {
        final dest = Directory('$home/.config/opencode/mark-tools/youtube');
        await dest.create(recursive: true);
        // Keep everything the user made there (voice.md, the YouTube sign-in).
        await for (final e in old.list(recursive: true)) {
          if (e is! File) continue;
          final rel = e.path.substring(old.path.length + 1);
          final to = File('${dest.path}/$rel');
          if (await to.exists()) continue;
          await to.parent.create(recursive: true);
          await e.copy(to.path);
        }
        await old.delete(recursive: true);
      }
    } catch (e) {
      log.add('YouTube tools migration: $e');
    }
  }

  Future<void> _copyTemplates(LinuxEnvironment env) async {
    await _migrateYoutubeTools(env.homePath);
    for (final entry in _templates.entries) {
      try {
        final file = File('${env.homePath}/${entry.value}');
        await file.parent.create(recursive: true);
        if (entry.value.endsWith('.gz')) {
          // Map data: binary, copied as bytes. (Destination se check karte
          // hain — source asset ka naam ab .bin hai, .gz nahi.)
          final bytes = await rootBundle.load(entry.key);
          await file.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
        } else {
          await file.writeAsString(await rootBundle.loadString(entry.key));
        }
      } catch (e) {
        log.add('Template copy failed (${entry.key}): $e');
      }
    }
    // Mark's own name for the engine config: ~/.mark/mark.json is a link to
    // ~/.config/opencode/opencode.json, so the AI edits (and the chat shows)
    // mark.json. Relative target, valid both on the host and in the guest.
    try {
      final cfg = File('${env.homePath}/.config/opencode/opencode.json');
      if (!await cfg.exists()) {
        await cfg.writeAsString('{\n  "\$schema": "https://opencode.ai/config.json"\n}\n');
      }
      await Directory('${env.homePath}/.mark').create(recursive: true);
      final link = Link('${env.homePath}/.mark/mark.json');
      if (!await link.exists()) await link.create('../.config/opencode/opencode.json');
    } catch (e) {
      log.add('mark.json link failed: $e');
    }
    // The chat shows the app's private folder ~/.mui as ~/.mark, so each of
    // its files is linked there too (relative, valid on host and guest).
    try {
      final mui = Directory('${env.homePath}/.mui');
      if (await mui.exists()) {
        await for (final e in mui.list(followLinks: false)) {
          final name = e.path.split('/').last;
          if (name == 'mark.json') continue;
          final l = Link('${env.homePath}/.mark/$name');
          if (await l.exists() || await File(l.path).exists() || await Directory(l.path).exists()) continue;
          await l.create('../.mui/$name');
        }
      }
    } catch (e) {
      log.add('.mark links failed: $e');
    }
    // Tell the agent where it runs: proot Ubuntu on a phone, its limits,
    // timeouts and installed tools. Appended to the global AGENTS.md.
    try {
      final where = await EngineEnvironment.write(env);
      final agents = File('${env.homePath}/.config/opencode/AGENTS.md');
      if (await agents.exists()) {
        await agents.writeAsString('\n\n$where', mode: FileMode.append);
      }
      // About the user (nickname etc.) from Settings > Profile.
      await ProfileDetails.instance.writeForAgent();
      await MemoryStore.instance.load();
      await MemoryStore.instance.writeForAgent();
    } catch (e) {
      log.add('Environment note failed: $e');
    }
    try {
      await MuiAgents.write(env.homePath);
      await MarkBrain.syncCatalog(env.homePath);
      await MarkCommands.write(env.homePath);
      await SkillRepository.installDefaults(env.homePath);
      await Directory('${env.homePath}/projects').create(recursive: true);
      await Directory('${env.homePath}/workspace').create(recursive: true);
    } catch (e) {
      log.add('Writing agent configs failed: $e');
    }
  }
}
