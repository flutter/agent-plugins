// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/link.dart';

/// Every screen has its own path, so it can be linked, reloaded, and reached
/// with the browser's back and forward buttons.
GoRouter buildRouter({String initialLocation = '/'}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    GoRoute(
      path: '/',
      name: 'home',
      builder: (context, state) =>
          const _Page(heading: 'Shop', links: {'Help': '/help'}),
      routes: [
        GoRoute(
          path: 'help',
          name: 'help',
          builder: (context, state) => const _Page(
            heading: 'Help',
            links: {'Shipping': '/help/shipping', 'Returns': '/help/returns'},
          ),
          routes: [
            GoRoute(
              path: ':topic',
              name: 'helpTopic',
              builder: (context, state) =>
                  _Page(heading: 'Help: ${state.pathParameters['topic']}'),
            ),
          ],
        ),
      ],
    ),
  ],
);

const appTitle = 'Demo Shop';

/// The browser tab title for the page the router currently shows.
String pageTitle(GoRouterState state) => switch (state.name) {
  'help' => 'Help | $appTitle',
  'helpTopic' => '${state.pathParameters['topic']} help | $appTitle',
  _ => appTitle,
};

class WebApp extends StatefulWidget {
  const WebApp({super.key, required this.router});

  final GoRouter router;

  @override
  State<WebApp> createState() => _WebAppState();
}

class _WebAppState extends State<WebApp> {
  @override
  void initState() {
    super.initState();
    // Set the title in one place, from the router, on every navigation. A
    // Title widget inside each page would not update when the user goes back.
    widget.router.routerDelegate.addListener(_updateTitle);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_updateTitle);
    super.dispose();
  }

  void _updateTitle() {
    final router = widget.router;
    // No page is matched until the router has parsed the first URL.
    if (router.routerDelegate.currentConfiguration.isEmpty) return;
    SystemChrome.setApplicationSwitcherDescription(
      ApplicationSwitcherDescription(
        label: pageTitle(router.state),
        primaryColor: _brandColor.toARGB32(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: appTitle,
      color: _brandColor,
      routerConfig: widget.router,
    );
  }
}

const _brandColor = Color(0xFF3F51B5);

class _Page extends StatelessWidget {
  const _Page({required this.heading, this.links = const {}});

  final String heading;
  final Map<String, String> links;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(heading)),
      // Lets users select and copy the page's text, as they expect on the web.
      body: SelectionArea(
        child: ListView(
          children: [
            const Text('Orders ship within two business days.'),
            for (final MapEntry(key: label, value: path) in links.entries)
              // A real link: the browser shows the URL on hover and can open
              // it in a new tab or copy it.
              Link(
                uri: Uri.parse(path),
                builder: (context, followLink) =>
                    TextButton(onPressed: followLink, child: Text(label)),
              ),
          ],
        ),
      ),
    );
  }
}
