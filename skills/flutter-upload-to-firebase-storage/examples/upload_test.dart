// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'upload.dart';

class FakeUploadHandle implements UploadHandle {
  final progressController = StreamController<double>();
  final resultCompleter = Completer<UploadResult>();

  @override
  Stream<double> get progress => progressController.stream;

  @override
  Future<UploadResult> get result => resultCompleter.future;

  @override
  Future<void> cancel() async =>
      resultCompleter.complete(const UploadCanceled());
}

class FakeImageUploader implements ImageUploader {
  final handle = FakeUploadHandle();
  String? path;
  String? contentType;

  @override
  UploadHandle upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  }) {
    this.path = path;
    this.contentType = contentType;
    return handle;
  }
}

// The first bytes of each file type.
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
final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46]);
final webp = Uint8List.fromList('RIFF\x00\x00\x00\x00WEBPVP8 '.codeUnits);
final zip = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0, 0, 0, 0]);
final text = Uint8List.fromList('hello there'.codeUnits);

void main() {
  late FakeImageUploader uploader;
  late UploadController controller;

  setUp(() {
    uploader = FakeImageUploader();
    controller = UploadController(uploader);
  });

  Future<void> start(Uint8List bytes) =>
      controller.start(userId: 'u1', uploadId: 'id1', bytes: bytes);

  test('recognises accepted images by content', () {
    expect(acceptedImageType(png), 'image/png');
    expect(acceptedImageType(jpeg), 'image/jpeg');
    expect(acceptedImageType(webp), 'image/webp');
    expect(acceptedImageType(zip), isNull);
    expect(acceptedImageType(text), isNull);
    expect(acceptedImageType(Uint8List(0)), isNull);
  });

  test('a file that is not an image is refused before upload', () async {
    await start(zip);
    expect(
      controller.state,
      isA<UploadRejected>().having(
        (s) => s.reason,
        'reason',
        UploadRejection.notAnImage,
      ),
    );
    expect(uploader.path, isNull);
  });

  test('a file over the size limit is refused before upload', () async {
    final big = Uint8List(maxImageBytes + 1)..setAll(0, png);
    await start(big);
    expect(
      controller.state,
      isA<UploadRejected>().having(
        (s) => s.reason,
        'reason',
        UploadRejection.tooLarge,
      ),
    );
    expect(uploader.path, isNull);
  });

  test('reports progress, then success', () async {
    final states = <UploadState>[];
    controller.addListener(() => states.add(controller.state));

    final done = start(png);
    await pumpEventQueue();
    expect(uploader.path, 'users/u1/images/id1.png');
    expect(uploader.contentType, 'image/png');

    uploader.handle.progressController.add(0.5);
    await pumpEventQueue();
    expect((controller.state as UploadInProgress).fraction, 0.5);

    uploader.handle.resultCompleter.complete(
      const UploadSucceeded('https://x'),
    );
    await done;
    expect((controller.state as UploadFinished).result, isA<UploadSucceeded>());
    expect(states.first, isA<UploadInProgress>());
  });

  test('cancel ends as canceled, not as a failure', () async {
    final done = start(png);
    await pumpEventQueue();
    await controller.cancel();
    await done;
    expect((controller.state as UploadFinished).result, isA<UploadCanceled>());
  });

  test('a failure keeps its error code', () async {
    final done = start(png);
    await pumpEventQueue();
    uploader.handle.resultCompleter.complete(
      const UploadFailed('unauthorized'),
    );
    await done;
    final result = (controller.state as UploadFinished).result;
    expect((result as UploadFailed).code, 'unauthorized');
  });
}
