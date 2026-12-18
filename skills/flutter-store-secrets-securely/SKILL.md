---
name: flutter-store-secrets-securely
description: Stores auth tokens and other secrets in platform secure storage (Keychain, Android Keystore) with `flutter_secure_storage`, including platform setup, moving values out of plain-text storage, and restoring a session at startup. Use when asked to store a token, password, or API key securely, or to stop keeping secrets in `shared_preferences`.
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:49:42 GMT
---
# Storing Secrets Securely in Flutter

## Contents

- [Classifying Secrets and Hygiene](#classifying-secrets-and-hygiene)
- [Installing and Checking Version Requirements](#installing-and-checking-version-requirements)
- [Configuring Target Platforms](#configuring-target-platforms)
- [Designing the Token Store and Session Lifecycle](#designing-the-token-store-and-session-lifecycle)
- [Implementation Workflow](#implementation-workflow)
- [Testing Secure Storage](#testing-secure-storage)
- [Examples](#examples)

## Classifying Secrets and Hygiene

Store authentication tokens, refresh tokens, API keys, and passwords exclusively in encrypted storage via `flutter_secure_storage`. Plain preferences (`shared_preferences`) and regular files are unencrypted on disk; OWASP MASVS (`MASVS-STORAGE-1`) prohibits keeping tokens there.

Apply these hygiene rules across the codebase:

- **Minimize stored secrets:** Persist an auth or refresh token, never the user's password.
- **Keep secrets out of telemetry:** Never print, log, include in exception messages, or send secrets to analytics or crash reporters.
- **Centralize access:** Restrict all `FlutterSecureStorage` calls to a single repository/store class; never call the plugin from widgets or scatter key strings across files.

## Installing and Checking Version Requirements

Add the package with:

```bash
flutter pub add flutter_secure_storage
```

Platform requirements and defaults change between major versions. Read the installed version's `README.md` and `CHANGELOG.md` in the pub cache or on pub.dev before writing platform config. Where the README and CHANGELOG disagree, trust the CHANGELOG.

### Version 11 Requirements

- **Android `minSdk`:** v11 raises `minSdk` to `24`. Set `minSdk = 24` in `android/app/build.gradle.kts` (or `minSdkVersion 24` in `build.gradle`); Flutter's default can be lower and cause build failures.
- **Removed v10 deprecations:** v11 removed `encryptedSharedPreferences`, `sharedPreferencesName` (use `storageNamespace`), `KeyCipherAlgorithm.RSA_ECB_PKCS1Padding`, and `StorageCipherAlgorithm.AES_CBC_PKCS7Padding`. Data written with those options can no longer be read in v11.
- **Upgrading from v9 or older:** Do not jump directly to v11. Release an intermediate upgrade on v10 first so automatic migration (`migrateOnAlgorithmChange: true`) converts existing Android data to RSA OAEP + AES-GCM before moving to v11.
- **Startup binding:** Call `WidgetsFlutterBinding.ensureInitialized()` in `main()` before invoking plugin methods prior to `runApp()`.

## Configuring Target Platforms

Configure every platform the app ships on before writing Dart code.

### Android

Exclude encrypted values from Auto Backup. Android backs up SharedPreferences to Google Drive by default, but the Android Keystore key that decrypts them is not restored to a new device, causing `InvalidKeyException` on read.

Choose one approach in `android/app/src/main/AndroidManifest.xml`:

- **Disable Auto Backup entirely:**
  ```xml
  <application android:allowBackup="false" ... >
  ```
- **Exclude only the plugin's storage:** Keep Auto Backup enabled for other app data and exclude the plugin's SharedPreferences file using `android:fullBackupContent` (Android 11 and lower) and `android:dataExtractionRules` (Android 12 and higher), as specified in the installed plugin's README.

### iOS

Set Keychain accessibility deliberately through `IOSOptions(accessibility: ...)`. The default is `KeychainAccessibility.unlocked`.

- **Background access required:** Use `KeychainAccessibility.first_unlock_this_device`. The token remains readable after the first unlock following a reboot and does not migrate to other devices via backup.
- **Foreground-only access:** Use `KeychainAccessibility.unlocked_this_device` (or `unlocked` if migration is desired).

### macOS (and iOS with Keychain Sharing)

Add the `keychain-access-groups` entitlement to **both** `DebugProfile.entitlements` and `Release.entitlements` (under `macos/Runner/` or `ios/Runner/`):

```xml
<key>keychain-access-groups</key>
<array>
  <string>$(AppIdentifierPrefix)com.example.group</string>
</array>
```

Replace `com.example.group` with your app's keychain access group (or App Group identifier). Without this entitlement on macOS, writes can appear to succeed while storing nothing.

If distributing a macOS app outside the App Store without Keychain Sharing or a provisioning profile, disable the data protection keychain instead:

```dart
const MacOsOptions(usesDataProtectionKeychain: false)
```

### Web

The web implementation is experimental and uses WebCrypto with browser storage (`localStorage` or `sessionStorage`). It operates only in secure contexts (HTTPS or `localhost`). Do not treat it as equivalent to a mobile hardware-backed keystore.

### Linux

Install `libsecret` (`libsecret-1-dev` for builds, `libsecret-1-0` at runtime) and ensure a Secret Service daemon (such as `gnome-keyring` or `kwalletmanager`) is running.

## Designing the Token Store and Session Lifecycle

### Wrap the Plugin Behind an Interface

Define a minimal app-owned interface (`read`, `write`, `delete`) and one concrete implementation that owns the storage keys and platform options. Inject the interface into controllers, repositories, and tests.

### Treat Every Read as Fallible

Every `FlutterSecureStorage` call can throw `PlatformException`. A read fails when the stored ciphertext can no longer be decrypted (for example, after a device restore or keystore reset).

- Catch `PlatformException` on `read()`, delete the unreadable entry quietly, and return `null` (signed out).
- On Android, `resetOnError: true` is the default, so unreadable entries may be erased automatically and return `null`. Treat `null` as signed out.
- On iOS, Keychain items commonly survive app uninstallation. If stale credentials after reinstall are undesirable, store a non-secret `has_launched` flag in plain preferences; on first launch when the flag is absent, clear secure storage and set the flag.

### Migrate Existing Plain-Text Values Safely

If an earlier version stored tokens in plain preferences (`SharedPreferences`), run a migration at startup **before** restoring the session:

1. Read the old value using the exact API that wrote it. Legacy `SharedPreferences` prefixes keys with `flutter.` on disk, so reading through `SharedPreferences` ensures the key matches.
2. If no legacy value exists, return immediately.
3. If secure storage already has a value, **do not overwrite it**: skip the write and delete the legacy plain-text copy (this recovers from a prior run interrupted between write and delete).
4. If secure storage is empty, write the legacy value to secure storage and read it back to confirm.
5. Delete the legacy plain-text copy only after confirmation. If the secure write fails or verification fails, leave the legacy copy intact so the user is not signed out; retry on the next launch.
6. Keep migration idempotent so calling it on every launch is a no-op once complete.

### Restore the Session Without the Network

Do not block startup sign-in on network reachability:

1. Read the token from the token store. If `null`, transition to `signedOut` and return.
2. If a token is present, transition to `signedIn` immediately.
3. Validate or refresh the token against the backend in the background.
4. End the session (`delete()` token and transition to `signedOut`) **only** on an explicit rejection (HTTP 401 or an invalid-token refresh response).
5. Ignore timeouts, offline errors (`SocketException`), and 5xx server errors during startup validation. They say nothing about token validity, so keep the user signed in.
6. On explicit user sign-out, delete the token from the token store and transition to `signedOut`.

## Implementation Workflow

Copy this checklist to track progress:

```markdown
Task Progress:
- [ ] Add `flutter_secure_storage` and inspect installed README + CHANGELOG
- [ ] Check upgrade path (if upgrading from v9 or older, migrate through v10 first)
- [ ] Configure Android (`minSdk = 24`, Auto Backup exclusion), iOS (`IOSOptions`), and macOS/Web/Linux as applicable
- [ ] Implement `TokenStore` interface and `SecureTokenStore` wrapper
- [ ] Implement `migrateLegacyToken` (if migrating from plain preferences)
- [ ] Implement offline-safe `SessionController` and wire into startup before `runApp`
- [ ] Write unit tests with `FakeTokenStore` and `FlutterSecureStorage.setMockInitialValues`
- [ ] Run `flutter analyze` and `flutter test` -> fix issues -> re-run until green
```

### Decision Points

- **If adding secure storage to a new app:** Skip legacy migration and implement `TokenStore`, `SecureTokenStore`, and `SessionController`.
- **If migrating tokens from `SharedPreferences`:** Run `migrateLegacyToken()` at startup before calling `sessionController.restore()`.
- **If upgrading `flutter_secure_storage` from v9.x or older:** Upgrade to v10.x first, ship to migrate stored Android cipher data, then upgrade to v11.x.

### Verification Loop

After implementation, run:

```bash
flutter analyze
flutter test
```

Review any analyzer warnings or failing test cases, fix them, and re-run both commands until they pass with zero warnings and zero failures.

## Testing Secure Storage

`FlutterSecureStorage.setMockInitialValues({...})` backs the plugin with an in-memory map for unit tests, which is useful for verifying `SecureTokenStore` wiring. However, that built-in test double never throws.

To test failure paths, inject an in-memory `FakeTokenStore` implementing `TokenStore` with configurable failure flags (such as `failWrites = true`). Ensure your test suite covers:

- Migration moves the token to secure storage and removes the plain-text copy.
- Running migration a second time is a no-op.
- Migration preserves a newer secure token while still deleting the stale plain-text copy.
- A failed secure write leaves the plain-text copy intact.
- Restoring with no token yields `signedOut`.
- Restoring when the server is unreachable keeps the user `signedIn` and retains the token.
- Restoring when the server explicitly rejects the token signs out and deletes the token.

## Examples

Read the complete, tested reference files when implementing or extending the token store:

- [examples/token_store.dart](examples/token_store.dart): Full `TokenStore` interface, `SecureTokenStore`, `migrateLegacyToken`, and `SessionController` (verified against `flutter_secure_storage` 11.2.0).
- [examples/token_store_test.dart](examples/token_store_test.dart): Complete unit test suite covering migration, idempotency, failure handling, session restoration, and the plugin mock double.

### Token Store, Migration, and Session Controller

```dart
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the app keeps its auth token. The rest of the app depends on this
/// interface, not on the storage plugin.
abstract interface class TokenStore {
  /// The stored token, or null when there is none or it cannot be read.
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage(iOptions: _apple);

  // Readable after the first unlock following a restart, and never copied
  // to another device through a backup.
  static const _apple = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );
  static const _key = 'auth_token';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } on PlatformException {
      // The value can no longer be decrypted, for example after a restore
      // to a new device. Drop it and treat the user as signed out.
      await _deleteQuietly();
      return null;
    }
  }

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> delete() => _storage.delete(key: _key);

  Future<void> _deleteQuietly() async {
    try {
      await _storage.delete(key: _key);
    } on PlatformException {
      // Nothing more to do; the next write replaces the value.
    }
  }
}

/// Moves a token that an older app version kept in plain preferences.
///
/// Safe to call on every launch: it does nothing once the old value is gone.
Future<void> migrateLegacyToken({
  required SharedPreferences legacyPrefs,
  required TokenStore store,
  String legacyKey = 'auth_token',
}) async {
  final legacy = legacyPrefs.getString(legacyKey);
  if (legacy == null) return;

  if (await store.read() == null) {
    await store.write(legacy);
    // Keep the old copy until the new one is confirmed, so a failed write
    // does not sign the user out. Try again on the next launch.
    if (await store.read() != legacy) return;
  }
  // Also reached when an earlier run stopped between the two steps.
  await legacyPrefs.remove(legacyKey);
}

enum SessionStatus { unknown, signedOut, signedIn }

/// Thrown by the backend client when the server rejects the token (HTTP 401).
class AuthRejectedException implements Exception {
  const AuthRejectedException();
}

class SessionController extends ChangeNotifier {
  SessionController({
    required TokenStore store,
    required Future<void> Function(String token) validate,
  }) : _store = store,
       _validate = validate;

  final TokenStore _store;
  final Future<void> Function(String token) _validate;

  SessionStatus _status = SessionStatus.unknown;
  SessionStatus get status => _status;

  /// Restores the session from storage. Needs no network to sign the user in.
  Future<void> restore() async {
    final token = await _store.read();
    if (token == null) {
      _set(SessionStatus.signedOut);
      return;
    }
    _set(SessionStatus.signedIn);
    try {
      await _validate(token);
    } on AuthRejectedException {
      // Only the server saying "no" ends the session.
      await signOut();
    } on Exception {
      // Offline, slow, or a server error says nothing about the token.
    }
  }

  Future<void> signIn(String token) async {
    await _store.write(token);
    _set(SessionStatus.signedIn);
  }

  Future<void> signOut() async {
    await _store.delete();
    _set(SessionStatus.signedOut);
  }

  void _set(SessionStatus status) {
    _status = status;
    notifyListeners();
  }
}
```

### Unit Tests (Shortened)

See [examples/token_store_test.dart](examples/token_store_test.dart) for all test cases.

```dart
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'token_store.dart';

class FakeTokenStore implements TokenStore {
  FakeTokenStore([this.token]);

  String? token;
  bool failWrites = false;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async {
    if (failWrites) throw PlatformException(code: 'write-failed');
    token = value;
  }

  @override
  Future<void> delete() async => token = null;
}

void main() {
  Future<SharedPreferences> prefsWith(Map<String, Object> values) {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  test('migration moves token, cleans up, and keeps old copy on failure', () async {
    final prefs = await prefsWith({'auth_token': 'abc'});
    final failingStore = FakeTokenStore()..failWrites = true;

    await expectLater(
      migrateLegacyToken(legacyPrefs: prefs, store: failingStore),
      throwsA(isA<PlatformException>()),
    );
    expect(prefs.getString('auth_token'), 'abc');

    final store = FakeTokenStore();
    await migrateLegacyToken(legacyPrefs: prefs, store: store);
    expect(store.token, 'abc');
    expect(prefs.containsKey('auth_token'), isFalse);
  });

  test('restore stays signed in offline and signs out on rejection', () async {
    final offlineStore = FakeTokenStore('abc');
    final offlineSession = SessionController(
      store: offlineStore,
      validate: (_) async => throw const SocketException('offline'),
    );
    await offlineSession.restore();
    expect(offlineSession.status, SessionStatus.signedIn);
    expect(offlineStore.token, 'abc');

    final rejectedStore = FakeTokenStore('abc');
    final rejectedSession = SessionController(
      store: rejectedStore,
      validate: (_) async => throw const AuthRejectedException(),
    );
    await rejectedSession.restore();
    expect(rejectedSession.status, SessionStatus.signedOut);
    expect(rejectedStore.token, isNull);
  });

  test('plugin test double backs SecureTokenStore', () async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'abc'});
    final store = SecureTokenStore();
    expect(await store.read(), 'abc');
    await store.delete();
    expect(await store.read(), isNull);
  });
}
```
