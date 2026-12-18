// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

const signInPath = '/sign-in';

/// Paths anyone may open. Everything else needs a signed-in user, so a new
/// route is protected unless it is added here.
const _publicPaths = {'/', signInPath};

/// Decides where a navigation should end up. Returns null to let it through.
///
/// A plain function, so it can be unit tested without a router.
String? authRedirect({required bool signedIn, required Uri location}) {
  final atSignIn = location.path == signInPath;

  if (!signedIn) {
    if (_publicPaths.contains(location.path)) return null;
    // Remember where the user was going.
    return Uri(
      path: signInPath,
      queryParameters: {'from': location.toString()},
    ).toString();
  }

  if (atSignIn) return _inAppPath(location.queryParameters['from']) ?? '/';
  return null;
}

/// Accepts only paths inside the app, so a crafted link cannot send the user
/// to another site after sign-in.
String? _inAppPath(String? from) {
  if (from == null || !from.startsWith('/') || from.startsWith('//')) {
    return null;
  }
  final uri = Uri.tryParse(from);
  if (uri == null || uri.path == signInPath) return null;
  return from;
}

/// Builds the router. [auth] tells it when to run [authRedirect] again and
/// [isSignedIn] reads the current answer.
GoRouter buildRouter({
  required Listenable auth,
  required bool Function() isSignedIn,
  required List<RouteBase> routes,
}) {
  return GoRouter(
    routes: routes,
    // Runs before every navigation: taps, deep links, browser URLs, and
    // restored state.
    redirect: (context, state) =>
        authRedirect(signedIn: isSignedIn(), location: state.uri),
    // Runs the redirect again whenever the auth state changes, so signing
    // out leaves a protected page without any widget navigating.
    refreshListenable: auth,
  );
}
