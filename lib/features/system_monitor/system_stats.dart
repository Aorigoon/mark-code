import 'dart:io';

import 'package:flutter/services.dart';

/// One CPU core: load (0..100) when /proc/stat is readable, plus its current
/// and maximum frequency in MHz when cpufreq is readable.
class CoreStat {
  final int index;
  final double? load;
  final int? curMhz;
  final int? maxMhz;
  const CoreStat(this.index, {this.load, this.curMhz, this.maxMhz});

  /// Load if known, else frequency as a share of max (an estimate).
  double get usage => load ?? ((curMhz != null && maxMhz != null && maxMhz! > 0) ? curMhz! / maxMhz! * 100 : 0);
}

class CpuSnapshot {
  /// Total CPU load 0..100. From /proc/stat when allowed, otherwise the
  /// average frequency share across cores (marked by [estimated]).
  final double total;
  final bool estimated;
  final List<CoreStat> cores;
  const CpuSnapshot(this.total, this.cores, {this.estimated = false});
}

class MemSnapshot {
  final int totalKb, availKb, cachedKb, swapTotalKb, swapFreeKb;
  const MemSnapshot({
    required this.totalKb,
    required this.availKb,
    required this.cachedKb,
    required this.swapTotalKb,
    required this.swapFreeKb,
  });
  int get usedKb => totalKb - availKb;
  int get swapUsedKb => swapTotalKb - swapFreeKb;
  double get usedFraction => totalKb > 0 ? usedKb / totalKb : 0;
}

class ThermalZone {
  final String type;
  final double celsius;
  const ThermalZone(this.type, this.celsius);
}

class ProcInfo {
  final int pid;
  final String name;
  final String command;
  final String state;
  final int rssKb;
  final double cpu;
  const ProcInfo({
    required this.pid,
    required this.name,
    required this.command,
    required this.state,
    required this.rssKb,
    required this.cpu,
  });
}

/// Reads live figures from /proc, /sys and the native `termoox/system`
/// channel (battery, network counters, storage, device info).
///
/// Everything degrades gracefully: any source Android blocks returns null.
class SystemStats {
  static const _channel = MethodChannel('termoox/system');

  List<List<int>> _prevCpu = [];
  final Map<int, int> _prevProcTicks = {};
  DateTime? _prevProcAt;

  // ---------------------------------------------------------------- native

  Future<Map<String, Object?>> nativeSnapshot() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('snapshot');
      return m ?? const {};
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, Object?>> deviceInfo() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('device');
      return m ?? const {};
    } catch (_) {
      return const {};
    }
  }

  // ---------------------------------------------------------------- memory

  Future<MemSnapshot?> memory() async {
    try {
      final content = await File('/proc/meminfo').readAsString();
      final v = <String, int>{};
      for (final line in content.split('\n')) {
        final i = line.indexOf(':');
        if (i <= 0) continue;
        final num = int.tryParse(line.substring(i + 1).trim().split(RegExp(r'\s+')).first);
        if (num != null) v[line.substring(0, i)] = num;
      }
      final total = v['MemTotal'] ?? 0;
      if (total == 0) return null;
      return MemSnapshot(
        totalKb: total,
        availKb: v['MemAvailable'] ?? ((v['MemFree'] ?? 0) + (v['Cached'] ?? 0)),
        cachedKb: (v['Cached'] ?? 0) + (v['Buffers'] ?? 0),
        swapTotalKb: v['SwapTotal'] ?? 0,
        swapFreeKb: v['SwapFree'] ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- cpu

  Future<CpuSnapshot?> cpu(int coreCount) async {
    final freqs = await _coreFrequencies(coreCount);
    List<double?>? loads;
    double? total;
    try {
      final lines = (await File('/proc/stat').readAsString()).split('\n').where((l) => l.startsWith('cpu')).toList();
      final rows = lines
          .map(
            (l) => l.split(RegExp(r'\s+')).skip(1).where((s) => s.isNotEmpty).map((s) => int.tryParse(s) ?? 0).toList(),
          )
          .toList();
      if (_prevCpu.length == rows.length) {
        double? pct(List<int> now, List<int> prev) {
          if (now.length < 5 || prev.length < 5) return null;
          final idle = (now[3] + now[4]) - (prev[3] + prev[4]);
          final sum = now.fold<int>(0, (a, b) => a + b) - prev.fold<int>(0, (a, b) => a + b);
          return sum > 0 ? ((1 - idle / sum) * 100).clamp(0.0, 100.0) : null;
        }

        total = pct(rows.first, _prevCpu.first);
        loads = [for (var i = 1; i < rows.length; i++) pct(rows[i], _prevCpu[i])];
      }
      _prevCpu = rows;
    } catch (_) {
      // /proc/stat is blocked for apps on Android 8+: fall back to frequency.
    }
    final cores = <CoreStat>[
      for (var i = 0; i < coreCount; i++)
        CoreStat(
          i,
          load: (loads != null && i < loads.length) ? loads[i] : null,
          curMhz: freqs[i]?.$1,
          maxMhz: freqs[i]?.$2,
        ),
    ];
    if (total != null) return CpuSnapshot(total, cores);
    if (_prevCpu.isNotEmpty && loads == null) return null; // first sample of /proc/stat
    final withFreq = cores.where((c) => c.curMhz != null && c.maxMhz != null).toList();
    if (withFreq.isEmpty) return null;
    final avg = withFreq.map((c) => c.usage).fold<double>(0, (a, b) => a + b) / withFreq.length;
    return CpuSnapshot(avg.clamp(0.0, 100.0), cores, estimated: true);
  }

  Future<Map<int, (int?, int?)>> _coreFrequencies(int count) async {
    final out = <int, (int?, int?)>{};
    for (var i = 0; i < count; i++) {
      final base = '/sys/devices/system/cpu/cpu$i/cpufreq';
      final cur = await _readInt('$base/scaling_cur_freq');
      final max = await _readInt('$base/cpuinfo_max_freq');
      out[i] = (cur == null ? null : cur ~/ 1000, max == null ? null : max ~/ 1000);
    }
    return out;
  }

  // ---------------------------------------------------------------- thermal

  Future<List<ThermalZone>> thermalZones() async {
    final zones = <ThermalZone>[];
    try {
      final dir = Directory('/sys/class/thermal');
      if (!await dir.exists()) return zones;
      await for (final e in dir.list()) {
        final name = e.path.split('/').last;
        if (!name.startsWith('thermal_zone')) continue;
        final raw = await _readInt('${e.path}/temp');
        if (raw == null) continue;
        final c = raw.abs() > 1000 ? raw / 1000 : raw.toDouble();
        if (c <= 0 || c > 150) continue;
        String type = name;
        try {
          type = (await File('${e.path}/type').readAsString()).trim();
        } catch (_) {}
        zones.add(ThermalZone(type, c));
      }
    } catch (_) {}
    zones.sort((a, b) => b.celsius.compareTo(a.celsius));
    return zones;
  }

  // ---------------------------------------------------------------- misc /proc

  Future<Duration?> uptime() async {
    try {
      final s = (await File('/proc/uptime').readAsString()).split(' ').first;
      final secs = double.tryParse(s);
      return secs == null ? null : Duration(seconds: secs.round());
    } catch (_) {
      return null;
    }
  }

  Future<String?> kernel() async {
    try {
      final r = await Process.run('uname', ['-r']);
      final v = r.stdout.toString().trim();
      if (v.isNotEmpty) return v;
    } catch (_) {}
    try {
      final v = (await File('/proc/version').readAsString()).split(' ');
      return v.length > 2 ? v[2] : null;
    } catch (_) {
      return null;
    }
  }

  /// Processes this app can see (Mui itself, proot and everything running
  /// inside the Linux environment), sorted by CPU then memory.
  Future<List<ProcInfo>> processes() async {
    final now = DateTime.now();
    final elapsed = _prevProcAt == null ? 0.0 : now.difference(_prevProcAt!).inMilliseconds / 1000;
    final ticks = <int, int>{};
    final list = <ProcInfo>[];
    try {
      await for (final e in Directory('/proc').list(followLinks: false)) {
        final pid = int.tryParse(e.path.split('/').last);
        if (pid == null) continue;
        try {
          final stat = await File('/proc/$pid/stat').readAsString();
          final open = stat.indexOf('(');
          final close = stat.lastIndexOf(')');
          if (open < 0 || close < 0) continue;
          final comm = stat.substring(open + 1, close);
          final f = stat.substring(close + 2).split(' ');
          // f[0]=state, utime=f[11], stime=f[12], rss(pages)=f[21]
          if (f.length < 22) continue;
          final t = (int.tryParse(f[11]) ?? 0) + (int.tryParse(f[12]) ?? 0);
          ticks[pid] = t;
          final prev = _prevProcTicks[pid];
          final cpu = (prev != null && elapsed > 0) ? ((t - prev) / 100 / elapsed * 100).clamp(0.0, 800.0) : 0.0;
          String cmd = '';
          try {
            cmd = (await File('/proc/$pid/cmdline').readAsString()).replaceAll('\u0000', ' ').trim();
          } catch (_) {}
          list.add(
            ProcInfo(
              pid: pid,
              name: _prettyName(comm, cmd),
              command: cmd.isEmpty ? comm : cmd,
              state: f[0],
              rssKb: (int.tryParse(f[21]) ?? 0) * 4,
              cpu: cpu.toDouble(),
            ),
          );
        } catch (_) {
          // process exited or not readable
        }
      }
    } catch (_) {}
    _prevProcTicks
      ..clear()
      ..addAll(ticks);
    _prevProcAt = now;
    list.sort((a, b) {
      final c = b.cpu.compareTo(a.cpu);
      return c != 0 ? c : b.rssKb.compareTo(a.rssKb);
    });
    return list;
  }

  static String _prettyName(String comm, String cmd) {
    if (cmd.isEmpty) return comm;
    final first = cmd.split(' ').first.split('/').last;
    if (first == 'proot' || first.startsWith('libproot') || first == 'loader') {
      // proot ... /bin/bash -lc <cmd>: show the guest program.
      final parts = cmd.split(' ');
      final i = parts.indexWhere((p) => p.startsWith('/bin/') || p.startsWith('/usr/'));
      if (i >= 0) return 'proot · ${parts[i].split('/').last}';
      return 'proot';
    }
    return first.isEmpty ? comm : first;
  }

  // ---------------------------------------------------------------- storage

  /// Size of a directory in bytes using `du -sk` (can take a few seconds on
  /// the Linux rootfs, so call it rarely).
  Future<int?> directorySize(String path) async {
    try {
      if (!await Directory(path).exists()) return null;
      final r = await Process.run('du', ['-sk', path]).timeout(const Duration(seconds: 45));
      final kb = int.tryParse(r.stdout.toString().trim().split(RegExp(r'\s+')).first);
      return kb == null ? null : kb * 1024;
    } catch (_) {
      return null;
    }
  }

  static Future<int?> _readInt(String path) async {
    try {
      return int.tryParse((await File(path).readAsString()).trim());
    } catch (_) {
      return null;
    }
  }
}
