// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'upload.dart';

// Run against the local Firebase Emulators:
//   firebase emulators:exec --only auth,storage \
//     "flutter test integration_test/upload_emulator_test.dart"
void main() {
  late FirebaseAuth auth;
  late FirebaseStorage storage;
  late FirebaseImageUploader uploader;

  final png = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ]);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'demo-api-key',
        appId: '1:000000000000:web:demo',
        messagingSenderId: '000000000000',
        projectId: 'demo-project',
        storageBucket: 'demo-project.appspot.com',
      ),
    );
    auth = FirebaseAuth.instance;
    storage = FirebaseStorage.instance;
    await auth.useAuthEmulator('localhost', 9099);
    await storage.useStorageEmulator('localhost', 9199);
    uploader = FirebaseImageUploader(storage);
  });

  tearDown(() async {
    await auth.signOut();
  });

  test('uploads and lists an image in the signed-in user folder', () async {
    final credential = await auth.signInAnonymously();
    final uid = credential.user!.uid;
    final path = 'users/$uid/images/photo-1.png';
    addTearDown(() async {
      try {
        await storage.ref(path).delete();
      } on FirebaseException catch (e) {
        if (e.code != 'object-not-found') rethrow;
      }
    });

    final handle = uploader.upload(
      path: path,
      bytes: png,
      contentType: 'image/png',
    );
    final result = await handle.result;
    expect(result, isA<UploadSucceeded>());

    final page = await storage
        .ref('users/$uid/images')
        .list(const ListOptions(maxResults: 10));
    expect(page.items.map((ref) => ref.fullPath), contains(path));
  });

  test('security rules reject writes to another user folder', () async {
    await auth.signInAnonymously();

    final handle = uploader.upload(
      path: 'users/someone-else/images/photo-1.png',
      bytes: png,
      contentType: 'image/png',
    );
    final result = await handle.result;
    expect(
      result,
      isA<UploadFailed>().having((r) => r.code, 'code', 'unauthorized'),
    );
  });
}
