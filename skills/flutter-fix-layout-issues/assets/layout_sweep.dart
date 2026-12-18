// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

// A widget-test helper that lays a screen out under several window setups
// (small, landscape, large text, keyboard open) and reports every layout
// error it sees, instead of stopping at the first one.
//
// Copy this file into `test/` and call `sweepLayout` from a `testWidgets`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// One window setup to lay the UI out in. Sizes are in logical pixels.
class LayoutScenario {
  const LayoutScenario(
    this.name,
    this.size, {
    this.textScale = 1.0,
    this.keyboardHeight = 0.0,
  });

  final String name;
  final Size size;
  final double textScale;

  /// Height the on-screen keyboard takes from the bottom of the window.
  final double keyboardHeight;
}

/// Small windows, the largest system text sizes, and an open keyboard.
///
/// 320 px is the narrowest width WCAG reflow asks for. Android scales text up
/// to 2.0x and the largest iOS accessibility size is about 3.1x.
const defaultLayoutScenarios = <LayoutScenario>[
  LayoutScenario('small phone', Size(320, 568)),
  LayoutScenario('small phone, landscape', Size(568, 320)),
  LayoutScenario('small phone, 2x text', Size(320, 568), textScale: 2.0),
  LayoutScenario('small phone, 3.1x text', Size(320, 568), textScale: 3.1),
  LayoutScenario('landscape, 2x text', Size(568, 320), textScale: 2.0),
  LayoutScenario('small phone, keyboard', Size(320, 568), keyboardHeight: 260),
  LayoutScenario(
    'small phone, 2x text, keyboard',
    Size(320, 568),
    textScale: 2.0,
    keyboardHeight: 260,
  ),
  LayoutScenario('landscape, keyboard', Size(568, 320), keyboardHeight: 180),
  LayoutScenario('tablet', Size(840, 1180)),
];

/// Runs [pumpScreen] once per scenario and returns one line per layout error.
///
/// [pumpScreen] must build the UI from scratch and navigate to the state under
/// test, for example open a dialog or expand a section.
Future<List<String>> sweepLayout(
  WidgetTester tester, {
  required Future<void> Function(WidgetTester tester) pumpScreen,
  List<LayoutScenario> scenarios = defaultLayoutScenarios,
}) async {
  final failures = <String>[];
  final originalOnError = FlutterError.onError;
  addTearDown(() {
    FlutterError.onError = originalOnError;
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
  });

  for (final scenario in scenarios) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = scenario.size;
    tester.view.viewInsets = FakeViewPadding(bottom: scenario.keyboardHeight);
    tester.platformDispatcher.textScaleFactorTestValue = scenario.textScale;

    // Collect errors here so one overflow does not hide the next.
    final errors = <FlutterErrorDetails>[];
    FlutterError.onError = errors.add;
    try {
      await pumpScreen(tester);
      await tester.pump();
    } finally {
      FlutterError.onError = originalOnError;
    }
    for (final error in errors) {
      failures.add('[${scenario.name}] ${_describe(error)}');
    }
    // Unmount so the next scenario starts from a clean tree.
    await tester.pumpWidget(const SizedBox.shrink());
  }
  return failures;
}

/// The error's first line plus the widget and source location that caused it.
String _describe(FlutterErrorDetails details) {
  final summary = details.exceptionAsString().split('\n').first;
  final lines = details.toString().split('\n').map((line) => line.trim());
  // The report names the widget, then its `Widget:file:///path:line:column`.
  final widget = lines
      .skipWhile(
        (line) => !line.startsWith('The relevant error-causing widget'),
      )
      .skip(1)
      .takeWhile((line) => line.isNotEmpty)
      .lastOrNull;
  return widget == null ? summary : '$summary ($widget)';
}
