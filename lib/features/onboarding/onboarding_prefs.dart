import 'dart:convert';
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/bootstrap_service.dart';
import '../../services/profile_details.dart';
import '../../services/profile_store.dart';
import '../../services/proot_runner.dart';

/// What the user told Mark on first launch. Kept on the phone and written to
/// ~/.mui/user.json so the AI knows who it works with.
class OnboardingPrefs {
  OnboardingPrefs._();
  static final instance = OnboardingPrefs._();
  static const _doneKey = 'onboarding.done';
  static const _dataKey = 'onboarding.data';

  static const _uidKey = 'onboarding.uid';

  /// Done only for the account that finished it on this phone. A fresh
  /// install or another account sees the questions again, right after login.
  Future<bool> isDone() async {
    final p = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!(p.getBool(_doneKey) ?? false)) return false;
    final saved = p.getString(_uidKey);
    if (saved == null) {
      if (uid != null) await p.setString(_uidKey, uid);
      return true;
    }
    return uid == null || saved == uid;
  }

  Future<void> finish(Map<String, Object?> data) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_dataKey, jsonEncode(data));
    await p.setBool(_doneKey, true);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) await p.setString(_uidKey, uid);
    final name = '${data['name'] ?? ''}'.trim();
    if (name.isNotEmpty) await ProfileStore.instance.setName(name);
    // Pet from onboarding goes straight into the Profile.
    final petKind = '${data['pet_kind'] ?? ''}'.trim();
    final petName = '${data['pet_name'] ?? ''}'.trim();
    if (petKind.isNotEmpty) {
      await ProfileDetails.instance.load();
      await ProfileDetails.instance.set('pets', petKind);
      await ProfileDetails.instance.set('petName', petName);
    }
    unawaited(_sync(data));
  }

  Future<void> _sync(Map<String, Object?> data) async {
    try {
      final env = await BootstrapService.bootstrap();
      await ProotRunner.run(
        env,
        r'mkdir -p ~/.mui && printf "%s\n" "$MARK_USER" > ~/.mui/user.json',
        extraEnv: {'MARK_USER': const JsonEncoder.withIndent('  ').convert(data)},
        timeout: const Duration(seconds: 30),
      );
    } catch (e) {
      debugPrint('onboarding sync failed: $e');
    }
  }
}


