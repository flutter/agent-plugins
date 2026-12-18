// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the app keeps its auth token. The rest of the app depends on this
/// interface, not on the storage plugin.
abstract interface class TokenStore {
  /// The stored token, or null when there is none or it cannot be read.
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage(iOptions: _apple);

  // Readable after the first unlock following a restart, and never copied
  // to another device through a backup.
  static const _apple = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );
  static const _key = 'auth_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } on PlatformException {
      // The value can no longer be decrypted, for example after a restore
      // to a new device. Drop it and treat the user as signed out.
      await _deleteQuietly();
      return null;
    }
  }

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> delete() => _storage.delete(key: _key);

  Future<void> _deleteQuietly() async {
    try {
      await _storage.delete(key: _key);
    } on PlatformException {
      // Nothing more to do; the next write replaces the value.
    }
  }
}

/// Moves a token that an older app version kept in plain preferences.
///
/// Safe to call on every launch: it does nothing once the old value is gone.
Future<void> migrateLegacyToken({
  required SharedPreferences legacyPrefs,
  required TokenStore store,
  String legacyKey = 'auth_token',
}) async {
  final legacy = legacyPrefs.getString(legacyKey);
  if (legacy == null) return;

  if (await store.read() == null) {
    await store.write(legacy);
    // Keep the old copy until the new one is confirmed, so a failed write
    // does not sign the user out. Try again on the next launch.
    if (await store.read() != legacy) return;
  }
  // Also reached when an earlier run stopped between the two steps.
  await legacyPrefs.remove(legacyKey);
}

enum SessionStatus { unknown, signedOut, signedIn }

/// Thrown by the backend client when the server rejects the token (HTTP 401).
class AuthRejectedException implements Exception {
  const AuthRejectedException();
}

class SessionController extends ChangeNotifier {
  SessionController({
    required TokenStore store,
    required Future<void> Function(String token) validate,
  }) : _store = store,
       _validate = validate;

  final TokenStore _store;
  final Future<void> Function(String token) _validate;

  SessionStatus _status = SessionStatus.unknown;
  SessionStatus get status => _status;

  /// Restores the session from storage. Needs no network to sign the user in.
  Future<void> restore() async {
    final token = await _store.read();
    if (token == null) {
      _set(SessionStatus.signedOut);
      return;
    }
    _set(SessionStatus.signedIn);
    try {
      await _validate(token);
    } on AuthRejectedException {
      // Only the server saying "no" ends the session.
      await signOut();
    } on Exception {
      // Offline, slow, or a server error says nothing about the token.
    }
  }

  Future<void> signIn(String token) async {
    await _store.write(token);
    _set(SessionStatus.signedIn);
  }

  Future<void> signOut() async {
    await _store.delete();
    _set(SessionStatus.signedOut);
  }

  void _set(SessionStatus status) {
    _status = status;
    notifyListeners();
  }
}
