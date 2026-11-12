import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The local profile shown in Settings and on the avatar (name only).
class ProfileStore extends ValueNotifier<String> {
  ProfileStore._() : super('User');
  static final instance = ProfileStore._();
  static const _key = 'profile.name';
  static const _avatarKey = 'profile.avatar';

  /// Path of the user's own avatar photo, or null for the initial letter.
  final avatar = ValueNotifier<String?>(null);

  String get initial => value.trim().isEmpty ? 'U' : value.trim()[0].toUpperCase();

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    value = prefs.getString(_key) ?? 'User';
    final a = prefs.getString(_avatarKey);
    avatar.value = (a != null && File(a).existsSync()) ? a : null;
  }

  /// Copies [source] into app storage and uses it as the avatar.
  Future<void> setAvatar(String source) async {
    final dir = await getApplicationSupportDirectory();
    // New name each time so the image cache never shows the old photo.
    final dest = '${dir.path}/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(source).copy(dest);
    final old = avatar.value;
    avatar.value = dest;
    await (await SharedPreferences.getInstance()).setString(_avatarKey, dest);
    if (old != null && old != dest) {
      try {
        await File(old).delete();
      } catch (_) {}
    }
  }

  Future<void> removeAvatar() async {
    final old = avatar.value;
    avatar.value = null;
    await (await SharedPreferences.getInstance()).remove(_avatarKey);
    if (old != null) {
      try {
        await File(old).delete();
      } catch (_) {}
    }
  }

  Future<void> setName(String name) async {
    value = name.trim().isEmpty ? 'User' : name.trim();
    await (await SharedPreferences.getInstance()).setString(_key, value);
  }
}
