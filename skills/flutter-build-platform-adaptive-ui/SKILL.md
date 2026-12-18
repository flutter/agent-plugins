---
name: flutter-build-platform-adaptive-ui
description: Makes a Flutter app feel native on each platform by using Material on Android and Cupertino on iOS, with navigation that follows both the platform and the window width. Use when asked to make an app feel native on iOS, to add Cupertino counterparts for Material widgets, or to build adaptive navigation (bottom bar, tab bar, rail, sidebar) from one list of destinations.
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:48:56 GMT
---
# Building Platform-Adaptive UI in Flutter

## Contents
- [Deciding What to Adapt](#deciding-what-to-adapt)
- [Detecting the Platform](#detecting-the-platform)
- [Mapping Adaptive Controls and Cupertino Counterparts](#mapping-adaptive-controls-and-cupertino-counterparts)
- [Building Adaptive Navigation](#building-adaptive-navigation)
- [Workflow: Adapting a Feature or App](#workflow-adapting-a-feature-or-app)
- [Testing and Verification](#testing-and-verification)

## Deciding What to Adapt

Distinguish between OS-level behaviors that Flutter handles automatically and design-system choices that require explicit branching.

**Do not re-implement automatic Flutter adaptations:**
- **Scrolling:** Platform physics, overscroll glow (Android) vs. bounce (iOS), stacked fling momentum (iOS), status-bar tap-to-top (iOS), and minimal vs. persistent scrollbars.
- **Page transitions & back navigation:** Zoom transitions and OS back button on Android; end-to-start push transitions with parallax, `CupertinoNavigationBar` subcomponent morphing, modal bottom-up transitions (`fullscreenDialog: true`), and edge-swipe back on iOS.
- **Text editing & selection:** Spellcheck configuration, selection toolbars, tap/long-press cursor placement, and spacebar/3D-Touch cursor navigation.
- **Typography, haptics, and system icons:** Platform font defaults (Roboto vs. San Francisco), standard haptic feedback, and `Icons.adaptive` (back chevrons, overflow dots, share icons).

**Explicitly adapt design choices:**
- Navigation structure, page chrome, buttons, dialogs, sheets, pickers, and text fields remain Material unless you select Cupertino widgets on Apple platforms.
- Prioritize OS-familiar controls (toggles, alerts, pickers, action sheets) and navigation chrome first.
- Adapt visual styling only as far as it remains cohesive with the app's branding.
- On desktop and web targets, layer platform idioms as needed: `Scrollbar(thumbVisibility: true)` for desktop scrollables, `SelectableText` for readable web copy, `Tooltip` for hoverable actions, and right-aligned confirmation buttons on macOS/Linux vs. left-aligned on Windows.

## Detecting the Platform

Read the target platform through Flutter's testable APIs so UI decisions work on web and in widget tests.

- Use `Theme.of(context).platform` inside Material/Cupertino widget trees.
- Use `defaultTargetPlatform` (from `package:flutter/foundation.dart`) below the Material layer or outside a `Theme`.
- **Never use `Platform.isIOS` or `Platform.isMacOS` from `dart:io` for UI decisions.** `dart:io` throws on web and cannot be overridden in widget tests.
- Treat `TargetPlatform.iOS` and `TargetPlatform.macOS` as Apple platforms and all other targets as Material, unless the app defines a dedicated desktop design system:

```dart
bool isApplePlatform(BuildContext context) => switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
```

- Override the platform in widget tests with `TargetPlatformVariant` or `debugDefaultTargetPlatformOverride` (always reset overrides via `addTearDown`).

## Mapping Adaptive Controls and Cupertino Counterparts

Keep platform branching isolated in a small set of reusable adaptive wrapper widgets (for example `AdaptivePageScaffold`, `AdaptiveButton`, `showAdaptiveActionSheet`). Share screen content and business logic across platforms; never fork entire screens.

### Built-in `.adaptive` Constructors

Use Flutter's `.adaptive` constructors wherever they exist:

| Material / Adaptive API | Apple Counterpart Rendered | Notes |
| --- | --- | --- |
| `Switch.adaptive` | `CupertinoSwitch` | Toggle input |
| `Slider.adaptive` | `CupertinoSlider` | Range selection |
| `Checkbox.adaptive` | `CupertinoCheckbox` | Boolean selection |
| `Radio.adaptive` | `CupertinoRadio` | Single-choice selection |
| `CircularProgressIndicator.adaptive` | `CupertinoActivityIndicator` | Indeterminate loading |
| `RefreshIndicator.adaptive` | `CupertinoActivityIndicator` | Pull-to-refresh |
| `AlertDialog.adaptive` + `showAdaptiveDialog` | `CupertinoAlertDialog` | Supply `CupertinoDialogAction` on Apple and `TextButton` on Material |

### Cupertino Counterparts & Screen Audit Checklist

Where no `.adaptive` constructor exists, wrap the Material/Cupertino pair in a small adaptive widget. Apply these counterparts consistently across the entire user flow (home, detail, form, and confirmation screens alike), not only on the top-level screen:

| Material Widget | Apple Counterpart |
| --- | --- |
| `Scaffold` | `CupertinoPageScaffold` (or `Scaffold` with Cupertino chrome when mixing Material content) |
| `AppBar` | `CupertinoNavigationBar` |
| `SliverAppBar` | `CupertinoSliverNavigationBar` |
| `ElevatedButton` / `FilledButton` | `CupertinoButton.filled` |
| `TextButton` / `InkWell` action | `CupertinoButton` |
| `TextFormField` / `TextField` | `CupertinoTextField` (or a `TextField` styled with Cupertino border/padding) |
| `ListTile` | `CupertinoListTile` (or `CupertinoListTile.notched` for inset-grouped lists) |
| `showDialog` | `showCupertinoDialog` (or `showAdaptiveDialog` + `AlertDialog.adaptive`) |
| `showModalBottomSheet` | `showCupertinoModalPopup` + `CupertinoActionSheet` |
| `showDatePicker` / `DropdownButton` | `CupertinoDatePicker` / `CupertinoPicker` in `showCupertinoModalPopup` |

Example of a reusable adaptive dialog action helper:

```dart
Widget adaptiveDialogAction({
  required BuildContext context,
  required VoidCallback onPressed,
  required Widget child,
  bool isDestructiveAction = false,
}) {
  if (isApplePlatform(context)) {
    return CupertinoDialogAction(
      onPressed: onPressed,
      isDestructiveAction: isDestructiveAction,
      child: child,
    );
  }
  return TextButton(onPressed: onPressed, child: child);
}
```

## Building Adaptive Navigation

Read [examples/adaptive_shell.dart](examples/adaptive_shell.dart) before implementing a custom adaptive navigation shell; it provides the complete, tested implementation of the one-destination-list, keyed-body, four-layout pattern described below.

### 1. Define One Destination List

Declare top-level destinations once in a single immutable list holding each destination's `label`, `icon`, `selectedIcon`, and root page `builder`. Map this list into every navigation widget (`NavigationDestination`, `NavigationRailDestination`, `BottomNavigationBarItem`, and sidebar `CupertinoListTile` rows). Never duplicate labels or icons per layout.

### 2. Branch on Platform and Window Width

Measure available space with `MediaQuery.sizeOf(context).width` (not `MediaQuery.of(context)`, hardware type checks, or device orientation). Branch using the 600 logical pixel breakpoint:

| Platform | Compact (`width < 600`) | Wide (`width >= 600`) |
| --- | --- | --- |
| **Material** | `NavigationBar` | `NavigationRail` |
| **Apple (iOS / macOS)** | `CupertinoTabBar` | Cupertino sidebar (or tab bar per Apple HIG) |

- **Never fall back to Material `NavigationRail` or `Drawer` on Apple platforms at any width**, including medium widths (600–1200 px).
- Because Flutter has no built-in Cupertino sidebar widget, build one from Cupertino widgets, for example `CupertinoListTile` rows inside a fixed-width `SizedBox` column with `CupertinoColors.systemGroupedBackground`. See `_CupertinoSidebar` in [examples/adaptive_shell.dart](examples/adaptive_shell.dart).

### 3. Preserve Tab State Across Resizes and Switches

Swap only the navigation chrome between compact and wide layouts. Build the tab content once and wrap it in a `KeyedSubtree` with a long-lived `GlobalKey` owned by the shell's `State` object (never created inside `build`). Reparenting via `GlobalKey` keeps every tab mounted so resizing across 600 px or switching tabs does not reset scroll position or navigation state. (Refer to the `flutter-build-responsive-layout` skill for why unkeyed layout branches lose widget state.)

### 4. Give Each Destination Its Own Navigation Stack

Ensure pushing a detail page keeps the tab bar, rail, or sidebar visible:

- **If using `go_router`:** Follow the `flutter-setup-declarative-routing` skill (`StatefulShellRoute.indexedStack`) and wrap its `StatefulNavigationShell` in the adaptive chrome.
- **If not using a routing package:** Host one `Navigator` per destination inside an `IndexedStack`, assigning each `Navigator` a long-lived `GlobalKey<NavigatorState>()` owned by the shell `State` (as shown in [examples/adaptive_shell.dart](examples/adaptive_shell.dart)). On iOS-only tabbed scaffolds, `CupertinoTabView` provides the Cupertino equivalent of a per-tab `Navigator`.

## Workflow: Adapting a Feature or App

Copy this checklist and track progress sequentially:

```markdown
Task Progress:
- [ ] 1. Audit screens against the Material-to-Cupertino widget-pair table
- [ ] 2. Replace `dart:io` platform checks with `Theme.of(context).platform`
- [ ] 3. Switch supported controls to `.adaptive` constructors
- [ ] 4. Extract reusable adaptive wrappers for chrome, buttons, dialogs, sheets, and inputs
- [ ] 5. Unify top-level navigation behind one destination list and a keyed shell
- [ ] 6. Add widget tests covering Android/iOS and compact/wide window sizes
- [ ] 7. Run `flutter test` -> review failures -> fix -> re-run until green
```

**Conditional decisions:**
- **If building a new multi-tab app:** Start from [examples/adaptive_shell.dart](examples/adaptive_shell.dart) (or wrap `StatefulShellRoute.indexedStack` if using `go_router`) and introduce adaptive wrappers from day one.
- **If adapting an existing Material app:** Audit every screen in the user flow (not just the landing screen) for leftover `AppBar`, `SliverAppBar`, `ElevatedButton`, `InkWell`, `TextFormField`, `ListTile`, and `showModalBottomSheet` calls. Replace them incrementally with shared adaptive wrappers while keeping business logic untouched.

## Testing and Verification

Verify both platforms and both window-size classes in widget tests. Confirm that navigation chrome switches correctly and that an open pushed page survives both a tab switch and a window resize across the 600 px breakpoint:

```dart
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'preserves pushed page across tab switches and window resizes',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(400, 800); // Compact
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MyAdaptiveApp());

      final isApple =
          Theme.of(tester.element(find.byType(MyAdaptiveApp))).platform ==
              TargetPlatform.iOS;

      // Compact chrome check.
      expect(
        find.byType(isApple ? CupertinoTabBar : NavigationBar),
        findsOneWidget,
      );

      // Push a detail page on tab 0.
      await tester.tap(find.text('Open Detail'));
      await tester.pumpAndSettle();
      expect(find.text('Detail Screen'), findsOneWidget);

      // Switch to tab 1 and back to tab 0.
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.text('Detail Screen'), findsOneWidget);

      // Resize to wide (>= 600 px) and verify chrome + preserved route.
      tester.view.physicalSize = const Size(900, 800);
      await tester.pumpAndSettle();

      expect(
        find.byType(isApple ? CupertinoListTile : NavigationRail),
        findsWidgets,
      );
      expect(find.text('Detail Screen'), findsOneWidget);
    },
    variant: const TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
```

### Verification Loop

1. Run `flutter test` across all adaptive widget tests.
2. If any test fails (for example, lost route state on resize, missing `Material` ancestor for a Material widget, or wrong chrome type), fix the shell or wrapper and re-run `flutter test` until all variants pass.
3. Inspect every screen in the flow on an iOS target (or `debugDefaultTargetPlatformOverride = TargetPlatform.iOS`) to confirm no Material-only controls remain, and on Android to confirm Material behavior is unchanged.
