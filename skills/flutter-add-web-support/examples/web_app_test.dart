// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_app/web_app.dart';
import 'package:url_launcher/link.dart';

/// Records the titles the app sends to the platform (the browser tab title on
/// the web).
List<String> _recordTitles(WidgetTester tester) {
  final titles = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemChrome.setApplicationSwitcherDescription') {
        titles.add((call.arguments as Map)['label'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return titles;
}

void main() {
  testWidgets('the title follows the page, including on back', (tester) async {
    final titles = _recordTitles(tester);
    final router = buildRouter();
    await tester.pumpWidget(WebApp(router: router));
    expect(titles.last, 'Demo Shop');

    router.go('/help');
    await tester.pumpAndSettle();
    expect(titles.last, 'Help | Demo Shop');

    router.go('/help/returns');
    await tester.pumpAndSettle();
    expect(titles.last, 'returns help | Demo Shop');

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Help'), findsWidgets);
    expect(titles.last, 'Help | Demo Shop');
  });

  testWidgets('a deep link opens the page and sets its title', (tester) async {
    final titles = _recordTitles(tester);
    final router = buildRouter(initialLocation: '/help/shipping');
    await tester.pumpWidget(WebApp(router: router));
    await tester.pumpAndSettle();
    expect(find.text('Help: shipping'), findsOneWidget);
    expect(titles.last, 'shipping help | Demo Shop');
  });

  testWidgets('following a link opens its page', (tester) async {
    final titles = _recordTitles(tester);
    await tester.pumpWidget(WebApp(router: buildRouter()));
    expect(tester.widget<Link>(find.byType(Link)).uri, Uri.parse('/help'));

    // Following an in-app Link sends its path to the framework as a
    // `pushRouteInformation` navigation message. A widget test cannot follow
    // the link itself, so deliver the same message and check the router.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/navigation',
      const JSONMethodCodec().encodeMethodCall(
        const MethodCall('pushRouteInformation', {
          'location': '/help',
          'state': null,
        }),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Help'), findsOneWidget);
    expect(titles.last, 'Help | Demo Shop');
  });
}
