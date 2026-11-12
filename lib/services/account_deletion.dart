import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Scheduled account deletion with a grace period.
///
/// "Delete account" does not delete right away. It writes a request to
/// Firestore at `deletion_requests/{uid}` with `deleteAt` = now + [graceDays].
/// The scheduled Cloud Function in `firebase/functions` deletes every account
/// whose `deleteAt` has passed. Until then the user can cancel, which removes
/// the request. As a fallback, if the user opens the app after `deleteAt`,
/// the app deletes the account itself ([enforceIfDue]).
///
/// Talks to Firestore over REST with the user's ID token, so no extra
/// Firebase plugin is needed.
class AccountDeletion extends ChangeNotifier {
  AccountDeletion._();
  static final instance = AccountDeletion._();

  /// Days between the request and the actual deletion.
  static const graceDays = 15;

  static const _prefsKey = 'account.deleteAt';

  DateTime? _deleteAt;
  bool _busy = false;

  /// When the account will be deleted, or null when no request is pending.
  DateTime? get deleteAt => _deleteAt;
  bool get scheduled => _deleteAt != null;
  bool get busy => _busy;

  /// Whole days left, at least 0.
  int get daysLeft {
    final d = _deleteAt;
    if (d == null) return 0;
    final h = d.difference(DateTime.now()).inHours;
    return h <= 0 ? 0 : (h / 24).ceil();
  }

  User? get _user => Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser;
  String? get _uid => _user?.uid;

  Uri _doc(String uid) {
    final project = Firebase.app().options.projectId;
    return Uri.parse('https://firestore.googleapis.com/v1/projects/$project/databases/(default)/documents/deletion_requests/$uid');
  }

  Future<Map<String, String>> _headers() async {
    final token = await FirebaseAuth.instance.currentUser!.getIdToken();
    return {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
  }

  /// Loads the cached state, then refreshes it from Firestore.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_prefsKey);
    final local = cached == null ? null : DateTime.tryParse(cached);
    if (local != _deleteAt) {
      _deleteAt = local;
      notifyListeners();
    }
    await refresh();
  }

  /// Reads the request from Firestore (keeps the cached value when offline).
  Future<void> refresh() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final res = await http.get(_doc(uid), headers: await _headers()).timeout(const Duration(seconds: 12));
      DateTime? remote;
      if (res.statusCode == 200) {
        final fields = (jsonDecode(res.body) as Map<String, dynamic>)['fields'] as Map<String, dynamic>?;
        final ts = (fields?['deleteAt'] as Map<String, dynamic>?)?['timestampValue'] as String?;
        remote = ts == null ? null : DateTime.tryParse(ts)?.toLocal();
      } else if (res.statusCode != 404) {
        return; // Permission or server problem: keep what we have.
      }
      await _store(remote);
    } catch (e) {
      debugPrint('AccountDeletion.refresh: $e');
    }
  }

  /// Asks for deletion in [graceDays] days. Throws on failure.
  Future<void> request() async {
    final user = _user;
    if (user == null) throw StateError('Not signed in');
    _setBusy(true);
    try {
      final now = DateTime.now().toUtc();
      final at = now.add(const Duration(days: graceDays));
      final body = jsonEncode({
        'fields': {
          'uid': {'stringValue': user.uid},
          'email': {'stringValue': user.email ?? ''},
          'requestedAt': {'timestampValue': now.toIso8601String()},
          'deleteAt': {'timestampValue': at.toIso8601String()},
          'graceDays': {'integerValue': '$graceDays'},
        },
      });
      final res = await http.patch(_doc(user.uid), headers: await _headers(), body: body).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw Exception('Firestore ${res.statusCode}: ${res.body}');
      await _store(at.toLocal());
    } finally {
      _setBusy(false);
    }
  }

  /// Cancels a pending request. Throws on failure.
  Future<void> cancel() async {
    final uid = _uid;
    if (uid == null) throw StateError('Not signed in');
    _setBusy(true);
    try {
      final res = await http.delete(_doc(uid), headers: await _headers()).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200 && res.statusCode != 404) throw Exception('Firestore ${res.statusCode}: ${res.body}');
      await _store(null);
    } finally {
      _setBusy(false);
    }
  }

  /// Fallback for when the server job has not run: if the date has passed,
  /// delete the request and the Firebase account. Returns true when deleted.
  Future<bool> enforceIfDue() async {
    await load();
    final at = _deleteAt;
    final user = _user;
    if (at == null || user == null || DateTime.now().isBefore(at)) return false;
    try {
      await http.delete(_doc(user.uid), headers: await _headers());
      await user.delete();
      await _store(null);
      return true;
    } catch (e) {
      // e.g. requires-recent-login: the scheduled function will finish it.
      debugPrint('AccountDeletion.enforceIfDue: $e');
      return false;
    }
  }

  /// Forgets the cached state (on sign out; Firestore keeps the request).
  Future<void> clearLocal() => _store(null);

  Future<void> _store(DateTime? at) async {
    final prefs = await SharedPreferences.getInstance();
    if (at == null) {
      await prefs.remove(_prefsKey);
    } else {
      await prefs.setString(_prefsKey, at.toIso8601String());
    }
    if (at != _deleteAt) {
      _deleteAt = at;
      notifyListeners();
    }
  }

  void _setBusy(bool v) {
    _busy = v;
    notifyListeners();
  }
}
