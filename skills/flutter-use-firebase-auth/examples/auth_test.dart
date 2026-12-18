// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'auth.dart';

class FakeAuthService implements AuthService {
  final _controller = StreamController<String?>.broadcast();
  String? token = 'token-1';
  int signOuts = 0;
  int refreshes = 0;

  /// What a forced refresh returns. Null means the session has ended.
  String? refreshedToken = 'token-2';

  void emit(String? userId) => _controller.add(userId);

  @override
  Stream<String?> get userIdChanges => _controller.stream;

  @override
  Future<String?> idToken({bool forceRefresh = false}) async {
    if (forceRefresh) {
      refreshes++;
      token = refreshedToken;
    }
    return token;
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    emit('user-1');
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    token = null;
    emit(null);
  }
}

void main() {
  group('AuthController', () {
    test('is not ready until the first auth event', () async {
      final service = FakeAuthService();
      final auth = AuthController(service);
      addTearDown(auth.dispose);
      var ready = false;
      unawaited(auth.ready.then((_) => ready = true));
      await pumpEventQueue();
      expect(ready, isFalse);

      service.emit(null);
      await auth.ready;
      expect(auth.isSignedIn, isFalse);
    });

    test('follows the stream and notifies listeners', () async {
      final service = FakeAuthService();
      final auth = AuthController(service);
      addTearDown(auth.dispose);
      var notifications = 0;
      auth.addListener(() => notifications++);

      service.emit('user-1');
      await pumpEventQueue();
      expect(auth.isSignedIn, isTrue);

      await service.signOut();
      await pumpEventQueue();
      expect(auth.isSignedIn, isFalse);
      expect(notifications, 2);
    });
  });

  group('ApiClient', () {
    final uri = Uri.parse('https://api.example.com/orders');

    test('sends the ID token', () async {
      final api = ApiClient(
        auth: FakeAuthService(),
        client: MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer token-1');
          return http.Response('[]', 200);
        }),
      );
      expect((await api.get(uri)).statusCode, 200);
    });

    test('refreshes a stale token once and retries', () async {
      final service = FakeAuthService();
      final api = ApiClient(
        auth: service,
        client: MockClient((request) async {
          final fresh = request.headers['authorization'] == 'Bearer token-2';
          return http.Response('', fresh ? 200 : 401);
        }),
      );
      expect((await api.get(uri)).statusCode, 200);
      expect(service.refreshes, 1);
      expect(service.signOuts, 0);
    });

    test('signs out when the server still rejects the session', () async {
      final service = FakeAuthService();
      final api = ApiClient(
        auth: service,
        client: MockClient((_) async => http.Response('', 401)),
      );
      await expectLater(api.get(uri), throwsA(isA<SessionExpiredException>()));
      expect(service.signOuts, 1);
    });

    test('signs out when the token cannot be refreshed', () async {
      final service = FakeAuthService()..refreshedToken = null;
      final api = ApiClient(
        auth: service,
        client: MockClient((_) async => http.Response('', 401)),
      );
      await expectLater(api.post(uri), throwsA(isA<SessionExpiredException>()));
      expect(service.signOuts, 1);
    });

    test(
      'coalesces concurrent 401s into a single sign-out and notifies UI',
      () async {
        final service = FakeAuthService();
        var expiredCount = 0;
        final api = ApiClient(
          auth: service,
          onSessionExpired: () => expiredCount++,
          client: MockClient((_) async => http.Response('', 401)),
        );
        await Future.wait([
          expectLater(api.get(uri), throwsA(isA<SessionExpiredException>())),
          expectLater(api.post(uri), throwsA(isA<SessionExpiredException>())),
        ]);
        expect(service.signOuts, 1);
        expect(expiredCount, 1);
      },
    );

    test('a network failure does not sign the user out', () async {
      final service = FakeAuthService();
      final api = ApiClient(
        auth: service,
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      await expectLater(api.get(uri), throwsA(isA<http.ClientException>()));
      expect(service.signOuts, 0);
    });
  });
}
