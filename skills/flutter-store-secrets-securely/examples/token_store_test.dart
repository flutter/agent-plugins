// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'token_store.dart';

/// An in-memory store that can be told to fail, which the plugin's own test
/// double cannot.
class FakeTokenStore implements TokenStore {
  FakeTokenStore([this.token]);

  String? token;
  bool failWrites = false;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async {
    if (failWrites) throw PlatformException(code: 'write-failed');
    token = value;
  }

  @override
  Future<void> delete() async => token = null;
}

void main() {
  group('migrateLegacyToken', () {
    Future<SharedPreferences> prefsWith(Map<String, Object> values) {
      SharedPreferences.setMockInitialValues(values);
      return SharedPreferences.getInstance();
    }

    test('moves the token and removes the plain-text copy', () async {
      final prefs = await prefsWith({'auth_token': 'abc'});
      final store = FakeTokenStore();

      await migrateLegacyToken(legacyPrefs: prefs, store: store);

      expect(store.token, 'abc');
      expect(prefs.containsKey('auth_token'), isFalse);
    });

    test('running it again changes nothing', () async {
      final prefs = await prefsWith({'auth_token': 'abc'});
      final store = FakeTokenStore();
      await migrateLegacyToken(legacyPrefs: prefs, store: store);
      await migrateLegacyToken(legacyPrefs: prefs, store: store);
      expect(store.token, 'abc');
    });

    test(
      'does not replace a newer secure token, but still cleans up',
      () async {
        final prefs = await prefsWith({'auth_token': 'old'});
        final store = FakeTokenStore('new');

        await migrateLegacyToken(legacyPrefs: prefs, store: store);

        expect(store.token, 'new');
        expect(prefs.containsKey('auth_token'), isFalse);
      },
    );

    test('keeps the old copy when the secure write fails', () async {
      final prefs = await prefsWith({'auth_token': 'abc'});
      final store = FakeTokenStore()..failWrites = true;

      await expectLater(
        migrateLegacyToken(legacyPrefs: prefs, store: store),
        throwsA(isA<PlatformException>()),
      );
      expect(prefs.getString('auth_token'), 'abc');
    });
  });

  group('SessionController.restore', () {
    test('no token means signed out', () async {
      final session = SessionController(
        store: FakeTokenStore(),
        validate: (_) async {},
      );
      await session.restore();
      expect(session.status, SessionStatus.signedOut);
    });

    test('stays signed in when the server cannot be reached', () async {
      final store = FakeTokenStore('abc');
      final session = SessionController(
        store: store,
        validate: (_) async => throw const SocketException('offline'),
      );
      await session.restore();
      expect(session.status, SessionStatus.signedIn);
      expect(store.token, 'abc');
    });

    test(
      'signs out and deletes the token when the server rejects it',
      () async {
        final store = FakeTokenStore('abc');
        final session = SessionController(
          store: store,
          validate: (_) async => throw const AuthRejectedException(),
        );
        await session.restore();
        expect(session.status, SessionStatus.signedOut);
        expect(store.token, isNull);
      },
    );
  });

  test('the plugin test double backs SecureTokenStore', () async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'abc'});
    final store = SecureTokenStore();
    expect(await store.read(), 'abc');
    await store.delete();
    expect(await store.read(), isNull);
  });
}
