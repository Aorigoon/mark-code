import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/bootstrap_service.dart';
import '../../services/proot_runner.dart';

/// A VPS the user added (Contabo, Hetzner, DigitalOcean, any Linux box).
/// Only the address is kept here; the login is an SSH key that lives in the
/// Linux environment (~/.ssh/mark_ed25519), so no password is stored.
class ServerInfo {
  final String id;
  final String name;
  final String host;
  final int port;
  final String user;
  final String? os;
  final String? cpu;
  final String? ram;
  final String? disk;
  final bool connected;
  final DateTime added;

  const ServerInfo({
    required this.id,
    required this.name,
    required this.host,
    this.port = 22,
    this.user = 'root',
    this.os,
    this.cpu,
    this.ram,
    this.disk,
    this.connected = false,
    required this.added,
  });

  /// The `ssh <alias>` name the AI and terminal use.
  String get alias => 'mark-$id';

  String get address => port == 22 ? '$user@$host' : '$user@$host:$port';

  ServerInfo copyWith({String? name, String? os, String? cpu, String? ram, String? disk, bool? connected}) =>
      ServerInfo(
        id: id,
        name: name ?? this.name,
        host: host,
        port: port,
        user: user,
        os: os ?? this.os,
        cpu: cpu ?? this.cpu,
        ram: ram ?? this.ram,
        disk: disk ?? this.disk,
        connected: connected ?? this.connected,
        added: added,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'user': user,
        'os': os,
        'cpu': cpu,
        'ram': ram,
        'disk': disk,
        'connected': connected,
        'added': added.toIso8601String(),
      };

  static ServerInfo fromJson(Map<String, dynamic> j) => ServerInfo(
        id: '${j['id']}',
        name: '${j['name'] ?? j['host']}',
        host: '${j['host']}',
        port: (j['port'] as num?)?.toInt() ?? 22,
        user: '${j['user'] ?? 'root'}',
        os: j['os'] as String?,
        cpu: j['cpu'] as String?,
        ram: j['ram'] as String?,
        disk: j['disk'] as String?,
        connected: j['connected'] == true,
        added: DateTime.tryParse('${j['added']}') ?? DateTime.now(),
      );
}

class ServerStore extends ChangeNotifier {
  ServerStore._();
  static final instance = ServerStore._();

  static const _key = 'mark_servers_v1';
  final List<ServerInfo> _servers = [];
  bool _loaded = false;

  List<ServerInfo> get servers => List.unmodifiable(_servers);

  @visibleForTesting
  void debugReset() => _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(prefs.getString(_key) ?? '[]') as List;
      _servers
        ..clear()
        ..addAll(raw.map((e) => ServerInfo.fromJson(Map<String, dynamic>.from(e as Map))));
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode([for (final s in _servers) s.toJson()]));
    notifyListeners();
    await syncToLinux();
  }

  Future<void> upsert(ServerInfo s) async {
    final i = _servers.indexWhere((e) => e.id == s.id);
    if (i >= 0) {
      _servers[i] = s;
    } else {
      _servers.add(s);
    }
    await _persist();
  }

  Future<void> remove(String id) async {
    _servers.removeWhere((e) => e.id == id);
    await _persist();
  }

  /// A short, ssh-safe id from the name ("My Contabo" -> "my-contabo").
  String newId(String name) {
    var base = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty) base = 'server';
    if (base.length > 24) base = base.substring(0, 24);
    var id = base;
    var n = 2;
    while (_servers.any((s) => s.id == id)) {
      id = '$base-${n++}';
    }
    return id;
  }

  /// Writes ~/.ssh/config (one `Host mark-<id>` block per server, between
  /// markers) and ~/.mui/servers.json, which the AI reads.
  Future<void> syncToLinux() async {
    try {
      final env = await BootstrapService.bootstrap();
      final blocks = StringBuffer();
      for (final s in _servers) {
        blocks
          ..writeln('Host ${s.alias}')
          ..writeln('  HostName ${s.host}')
          ..writeln('  User ${s.user}')
          ..writeln('  Port ${s.port}')
          ..writeln('  IdentityFile ~/.ssh/mark_ed25519')
          ..writeln('  IdentitiesOnly yes')
          ..writeln('  StrictHostKeyChecking accept-new')
          ..writeln('  ServerAliveInterval 30')
          ..writeln('  ServerAliveCountMax 4')
          ..writeln('  ConnectTimeout 15');
      }
      final json = const JsonEncoder.withIndent('  ').convert([
        for (final s in _servers)
          {
            'name': s.name,
            'ssh': s.alias,
            'host': s.host,
            'user': s.user,
            'port': s.port,
            'os': s.os,
            'cpu': s.cpu,
            'ram': s.ram,
            'disk': s.disk,
            'connected': s.connected,
          },
      ]);
      await ProotRunner.run(
        env,
        r'mkdir -p ~/.ssh ~/.mui && chmod 700 ~/.ssh && touch ~/.ssh/config && '
        r'''awk '/^# >>> mark servers/{skip=1} !skip{print} /^# <<< mark servers/{skip=0}' ~/.ssh/config > ~/.ssh/config.tmp && '''
        r'{ cat ~/.ssh/config.tmp; echo "# >>> mark servers"; printf "%s" "$MARK_SSH"; echo "# <<< mark servers"; } > ~/.ssh/config && '
        r'rm -f ~/.ssh/config.tmp && chmod 600 ~/.ssh/config && printf "%s\n" "$MARK_SERVERS" > ~/.mui/servers.json',
        extraEnv: {'MARK_SSH': blocks.toString(), 'MARK_SERVERS': json},
        timeout: const Duration(seconds: 30),
      );
    } catch (e) {
      debugPrint('server sync failed: $e');
    }
  }
}
