// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'auth_guard.dart';

void main() {
  group('authRedirect', () {
    String? go(String location, {required bool signedIn}) =>
        authRedirect(signedIn: signedIn, location: Uri.parse(location));

    test('public pages are open to everyone', () {
      expect(go('/', signedIn: false), isNull);
      expect(go(signInPath, signedIn: false), isNull);
    });

    test('a signed-out user is sent to sign-in with the destination kept', () {
      expect(
        go('/orders/7?tab=items', signedIn: false),
        '/sign-in?from=%2Forders%2F7%3Ftab%3Ditems',
      );
    });

    test('after sign-in the user returns to the destination', () {
      expect(
        go('/sign-in?from=%2Forders%2F7%3Ftab%3Ditems', signedIn: true),
        '/orders/7?tab=items',
      );
      expect(go('/sign-in', signedIn: true), '/');
    });

    test('a destination outside the app is ignored', () {
      expect(
        go('/sign-in?from=https%3A%2F%2Fevil.example', signedIn: true),
        '/',
      );
      expect(go('/sign-in?from=%2F%2Fevil.example', signedIn: true), '/');
    });

    test('a malformed destination is ignored without crashing', () {
      expect(go('/sign-in?from=%', signedIn: true), '/');
      expect(go('/sign-in?from=%G', signedIn: true), '/');
    });

    test('a signed-in user is not redirected elsewhere', () {
      expect(go('/orders/7', signedIn: true), isNull);
    });
  });

  testWidgets('the router follows sign-in and sign-out', (tester) async {
    // Any Listenable works: a ChangeNotifier that listens to an auth stream,
    // a ValueNotifier, or a view model.
    final signedIn = ValueNotifier(false);
    addTearDown(signedIn.dispose);

    Widget page(String name) => Text(name, textDirection: TextDirection.ltr);
    final router = buildRouter(
      auth: signedIn,
      isSignedIn: () => signedIn.value,
      routes: [
        GoRoute(path: '/', builder: (_, _) => page('home')),
        GoRoute(path: signInPath, builder: (_, _) => page('sign-in')),
        GoRoute(path: '/orders/:id', builder: (_, _) => page('order')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      WidgetsApp.router(routerConfig: router, color: const Color(0xFF000000)),
    );

    // A deep link to a protected page while signed out.
    router.go('/orders/7');
    await tester.pumpAndSettle();
    expect(find.text('sign-in'), findsOneWidget);

    // Signing in returns to it. Nothing calls go() or push().
    signedIn.value = true;
    await tester.pumpAndSettle();
    expect(find.text('order'), findsOneWidget);

    // Signing out leaves the protected page.
    signedIn.value = false;
    await tester.pumpAndSettle();
    expect(find.text('sign-in'), findsOneWidget);
  });
}
