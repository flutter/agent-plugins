// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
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
