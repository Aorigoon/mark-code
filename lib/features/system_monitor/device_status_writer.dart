import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../services/bootstrap_service.dart';
import 'system_stats.dart';

/// Writes a small snapshot of the phone's load to `~/.mui/device.json`
/// inside Linux every 15 s while the app runs, so agents can decide whether
/// a project is light enough to build and run locally (`check_device` rule
/// in AGENTS.md).
class DeviceStatusWriter {
  DeviceStatusWriter._();
  static Timer? _timer;
  static final _stats = SystemStats();

  static void start() {
    if (_timer != null) return;
    _write();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _write());
  }

  static Future<void> _write() async {
    try {
      final home = (await BootstrapService.bootstrap()).homePath;
      final mem = await _stats.memory();
      final cores = Platform.numberOfProcessors;
      final cpu = await _stats.cpu(cores);
      final n = await _stats.nativeSnapshot();
      final availMb = mem == null ? null : mem.availKb ~/ 1024;
      final temp = n['batteryTemp'] is int && (n['batteryTemp'] as int) > -1000 ? (n['batteryTemp'] as int) / 10 : null;
      final thermal = n['thermalStatus'];
      final load = cpu?.total;
      String verdict;
      if ((availMb != null && availMb < 600) ||
          (temp != null && temp >= 43) ||
          (thermal is String && ['severe', 'critical', 'emergency', 'shutdown'].contains(thermal)) ||
          (load != null && load > 85)) {
        verdict = 'busy';
      } else if ((availMb != null && availMb < 1500) || (load != null && load > 60)) {
        verdict = 'light-only';
      } else {
        verdict = 'ok';
      }
      final data = {
        'updated': DateTime.now().toIso8601String(),
        'cores': cores,
        'cpuPercent': load?.round(),
        'memTotalMb': mem == null ? null : mem.totalKb ~/ 1024,
        'memAvailableMb': availMb,
        'batteryPercent': n['batteryLevel'],
        'charging': n['batteryStatus'],
        'batteryTempC': temp,
        'thermalStatus': thermal,
        'verdict': verdict,
        'meaning': {
          'ok': 'Phone can build and run small/medium projects locally.',
          'light-only': 'Only light work (static sites, small node/python apps). Avoid big builds.',
          'busy': 'Do not start builds or servers now; tell the user the phone is busy or hot.',
        }[verdict],
      };
      final dir = Directory('$home/.mui');
      await dir.create(recursive: true);
      await File('${dir.path}/device.json').writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    } catch (_) {
      // Linux not ready yet.
    }
  }
}
