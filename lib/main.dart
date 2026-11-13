import 'dart:async';

import 'core/widgets/animated_mascot/companion.dart';
import 'features/settings/providers/disabled_providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'app.dart';
import 'core/diagnostics/startup_diagnostics.dart';
import 'core/widgets/animated_mascot/mascot.dart';
import 'services/app_hooks.dart';
import 'services/engine_selector.dart';
import 'services/skill_vault.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  StartupDiagnostics.install();
  // Gallery picks open Android's Photo Picker (photos & videos bottom sheet),
  // not the Files app. Older phones fall back to the system picker.
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) picker.useAndroidPhotoPicker = true;
  FlutterForegroundTask.initCommunicationPort();
  _registerLicenses();
  // Edge to edge: no dark strip behind the status bar.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));
  MascotPreferences.instance.load();
  CompanionPrefs.instance.load();
  DisabledProviders.load();
  EngineSupervisor.instance.load();
  runApp(const TermooxApp());
  // Engine app khulte hi khud start ho (agar setting on hai) — chat
  // kholne ya Retry dabanay ka intezar nahi karna parta.
  unawaited(EngineSupervisor.instance.autoStartIfEnabled());
  // Share to Mui, notification/widget taps, completion notifications, scheduled alarms.
  AppHooks.start();
  // Safe copy of skills/agents in /storage/emulated/0/.Mark (when turned on).
  SkillVault.instance.load();
}

/// Third-party licenses not shipped as Dart packages (shown in showLicensePage).
void _registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    try {
      final text = await rootBundle.loadString('third_party/opencode/LICENSE');
      yield LicenseEntryWithLineBreaks(['OpenCode'], text);
    } catch (_) {}
    try {
      final text = await rootBundle.loadString('third_party/geist/LICENSE');
      yield LicenseEntryWithLineBreaks(['Geist font (Vercel)'], text);
    } catch (_) {}
  });
}
