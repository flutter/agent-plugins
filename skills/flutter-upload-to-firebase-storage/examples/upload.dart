// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:mime/mime.dart';

const maxImageBytes = 5 * 1024 * 1024;

/// Content types the app accepts, with the file extension used in Storage.
const _imageExtensions = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};

enum UploadRejection { tooLarge, notAnImage }

/// The content type of an acceptable image, judged from its first bytes
/// because a file name can say anything. Null when it is not an accepted
/// image.
String? acceptedImageType(Uint8List bytes) {
  // An empty path turns off the lookup by file extension.
  final type = lookupMimeType('', headerBytes: bytes);
  return _imageExtensions.containsKey(type) ? type : null;
}

sealed class UploadResult {
  const UploadResult();
}

final class UploadSucceeded extends UploadResult {
  const UploadSucceeded(this.downloadUrl);

  final String downloadUrl;
}

/// The user stopped the upload. Not an error.
final class UploadCanceled extends UploadResult {
  const UploadCanceled();
}

final class UploadFailed extends UploadResult {
  const UploadFailed(this.code);

  /// The Firebase error code, such as `unauthorized` or `quota-exceeded`.
  final String code;
}

/// One running upload.
abstract interface class UploadHandle {
  /// Fraction sent so far, from 0 to 1.
  Stream<double> get progress;

  /// How the upload ended. Never completes with an error.
  Future<UploadResult> get result;

  Future<void> cancel();
}

/// What the app needs from file storage. Tests use a fake of this.
abstract interface class ImageUploader {
  UploadHandle upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  });
}

class FirebaseImageUploader implements ImageUploader {
  FirebaseImageUploader(this._storage);

  final FirebaseStorage _storage;

  @override
  UploadHandle upload({
    required String path,
    required Uint8List bytes,
    required String contentType,
  }) {
    final task = _storage
        .ref(path)
        // Set the type explicitly so Security Rules can check it.
        .putData(bytes, SettableMetadata(contentType: contentType));
    return _FirebaseUploadHandle(task);
  }
}

class _FirebaseUploadHandle implements UploadHandle {
  _FirebaseUploadHandle(this._task);

  final UploadTask _task;

  @override
  Stream<double> get progress => _task.snapshotEvents
      .where((snapshot) => snapshot.totalBytes > 0)
      .map((snapshot) => snapshot.bytesTransferred / snapshot.totalBytes)
      // Failure and cancel also arrive here as errors. [result] reports
      // them, so they are dropped from the progress stream.
      .handleError((Object _) {}, test: (error) => error is FirebaseException);

  @override
  late final Future<UploadResult> result = _waitForResult();

  Future<UploadResult> _waitForResult() async {
    try {
      final snapshot = await _task;
      return UploadSucceeded(await snapshot.ref.getDownloadURL());
    } on FirebaseException catch (e) {
      // Cancel is reported as an error with this code, not as an event.
      return e.code == 'canceled'
          ? const UploadCanceled()
          : UploadFailed(e.code);
    }
  }

  @override
  Future<void> cancel() => _task.cancel();
}

sealed class UploadState {
  const UploadState();
}

final class UploadIdle extends UploadState {
  const UploadIdle();
}

final class UploadRejected extends UploadState {
  const UploadRejected(this.reason);

  final UploadRejection reason;
}

final class UploadInProgress extends UploadState {
  const UploadInProgress(this.fraction);

  final double fraction;
}

final class UploadFinished extends UploadState {
  const UploadFinished(this.result);

  final UploadResult result;
}

/// Drives one upload for the UI: validate, show progress, allow cancel.
class UploadController extends ChangeNotifier {
  UploadController(this._uploader);

  final ImageUploader _uploader;
  UploadHandle? _handle;

  UploadState _state = const UploadIdle();
  UploadState get state => _state;

  Future<void> start({
    required String userId,
    required String uploadId,
    required Uint8List bytes,
  }) async {
    // Check before sending anything. This is for quick feedback; Security
    // Rules enforce the same limits on the server.
    if (bytes.length > maxImageBytes) {
      return _set(const UploadRejected(UploadRejection.tooLarge));
    }
    final contentType = acceptedImageType(bytes);
    if (contentType == null) {
      return _set(const UploadRejected(UploadRejection.notAnImage));
    }

    _set(const UploadInProgress(0));
    final handle = _handle = _uploader.upload(
      // One folder per user, matching the Security Rules, and a new name per
      // upload so files never overwrite each other.
      path: 'users/$userId/images/$uploadId.${_imageExtensions[contentType]}',
      bytes: bytes,
      contentType: contentType,
    );
    final progress = handle.progress.listen(
      (fraction) => _set(UploadInProgress(fraction)),
    );
    final result = await handle.result;
    await progress.cancel();
    _handle = null;
    _set(UploadFinished(result));
  }

  Future<void> cancel() async => _handle?.cancel();

  void _set(UploadState state) {
    _state = state;
    notifyListeners();
  }
}
