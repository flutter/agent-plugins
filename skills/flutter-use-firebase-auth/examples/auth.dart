// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// What the app needs from authentication. Tests use a fake of this; only
/// [FirebaseAuthService] touches the Firebase SDK.
abstract interface class AuthService {
  /// The signed-in user's id, or null. Emits once at startup, after the
  /// saved session has been restored, and then on every sign-in or sign-out.
  Stream<String?> get userIdChanges;

  /// A token for backend calls, or null when the session is no longer valid.
  Future<String?> idToken({bool forceRefresh = false});

  Future<void> signIn({required String email, required String password});
  Future<void> signOut();
}

enum SignInFailure {
  invalidEmail,
  wrongCredentials,
  userDisabled,
  tooManyAttempts,
  network,
  other,
}

class SignInException implements Exception {
  const SignInException(this.reason);

  final SignInFailure reason;
}

class FirebaseAuthService implements AuthService {
  FirebaseAuthService(this._auth);

  final FirebaseAuth _auth;

  // Codes that mean the session itself has ended.
  static const _sessionEnded = {
    'user-token-expired',
    'user-disabled',
    'user-not-found',
    'invalid-user-token',
  };

  @override
  Stream<String?> get userIdChanges =>
      _auth.authStateChanges().map((user) => user?.uid);

  @override
  Future<String?> idToken({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) return null;
    try {
      return await user.getIdToken(forceRefresh);
    } on FirebaseAuthException catch (e) {
      if (_sessionEnded.contains(e.code)) return null;
      rethrow;
    }
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      // Branch on the code. Messages differ between platforms.
      throw SignInException(switch (e.code) {
        // One answer for all of these, so the UI does not reveal whether
        // an account exists.
        'invalid-credential' ||
        'invalid-login-credentials' ||
        'user-not-found' ||
        'wrong-password' => SignInFailure.wrongCredentials,
        // Format error only; safe to report specifically.
        'invalid-email' => SignInFailure.invalidEmail,
        'user-disabled' => SignInFailure.userDisabled,
        'too-many-requests' => SignInFailure.tooManyAttempts,
        'network-request-failed' => SignInFailure.network,
        _ => SignInFailure.other,
      });
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();
}

/// The app's single answer to "is someone signed in?". It only repeats what
/// the auth stream says; nothing else sets it.
class AuthController extends ChangeNotifier {
  AuthController(AuthService service) {
    _subscription = service.userIdChanges.listen((userId) {
      _userId = userId;
      if (userId != null) _sessionExpiredNotice = null;
      if (!_ready.isCompleted) _ready.complete();
      notifyListeners();
    });
  }

  late final StreamSubscription<String?> _subscription;
  final _ready = Completer<void>();
  String? _userId;
  String? _sessionExpiredNotice;

  /// Completes when the first auth event has arrived. Until then the app
  /// does not know whether a session exists.
  Future<void> get ready => _ready.future;

  String? get userId => _userId;
  bool get isSignedIn => _userId != null;

  /// Message shown on the sign-in screen after a rejected or expired session.
  String? get sessionExpiredNotice => _sessionExpiredNotice;

  void recordSessionExpired([
    String message = 'Your session expired. Sign in again.',
  ]) {
    _sessionExpiredNotice = message;
    notifyListeners();
  }

  void clearSessionExpiredNotice() {
    if (_sessionExpiredNotice == null) return;
    _sessionExpiredNotice = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

/// Thrown when the backend no longer accepts the user's session.
class SessionExpiredException implements Exception {
  const SessionExpiredException();
}

/// Sends backend requests with the user's ID token. Every authenticated call
/// goes through here, so a rejected session is handled the same way everywhere.
class ApiClient {
  ApiClient({
    required http.Client client,
    required AuthService auth,
    void Function()? onSessionExpired,
  }) : _client = client,
       _auth = auth,
       _onSessionExpired = onSessionExpired;

  final http.Client _client;
  final AuthService _auth;
  final void Function()? _onSessionExpired;
  Future<void>? _pendingSignOut;

  Future<http.Response> get(Uri uri) =>
      _send((headers) => _client.get(uri, headers: headers));

  Future<http.Response> post(Uri uri, {Object? body}) =>
      _send((headers) => _client.post(uri, headers: headers, body: body));

  Future<http.Response> _send(
    Future<http.Response> Function(Map<String, String> headers) request,
  ) async {
    var response = await request(await _headers());
    if (response.statusCode != 401) return response;

    // The token may only be stale. Refresh it and try once more.
    response = await request(await _headers(forceRefresh: true));
    if (response.statusCode == 401) await _endSession();
    return response;
  }

  Future<Map<String, String>> _headers({bool forceRefresh = false}) async {
    final token = await _auth.idToken(forceRefresh: forceRefresh);
    if (token == null) {
      await _endSession();
    }
    _pendingSignOut = null;
    return {'authorization': 'Bearer $token'};
  }

  /// Signs out once for a rejected session and notifies the UI why it ended.
  /// Concurrent and delayed 401s share the same sign-out until a new token arrives.
  Future<Never> _endSession() async {
    if (_pendingSignOut == null) {
      _onSessionExpired?.call();
      _pendingSignOut = _auth.signOut();
    }
    await _pendingSignOut;
    throw const SessionExpiredException();
  }
}

/// Points the SDK at the local Auth emulator, in debug builds that ask for it:
/// `flutter run --dart-define=USE_FIREBASE_EMULATOR=true`.
///
/// Call right after `Firebase.initializeApp()` and before any other Auth use.
Future<void> useAuthEmulatorInDebug() async {
  const requested = bool.fromEnvironment('USE_FIREBASE_EMULATOR');
  if (kDebugMode && requested) {
    // On an Android emulator the plugin maps localhost to 10.0.2.2.
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
  }
}
