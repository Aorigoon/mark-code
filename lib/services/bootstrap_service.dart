import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Paths produced by a successful bootstrap.
class LinuxEnvironment {
  final String prootPath;
  final String rootfsPath;
  final String binDir;

  /// Desktop (Linux/Windows/macOS): koi proot/rootfs nahi — [rootfsPath]
  /// asal HOME hai, commands seedha OS par chalte hain.
  final bool isDesktop;

  const LinuxEnvironment({
    required this.prootPath,
    required this.rootfsPath,
    required this.binDir,
    this.isDesktop = false,
  });

  /// Host path of `/root` inside the rootfs (desktop par asal HOME).
  String get homePath => isDesktop ? rootfsPath : '$rootfsPath/root';
}

/// Copies proot + loaders out of the APK and extracts the Ubuntu rootfs once.
///
/// The terminal and the agent server both call [bootstrap]; the work runs only
/// once and later callers share the same future.
class BootstrapService {
  BootstrapService._();

  static const _executables = ['proot', 'loader', 'loader32'];
  static const _libraries = ['libandroid-shmem.so', 'libtalloc.so.2'];

  static Future<LinuxEnvironment>? _pending;
  static final status = ValueNotifier<String>('Initializing Mark...');
  static LinuxEnvironment? current;

  static Future<LinuxEnvironment> bootstrap({void Function(String status)? onStatus}) {
    void listener() => onStatus?.call(status.value);
    if (onStatus != null) status.addListener(listener);
    final future = _pending ??= _run().then((env) => current = env).catchError((Object e) {
      _pending = null;
      throw e;
    });
    return future.whenComplete(() => status.removeListener(listener));
  }

  /// Desktop par Ubuntu environment bilkul nahi banta — sirf Android par.
  static bool get isDesktopPlatform => !kIsWeb && !Platform.isAndroid;

  static Future<LinuxEnvironment> _run() async {
    if (isDesktopPlatform) {
      // Asal HOME hi workspace hai: ~/projects, ~/workspace. Koi asset
      // copy nahi, koi rootfs extract nahi, koi proot nahi.
      final home =
          Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          (await getApplicationDocumentsDirectory()).path;
      await Directory('$home/projects').create(recursive: true);
      await Directory('$home/workspace').create(recursive: true);
      status.value = 'Ready';
      return LinuxEnvironment(
        prootPath: '',
        rootfsPath: home,
        binDir: '',
        isDesktop: true,
      );
    }
    final docDir = await getApplicationDocumentsDirectory();
    final base = docDir.path;
    final rootfsDir = Directory('$base/ubuntu');

    status.value = 'Copying binaries...';
    for (final name in _executables) {
      await _copyAsset(name, '$base/$name', executable: true);
    }
    for (final name in _libraries) {
      await _copyAsset(name, '$base/$name');
    }

    if (!await rootfsDir.exists()) {
      status.value = 'Extracting RootFS (first time only)...';
      await _extractRootfs(base, rootfsDir);
    }
    status.value = 'Ready';

    return LinuxEnvironment(
      prootPath: '$base/proot',
      rootfsPath: rootfsDir.path,
      binDir: base,
    );
  }

  static Future<void> _copyAsset(String asset, String target, {bool executable = false}) async {
    final file = File(target);
    if (await file.exists()) return;
    final data = await rootBundle.load('assets/$asset');
    await file.writeAsBytes(data.buffer.asUint8List());
    if (executable) await Process.run('chmod', ['+x', file.path]);
  }

  static Future<void> _extractRootfs(String base, Directory rootfsDir) async {
    // Asset ka naam .tar.bin hai (.gz nahi) — Flutter 3.50 .gz assets ko
    // build me gunzip kar deta hai, jis se ye load fail hota tha. Bytes
    // abhi bhi gzipped tar hain, is liye temp file ka naam .tar.gz hai
    // (tar content dekh kar khud pehchan leta hai).
    final archiveData = await rootBundle.load('assets/ubuntu-rootfs.tar.bin');
    final archiveFile = File('$base/ubuntu-rootfs.tar.gz');
    await archiveFile.writeAsBytes(archiveData.buffer.asUint8List());
    await rootfsDir.create();
    final result = await Process.run(
      '$base/proot',
      ['--link2symlink', '-0', '/system/bin/tar', '-xf', archiveFile.path, '-C', rootfsDir.path],
      environment: {
        'PROOT_LOADER': '$base/loader',
        'PROOT_LOADER_32': '$base/loader32',
        'LD_LIBRARY_PATH': base,
        'PROOT_TMP_DIR': base,
        'PATH': '/bin:/usr/bin:/sbin:/usr/sbin',
      },
    );
    if (result.exitCode != 0) throw Exception('Tar failed: ${result.stderr}');
    await File('${rootfsDir.path}/etc/resolv.conf')
        .writeAsString('nameserver 8.8.8.8\nnameserver 1.1.1.1\n');
    await File('${rootfsDir.path}/etc/hosts')
        .writeAsString('127.0.0.1 localhost\n::1 localhost\n');
    await archiveFile.delete();
  }
}
