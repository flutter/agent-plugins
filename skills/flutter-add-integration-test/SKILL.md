---
name: flutter-add-integration-test
description: Configures Flutter Driver for app interaction and converts MCP actions into permanent integration tests. Use when adding integration testing to a project, exploring UI components via MCP, or automating user flows with the integration_test package.
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:47:57 GMT
---
# Writing Flutter Integration Tests

## Contents

- [Project Setup and Dependencies](#project-setup-and-dependencies)
- [Interactive Exploration with Dart MCP Server](#interactive-exploration-with-dart-mcp-server)
- [Writing Integration Tests](#writing-integration-tests)
- [Running Integration Tests](#running-integration-tests)
- [Performance Profiling](#performance-profiling)
- [Workflow: Adding and Verifying an Integration Test](#workflow-adding-and-verifying-an-integration-test)
- [Examples](#examples)

## Project Setup and Dependencies

1. Add `integration_test` from the Flutter SDK as a `dev_dependency`:

   ```bash
   flutter pub add 'dev:integration_test:{"sdk":"flutter"}'
   ```

2. Verify `flutter_test` is also present under `dev_dependencies` in `pubspec.yaml`:

   ```yaml
   dev_dependencies:
     flutter_test:
       sdk: flutter
     integration_test:
       sdk: flutter
   ```

3. Create an `integration_test/` directory at the project root (or in `example/` when testing a Flutter plugin) and add test files named `<name>_test.dart`.
4. **Do not** add `enableFlutterDriverExtension()` to `lib/main.dart` for `integration_test` suites. The `integration_test` package runs without the Flutter Driver extension.
5. Only create `test_driver/integration_test.dart` if running tests in a web browser via `flutter drive` (or `test_driver/perf_driver.dart` when capturing performance timelines).

### Guarding Flutter Driver for Interactive MCP Sessions

If driving a live app through the Dart MCP server's `flutter_driver_command` tool, guard `enableFlutterDriverExtension()` behind a compile-time define so release builds never include it:

```dart
// lib/main.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_driver/driver_extension.dart';

import 'app.dart';

void main() {
  if (const bool.fromEnvironment('ENABLE_FLUTTER_DRIVER')) {
    enableFlutterDriverExtension();
  }
  runApp(const MyApp());
}
```

Launch with `--dart-define=ENABLE_FLUTTER_DRIVER=true`. Because `bool.fromEnvironment` resolves at compile time, toggling it requires quitting and relaunching the app rather than hot reloading.

## Interactive Exploration with Dart MCP Server

Use the Dart MCP server optionally to inspect a running app's widget tree, discover keys and text, and validate user journeys before writing test code. Check the tools actually exposed by the connected server first, as names and defaults vary across versions.

### Connect, Inspect, and Interact

1. **Launch and connect**: Start the app in debug mode yourself (`launch_app` is disabled by default) and pass `--print-dtd` (plus the driver define if driving the UI):

   ```bash
   flutter run -d <device_id> --print-dtd --dart-define=ENABLE_FLUTTER_DRIVER=true
   ```

   Connect using the `dtd` tool:
   - Call `dtd(command: "listDtdUris")` or use the printed DTD URI directly.
   - Call `dtd(command: "connect", uri: "<dtd_ws_uri>")`.
   - Call `dtd(command: "listConnectedApps")` to obtain each app's VM Service URI. If multiple apps are connected, pass `appUri` on every subsequent tool call.

2. **Inspect**: Call `widget_inspector` to inspect the widget tree and locate `Key`s, visible text, and widget types. Request a summary tree first (`summaryOnly: true`) to avoid oversized payloads.

3. **Interact**: Call `flutter_driver_command` with the `command` argument (such as `tap`, `enter_text`, `scroll`, `waitFor`, and `screenshot`) rather than standalone tools:

   ```text
   flutter_driver_command(command: "screenshot", appUri: "<vm_service_uri>")
   flutter_driver_command(command: "tap", finderType: "ByText", text: "Sign In", appUri: "<vm_service_uri>")
   ```

### Driver and Platform Gotchas

- **Lazy lists**: If a widget is not found, it may be unmounted inside a `ListView` or `SliverList`. Scroll it into view before interacting.
- **String booleans**: Pass `enabled` as `"true"` or `"false"` (strings, not bare booleans) for `set_semantics`, `set_frame_sync`, and `set_text_entry_emulation`.
- **TextField hints**: Hint text is part of input decoration, not a `Text` widget, so `ByText` will not match it. Use `ByValueKey` or `BySemanticsLabel`.
- **Semantics finders**: Call `flutter_driver_command(command: "set_semantics", enabled: "true")` once per session before using `BySemanticsLabel`.
- **Continuous animations**: If frame sync times out on spinners or continuous animations (Lottie, Rive), call `flutter_driver_command(command: "set_frame_sync", enabled: "false")` once per session.
- **Web targets**: With `-d web-server`, DTD does not register the app until you open the dev URL in a browser tab. With `-d chrome`, interact only with the Chrome window Flutter spawned; extra tabs are ignored by DTD.

## Writing Integration Tests

Integration tests run the full app on a target device (including real plugin host code) using `flutter_test` APIs.

### Core Rules

- Call `IntegrationTestWidgetsFlutterBinding.ensureInitialized();` at the start of `main()`.
- Load the root app widget with `await tester.pumpWidget(const MyApp());`.
- Trigger interactions with `tester.tap`, `tester.enterText`, or `tester.drag`, then wait for animations and async UI updates with `await tester.pumpAndSettle()`.
- Assert widget presence with `expect(finder, findsOneWidget)` and absence with `expect(finder, findsNothing)`.
- Scroll lazily built lists with `await tester.scrollUntilVisible(itemFinder, 500.0, scrollable: find.byType(Scrollable))`.
- Add stable `Key`s (such as `const ValueKey('increment')`) to interactive widgets that lack unique visible text or semantics.
- Follow widget-test finder discipline (see the `flutter-add-widget-test` skill): identify widgets by what they are (text, icon, semantics, or explicit `Key`), scope finders for repeated rows with `find.descendant`, and avoid brittle positional selection (`.first`, `.at(index)`).
- **Native UI limitation**: `integration_test` cannot interact with native platform dialogs (permissions, system sheets) or native platform view contents. Use `patrol` if a flow requires native UI interaction.
- **Legacy `flutter_driver` tests**: When maintaining or migrating legacy `flutter_driver` suites, use `waitFor`, `waitForAbsent`, `driver.tap`, and `driver.scroll`. Prefer `integration_test` for all new tests.

## Running Integration Tests

Select the execution path based on the target platform:

### Desktop, Android, and iOS (Default)

Run directly with `flutter test` (no `test_driver/` file is needed):

```bash
# Run all integration tests
flutter test integration_test -d <device_id>

# Run a single test file
flutter test integration_test/app_test.dart -d <device_id>
```

- **Linux CI**: Wrap the command in an X virtual framebuffer (`xvfb-run -a flutter test integration_test -d linux`) or the app launch will fail waiting for a debug connection.
- **Physical mobile devices**: Verify the test app is uninstalled after the run; leftover installs can cause subsequent runs to fail.
- **Plugins**: Run the command from the plugin's `example/` directory.

### Web Browser (`flutter drive`)

Web integration tests require `chromedriver` and a `test_driver/integration_test.dart` entrypoint:

1. Start ChromeDriver:

   ```bash
   chromedriver --port=4444
   ```

2. Run in Chrome or headless via `web-server`:

   ```bash
   # Chrome browser
   flutter drive \
     --driver=test_driver/integration_test.dart \
     --target=integration_test/app_test.dart \
     -d chrome

   # Headless web-server
   flutter drive \
     --driver=test_driver/integration_test.dart \
     --target=integration_test/app_test.dart \
     -d web-server
   ```

### Firebase Test Lab (Android)

Build both the debug app APK (release builds exclude `integration_test`) and the Android instrumentation test APK from `android/`:

```bash
pushd android
flutter build apk --debug
./gradlew app:assembleAndroidTest
./gradlew app:assembleDebug -Ptarget=integration_test/<name>_test.dart
popd
```

Pass compile-time defines as comma-separated base64-encoded pairs if needed:

```bash
./gradlew app:assembleDebug -Ptarget=integration_test/<name>_test.dart -Pdart-defines="<base64(key=value)>"
```

Upload both APKs in the Firebase Console under **Quality > Test Lab > Run a test > Instrumentation**:
- **App APK**: `build/app/outputs/apk/debug/<app>.apk`
- **Test APK**: `build/app/outputs/apk/androidTest/debug/<test>.apk`

## Performance Profiling

Measure frame build and rasterizer times on mobile or desktop (timeline recording is not supported on web):

1. Capture the binding instance (`final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();`) and wrap the measured action in `binding.traceAction(..., reportKey: '<key>')`.
2. Create `test_driver/perf_driver.dart` using `integrationDriver(responseDataCallback: ...)` to convert the JSON timeline into a `TimelineSummary` and write it to `build/`.
3. Execute in profile mode (add `--no-dds` on mobile devices and emulators):

   ```bash
   flutter drive \
     --driver=test_driver/perf_driver.dart \
     --target=integration_test/scrolling_test.dart \
     --profile \
     --no-dds
   ```

4. Inspect `build/<reportKey>.timeline_summary.json` for frame budget metrics and open `build/<reportKey>.timeline.json` in `chrome://tracing` for frame-level diagnostics.

## Workflow: Adding and Verifying an Integration Test

Copy this checklist to track progress:

```markdown
Task Progress:
- [ ] Verify `integration_test` and `flutter_test` in `pubspec.yaml`
- [ ] Identify target user journey and add `Key`s to ambiguous widgets (if needed)
- [ ] (Optional) Explore live UI via Dart MCP `dtd`, `widget_inspector`, and `flutter_driver_command`
- [ ] Create `integration_test/<name>_test.dart` (and `test_driver/integration_test.dart` only if targeting web)
- [ ] Run static analysis (`dart analyze` or MCP `analyze_files`)
- [ ] Run integration test on target device and iterate until green
- [ ] Remove any temporary debug-only changes if not intended to remain
```

### Feedback Loop

1. Run static analysis on the new test file and modified app files (`dart analyze` or `analyze_files`). Fix all lint and type errors.
2. Execute the integration test on the target platform (`flutter test integration_test/<name>_test.dart -d <device_id>` or `flutter drive` for web).
3. If a test fails:
   - **Finder matched 0 widgets**: Confirm the widget is mounted (scroll lists with `scrollUntilVisible`), verify `pumpAndSettle()` completed, or check `Key`/text spelling.
   - **Finder matched multiple widgets**: Narrow with `find.descendant` or add a unique `ValueKey`.
   - **`pumpAndSettle` timed out**: Replace with explicit `tester.pump(const Duration(...))` frames if the screen contains an infinite animation.
4. Re-run until all tests pass cleanly.

## Examples

### End-to-End Integration Test

`integration_test/app_test.dart`:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_app/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('end-to-end test', () {
    testWidgets('tap on the floating action button, verify counter', (
      tester,
    ) async {
      await tester.pumpWidget(const MyApp());

      expect(find.text('0'), findsOneWidget);

      final fab = find.byKey(const ValueKey('increment'));
      await tester.tap(fab);
      await tester.pumpAndSettle();

      expect(find.text('1'), findsOneWidget);
      expect(find.text('0'), findsNothing);
    });
  });
}
```

### Web Driver Entrypoint

`test_driver/integration_test.dart` (only needed for web `flutter drive` runs):

```dart
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver();
```

### Scrolling Performance Test and Driver

`integration_test/scrolling_test.dart`:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:my_app/main.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('profile list scrolling', (tester) async {
    await tester.pumpWidget(
      MyApp(items: List<String>.generate(10000, (i) => 'Item $i')),
    );

    final listFinder = find.byType(Scrollable);
    final itemFinder = find.byKey(const ValueKey('item_50_text'));

    await binding.traceAction(() async {
      await tester.scrollUntilVisible(
        itemFinder,
        500.0,
        scrollable: listFinder,
      );
    }, reportKey: 'scrolling_timeline');
  });
}
```

`test_driver/perf_driver.dart`:

```dart
import 'package:flutter_driver/flutter_driver.dart' as driver;
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() {
  return integrationDriver(
    responseDataCallback: (data) async {
      if (data != null) {
        final timeline = driver.Timeline.fromJson(
          data['scrolling_timeline'] as Map<String, dynamic>,
        );
        final summary = driver.TimelineSummary.summarize(timeline);
        await summary.writeTimelineToFile(
          'scrolling_timeline',
          pretty: true,
          includeSummary: true,
        );
      }
    },
  );
}
```
