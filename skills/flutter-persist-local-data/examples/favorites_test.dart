// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'favorites.dart';

/// A store whose writes can be slowed down or made to fail.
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

  test('every kind of change is saved', () async {
    final first = newController();
    await first.load();
    first.toggle('a');
    first.clear();
    await first.saved;

    final second = newController();
    await second.load();
    expect(second.ids, isEmpty);
  });

  test('unreadable stored data loads as empty', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({'favorites.v1': '{oops'});
    final controller = newController();
    await controller.load();
    expect(controller.ids, isEmpty);
  });

  test('changing before load is a programming error', () {
    expect(() => newController().toggle('a'), throwsStateError);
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
