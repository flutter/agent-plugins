---
name: flutter-build-responsive-layout
description: Use `LayoutBuilder`, `MediaQuery`, or `Expanded/Flexible` to create a layout that adapts to different screen sizes. Use when you need the UI to look good on both mobile and tablet/desktop form factors, or when a layout switches at a width breakpoint and must keep its state.
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:47:57 GMT
---
# Building Adaptive and Responsive Layouts in Flutter

Build Flutter UIs that adapt to available window dimensions across mobile, tablet, foldable, desktop, and web viewports without losing user state during resizes or rotations.

## Contents

- [Scope and Related Skills](#scope-and-related-skills)
- [Measuring Available Space](#measuring-available-space)
- [Managing Constraints and Sizing](#managing-constraints-and-sizing)
- [Handling Orientation, Foldables, and Input](#handling-orientation-foldables-and-input)
- [Preserving State Across Breakpoints](#preserving-state-across-breakpoints)
- [Workflow: Building a State-Preserving Adaptive Layout](#workflow-building-a-state-preserving-adaptive-layout)
- [Examples](#examples)

## Scope and Related Skills

Focus this skill strictly on layout adaptation driven by available window and widget space.

- Use the `flutter-build-platform-adaptive-ui` skill when navigation or controls must also differ by OS platform (Material on Android, Cupertino on iOS).
- Use the `flutter-setup-declarative-routing` skill when tabs require independent navigation stacks.

## Measuring Available Space

Choose the measurement API based on whether layout decisions depend on the entire app window or a local parent container:

- **App window size**: Call `MediaQuery.sizeOf(context)`. Prefer `sizeOf` over `MediaQuery.of(context).size` so the widget only rebuilds when window dimensions change rather than on unrelated `MediaQuery` updates.
- **Local parent constraints**: Use `LayoutBuilder` to read the parent's `BoxConstraints` (`constraints.maxWidth`, `constraints.maxHeight`) and return space-appropriate widget trees for reusable or nested components.

Follow these strict measurement rules:

- **Never branch layouts on hardware type**: Do not check whether the device is a "phone" or "tablet". Flutter apps run in resizable desktop/web windows, split-screen multi-window modes, and picture-in-picture where window size does not match physical screen size.
- **Avoid orientation-based layout switches**: Do not use `MediaQuery.orientationOf(context)` or `OrientationBuilder` near the top of the widget tree to switch app layouts. Orientation does not reliably reflect available width in multi-window or foldable modes.
- **Protect content with `SafeArea`**: Wrap the `Scaffold` body (or specific content that must not be obscured) in `SafeArea` rather than the entire `Scaffold` so `AppBar` can extend under system bars. Nesting `SafeArea` is safe because it strips consumed padding from descendant `MediaQuery` data.

### Adaptive Breakpoints

Use Material 3 window size classes as the default breakpoint standard:

| Width (logical pixels) | Size Class | Default Navigation Chrome | Layout Pattern |
|---|---|---|---|
| `< 600` | Compact | Bottom `NavigationBar` | Single-pane navigation stack |
| `>= 600` | Medium / Expanded | Side `NavigationRail` or fixed sidebar | Two-pane `Row` (sidebar + `Expanded` detail) |

## Managing Constraints and Sizing

Apply Flutter's single-pass layout rule: **Constraints go down. Sizes go up. Parent sets position.**

### Distributing Space with Flex Widgets

Inside `Row`, `Column`, or `Flex`, control child space allocation with `Expanded` and `Flexible`:

- Use `Expanded` to force a child to fill remaining available space along the main axis. `Expanded` is equivalent to `Flexible(fit: FlexFit.tight, flex: 1)`.
- Use `Flexible` when a child may be smaller than its allocated share. Set `flex` to define space ratios (for example, `flex: 2` receives twice the space of `flex: 1`).
- Remember that both `Expanded` and `Flexible` ignore a child's preferred main-axis size when allocating space.

### Preventing Full-Width Stretching on Large Screens

Do not let text blocks, forms, cards, or list tiles stretch across the full width of wide windows:

- **Constrain content width**: Wrap wide content or grids in `ConstrainedBox(constraints: const BoxConstraints(maxWidth: 840), child: ...)` or a `Container` with `constraints` and center it.
- **Convert long lists to responsive grids**: Swap `ListView.builder` for `GridView.builder` to lazily render unknown or large item counts. Use `SliverGridDelegateWithMaxCrossAxisExtent` to cap item width automatically, or compute `crossAxisCount` from `MediaQuery.sizeOf(context)` / `LayoutBuilder` constraints; never hardcode column counts by device type.

### Resolving Common Layout Errors

- **`A RenderFlex overflowed`**: Wrap unconstrained children (such as a `Column` or `Text` inside a `Row`) in `Expanded` or `Flexible`.
- **`Vertical viewport was given unbounded height`**: Wrap `ListView` or `GridView` inside a `Column` with `Expanded`, `Flexible`, or a fixed-height `SizedBox`.
- **`An InputDecorator...cannot have an unbounded width`**: Wrap `TextField` or `TextFormField` inside a `Row` with `Expanded` or `SizedBox`.
- **`LayoutBuilder` not updating on state change**: `LayoutBuilder` skips invoking `builder` when incoming `BoxConstraints` are unchanged. Always call `setState` explicitly when state referenced inside `builder` changes (including inside `Animation` listeners).

## Handling Orientation, Foldables, and Input

- **Do not lock screen orientation**: Avoid calling `SystemChrome.setPreferredOrientations` to restrict the app to portrait. Orientation locking harms accessibility, violates Android large-format tier requirements (which mandate both portrait and landscape support), and causes letterboxing (centered app surrounded by black bars) when unfolding foldable devices.
- **Foldable fallback if orientation is locked**: In compatibility/letterboxed mode, `MediaQuery` never receives the unfolded screen size. If orientation locking is unavoidable, read physical display metrics via the `Display` API instead:
  ```dart
  import 'dart:ui' as ui;

  // Inside State:
  ui.FlutterView? _view;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _view = View.maybeOf(context);
  }

  void _checkDisplay() {
    final ui.Display? display = _view?.display;
    // Use display?.size and display?.devicePixelRatio
  }
  ```
- **Support multi-modal input**: Design touch interactions first, then layer pointer and keyboard accelerators. Use Material 3 controls for built-in hover, focus, mouse, trackpad, stylus, and keyboard shortcut support, and ensure custom widgets expose focus and keyboard navigation.

## Preserving State Across Breakpoints

Follow the **Abstract → Measure → Branch** sequence so resizing, rotating, or folding never resets user progress:

1. **Abstract**: Extract data shared across layouts (such as navigation destinations with icon and label, or selected item IDs) into shared models.
2. **Measure**: Read `MediaQuery.sizeOf(context).width` (for top-level app chrome) or `LayoutBuilder` `constraints.maxWidth` (for local subtrees).
3. **Branch**: Switch **only the surrounding chrome** at the breakpoint (for example, `NavigationBar` below `600` logical pixels vs. `NavigationRail` at `>= 600`).

### Preventing State Loss During Tree Changes

Flutter destroys and recreates a widget's `State` whenever the widget moves to a different position or parent in the widget tree.

- **Build content once**: Do not instantiate separate content widget trees inside the narrow and wide branches. Construct the content widget once and pass it into whichever chrome layout is active.
- **Reparent with a long-lived `GlobalKey`**: When the content widget's parent changes across a breakpoint (e.g., direct `Scaffold.body` in compact mode vs. inside `Row > Expanded` in medium/expanded mode), attach a `GlobalKey` so Flutter moves the existing `Element` and preserves its `State` in the same frame.
  - Own the `GlobalKey` as a `final` field on a `State` object (or initialize it in `initState`). Never create a `GlobalKey` inside `build()`.
  - Never mount two widgets with the same `GlobalKey` simultaneously.
- **Restore scroll offsets with `PageStorageKey`**: On scrollables (`ListView`, `GridView`, `SingleChildScrollView`) that may be rebuilt or switched out, assign a stable `const PageStorageKey<String>('unique_id')` so Flutter persists and restores scroll position automatically.

## Workflow: Building a State-Preserving Adaptive Layout

Copy this checklist to track progress:

```text
Task Progress:
- [ ] 1. Abstract shared navigation/layout data and hoist selection state
- [ ] 2. Build shared content once with a long-lived GlobalKey and PageStorageKey on scrollables
- [ ] 3. Measure available width with MediaQuery.sizeOf or LayoutBuilder (breakpoint: 600px)
- [ ] 4. Branch only surrounding chrome (NavigationBar vs NavigationRail / single vs side-by-side)
- [ ] 5. Constrain wide content (ConstrainedBox / GridView.builder) and wrap content in SafeArea
- [ ] 6. Write and run a widget test resizing across the breakpoint to verify state preservation
```

1. **Abstract shared data**: Define destination models (icon, label) and lift shared selection state (such as `selectedIndex` or `selectedItemId`) to the adaptive parent `StatefulWidget`.
2. **Isolate stateful content**: Declare a `final GlobalKey _contentKey = GlobalKey();` on the `State` class. Build the active content widget once using `_contentKey` and attach `const PageStorageKey<String>(...)` to scrollable lists inside it.
3. **Measure space**:
   - If switching top-level app navigation chrome, read `final width = MediaQuery.sizeOf(context).width;`.
   - If adapting a nested component to its parent container, wrap it in `LayoutBuilder` and read `constraints.maxWidth`.
4. **Branch chrome only**:
   - If `width < 600`: Render `Scaffold(body: SafeArea(child: content), bottomNavigationBar: NavigationBar(...))`.
   - If `width >= 600`: Render `Scaffold(body: SafeArea(child: Row(children: [NavigationRail(...), const VerticalDivider(width: 1), Expanded(child: content)])))`.
5. **Constrain large-screen content**: Ensure wide bodies use `ConstrainedBox(constraints: const BoxConstraints(maxWidth: 840))` or `GridView.builder` with `SliverGridDelegateWithMaxCrossAxisExtent` so UI elements do not stretch edge-to-edge.
6. **Verify and iterate (feedback loop)**:
   - Write a widget test that interacts with the UI (selects a tab/destination or mutates content state), resizes `tester.view.physicalSize` across `600` logical pixels, pumps, and asserts that both the navigation chrome switched and the content state remained intact.
   - Run `flutter test`. If state resets or layout overflows occur, inspect whether the content widget was duplicated across branches, whether the `GlobalKey` was recreated in `build()`, or whether a `Row`/`Column` child lacks `Expanded`/`Flexible`, fix the issue, and re-run `flutter test` until green.

## Examples

### Adaptive Navigation Chrome with Preserved Content State

Switches between `NavigationBar` (`< 600px`) and `NavigationRail` (`>= 600px`) while reparenting the same stateful content subtree via a `GlobalKey` and preserving list scroll position with `PageStorageKey`.

```dart
import 'package:material_ui/material_ui.dart';

class Destination {
  const Destination(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _destinations = [
  Destination('Inbox', Icons.inbox),
  Destination('Drafts', Icons.drafts),
  Destination('Settings', Icons.settings),
];

class AdaptiveShell extends StatefulWidget {
  const AdaptiveShell({super.key});

  @override
  State<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends State<AdaptiveShell> {
  static const double _mediumBreakpoint = 600;

  // One long-lived key per destination so resizing preserves state without
  // sharing it across tabs.
  final List<GlobalKey> _contentKeys = List.generate(
    _destinations.length,
    (_) => GlobalKey(),
  );
  int _selectedIndex = 0;

  void _onDestinationSelected(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final bool isWide = MediaQuery.sizeOf(context).width >= _mediumBreakpoint;

    // Build content once so Flutter reparents it instead of recreating State.
    final Widget content = _DestinationContent(
      key: _contentKeys[_selectedIndex],
      selectedIndex: _selectedIndex,
    );

    if (isWide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: _selectedIndex,
                onDestinationSelected: _onDestinationSelected,
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final d in _destinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      label: Text(d.label),
                    ),
                ],
              ),
              const VerticalDivider(thickness: 1, width: 1),
              Expanded(child: content),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(child: content),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _onDestinationSelected,
        destinations: [
          for (final d in _destinations)
            NavigationDestination(icon: Icon(d.icon), label: d.label),
        ],
      ),
    );
  }
}

class _DestinationContent extends StatefulWidget {
  const _DestinationContent({super.key, required this.selectedIndex});
  final int selectedIndex;

  @override
  State<_DestinationContent> createState() => _DestinationContentState();
}

class _DestinationContentState extends State<_DestinationContent> {
  int _counter = 0;

  @override
  Widget build(BuildContext context) {
    final label = _destinations[widget.selectedIndex].label;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('$label (taps: $_counter)'),
                  FilledButton(
                    onPressed: () => setState(() => _counter++),
                    child: const Text('Increment'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.builder(
                key: PageStorageKey<String>('grid_${widget.selectedIndex}'),
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 280,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 3,
                ),
                itemCount: 50,
                itemBuilder: (context, index) => Card(
                  child: Center(child: Text('$label item $index')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

### Local Side-by-Side Split Layout with `LayoutBuilder`

Use `LayoutBuilder` when a component must adapt to its parent's constraints rather than the full window.

```dart
class MasterDetailPane extends StatelessWidget {
  const MasterDetailPane({
    super.key,
    required this.sidebar,
    required this.detail,
  });

  final Widget sidebar;
  final Widget detail;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            children: [
              SizedBox(width: 320, child: sidebar),
              const VerticalDivider(width: 1),
              Expanded(child: detail),
            ],
          );
        }
        return sidebar;
      },
    );
  }
}
```

### Widget Test Verifying State Preservation Across a Breakpoint

```dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('preserves destination and content state across 600px breakpoint',
      (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: AdaptiveShell()));

    // Compact layout shows NavigationBar.
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    // Navigate to Drafts and mutate content state.
    await tester.tap(find.text('Drafts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Increment'));
    await tester.pump();
    expect(find.text('Drafts (taps: 1)'), findsOneWidget);

    // Resize across the 600px breakpoint.
    tester.view.physicalSize = const Size(800, 800);
    await tester.pumpAndSettle();

    // Chrome switches to NavigationRail while page and state remain intact.
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Drafts (taps: 1)'), findsOneWidget);
  });
}
```
