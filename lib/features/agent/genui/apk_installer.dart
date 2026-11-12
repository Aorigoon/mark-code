import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../../../services/bootstrap_service.dart';
import '../../../services/proot_runner.dart';

/// Opens an APK built inside Linux with the system package installer.
class ApkInstaller {
  ApkInstaller._();

  static Future<void> install(BuildContext context, String guestPath) async {
    final messenger = ScaffoldMessenger.of(context);
    final env = await BootstrapService.bootstrap();
    final hostPath = ProotRunner.hostPath(env, guestPath);
    if (!await File(hostPath).exists()) {
      messenger.showSnackBar(SnackBar(content: Text('APK not found: $guestPath')));
      return;
    }
    final result = await OpenFilex.open(hostPath, type: 'application/vnd.android.package-archive');
    if (result.type != ResultType.done) {
      messenger.showSnackBar(SnackBar(content: Text('Could not open the installer: ${result.message}')));
    }
  }
}
