import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bootstrap_service.dart';

/// Keeps a copy of the user's skills and agents in a hidden folder on the
/// phone's own storage (`/storage/emulated/0/.Mark/`), outside the app's
/// data. If Mark is uninstalled and installed again, the skills and agents
/// the AI made come back from there.
///
/// The app still reads them from `~/.config/opencode/` (inside Linux); this
/// folder is only the safe copy. The dot keeps it out of the file manager's
/// normal view so it is not deleted by mistake.
class SkillVault {
  SkillVault._();
  static final instance = SkillVault._();

  static const root = '/storage/emulated/0/.Mark';
  static const _enabledKey = 'skillVault.enabled';
  static const _pairs = {
    '.config/opencode/skills': 'skills',
    '.config/opencode/agents': 'agents',
  };

  final enabled = ValueNotifier<bool>(false);
  final lastSync = ValueNotifier<DateTime?>(null);
  Timer? _timer;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    enabled.value = p.getBool(_enabledKey) ?? false;
    if (enabled.value && await _granted()) {
      await restore();
      await backup();
      _startTimer();
    }
  }

  Future<bool> _granted() async {
    try {
      if (await Permission.manageExternalStorage.isGranted) return true;
      return await Permission.storage.isGranted;
    } catch (_) {
      return false;
    }
  }

  /// Turns the safe copy on (asks for storage access) or off.
  Future<bool> setEnabled(bool on) async {
    final p = await SharedPreferences.getInstance();
    if (on) {
      var ok = await _granted();
      if (!ok) {
        final r = await Permission.storage.request();
        ok = r.isGranted;
        if (!ok) ok = (await Permission.manageExternalStorage.request()).isGranted;
      }
      if (!ok) return false;
      await p.setBool(_enabledKey, true);
      enabled.value = true;
      await restore();
      await backup();
      _startTimer();
      return true;
    }
    await p.setBool(_enabledKey, false);
    enabled.value = false;
    _timer?.cancel();
    return true;
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => unawaited(backup()));
  }

  /// Call after a skill or agent is saved or deleted.
  void changed() {
    if (enabled.value) unawaited(backup());
  }

  Future<String> _home() async => (await BootstrapService.bootstrap()).homePath;

  /// App -> hidden folder (mirror: deleted skills are deleted there too).
  Future<void> backup() async {
    if (!enabled.value) return;
    try {
      final home = await _home();
      for (final e in _pairs.entries) {
        final src = Directory('$home/${e.key}');
        final dst = Directory('$root/${e.value}');
        if (!await src.exists()) continue;
        if (await dst.exists()) await dst.delete(recursive: true);
        await _copy(src, dst);
      }
      await File('$root/README.txt').writeAsString(
          'Mark keeps a safe copy of your skills and agents here.\n'
          'Do not delete this folder if you want them back after reinstalling Mark.\n');
      lastSync.value = DateTime.now();
    } catch (e) {
      debugPrint('skill vault backup failed: $e');
    }
  }

  /// Hidden folder -> app, only for items the app does not have (after a
  /// reinstall). Never overwrites what is already there.
  Future<void> restore() async {
    try {
      final home = await _home();
      for (final e in _pairs.entries) {
        final src = Directory('$root/${e.value}');
        if (!await src.exists()) continue;
        final dst = Directory('$home/${e.key}');
        await dst.create(recursive: true);
        await for (final item in src.list()) {
          final name = item.path.split('/').last;
          final target = '${dst.path}/$name';
          if (item is Directory && !await Directory(target).exists()) {
            await _copy(item, Directory(target));
          } else if (item is File && !await File(target).exists()) {
            await item.copy(target);
          }
        }
      }
    } catch (e) {
      debugPrint('skill vault restore failed: $e');
    }
  }

  static Future<void> _copy(Directory src, Directory dst) async {
    await dst.create(recursive: true);
    await for (final e in src.list(followLinks: false)) {
      final name = e.path.split('/').last;
      if (e is Directory) {
        await _copy(e, Directory('${dst.path}/$name'));
      } else if (e is File) {
        await e.copy('${dst.path}/$name');
      }
    }
  }
}
