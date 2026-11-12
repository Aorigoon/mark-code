import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/account_deletion.dart';
import '../connectors/connector_actions.dart';

/// Firebase project "mark-aorigoon" (values from google-services.json).
/// Given in code so no Gradle plugin is needed.
const _firebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyDUs5reIUv-E-wvErnGJL2nN8xdcvaBpkA',
  appId: '1:988169231753:android:fb4d15b171c9b1b83e1558',
  messagingSenderId: '988169231753',
  projectId: 'mark-aorigoon',
  storageBucket: 'mark-aorigoon.firebasestorage.app',
);

/// Web client (type 3) of the same project: Google returns an ID token for it,
/// which Firebase accepts.
const _webClientId = '988169231753-0cf6u8v5a14ateuni5fukhccaldoqnbt.apps.googleusercontent.com';

/// Thrown with a short, user-facing message. Cancelled sign-ins are silent.
class AuthCancelled implements Exception {}

/// Sign-in for the app: Continue with Google (Android Credential Manager
/// bottom sheet) or Continue with GitHub (Firebase GitHub provider). Only
/// these two; no passwords.
class AuthService extends ChangeNotifier {
  AuthService._();
  static final instance = AuthService._();

  bool _ready = false;
  User? _user;
  Future<void>? _init;

  bool get ready => _ready;
  User? get user => _user;
  /// CI emulator test only (--dart-define=MARK_TEST_SKIP_AUTH=true): acts
  /// signed in so the screens after login can be checked without Google.
  static const _testSkipAuth = bool.fromEnvironment('MARK_TEST_SKIP_AUTH');
  bool get signedIn => _testSkipAuth || _user != null;

  Future<void> init() => _init ??= _doInit();

  Future<void> _doInit() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: _firebaseOptions);
      _user = FirebaseAuth.instance.currentUser;
      // Finish a deletion whose grace period ran out (server job fallback).
      if (_user != null) unawaited(AccountDeletion.instance.enforceIfDue());
      FirebaseAuth.instance.authStateChanges().listen((u) {
        _user = u;
        notifyListeners();
      });
    } catch (e) {
      debugPrint('Firebase init failed: $e');
    }
    _ready = true;
    notifyListeners();
  }

  bool _googleInit = false;

  Future<User?> signInWithGoogle() async {
    await init();
    final g = GoogleSignIn.instance;
    if (!_googleInit) {
      await g.initialize(serverClientId: _webClientId);
      _googleInit = true;
    }
    GoogleSignInAccount? account;
    try {
      // Always the account list (Credential Manager sheet with every Google
      // account on the phone). No silent sign-in into the last used account.
      try {
        await g.signOut();
      } catch (_) {}
      // Bottom sheet first (Credential Manager list, no auto-select after
      // signOut); the full Google dialog only if the sheet gives nothing.
      account = await g.attemptLightweightAuthentication();
      account ??= await g.authenticate(scopeHint: const ['email', 'profile']);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) {
        throw AuthCancelled();
      }
      throw 'Google sign-in failed. ${e.description ?? ''}'.trim();
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) throw 'Google did not return a sign-in token.';
    final cred = await FirebaseAuth.instance.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
    return cred.user;
  }

  /// GitHub through Firebase (opens GitHub in a secure browser tab). The
  /// GitHub token it returns also connects GitHub for the AI (push, repos).
  Future<User?> signInWithGithub() async {
    await init();
    final provider = GithubAuthProvider()
      ..addScope('read:user')
      ..addScope('user:email')
      ..addScope('repo')
      ..addScope('workflow');
    final UserCredential cred;
    try {
      cred = await FirebaseAuth.instance.signInWithProvider(provider);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'web-context-canceled' || e.code == 'canceled' || e.code == 'user-cancelled') throw AuthCancelled();
      if (e.code == 'account-exists-with-different-credential') {
        throw 'This email already signs in with Google. Use Continue with Google.';
      }
      throw e.message ?? 'GitHub sign-in failed.';
    }
    final token = cred.credential?.accessToken;
    if (token != null && token.isNotEmpty) {
      unawaited(ConnectorActions.connectGithubToken(token).then((_) {}, onError: (_) {}));
    }
    return cred.user;
  }

  Future<void> signOut() async {
    await FirebaseAuth.instance.signOut();
    await AccountDeletion.instance.clearLocal();
    // Every new login goes through onboarding again (Zain, 2026-10-18).
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove('onboarding.done');
      await p.remove('onboarding.uid');
    } catch (_) {}
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }
}
