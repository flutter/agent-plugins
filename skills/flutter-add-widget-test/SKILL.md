---
name: flutter-add-widget-test
description: Implement a component-level test using `WidgetTester` to verify UI rendering and user interactions (tapping, scrolling, entering text). Use when validating that a specific widget displays correct data and responds to events as expected.
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:47:59 GMT
---
# Testing Flutter Widgets

## Contents

- [Test Harness and Setup](#test-harness-and-setup)
- [Choosing Resilient Finders](#choosing-resilient-finders)
- [Interactions, Pumping, and Assertions](#interactions-pumping-and-assertions)
- [State Coverage and Failure Verification](#state-coverage-and-failure-verification)
- [Widget Testing Workflow](#widget-testing-workflow)
- [Examples](#examples)

## Test Harness and Setup

1. Ensure `flutter_test` is declared under `dev_dependencies` in `pubspec.yaml`:

```yaml
dev_dependencies:
  flutter_test:
    sdk: flutter
```

2. Place test files in `test/` with the `_test.dart` suffix, mirroring `lib/`.
3. Define tests with `testWidgets(description, (tester) async { ... })` from `package:flutter_test/flutter_test.dart`, and group related cases with `group()`.

### Pump Widgets the Way the App Builds Them

Do not instantiate `MaterialApp` inside individual screen or component widgets. Build a shared test helper (for example, `pumpApp` in `test/helpers/pump_app.dart`) that wraps the widget under test with the app's own `MaterialApp`, theme, localization delegates, router, and state providers:

- Configure viewport size and pixel ratio explicitly when testing responsive layouts or orientation, and always reset them in `addTearDown`:

```dart
tester.view.physicalSize = const Size(600, 800);
tester.view.devicePixelRatio = 1.0;
addTearDown(() {
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
});
```

- Inject fake repositories, storage, and clocks through constructor parameters or provider overrides in the helper so tests control every state deterministically.
- If a widget invokes a platform channel, register a mock handler through `tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, handler)` and clear it in `addTearDown`.

## Choosing Resilient Finders

Identify widgets by what they represent to the user, not by where they sit in the widget tree.

### Finder Priority Order

1. **User-perceived handles (preferred):**
   - `find.text('Save')` or `find.textContaining('Total')`
   - `find.widgetWithText(ElevatedButton, 'Save')`
   - `find.byTooltip('Add item')`
   - `find.bySemanticsLabel('Remove item')` (supports `RegExp` when Flutter merges semantics labels)
2. **App-assigned keys:**
   - `find.byKey(AppKeys.todoInput)`: share key constants between app code and tests instead of duplicating raw strings.
3. **Widget type or icon (last resort):**
   - Use `find.byType(...)` or `find.byIcon(...)` only when the screen can never render a second matching widget. Interaction methods (`tap`, `enterText`, `drag`) fail unless the `Finder` matches **exactly one** widget.

### Scoping and Repeated UI

- **Repeated items (list rows, cards, per-item actions):** Locate the target row by its unique content first, then query inside it with `find.descendant`:

```dart
final row = find.widgetWithText(ListTile, 'Buy milk');
final addButton = find.descendant(of: row, matching: find.byTooltip('Increment'));
```

  Use `find.ancestor(of: child, matching: container)` to walk from a unique child up to its enclosing widget, or assign deterministic item-ID keys such as `ValueKey('cart-item-${item.id}')`.
- **Overlays, dialogs, sheets, and pushed routes:** A dialog, bottom sheet, or pushed route does not remove the underlying page from the widget tree. Scope finders to the active surface:

```dart
final confirmRemove = find.descendant(
  of: find.byType(AlertDialog),
  matching: find.text('Remove'),
);
```

- **Never select by position:** Do not use `.first`, `.last`, or `.at(index)`. Positional selectors break or silently act on the wrong widget when item order or layout changes. Narrow the `Finder` instead.
- **Missing stable handles:** If a widget has no reliable handle, add one in the app: prefer a `tooltip` or `Semantics` label when it also improves accessibility, or add a shared `Key` constant. Do not pollute semantics labels with test-only strings that degrade screen readers.

## Interactions, Pumping, and Assertions

### Simulating User Input

- **Text entry:** `await tester.enterText(finder, 'value');`
- **Tapping:** `await tester.tap(finder);` (set `warnIfMissed: false` only when intentionally testing that a disabled or obscured widget ignores taps)
- **Dragging / swipe-to-dismiss:** `await tester.drag(finder, const Offset(500, 0));`
- **Scrolling lists:** Use `scrollUntilVisible` instead of fixed pixel offsets, because item heights vary across layouts and text scales:

```dart
await tester.scrollUntilVisible(
  find.byKey(const ValueKey('item-50')),
  500.0,
  scrollable: find.descendant(
    of: find.byKey(AppKeys.itemList),
    matching: find.byType(Scrollable),
  ),
);
```

### Rebuilding the Widget Tree

Flutter does not automatically schedule frames after state changes in tests. Choose the rebuild method based on what the interaction triggers:

- **If the change is synchronous (`setState`, immediate notifier update):** Call `await tester.pump()`.
- **If advancing a timer, debounce, or animation by a specific step:** Call `await tester.pump()` once with no duration to start the ticker, then `await tester.pump(const Duration(milliseconds: 300))`.
- **If waiting for finite animations or route transitions to finish:** Call `await tester.pumpAndSettle()`.
- **If the screen displays an infinite animation (such as `CircularProgressIndicator`):** Do not call `pumpAndSettle()`, because it will time out. Use `await tester.pump()` or `await tester.pump(duration)` instead.

### Assertions and Matchers

- Assert **exact widget counts** whenever the count matters:
  - `findsOneWidget`: exactly 1 match
  - `findsNWidgets(n)`: exactly `n` matches
  - `findsNothing`: 0 matches
  - Avoid `findsWidgets` (1 or more) when duplicates would indicate a bug.
- Assert **user-visible outcomes**: specific rendered text, updated values, enabled/disabled button state (`tester.widget<ElevatedButton>(finder).onPressed`), or visual snapshots via `matchesGoldenFile('goldens/my_widget.png')`. Do not stop at verifying that no exception was thrown.

## State Coverage and Failure Verification

Test every state a user can encounter, not just the happy path:

1. **Loading state:** Hold a `Completer` in a fake repository so the widget remains in its loading state while you assert the indicator and disabled actions.
2. **Empty state:** Return an empty collection from the fake and assert the empty-state message and call-to-action.
3. **Error state and retry path:** Configure the fake to fail first, assert the user-visible error message, tap the retry control, configure the fake to succeed, and assert the recovered UI.
4. **Success and interaction states:** Verify creation, mutation, deletion, validation errors, and confirmation dialogs.

### Prove Every Test Can Fail

After a new test passes, confirm it actually guards the intended behavior:
- Temporarily break the target production behavior (for example, skip `setState`, omit an error banner, or disable the retry callback).
- Run `flutter test` and verify the test fails for the expected reason.
- Revert the temporary break and re-run `flutter test` to confirm green.

## Widget Testing Workflow

Copy this checklist to track progress on each widget test suite:

```
Task Progress:
- [ ] Verify `flutter_test` is in `dev_dependencies`
- [ ] Create or reuse shared `pumpApp` harness (theme, l10n, router, providers)
- [ ] Create fakes for network, storage, clock, or platform channels
- [ ] Write `testWidgets` cases covering loading, empty, error + retry, and success/interaction states
- [ ] Audit all finders (no bare `byType`/`byIcon` on ambiguous widgets, no `.first`/`.last`/`.at()`, scoped to active surface)
- [ ] Run `flutter test <path_to_test>` -> review failures -> fix
- [ ] Prove tests fail when production behavior is broken, then restore and re-run
```

Run a single test file or group from the project root:

```bash
flutter test test/widget_test.dart
flutter test --plain-name "TodoScreen"
```

## Examples

### Shared App Harness and Resilient Interaction Test

The widget under test does not build its own `MaterialApp`. Shared keys, tooltips, and scoped finders replace fragile bare `find.byType` calls:

```dart
// lib/todo_screen.dart
import 'package:material_ui/material_ui.dart';

abstract final class TodoKeys {
  static const inputField = ValueKey('todo-input');
  static ValueKey<String> itemRow(String id) => ValueKey('todo-row-$id');
}

class TodoItem {
  const TodoItem({required this.id, required this.title});
  final String id;
  final String title;
}

class TodoScreen extends StatefulWidget {
  const TodoScreen({super.key, this.initialItems = const []});
  final List<TodoItem> initialItems;

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> {
  late final List<TodoItem> _todos = List.of(widget.initialItems);
  final _controller = TextEditingController();
  int _nextId = 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _addTodo() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _todos.add(TodoItem(id: 'new-${_nextId++}', title: text));
      _controller.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Todo List')),
      body: Column(
        children: [
          TextField(
            key: TodoKeys.inputField,
            controller: _controller,
            decoration: const InputDecoration(labelText: 'New todo'),
          ),
          Expanded(
            child: _todos.isEmpty
                ? const Center(child: Text('No todos yet'))
                : ListView.builder(
                    itemCount: _todos.length,
                    itemBuilder: (context, index) {
                      final todo = _todos[index];
                      return Dismissible(
                        key: TodoKeys.itemRow(todo.id),
                        onDismissed: (_) => setState(() => _todos.removeAt(index)),
                        child: ListTile(title: Text(todo.title)),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add todo',
        onPressed: _addTodo,
        child: const Icon(Icons.add),
      ),
    );
  }
}
```

```dart
// test/helpers/pump_app.dart
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

extension PumpApp on WidgetTester {
  Future<void> pumpApp(Widget widget) async {
    await pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: widget,
      ),
    );
  }
}
```

```dart
// test/todo_screen_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/todo_screen.dart';
import 'helpers/pump_app.dart';

void main() {
  group('TodoScreen', () {
    testWidgets('shows empty state, adds a todo, and dismisses it', (tester) async {
      await tester.pumpApp(const TodoScreen());

      // Verify empty state.
      expect(find.text('No todos yet'), findsOneWidget);

      // Enter text using a shared Key and tap via tooltip (not bare byType).
      await tester.enterText(find.byKey(TodoKeys.inputField), 'Buy milk');
      await tester.tap(find.byTooltip('Add todo'));
      await tester.pump();

      // Verify user-visible outcome with exact counts.
      expect(find.text('No todos yet'), findsNothing);
      expect(find.text('Buy milk'), findsOneWidget);

      // Target the specific row by its item-ID key, then swipe to dismiss.
      final row = find.byKey(TodoKeys.itemRow('new-1'));
      await tester.drag(row, const Offset(500, 0));
      await tester.pumpAndSettle();

      expect(find.text('Buy milk'), findsNothing);
      expect(find.text('No todos yet'), findsOneWidget);
    });
  });
}
```

### Testing Async States, Retry Paths, and Scoped Dialogs

Inject a controllable fake to verify loading, error, retry, and dialog-scoped confirmation without real I/O:

```dart
testWidgets('covers loading, error, retry, and scoped delete dialog', (tester) async {
  final repo = FakeItemsRepository();
  final firstLoad = Completer<List<Item>>();
  repo.onFetch = () => firstLoad.future;

  await tester.pumpApp(ItemsScreen(repository: repo));

  // Loading state (do not call pumpAndSettle on an active progress indicator).
  expect(find.bySemanticsLabel('Loading items'), findsOneWidget);

  // Error state.
  firstLoad.completeError(Exception('offline'));
  await tester.pump();
  expect(find.text('Could not load items'), findsOneWidget);

  // Retry path -> loaded state.
  repo.onFetch = () async => [const Item(id: '42', name: 'Espresso')];
  await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
  await tester.pumpAndSettle();
  expect(find.text('Espresso'), findsOneWidget);

  // Scoped finder inside a repeated row, then inside the confirmation dialog.
  final row = find.byKey(const ValueKey('item-42'));
  await tester.tap(find.descendant(of: row, matching: find.byTooltip('Remove')));
  await tester.pumpAndSettle();

  final dialogConfirm = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.widgetWithText(TextButton, 'Remove'),
  );
  await tester.tap(dialogConfirm);
  await tester.pumpAndSettle();

  expect(find.text('Espresso'), findsNothing);
});
```
