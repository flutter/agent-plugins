---
name: flutter-upload-to-firebase-storage
description: Uploads, lists, downloads, and manages files in Cloud Storage for Firebase from a Flutter app with progress, pause and cancel, pre-upload validation, matching Security Rules, emulator tests, and error handling. Use when integrating `firebase_storage`, writing Storage Security Rules, uploading or displaying photos, avatars, or attachments, or showing upload progress and cancel controls.
metadata:
  model: models/gemini-4-neon
  last_modified: Wed, 16 Dec 2026 19:30:22 GMT
---
# Uploading Files to Cloud Storage for Firebase in Flutter

## Contents

- [Architecture and SDK Isolation](#architecture-and-sdk-isolation)
- [Pre-Upload Validation and Safe Paths](#pre-upload-validation-and-safe-paths)
- [Progress, Task Controls, and Error Handling](#progress-task-controls-and-error-handling)
- [Paginated File Listing](#paginated-file-listing)
- [Security Rules and Emulator Configuration](#security-rules-and-emulator-configuration)
- [Implementation Workflow](#implementation-workflow)
- [Testing Strategy](#testing-strategy)

## Architecture and SDK Isolation

Isolate `firebase_storage` behind a single data-layer service. Widgets, views, and view models must never import `package:firebase_storage/firebase_storage.dart`.

- **Define an app-owned upload interface** (for example, `ImageUploader`) that accepts a target path, bytes, and content type, and returns an `UploadHandle`.
- **Expose three members on `UploadHandle`**:
  - `Stream<double> get progress` (0.0 to 1.0)
  - `Future<UploadResult> get result` (completes with a sealed value; never throws)
  - `Future<void> cancel()` (plus `pause()` / `resume()` if needed)
- **Implement the interface once** (for example, `FirebaseImageUploader`) wrapping `FirebaseStorage`.
- **Model outcomes with sealed types** (`UploadSucceeded`, `UploadCanceled`, `UploadFailed`) so callers handle cancellation separately from errors and tests can substitute a fake implementation.

Read [examples/upload.dart](examples/upload.dart) before implementing the upload service and controller to follow the verified interface, byte-header validation, and `ChangeNotifier` state machine.

## Pre-Upload Validation and Safe Paths

Validate files before initiating any network transfer, and refuse invalid files immediately in the UI. Never upload a refused file.

- **Inspect file bytes, not filenames or extensions**: Pass an empty path and the file's leading bytes to `lookupMimeType` from `package:mime` to disable extension-based guessing:
  ```dart
  final type = lookupMimeType('', headerBytes: bytes);
  ```
- **Enforce byte-size and allowlist checks**: Reject files exceeding your limit (default: 5 MB) or whose detected MIME type is outside your explicit allowlist (for example, `image/jpeg`, `image/png`, `image/webp`).
- **Treat client checks as UX feedback only**: Direct Storage API callers bypass client code. Mirror every size and MIME check in `storage.rules`.
- **Default to `putData` for cross-platform support**:
  - Use `ref.putData(bytes, SettableMetadata(contentType: contentType))` when targeting Web alongside mobile/desktop.
  - Use `ref.putFile(file, SettableMetadata(contentType: contentType))` only for native-only (`dart:io`) large-file streaming; `putFile` cannot run on Web.
- **Always pass `SettableMetadata(contentType: ...)`**: `putFile` infers MIME types only from the local file extension, and `putData` only from the Storage object name's extension. Objects named with an ID receive `application/octet-stream` unless `contentType` is set explicitly, which breaks `contentType` Security Rules.
- **Construct collision-free, user-scoped paths**: Use `users/<uid>/images/<uniqueId>.<ext>`. Uploading to an existing path silently overwrites the object. Never interpolate user-supplied filenames into Storage paths.

## Progress, Task Controls, and Error Handling

Both `putData` and `putFile` return an `UploadTask`, which is both a `Future<TaskSnapshot>` and a source of `snapshotEvents`.

### Tracking Progress and Completion

1. Listen to `task.snapshotEvents` and compute `snapshot.bytesTransferred / snapshot.totalBytes`.
2. Guard against zero totals (`snapshot.totalBytes > 0`); before the first transfer event, snapshots may report `0` of `1` or `0` of `0` bytes.
3. Always attach an error handler (`.handleError(...)` or `onError` in `.listen(...)`). Failures and cancellations arrive as errors on `snapshotEvents`; omitting error handling causes uncaught exceptions.
4. Await the `UploadTask` future for completion, then call `await snapshot.ref.getDownloadURL()`.

### Pause, Resume, Cancel, and Error Mapping

- **Control methods**: `task.pause()`, `task.resume()`, and `task.cancel()` each return `Future<bool>` indicating whether the transition succeeded.
- **Distinguish cancel from failure via error code**: Cancelling causes both the `UploadTask` future and `snapshotEvents` to fail with a `FirebaseException` where `e.code == 'canceled'`. On Android, iOS, macOS, and Windows, no `TaskState.canceled` snapshot is emitted, so switching on `snapshot.state` misses cancellations.
- **Handle cancellation as normal control flow**: Return the UI to an idle or canceled state without showing an error banner.
- **Map Dart `FirebaseException.code` values** (in Dart, codes omit the `storage/` prefix):

| Code | Cause | User Action / Handling |
|---|---|---|
| `canceled` | User stopped upload | Return to idle; show no error. |
| `unauthorized` | Blocked by Security Rules | Inform user they lack permission or file violates limits. |
| `unauthenticated` | No signed-in user | Prompt sign-in and retry. |
| `object-not-found` | Missing or deleted object | Handle gracefully on `getDownloadURL()` or `delete()`. |
| `quota-exceeded` | Bucket quota or Spark plan limit | Notify user; verify Blaze plan and billing. |
| `retry-limit-exceeded` | Network timeout / poor connection | Offer a retry button. |
| *(other)* | Transient or unknown failure | Show a generic error and log `e.code`. |

- **Cancel on screen exit**: Cancel active uploads in `dispose()` unless the feature explicitly supports background uploads.
- **Prevent orphaned objects**: If a follow-up step fails after upload succeeds (such as writing the download URL to Firestore), delete the uploaded object via `ref.delete()` (ignoring `object-not-found`).

## Paginated File Listing

Avoid `ref.listAll()` for galleries or user folders; it loads every reference into memory at once and degrades as folders grow.

Fetch pages incrementally with `ref.list` and persist `nextPageToken`:

```dart
final page = await storage
    .ref('users/$uid/images')
    .list(ListOptions(maxResults: 20, pageToken: nextPageToken));

final refs = page.items;
nextPageToken = page.nextPageToken; // null when no more pages exist
```

## Security Rules and Emulator Configuration

### Writing Matching Security Rules

Enforce authentication, ownership, file size, and content type in `storage.rules`. Writes rejected by rules return `unauthorized` on the client.

- **If storing files in per-user folders** (`users/{userId}/...`): Match `request.auth.uid == userId` on create, update, and delete.
- **If storing files in a shared folder** (such as `gallery/{imageId}`): Split `allow create` from `allow update, delete` instead of using a single `allow write`. On `create`, verify `request.resource.metadata.uploadedBy == request.auth.uid`; on `update, delete`, verify the existing object's `resource.metadata.uploadedBy == request.auth.uid` so other signed-in users cannot overwrite or delete someone else's upload.

```text
rules_version = '2';
service firebase.storage {
  match /b/{bucket}/o {
    function isValidImage() {
      return request.resource.size < 5 * 1024 * 1024
          && request.resource.contentType.matches('image/(jpeg|png|webp)');
    }

    // Per-user folder: owner controls all operations.
    match /users/{userId}/images/{imageId} {
      allow read: if request.auth != null && request.auth.uid == userId;
      allow create, update: if request.auth != null
          && request.auth.uid == userId
          && isValidImage();
      allow delete: if request.auth != null && request.auth.uid == userId;
    }

    // Shared folder: split create from update/delete to prevent overwrites.
    match /gallery/{imageId} {
      allow read: if request.auth != null;
      allow create: if request.auth != null
          && request.resource.metadata.uploadedBy == request.auth.uid
          && isValidImage();
      allow update: if request.auth != null
          && resource.metadata.uploadedBy == request.auth.uid
          && request.resource.metadata.uploadedBy == request.auth.uid
          && isValidImage();
      allow delete: if request.auth != null
          && resource.metadata.uploadedBy == request.auth.uid;
    }
  }
}
```

### Connecting to the Local Storage Emulator

Guard emulator configuration so release builds never route to unencrypted local endpoints. Call `useStorageEmulator` immediately after `Firebase.initializeApp()` and before any other `FirebaseStorage` call:

```dart
await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

if (kDebugMode && const bool.fromEnvironment('USE_FIREBASE_EMULATOR')) {
  await FirebaseStorage.instance.useStorageEmulator('localhost', 9199);
}
```

- On Android emulators, `firebase_storage` automatically maps `localhost` to `10.0.2.2` (`automaticHostMapping: true` by default).
- The Storage emulator is not supported on Windows desktop builds.

## Implementation Workflow

Copy this checklist to track progress when adding Firebase Storage uploads to a Flutter feature:

```text
Task Progress:
- [ ] Add `firebase_storage` and `mime` packages (`flutter pub add firebase_storage mime`)
- [ ] Define `ImageUploader`, `UploadHandle`, `UploadResult`, and `UploadState` without importing `firebase_storage`
- [ ] Implement `FirebaseImageUploader` using `putData` + `SettableMetadata(contentType: ...)`
- [ ] Implement byte-header MIME and size validation before upload
- [ ] Wire progress stream (zero-total guard + error handler), cancel handling, and orphan cleanup
- [ ] Replace any `listAll()` calls with paginated `list(ListOptions(...))`
- [ ] Write matching `storage.rules` (split `create` vs `update, delete` for shared paths)
- [ ] Guard `useStorageEmulator('localhost', 9199)` with `kDebugMode` and `USE_FIREBASE_EMULATOR`
- [ ] Run unit tests with fake uploader and emulator integration tests; fix all failures
```

**Verification loop**:
1. Run `flutter analyze` and fix any lint or type issues.
2. Run unit tests (`flutter test`) verifying fake-based upload states.
3. Run emulator integration tests against `storage.rules` (see [Testing Strategy](#testing-strategy)).
4. Review any `unauthorized` or state-transition failures, adjust service code or `storage.rules`, and re-run until green.

## Testing Strategy

### Unit and Widget Tests with Fakes

Inject a fake `ImageUploader` and `FakeUploadHandle` into the upload controller or view model so tests control progress events, completion, and cancellation deterministically.

Read [examples/upload_test.dart](examples/upload_test.dart) when writing unit tests. Cover at minimum:
- Refused MIME type (magic bytes fail check; uploader never called).
- Refused file size (exceeds byte limit; uploader never called).
- Progress updates followed by `UploadSucceeded` with expected path and `contentType`.
- Cancellation resolving as `UploadCanceled`, not `UploadFailed`.
- Failures preserving the Dart `FirebaseException.code` (for example, `'unauthorized'`).

### Integration Tests Against Local Emulators

Test the real `FirebaseImageUploader` (not raw HTTP calls) together with `storage.rules` using the Firebase Local Emulator Suite.

Read [examples/upload_emulator_test.dart](examples/upload_emulator_test.dart) when setting up emulator tests:
1. In `setUpAll`, initialize Firebase with demo options, connect `useAuthEmulator('localhost', 9099)` and `useStorageEmulator('localhost', 9199)`, and instantiate `FirebaseImageUploader(storage)`.
2. Sign in a test user, verify an authorized upload succeeds and appears in a paginated `list(ListOptions(maxResults: ...))` call, and clean up created objects in `addTearDown`.
3. Verify an unauthorized write (for example, writing to another user's folder or overwriting another user's shared object) returns `UploadFailed` with `code == 'unauthorized'`.
4. Execute tests under the emulator runner:
   ```bash
   firebase emulators:exec --only auth,storage \
     "flutter test integration_test/upload_emulator_test.dart"
   ```
