import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profile_store.dart';
import 'workspace_service.dart';

/// The user's profile (Settings > Profile). The display name itself stays in
/// [ProfileStore]; everything else lives here.
///
/// Mark (the AI) sees it as a short "About the user" section in the global
/// AGENTS.md and in `~/.mui/profile.md`, rewritten on every change, so it
/// calls the user by their nickname and knows the basics without asking.
class ProfileDetails extends ChangeNotifier {
  ProfileDetails._();
  static final instance = ProfileDetails._();

  static const _key = 'profile.details';
  static const _open = '<!-- mark-profile -->';
  static const _close = '<!-- /mark-profile -->';

  bool _loaded = false;
  Map<String, String> _v = {};

  String get nickname => _v['nickname'] ?? '';
  String get birthday => _v['birthday'] ?? ''; // yyyy-MM-dd
  String get dialCode => _v['dialCode'] ?? '+92';
  String get phone => _v['phone'] ?? '';
  String get home => _v['home'] ?? '';
  String get jobTitle => _v['jobTitle'] ?? '';
  String get company => _v['company'] ?? '';
  String get family => _v['family'] ?? '';
  String get interests => _v['interests'] ?? '';
  String get pets => _v['pets'] ?? '';
  String get petName => _v['petName'] ?? '';

  /// What Mark calls the user: the nickname, else the first name.
  String get callName {
    if (nickname.trim().isNotEmpty) return nickname.trim();
    final first = ProfileStore.instance.value.trim().split(RegExp(r'\s+')).first;
    return first == 'User' ? '' : first;
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) _v = (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '${v ?? ''}'));
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Timer? _agentDebounce;

  Future<void> set(String field, String value) async {
    final v = value.trim();
    if ((_v[field] ?? '') == v) return;
    if (v.isEmpty) {
      _v.remove(field);
    } else {
      _v[field] = v;
    }
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(_v));
    } catch (_) {}
    _agentDebounce?.cancel();
    _agentDebounce = Timer(const Duration(milliseconds: 800), () => unawaited(writeForAgent()));
  }

  /// The "About the user" section for the AI (empty when nothing is set).
  String agentSection() {
    final name = ProfileStore.instance.value.trim();
    final lines = <String>[
      if (name.isNotEmpty && name != 'User') '- Name: $name',
      if (nickname.isNotEmpty) '- Call the user: **$nickname** (use this name when you greet or address them)',
      if (birthday.isNotEmpty) '- Birthday: $birthday',
      if (phone.isNotEmpty) '- Phone: $dialCode $phone',
      if (home.isNotEmpty) '- Home: $home',
      if (jobTitle.isNotEmpty || company.isNotEmpty)
        '- Work: ${[jobTitle, company].where((s) => s.isNotEmpty).join(' at ')}',
      if (family.isNotEmpty) '- Family: $family',
      if (interests.isNotEmpty) '- Interests: $interests',
      if (pets.isNotEmpty || petName.isNotEmpty)
        '- Pet: ${[pets, if (petName.isNotEmpty) 'named **$petName** (remember and use this name)'].where((e) => e.isNotEmpty).join(' ')}',
    ];
    if (lines.isEmpty) return '';
    return [
      '## About the user (Settings > Profile, written by Mark)',
      ...lines,
      '- Use these details only when they help. Never read them back unasked, and never share the phone or address.',
    ].join('\n');
  }

  /// Writes `~/.mui/profile.md` and refreshes the section in the global
  /// AGENTS.md. Never throws (Linux may not be ready yet).
  Future<void> writeForAgent() async {
    await load();
    final section = agentSection();
    try {
      final f = File(await WorkspaceService.hostPath('/root/.mui/profile.md'));
      await f.parent.create(recursive: true);
      await f.writeAsString(section.isEmpty ? '' : '$section\n');
    } catch (_) {}
    try {
      final agents = File(await WorkspaceService.hostPath('/root/.config/opencode/AGENTS.md'));
      if (!await agents.exists()) return;
      var text = await agents.readAsString();
      final a = text.indexOf(_open);
      final b = text.indexOf(_close);
      if (a >= 0 && b > a) {
        text = text.substring(0, a).trimRight() + text.substring(b + _close.length);
      }
      if (section.isNotEmpty) text = '${text.trimRight()}\n\n$_open\n$section\n$_close\n';
      await agents.writeAsString(text);
    } catch (e) {
      debugPrint('profile → AGENTS.md failed: $e');
    }
  }
}
