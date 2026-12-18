---
name: flutter-fix-layout-issues
description: Finds and fixes Flutter layout errors (overflows, unbounded constraints) using a widget-test layout sweep and the Dart and Flutter MCP tools. Use when addressing "RenderFlex overflowed", "Vertical viewport was given unbounded height", or similar layout issues, or when asked to find every layout issue across screens, dialogs, small windows, large text, or an open keyboard.
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:47:58 GMT
---
# Fixing Flutter Layout Issues

## Contents

- [Diagnosing Common Layout Errors](#diagnosing-common-layout-errors)
- [Choosing Accessible, Non-Destructive Fixes](#choosing-accessible-non-destructive-fixes)
- [Auditing Every Surface with a Layout Sweep](#auditing-every-surface-with-a-layout-sweep)
- [Inspecting Live Failures with the Dart MCP Server](#inspecting-live-failures-with-the-dart-mcp-server)
- [End-to-End Resolution Workflow](#end-to-end-resolution-workflow)
- [Examples](#examples)

## Diagnosing Common Layout Errors

Flutter lays out widgets in one pass: **constraints go down, sizes go up, and the parent sets position**. Most layout failures stem from passing unbounded constraints (`double.infinity`) to a widget that expands to fill available space, or from children exceeding a `Flex` parent's finite bounds.

Match the error message or symptom to its root cause and primary fix:

| Error / Symptom | Root Cause | Fix |
| :--- | :--- | :--- |
| `A RenderFlex overflowed by N pixels...` (yellow/black stripes) | A `Row` or `Column` child exceeds the parent's finite main-axis space (e.g., an unconstrained `Text` or `Column` inside a `Row`, or tall content with the keyboard open). | Constrain the child with `Expanded` or `Flexible`, reflow controls with `Wrap`/`OverflowBar`, or make the container scrollable. |
| `Vertical viewport was given unbounded height` | A vertical scrollable (`ListView`, `GridView`) is placed inside a `Column` or another vertical scrollable, which passes `maxHeight: double.infinity`. | Wrap the scrollable in `Expanded` (fill remaining space), `Flexible` (relative height), or `SizedBox` (explicit height). |
| `An InputDecorator...cannot have an unbounded width` | A `TextField` or `TextFormField` is placed inside a `Row` without a finite horizontal constraint. | Wrap the field in `Expanded`, `Flexible` (with a `flex` factor), or a bounded `SizedBox`. |
| `RenderBox was not laid out` | Almost always a cascading side effect of an earlier constraint violation (typically unbounded height or width) higher in the log. | Scroll up to the first layout assertion in the error log and fix that primary constraint violation first. |
| `Incorrect use of ParentDataWidget` | A `ParentDataWidget` is not a direct child of its required ancestor. | Move the widget directly inside its expected parent (see table below). |
| Solid red screen (debug/profile) or grey screen (release) | Uncaught exception or build/layout/paint error handled by `ErrorWidget.builder`. | Inspect the debug console or runtime error log for the underlying exception and stack trace. |

### Required Ancestors for `ParentDataWidget`

| `ParentDataWidget` | Required Direct Parent |
| :--- | :--- |
| `Flexible` | `Row`, `Column`, or `Flex` |
| `Expanded` (equivalent to `Flexible(flex: 1, fit: FlexFit.tight)`) | `Row`, `Column`, or `Flex` |
| `Positioned` | `Stack` |
| `TableCell` | `Table` |

## Choosing Accessible, Non-Destructive Fixes

Change only the layout cause. Preserve the widget's content, visual order, and behavior at normal sizes while ensuring the UI remains legible and reachable under narrow viewports, landscape mode, open keyboards, and large system text scales.

Apply these default patterns:

- **Text beside other widgets in a `Row`:** Wrap the `Text` (or the `Column` containing it) in `Expanded` or `Flexible` so it wraps across lines. Add `maxLines` with `TextOverflow.ellipsis` only when truncation is acceptable (for example, a title displayed in full elsewhere).
- **Rows of non-shrinkable controls (buttons, chips, badges):** Replace `Row` with `Wrap` so items flow onto the next line when horizontal space runs out. Use `OverflowBar` for dialog action buttons so they stack vertically on overflow.
- **Content taller than remaining space (forms, dialogs, bottom sheets, landscape views, screens with an open keyboard):** Wrap the body in `SingleChildScrollView` or `ListView`. For `AlertDialog`, set `scrollable: true`. Keep `Scaffold.resizeToAvoidBottomInset` at its default (`true`) so the body shrinks above the on-screen keyboard.
- **Fixed heights or widths around text:** Replace rigid `SizedBox(height: ...)` or `Container(height: ...)` wrappers with `ConstrainedBox(constraints: BoxConstraints(minHeight: ...))` or `Padding` so the box expands as text scales up.

**Do not hide layout bugs:**
- Do not clamp or override the system text scale (`MediaQuery.textScalerOf` / `textScaleFactor`).
- Do not shrink body text with `FittedBox`.
- Do not clip overflowing content (`ClipRect`, `OverflowBox`) to suppress warnings.
- Do not remove content to make it fit.

## Auditing Every Surface with a Layout Sweep

A reported overflow is rarely isolated. Treat reports like "some views overflow" as a request to audit the entire app, not to patch only the first failing screen.

### 1. Enumerate Every Surface

Read the app's routing/navigation configuration and search for every `showDialog`, `showModalBottomSheet`, `showMenu`, `showSnackBar`, and banner call. List:
- Every route and tab.
- Transient surfaces: dialogs, bottom sheets, menus, snackbars, and banners.
- Alternate states: loading, empty, and error views.
- Multi-step flow endpoints (for example, a confirmation dialog at the end of a checkout or settings flow).

### 2. Stress-Test Space-Reducing Conditions

Test each surface under conditions that remove layout space:
- Narrow viewport: `320` logical pixels wide (WCAG reflow minimum).
- Landscape orientation.
- Large system text scales: `2.0x` (Android maximum) and `3.1x` (largest iOS accessibility size).
- Open on-screen keyboard (`viewInsets.bottom`).
- Combinations of the above, populated with realistic long content (long names, large numbers, longer translations).

### 3. Automate Using the Layout Sweep Helper

Read [assets/layout_sweep.dart](assets/layout_sweep.dart) before writing sweep tests, and copy it into the project's `test/` directory rather than rewriting it from scratch.

How `sweepLayout` works (adapt `defaultLayoutScenarios` if the app targets additional sizes):
- Sets `tester.view.devicePixelRatio = 1.0`, `tester.view.physicalSize`, `tester.view.viewInsets` (keyboard height), and `tester.platformDispatcher.textScaleFactorTestValue` for each `LayoutScenario`.
- Captures every layout error via `FlutterError.onError` instead of failing on the first exception so one overflow does not mask subsequent ones.
- Unmounts the widget tree (`SizedBox.shrink()`) between scenarios and resets `FlutterError.onError`, `tester.view`, and `tester.platformDispatcher` in `addTearDown`.
- Formats each failure as `[scenario] summary (Widget:file:///path:line:column)`.

### 4. Run Tests and Triage Failures

- Run `flutter test` in the foreground with a per-test timeout so hung animations or pumps never stall the suite:
  ```bash
  flutter test --timeout 30s test/layout_sweep_test.dart
  ```
- Group reported failure lines by **widget source location** (`file:line:column`). A single misconfigured widget typically fails across multiple scenarios; fixing the root widget resolves all grouped entries at once.

## Inspecting Live Failures with the Dart MCP Server

Use the widget-test sweep for app-wide coverage and the Dart MCP server to diagnose a single failure in a running app.

**If the Dart MCP server is available:**
1. Launch the app in debug mode with `--print-dtd`:
   ```bash
   flutter run --print-dtd
   ```
   *(If using `-d web-server`, open the printed URL in a browser first so DTD registers.)*
2. Connect using the `dtd` tool: call `listDtdUris`, then `connect` with the DTD `wsUri` (not the VM Service URI). Call `listConnectedApps` to inspect connected apps; if more than one app is connected, pass `appUri` on every subsequent tool call.
3. Navigate to the failing surface and call `get_runtime_errors` to read the reported layout errors.
4. Call `widget_inspector` (`get_widget_tree` with `summaryOnly: true` first, since full trees are large) to inspect the failing widget's parent chain, `constraints`, and `size`.
5. Apply the fix, call `hot_reload`, and call `get_runtime_errors` again to verify the error is gone.

**If the Dart MCP server is not available:**
- Rely on `sweepLayout` widget tests and the console output from `flutter run` or `flutter test`, which emit the same error summaries and source locations.

## End-to-End Resolution Workflow

Copy this checklist to track progress through a layout audit and fix cycle:

```markdown
Task Progress:
- [ ] Enumerate all app surfaces (routes, dialogs, sheets, menus, banners, loading/empty/error states)
- [ ] Copy `assets/layout_sweep.dart` into `test/` and write `testWidgets` sweeps covering every surface with realistic long content
- [ ] Run `flutter test --timeout 30s` in the foreground and collect all failures
- [ ] Group failures by widget source location (inspect live constraints with Dart MCP `widget_inspector` if needed)
- [ ] Apply minimal, accessible layout fixes without clamping text scale, shrinking body text, or clipping overflows
- [ ] Re-run the layout sweep -> review remaining errors -> fix until every surface passes
- [ ] Run `flutter analyze` (or `analyze_files` via Dart MCP) and the full existing test suite
- [ ] Keep the layout sweep tests in `test/` as permanent regression guards
```

Iterate tightly on individual fixes with `hot_reload` (when running live) or targeted `flutter test --timeout 30s test/layout_sweep_test.dart` runs until zero layout errors remain across all scenarios.

## Examples

### Layout Sweep Test Usage

Add one `testWidgets` per surface using `sweepLayout` from [assets/layout_sweep.dart](assets/layout_sweep.dart):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/main.dart';

import 'layout_sweep.dart';

void main() {
  testWidgets('checkout confirmation dialog has no layout overflows', (
    tester,
  ) async {
    final failures = await sweepLayout(
      tester,
      pumpScreen: (tester) async {
        await tester.pumpWidget(const MyApp());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Checkout'));
        await tester.pumpAndSettle();
      },
    );

    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
```

### Fixing Unbounded Height (`ListView` in `Column`)

```dart
// Before: throws "Vertical viewport was given unbounded height"
Column(
  children: [
    const Text('Header'),
    ListView(children: items),
  ],
)

// After: constrains ListView to remaining vertical space
Column(
  children: [
    const Text('Header'),
    Expanded(child: ListView(children: items)),
  ],
)
```

### Fixing Horizontal Overflow and Unbounded Width in a `Row`

```dart
// Before: Text/Column overflows Row; TextField throws unbounded width error
Row(
  children: [
    const Icon(Icons.search),
    const TextField(),
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(longTitle), Text(longSubtitle)],
    ),
  ],
)

// After: Expanded constrains both the TextField and the text Column
Row(
  children: [
    const Icon(Icons.search),
    const Expanded(flex: 2, child: TextField()),
    const SizedBox(width: 8),
    Expanded(
      flex: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [Text(longTitle), Text(longSubtitle)],
      ),
    ),
  ],
)
```

### Reflowing Non-Shrinkable Controls and Scrolling Tall Dialogs

```dart
// Dialog with scrollable content and action buttons that stack on narrow screens
AlertDialog(
  scrollable: true,
  title: const Text('Confirm Deletion'),
  content: const Text(
    'This action permanently removes the workspace and all associated records.',
  ),
  actions: [
    OverflowBar(
      alignment: MainAxisAlignment.end,
      spacing: 8,
      overflowSpacing: 8,
      children: [
        TextButton(onPressed: onCancel, child: const Text('Cancel')),
        FilledButton(onPressed: onConfirm, child: const Text('Delete Workspace')),
      ],
    ),
  ],
)
```

For chip or button rows outside dialogs, replace `Row` with `Wrap(spacing: 8, runSpacing: 8, children: [...])` so controls wrap onto additional lines instead of overflowing.
