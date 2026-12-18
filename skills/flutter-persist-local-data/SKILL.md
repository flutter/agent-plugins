---
name: flutter-persist-local-data
description: Saves simple app state on the device with `shared_preferences` and restores it at startup, so that settings, drafts, or a small list survive a restart. Use when asked to remember, persist, save, or restore app state locally, or when migrating away from the legacy `SharedPreferences.getInstance()` API.
metadata:
  model: models/gemini-4-neon
  last_modified: Tue, 15 Dec 2026 17:34:39 GMT
---
# Persisting Local Data in Flutter

## Contents
- [Choosing Storage and API](#choosing-storage-and-api)
- [Designing the Store and Controller](#designing-the-store-and-controller)
- [Implementation Workflow](#implementation-workflow)
- [Testing Persistence](#testing-persistence)
- [Examples](#examples)

## Choosing Storage and API

### Verify That Key-Value Storage Fits the Data
- Use `shared_preferences` only for settings and small, non-critical pieces of state. Supported types are `int`, `double`, `bool`, `String`, and `List<String>`.
- Do not store critical data in `shared_preferences`: writes are asynchronous and are not guaranteed to reach disk after returning.
- Store large or relational data in a local database (`sqflite`, `drift`), files, or a cloud database (Cloud Firestore, Firebase SQL Connect) instead.
- Never store secrets (auth tokens, API keys, passwords) in `shared_preferences`. Use platform secure storage (see the `flutter-store-secrets-securely` skill).
- Add the package with `flutter pub add shared_preferences`.

### Select the Current API
`SharedPreferences.getInstance()` is a legacy API slated for deprecation. Use `SharedPreferencesAsync` or `SharedPreferencesWithCache` (available since `shared_preferences` 2.3.0) for all new code:

- **Default to `SharedPreferencesAsync`** when the app loads values once into its own in-memory state. Every call hits the platform directly, avoiding stale caches across isolates, background engines, or native code.
- **Use `SharedPreferencesWithCache`** only when many places require synchronous reads. Always pass an `allowList` of the app's keys so unapproved keys cannot be accessed or cleared:
  ```dart
  final prefs = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(
      allowList: {'theme_mode.v1', 'locale.v1'},
    ),
  );
  ```

### Handle Existing Legacy Apps
- **If keeping the legacy API in an existing app:** Continue using `SharedPreferences.getInstance()` until you migrate; do not mix legacy and async APIs for the same keys.
- **If migrating an existing app to `SharedPreferencesAsync` or `SharedPreferencesWithCache`:** Run `migrateLegacySharedPreferencesToSharedPreferencesAsyncIfNecessary` once at startup before reading with the new API. The legacy API prefixes keys with `flutter.` and uses Android `SharedPreferences` instead of DataStore, so the new APIs cannot see old values without migration. The utility copies values without deleting the originals and is safe to call on every launch as long as `migrationCompletedKey` is preserved:
  ```dart
  import 'package:shared_preferences/shared_preferences.dart';
  import 'package:shared_preferences/util/legacy_to_async_migration_util.dart';

  const options = SharedPreferencesOptions();
  final legacyPrefs = await SharedPreferences.getInstance();
  await migrateLegacySharedPreferencesToSharedPreferencesAsyncIfNecessary(
    legacySharedPreferencesInstance: legacyPrefs,
    sharedPreferencesAsyncOptions: options,
    migrationCompletedKey: 'migrationCompleted',
  );
  ```

## Designing the Store and Controller

### Isolate Storage Behind One Store Class
- Place all preference keys, serialization formats, and plugin calls inside a single store (service) class. Controllers and widgets depend on the store, never on `shared_preferences`.
- For anything more complex than a single boolean flag, store one JSON string under a versioned key (for example `favorites.v1`) and validate its decoded shape on read.
- Tolerate missing, malformed, or outdated data and return a safe default. Typed getters throw `TypeError` when the stored value has a different type, and `jsonDecode` throws `FormatException`.

### Restore Before the First Frame
- In `main()`, call `WidgetsFlutterBinding.ensureInitialized()`, `await` the controller's `load()`, and only then call `runApp(...)`. This prevents the first frame from rendering defaults and jumping to restored state.
- If startup loading can be slow, render an explicit loading state rather than displaying defaults as if they were saved data.
- Guard mutations so nothing writes to storage before the first `load()` completes; an early save overwrites persisted data with defaults.
- If reading fails with an `Exception`, fall back to defaults rather than blocking app startup.

### Save on Every Change
- Route every mutation of persisted state (add, toggle, remove, clear, reorder, undo) through one private method (such as `_changed()`) that notifies listeners and schedules a save.
- Save immediately when state changes. Do not wait for `dispose()` or app backgrounding; the OS can terminate the process without invoking either.
- When a `StatefulWidget` subscribes with `addListener`, register a named method tear-off (`controller.addListener(_onChanged)`) and remove it in `dispose()` (`controller.removeListener(_onChanged)`), or use `ListenableBuilder`. Never pass an anonymous closure to `addListener`: it cannot be removed and leaks the callback.

### Serialize Writes and Handle Failures
- Chain asynchronous saves on a `Future<void>` queue so only one write runs at a time and each writes the latest in-memory snapshot. Unchained concurrent writes have no ordering guarantee and can persist an older snapshot last.
- Catch `Exception` around writes (platform failures surface as `PlatformException`) and expose a failure flag so the UI can inform the user. Retain the in-memory state so the next successful write recovers. Do not catch `Error`.

## Implementation Workflow

Copy this checklist to track progress when adding or updating local persistence:

```markdown
Task Progress:
- [ ] Confirm data is small, non-critical, and non-secret
- [ ] Add `shared_preferences` (and dev dependency `shared_preferences_platform_interface`)
- [ ] Choose API (`SharedPreferencesAsync` default, or `SharedPreferencesWithCache` with `allowList`); add startup migration if upgrading a legacy app
- [ ] Implement the Store class with versioned key(s) and defensive parsing
- [ ] Implement the ChangeNotifier Controller with load guard, single mutation funnel, serialized save chain, and failure state
- [ ] Restore state in `main()` before `runApp()` (or render an explicit loading state)
- [ ] Wire UI with `ListenableBuilder` or named `addListener`/`removeListener` tear-offs
- [ ] Write unit tests using `InMemorySharedPreferencesAsync` and a fake/subclassed store
- [ ] Run `flutter analyze` and `flutter test`; fix any errors and re-run
```

### Validation Loop
1. Run `flutter analyze` and fix any lints or type errors.
2. Run `flutter test` and verify all persistence tests pass.
3. If any test fails or an analyzer issue appears, fix the implementation and re-run both commands until clean.

## Testing Persistence

- Add `shared_preferences_platform_interface` as a dev dependency:
  ```bash
  flutter pub add --dev shared_preferences_platform_interface
  ```
- In `setUp()`, install the in-memory platform before instantiating `SharedPreferencesAsync` or calling `SharedPreferencesWithCache.create`:
  ```dart
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  // Or seed initial values:
  // InMemorySharedPreferencesAsync.withData({'favorites.v1': '["a"]'});
  ```
- Do not use `SharedPreferences.setMockInitialValues`; it only affects the legacy `SharedPreferences` API.
- Cover these cases in unit tests:
  1. **Restart persistence:** Mutate state, `await controller.saved`, construct a new controller backed by the same storage, call `load()`, and assert the state matches.
  2. **All mutation paths:** Exercise every mutation method (e.g., `toggle`, `clear`) to ensure none bypasses saving.
  3. **Malformed data:** Seed invalid JSON or wrong types via `.withData({...})` and assert `load()` falls back to defaults.
  4. **Pre-load guard:** Assert mutating before `load()` throws `StateError`.
  5. **Slow and failing writes:** Subclass or fake the store class (because `InMemorySharedPreferencesAsync` never fails) to verify serialized write ordering with a `Completer` gate and recovery after a `PlatformException`.

## Examples

### Store, Controller, and Startup
Read the complete, tested implementation in [examples/favorites.dart](examples/favorites.dart) when implementing a new store and controller from scratch.

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads and writes the saved favorites. The only class that knows the
/// storage key and format.
class FavoritesStore {
  FavoritesStore(this._prefs);

  static const _key = 'favorites.v1';

  final SharedPreferencesAsync _prefs;

  /// Returns the saved ids, or an empty set when nothing usable is stored.
  Future<Set<String>> load() async {
    final raw = await _prefs.getString(_key);
    if (raw == null) return {};
    try {
      return switch (jsonDecode(raw)) {
        final List<Object?> ids => ids.whereType<String>().toSet(),
        _ => {},
      };
    } on FormatException {
      return {};
    }
  }

  Future<void> save(Set<String> ids) =>
      _prefs.setString(_key, jsonEncode(ids.toList()));
}

/// Holds the favorites in memory and keeps storage in step with them.
class FavoritesController extends ChangeNotifier {
  FavoritesController(this._store);

  final FavoritesStore _store;
  final Set<String> _ids = {};
  bool _loaded = false;
  bool _saveFailed = false;
  bool _disposed = false;
  Future<void> _lastSave = Future.value();

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Set<String> get ids => Set.unmodifiable(_ids);

  /// True when the most recent save failed, so the UI can say so.
  bool get saveFailed => _saveFailed;

  /// Completes when every change made so far has been written.
  Future<void> get saved => _lastSave;

  /// Call once, before the first frame and before any change.
  Future<void> load() async {
    try {
      _ids.addAll(await _store.load());
    } on Exception {
      // Storage is unreadable. Start empty rather than block the app.
    }
    if (_disposed) return;
    _loaded = true;
    notifyListeners();
  }

  void toggle(String id) {
    if (!_ids.remove(id)) _ids.add(id);
    _changed();
  }

  void clear() {
    _ids.clear();
    _changed();
  }

  /// Every mutation ends here, so none can forget to save.
  void _changed() {
    if (!_loaded) {
      throw StateError('Call load() before changing favorites.');
    }
    notifyListeners();
    // Saves run one after another. Each writes the state at the time it
    // runs, so the last write always holds the latest state.
    _lastSave = _lastSave.then((_) => _save());
  }

  Future<void> _save() async {
    var failed = false;
    try {
      await _store.save(Set.of(_ids));
    } on Exception {
      failed = true;
    }
    if (_disposed) return;
    if (failed != _saveFailed) {
      _saveFailed = failed;
      notifyListeners();
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = FavoritesController(
    FavoritesStore(SharedPreferencesAsync()),
  );
  await controller.load();
  runApp(FavoritesApp(controller: controller));
}
```

### Unit Tests
Read the full test suite in [examples/favorites_test.dart](examples/favorites_test.dart) for all edge cases, including `clear()` persistence and the pre-load `StateError` check.

```dart
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'favorites.dart';

class _ControlledStore extends FavoritesStore {
  _ControlledStore() : super(SharedPreferencesAsync());

  final written = <Set<String>>[];
  Completer<void>? gate;
  bool failWrites = false;

  @override
  Future<void> save(Set<String> ids) async {
    await gate?.future;
    if (failWrites) throw PlatformException(code: 'io');
    written.add(ids);
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  FavoritesController newController() =>
      FavoritesController(FavoritesStore(SharedPreferencesAsync()));

  test('state survives a restart', () async {
    final first = newController();
    await first.load();
    first.toggle('a');
    first.toggle('b');
    first.toggle('a');
    await first.saved;

    final second = newController();
    await second.load();
    expect(second.ids, {'b'});
  });

  test('unreadable stored data loads as empty', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({'favorites.v1': '{oops'});
    final controller = newController();
    await controller.load();
    expect(controller.ids, isEmpty);
  });

  test('slow writes finish in order with the latest state last', () async {
    final store = _ControlledStore()..gate = Completer<void>();
    final controller = FavoritesController(store);
    await controller.load();
    controller.toggle('a');
    controller.toggle('b');
    store.gate!.complete();
    await controller.saved;
    expect(store.written.last, {'a', 'b'});
  });

  test('a failed save is reported and the next one can recover', () async {
    final store = _ControlledStore()..failWrites = true;
    final controller = FavoritesController(store);
    await controller.load();
    controller.toggle('a');
    await controller.saved;
    expect(controller.saveFailed, isTrue);
    expect(controller.ids, {'a'});

    store.failWrites = false;
    controller.toggle('b');
    await controller.saved;
    expect(controller.saveFailed, isFalse);
  });
}
```
