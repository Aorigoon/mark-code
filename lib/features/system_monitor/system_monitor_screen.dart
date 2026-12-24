import '../../core/brand.dart';
import 'dart:math' as math;
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart' show MuiPage;
import '../../services/bootstrap_service.dart';
import '../../services/opencode/opencode_server_manager.dart';
import '../../services/engine_selector.dart';
import 'system_stats.dart';
import 'widgets/monitor_widgets.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet;

/// Live device + Linux environment monitor: CPU (total, per core, 60 s chart),
/// memory/swap, storage, battery, temperature, network, OpenCode engine,
/// top processes and device information.
class SystemMonitorScreen extends StatefulWidget {
  const SystemMonitorScreen({super.key});

  @override
  State<SystemMonitorScreen> createState() => _SystemMonitorScreenState();
}

class _SystemMonitorScreenState extends State<SystemMonitorScreen> {
  static const _window = 60; // seconds of history in the charts

  final _stats = SystemStats();
  Timer? _timer;
  int _tick = 0;

  // live
  CpuSnapshot? _cpu;
  MemSnapshot? _mem;
  Map<String, Object?> _native = const {};
  Map<String, Object?> _device = const {};
  List<ThermalZone> _zones = const [];
  List<ProcInfo> _procs = const [];
  Duration? _uptime;
  String? _kernel;
  final List<double> _cpuHistory = [];
  final List<double> _ramHistory = [];

  // network speed
  int? _lastRx, _lastTx;
  DateTime? _lastNetAt;
  double _rxRate = 0, _txRate = 0;

  // slow (du)
  int? _appDataBytes, _rootfsBytes;
  bool _sizing = false;

  @override
  void initState() {
    super.initState();
    _loadStatic();
    _refresh();
    _measureSizes();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  int get _coreCount => (_device['cores'] as int?) ?? (_native['cores'] as int?) ?? Platform.numberOfProcessors;

  Future<void> _loadStatic() async {
    final device = await _stats.deviceInfo();
    final kernel = await _stats.kernel();
    if (!mounted) return;
    setState(() {
      _device = device;
      _kernel = kernel ?? device['kernel'] as String?;
    });
  }

  // Perf: `du` over the whole Ubuntu folder is heavy (it pins a core for many
  // seconds). Opening the monitor used to run it every time, which itself
  // showed up as a CPU spike. Sizes are now reused for 10 minutes.
  static int? _cachedAppBytes, _cachedRootfsBytes;
  static DateTime? _sizedAt;

  Future<void> _measureSizes({bool force = false}) async {
    if (_sizing) return;
    final at = _sizedAt;
    if (!force && at != null && DateTime.now().difference(at) < const Duration(minutes: 10)) {
      setState(() {
        _appDataBytes = _cachedAppBytes;
        _rootfsBytes = _cachedRootfsBytes;
      });
      return;
    }
    setState(() => _sizing = true);
    try {
      final docs = await getApplicationDocumentsDirectory();
      final appDir = docs.parent.path;
      final rootfs = BootstrapService.current?.rootfsPath;
      final results = await Future.wait([
        _stats.directorySize(appDir),
        if (rootfs != null) _stats.directorySize(rootfs),
      ]);
      if (!mounted) return;
      _cachedAppBytes = results.first;
      _cachedRootfsBytes = rootfs != null ? results.last : null;
      _sizedAt = DateTime.now();
      setState(() {
        _appDataBytes = results.first;
        if (rootfs != null) _rootfsBytes = results.last;
      });
    } catch (_) {
      // sizes stay unknown
    } finally {
      if (mounted) setState(() => _sizing = false);
    }
  }

  bool _refreshing = false;

  Future<void> _refresh() async {
    // Perf: never stack refreshes when one read takes longer than a second.
    if (_refreshing) return;
    _refreshing = true;
    try {
      await _refreshOnce();
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _refreshOnce() async {
    final tick = _tick++;
    final results = await Future.wait<Object?>([
      _stats.cpu(_coreCount),
      _stats.memory(),
      _stats.nativeSnapshot(),
      _stats.uptime(),
      if (tick % 3 == 0) _stats.processes() else Future.value(null),
      if (tick % 5 == 0) _stats.thermalZones() else Future.value(null),
    ]);
    if (!mounted) return;
    final cpu = results[0] as CpuSnapshot?;
    final mem = results[1] as MemSnapshot?;
    final native = results[2] as Map<String, Object?>;
    setState(() {
      if (cpu != null) {
        _cpu = cpu;
        _push(_cpuHistory, cpu.total);
      }
      if (mem != null) {
        _mem = mem;
        _push(_ramHistory, mem.usedFraction * 100);
      }
      _native = native;
      _uptime =
          results[3] as Duration? ??
          ((native['uptimeMs'] as int?) == null ? null : Duration(milliseconds: native['uptimeMs'] as int));
      if (results[4] != null) _procs = results[4] as List<ProcInfo>;
      if (results[5] != null) _zones = results[5] as List<ThermalZone>;
      _updateNet(native);
    });
  }

  void _push(List<double> list, double v) {
    list.add(v);
    if (list.length > _window) list.removeAt(0);
  }

  void _updateNet(Map<String, Object?> n) {
    final rx = n['netRx'] as int?;
    final tx = n['netTx'] as int?;
    final now = DateTime.now();
    if (rx != null && tx != null && _lastRx != null && _lastTx != null && _lastNetAt != null) {
      final secs = now.difference(_lastNetAt!).inMilliseconds / 1000;
      if (secs > 0) {
        _rxRate = ((rx - _lastRx!) / secs).clamp(0, double.infinity).toDouble();
        _txRate = ((tx - _lastTx!) / secs).clamp(0, double.infinity).toDouble();
      }
    }
    _lastRx = rx;
    _lastTx = tx;
    _lastNetAt = now;
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return MuiPage(
      title: 'System',
      actions: [
        MonitorPill('Live', leading: const StatusDot(AppColors.success, size: 6)),
        const SizedBox(width: 4),
      ],
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
          _overview(),
          const SizedBox(height: 12),
          _cpuCard(),
          const SizedBox(height: 12),
          _memoryCard(),
          const SizedBox(height: 12),
          _engineCard(),
          const SizedBox(height: 12),
          _batteryCard(),
          const SizedBox(height: 12),
          _thermalCard(),
          const SizedBox(height: 12),
          _networkCard(),
          const SizedBox(height: 12),
          _storageCard(),
          const SizedBox(height: 12),
          _processCard(),
          const SizedBox(height: 12),
          _deviceCard(),
        ],
    );
  }

  Widget _overview() {
    final cpu = _cpu;
    final mem = _mem;
    return MonitorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: BigStat(
                  label: cpu?.estimated == true ? 'CPU (estimated)' : 'CPU',
                  value: cpu == null ? '—' : '${cpu.total.toStringAsFixed(0)}%',
                  sub: '$_coreCount cores',
                ),
              ),
              Expanded(
                child: BigStat(
                  label: 'Memory',
                  value: mem == null ? '—' : '${(mem.usedFraction * 100).toStringAsFixed(0)}%',
                  sub: mem == null ? null : '${formatBytes(mem.usedKb * 1024)} of ${formatBytes(mem.totalKb * 1024)}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _chartLabel('CPU', 'last 60 s'),
          const SizedBox(height: 6),
          Sparkline(values: _cpuHistory, capacity: _window),
          const SizedBox(height: 16),
          _chartLabel('Memory', 'last 60 s'),
          const SizedBox(height: 6),
          Sparkline(values: _ramHistory, capacity: _window),
        ],
      ),
    );
  }

  Widget _chartLabel(String a, String b) => Row(
    children: [
      Text(
        a,
        style: TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
      ),
      const Spacer(),
      Text(b, style: TextStyle(color: AppColors.textTertiary, fontSize: 11)),
    ],
  );

  Widget _cpuCard() {
    final cores = _cpu?.cores ?? const <CoreStat>[];
    return MonitorCard(
      title: 'Processor',
      icon: Icons.memory_rounded,
      trailing: _cpu?.estimated == true ? const MonitorPill('From clock speed') : null,
      child: cores.isEmpty
          ? const _Muted('Reading cores…')
          : Column(
              children: [
                for (final c in cores)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 52,
                          child: Text(
                            'Core ${c.index}',
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                          ),
                        ),
                        Expanded(child: MeterBar(fraction: c.usage / 100, height: 6)),
                        SizedBox(
                          width: 92,
                          child: Text(
                            c.curMhz == null
                                ? (c.load == null ? 'offline' : '${c.load!.toStringAsFixed(0)}%')
                                : '${c.curMhz} MHz',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_device['soc'] != null || _device['hardware'] != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${_device['soc'] ?? _device['hardware']}',
                      style: TextStyle(color: AppColors.textTertiary, fontSize: 12),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _memoryCard() {
    final m = _mem;
    return MonitorCard(
      title: 'Memory',
      icon: Icons.developer_board_rounded,
      trailing: _native['lowMemory'] == true ? const MonitorPill('Low memory') : null,
      child: m == null
          ? const _Muted('Memory info unavailable')
          : Column(
              children: [
                MeterRow(
                  label: 'RAM',
                  value: '${formatBytes(m.usedKb * 1024)} / ${formatBytes(m.totalKb * 1024)}',
                  fraction: m.usedFraction,
                ),
                MeterRow(
                  label: 'Swap',
                  value: m.swapTotalKb == 0
                      ? 'none'
                      : '${formatBytes(m.swapUsedKb * 1024)} / ${formatBytes(m.swapTotalKb * 1024)}',
                  fraction: m.swapTotalKb == 0 ? 0 : m.swapUsedKb / m.swapTotalKb,
                ),
                InfoRow('Available', formatBytes(m.availKb * 1024)),
                InfoRow('Cached', formatBytes(m.cachedKb * 1024)),
              ],
            ),
    );
  }

  Widget _engineCard() {
    return ListenableBuilder(
      listenable: EngineSupervisor.instance,
      builder: (context, _) {
        final mgr = EngineSupervisor.instance;
        final engineProcs = _procs.where((p) => p.command.contains('opencode')).toList();
        final rss = engineProcs.fold<int>(0, (a, p) => a + p.rssKb);
        final cpu = engineProcs.fold<double>(0, (a, p) => a + p.cpu);
        final color = mgr.isRunning
            ? AppColors.success
            : mgr.hasError
            ? AppColors.danger
            : mgr.isBusy
            ? AppColors.warning
            : AppColors.textTertiary;
        return MonitorCard(
          title: 'Mark engine',
          icon: Icons.bolt_rounded,
          trailing: MonitorPill(
            mgr.isRunning ? 'Running' : (mgr.isBusy ? 'Starting' : 'Stopped'),
            leading: StatusDot(color, size: 6),
          ),
          child: Column(
            children: [
              InfoRow('Status', mgr.statusLabel),
              InfoRow('Address', '${OpenCodeServerManager.host}:${OpenCodeServerManager.port}'),
              InfoRow('Version', mgr.version ?? '—'),
              InfoRow('Memory', engineProcs.isEmpty ? '—' : formatBytes(rss * 1024)),
              InfoRow('CPU', engineProcs.isEmpty ? '—' : '${cpu.toStringAsFixed(1)}%'),
              InfoRow('Processes', engineProcs.isEmpty ? '—' : engineProcs.map((p) => p.pid).join(', ')),
            ],
          ),
        );
      },
    );
  }

  Widget _batteryCard() {
    final n = _native;
    final level = (n['batteryLevel'] as num?)?.toDouble();
    final status = n['batteryStatus'] as String?;
    final charging = status == 'Charging' || status == 'Full';
    final temp = (n['batteryTemp'] as num?)?.toDouble();
    final volt = n['batteryVoltage'] as int?;
    final current = n['batteryCurrentUa'] as int?;
    final health = n['batteryHealth'] as String?;
    final ringColor = level == null
        ? AppColors.textPrimary
        : (level <= 15 && !charging)
        ? AppColors.danger
        : AppColors.textPrimary;
    return MonitorCard(
      title: 'Battery',
      icon: charging ? Icons.battery_charging_full_rounded : Icons.battery_std_rounded,
      trailing: status == null
          ? null
          : MonitorPill(n['batteryPlugged'] == null ? status : '$status · ${n['batteryPlugged']}'),
      child: level == null
          ? const _Muted('Battery info unavailable')
          : Row(
              children: [
                RingGauge(fraction: level / 100, center: '${level.round()}%', color: ringColor),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    children: [
                      InfoRow('Temperature', temp == null ? '—' : '${temp.toStringAsFixed(1)} °C'),
                      InfoRow('Health', health ?? '—'),
                      InfoRow('Voltage', volt == null ? '—' : '${(volt / 1000).toStringAsFixed(2)} V'),
                      if (current != null) InfoRow('Current', '${(current / 1000).round()} mA'),
                      if (n['batteryTech'] != null) InfoRow('Type', '${n['batteryTech']}'),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _thermalCard() {
    final status = _native['thermalStatus'] as String?;
    final battTemp = (_native['batteryTemp'] as num?)?.toDouble();
    final top = _zones.take(5).toList();
    final hottest = top.isEmpty ? battTemp : top.first.celsius;
    Color tone(double c) => c >= 70 ? AppColors.danger : (c >= 50 ? AppColors.warning : AppColors.textPrimary);
    return MonitorCard(
      title: 'Temperature',
      icon: Icons.thermostat_rounded,
      trailing: status == null ? null : MonitorPill(status),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BigStat(
            label: top.isEmpty ? 'Battery' : 'Hottest sensor',
            value: hottest == null ? '—' : '${hottest.toStringAsFixed(1)} °C',
            color: hottest == null ? null : tone(hottest),
            sub: top.isEmpty ? 'Device sensors are not readable on this phone' : top.first.type,
          ),
          if (top.length > 1) ...[
            const SizedBox(height: 10),
            for (final z in top.skip(1)) InfoRow(z.type, '${z.celsius.toStringAsFixed(1)} °C'),
          ],
        ],
      ),
    );
  }

  Widget _networkCard() {
    final n = _native;
    return MonitorCard(
      title: 'Network',
      icon: Icons.swap_vert_rounded,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: BigStat(label: 'Download', value: '${formatBytes(_rxRate)}/s'),
              ),
              Expanded(
                child: BigStat(label: 'Upload', value: '${formatBytes(_txRate)}/s'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InfoRow('Total received', formatBytes(n['netRx'] as int?)),
          InfoRow('Total sent', formatBytes(n['netTx'] as int?)),
          InfoRow('Mark received', formatBytes(n['appRx'] as int?)),
          InfoRow('Mark sent', formatBytes(n['appTx'] as int?)),
        ],
      ),
    );
  }

  Widget _storageCard() {
    final n = _native;
    final dataTotal = n['dataTotal'] as int?;
    final dataFree = n['dataFree'] as int?;
    final extTotal = n['extTotal'] as int?;
    final extFree = n['extFree'] as int?;
    return MonitorCard(
      title: 'Storage',
      icon: Icons.sd_storage_rounded,
      trailing: GestureDetector(
        onTap: _sizing ? null : () => _measureSizes(force: true),
        child: _sizing
            ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.textSecondary),
              )
            : Icon(Icons.refresh_rounded, size: 18, color: AppColors.textSecondary),
      ),
      child: Column(
        children: [
          if (dataTotal != null && dataFree != null)
            MeterRow(
              label: 'Internal',
              value: '${formatBytes(dataTotal - dataFree)} / ${formatBytes(dataTotal)}',
              fraction: (dataTotal - dataFree) / dataTotal,
            ),
          if (extTotal != null && extFree != null && extTotal != dataTotal)
            MeterRow(
              label: 'Shared storage',
              value: '${formatBytes(extTotal - extFree)} / ${formatBytes(extTotal)}',
              fraction: (extTotal - extFree) / extTotal,
            ),
          InfoRow('Free space', formatBytes(dataFree)),
          InfoRow('Mark app data', _appDataBytes == null ? (_sizing ? 'Measuring…' : '—') : formatBytes(_appDataBytes)),
          InfoRow(BootstrapService.isDesktopPlatform ? 'Home workspace' : 'Linux (rootfs)', _rootfsBytes == null ? (_sizing ? 'Measuring…' : '—') : formatBytes(_rootfsBytes)),
        ],
      ),
    );
  }

  /// Share of the whole phone CPU used by Mark's own processes.
  double get _markCpu {
    final sum = _procs.fold<double>(0, (a, p) => a + p.cpu);
    return (sum / math.max(1, _coreCount)).clamp(0.0, 100.0);
  }

  Widget _processCard() {
    final top = _procs.take(12).toList();
    return MonitorCard(
      title: 'Top processes',
      icon: Icons.list_alt_rounded,
      // Android only lets an app see its own processes, so their sum is the
      // real CPU Mark uses (app + Linux + engine), unlike the clock-speed
      // estimate in the Processor card.
      trailing: _procs.isEmpty ? null : MonitorPill('${_procs.length} running · Mark ${_markCpu.toStringAsFixed(0)}%'),
      child: top.isEmpty
          ? const _Muted('Collecting…')
          : Column(
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text('Name', style: _hdr)),
                      SizedBox(
                        width: 56,
                        child: Text('CPU', textAlign: TextAlign.right, style: _hdr),
                      ),
                      SizedBox(
                        width: 76,
                        child: Text('Memory', textAlign: TextAlign.right, style: _hdr),
                      ),
                    ],
                  ),
                ),
                for (final p in top)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _showProcess(p),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                Text(
                                  'PID ${p.pid} · ${_stateLabel(p.state)}',
                                  style: TextStyle(color: AppColors.textTertiary, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 56,
                            child: Text('${p.cpu.toStringAsFixed(1)}%', textAlign: TextAlign.right, style: _cell),
                          ),
                          SizedBox(
                            width: 76,
                            child: Text(formatBytes(p.rssKb * 1024), textAlign: TextAlign.right, style: _cell),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  static final _hdr = TextStyle(color: AppColors.textTertiary, fontSize: 11, fontWeight: FontWeight.w600);
  static final _cell = TextStyle(
    color: AppColors.textSecondary,
    fontSize: 12,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static String _stateLabel(String s) => switch (s) {
    'R' => 'running',
    'S' => 'sleeping',
    'D' => 'waiting',
    'T' || 't' => 'stopped',
    'Z' => 'zombie',
    _ => s,
  };

  void _showProcess(ProcInfo p) {
    showSmokedSheet<void>(
      context,
      isScrollControlled: false,
      useSafeArea: false,
      useRootNavigator: false,
      handle: false,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              const SizedBox(height: 16),
              Text(
                p.name,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              InfoRow('PID', '${p.pid}'),
              InfoRow('State', _stateLabel(p.state)),
              InfoRow('CPU', '${p.cpu.toStringAsFixed(1)}%'),
              InfoRow('Memory', formatBytes(p.rssKb * 1024)),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(14)),
                child: SelectableText(
                  brandLog(p.command),
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12, fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deviceCard() {
    final d = _device;
    String? s(String k) => d[k]?.toString();
    final name = [s('manufacturer'), s('model')].whereType<String>().join(' ');
    return MonitorCard(
      title: 'Device',
      icon: Icons.phone_android_rounded,
      child: Column(
        children: [
          InfoRow('Model', name.isEmpty ? '—' : name),
          InfoRow('Android', d['release'] == null ? '—' : 'Android ${d['release']} (API ${d['sdk']})'),
          if (s('securityPatch') != null) InfoRow('Security patch', s('securityPatch')!),
          InfoRow('Kernel', _kernel ?? '—'),
          InfoRow('Architecture', s('abis') ?? '—'),
          InfoRow('Board', s('board') ?? '—'),
          InfoRow('Uptime', formatDuration(_uptime)),
          InfoRow('Environment', BootstrapService.isDesktopPlatform ? 'Desktop (native, no proot)' : (BootstrapService.current == null ? 'Not started' : 'Ubuntu (proot)')),
        ],
      ),
    );
  }
}

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);

  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(color: AppColors.textTertiary, fontSize: 13));
}
