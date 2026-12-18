---
name: flutter-use-firebase-auth
description: Adds Firebase Authentication to a Flutter app's client code, with the auth state stream as the single source of truth, protected routes, ID tokens on backend calls, consistent handling of an ended session, and the Auth emulator for development. Use when adding sign-in with `firebase_auth`, guarding screens for signed-in users, or calling a backend as the signed-in user. Not for creating or configuring a Firebase project.
metadata:
  model: models/gemini-4-neon
  last_modified: Wed, 16 Dec 2026 19:29:35 GMT
---
# Implementing Firebase Authentication in Flutter

## Contents

- [Setup and Initialization](#setup-and-initialization)
- [Architecture and Auth State](#architecture-and-auth-state)
- [Error Handling and Authenticated Requests](#error-handling-and-authenticated-requests)
- [Implementation Workflow](#implementation-workflow)
- [Testing](#testing)
- [Examples](#examples)

## Setup and Initialization

This skill covers the Flutter client only.

- **If `lib/firebase_options.dart` already exists:** Do not re-run Firebase project creation, provider setup, or `flutterfire configure`.
- **If `lib/firebase_options.dart` is missing:** Follow the official Firebase Flutter setup docs to configure the project and enable sign-in providers in the Firebase console before proceeding.

Install the required packages:

```bash
flutter pub add firebase_core firebase_auth http
```

Initialize Firebase in `main()` before any service accesses Firebase or builds the routed UI:

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await useAuthEmulatorInDebug();
  // Create AuthService and AuthController, then await authController.ready
  // (or render a splash state until ready completes).
}
```

### Connecting to the Auth Emulator (Development Only)

Call `FirebaseAuth.instance.useAuthEmulator('localhost', 9099)` immediately after `Firebase.initializeApp()` and before any other `FirebaseAuth` call. Emulator traffic is unencrypted and must never run against production credentials.

Guard the call with compile-time constants so release builds strip it completely:

```dart
const requested = bool.fromEnvironment('USE_FIREBASE_EMULATOR');
if (kDebugMode && requested) {
  await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
}
```

- Pass `'localhost'`; on Android emulators, the plugin maps `'localhost'` to `10.0.2.2` automatically.
- Launch with `flutter run --dart-define=USE_FIREBASE_EMULATOR=true` while `firebase emulators:start` is running.

## Architecture and Auth State

### Isolate the SDK Behind One Service

Define an app-owned interface (`AuthService`) exposing only what the app requires: a stream of the current user ID, ID token retrieval, sign-in, and sign-out. Implement it in a single class (`FirebaseAuthService`) backed by `FirebaseAuth`.

- Keep `package:firebase_auth/firebase_auth.dart` imported only in `FirebaseAuthService` and the emulator helper.
- Inject `AuthService` into controllers, repositories, and HTTP clients so all other layers remain testable with a fake.

### Use the Auth Stream as the Single Source of Truth

Choose the Firebase stream that matches what the app observes:

| Stream | Emits on |
| --- | --- |
| `authStateChanges()` | Listener registration (after session restore), sign-in, sign-out (default choice) |
| `idTokenChanges()` | All `authStateChanges()` events plus ID token refresh |
| `userChanges()` | All `idTokenChanges()` events plus profile mutations (`reload`, `updateProfile`, etc.) |

Enforce these state rules:

- **Never read `FirebaseAuth.instance.currentUser` at startup.** It returns `null` until the first stream event arrives, even when a persisted session exists.
- **Keep one app-level auth state holder** (such as `AuthController extends ChangeNotifier`) that listens to `AuthService.userIdChanges`.
- **Never duplicate auth state.** Do not store a separate `isLoggedIn` boolean in local preferences or view models, and do not manually mutate auth state after `signIn()` or `signOut()`. The SDK persists sessions automatically and reports every transition on the stream.
- **Wait for the first event before routing.** Either `await authController.ready` in `main()` or render a splash/loading state until `ready` completes so signed-in users never see `/sign-in` flash.
- **Cancel the subscription** in `AuthController.dispose()`.

### Guard Routes in the Router

Enforce authentication in the router, never inside button callbacks or individual page `build()` methods. Deep links, typed web URLs, browser back/forward navigation, and restored navigation state bypass buttons.

- With `go_router`, configure a top-level `redirect` and pass `AuthController` as `refreshListenable` so redirects re-evaluate automatically on sign-in and sign-out.
- Once a user is signed in, always redirect them away from `/sign-in`. Never keep a signed-in user trapped on `/sign-in` if a post-sign-in data fetch fails; surface sync errors inside the authenticated UI instead.
- Follow the `flutter-setup-declarative-routing` skill for redirect guard mechanics (preserving intended destination, preventing redirect loops).

## Error Handling and Authenticated Requests

### Handle Sign-In Errors by Code

Catch `FirebaseAuthException` inside `FirebaseAuthService` and switch on `e.code`, never on `e.message` (which varies across platforms). Map codes to an app-defined enum (`SignInFailure`) wrapped in `SignInException` so the UI never depends on Firebase error strings.

| Firebase `e.code` | App `SignInFailure` | Guidance |
| --- | --- | --- |
| `invalid-credential`, `invalid-login-credentials`, `user-not-found`, `wrong-password` | `wrongCredentials` | Show one unified message so the UI does not reveal whether an account exists (matches email enumeration protection, enabled by default on newer projects). |
| `invalid-email` | `invalidEmail` | Safe to show a specific format error; not an account-enumeration risk. |
| `user-disabled` | `userDisabled` | Inform the user the account is disabled. |
| `too-many-requests` | `tooManyAttempts` | Advise retrying later. |
| `network-request-failed` | `network` | Prompt to check connectivity. |
| Any other code | `other` | Show a generic sign-in failure message. |

Never store the user's password anywhere in the app; rely on Firebase's persisted session.

### Centralize Authenticated Backend Calls

Route every authenticated HTTP request through one client wrapper (`ApiClient`) that attaches `Authorization: Bearer <idToken>` from `user.getIdToken()`. The SDK refreshes expired tokens automatically.

Because Firebase auth streams do **not** emit when an account is disabled or deleted server-side, handle session revocation inside `ApiClient`:

1. Send the request with the current ID token.
2. On HTTP `401`, force-refresh the token once via `idToken(forceRefresh: true)` and retry the request once.
3. End the session if:
   - `getIdToken(forceRefresh)` throws `user-token-expired`, `user-disabled`, `user-not-found`, or `invalid-user-token` (mapped to `null` by `FirebaseAuthService.idToken`), or
   - the retried request still returns HTTP `401`.
4. **Coalesce concurrent `401`s** with an in-flight `Future<void>?` guard so simultaneous failing requests invoke `signOut()` and `onSessionExpired` only once.
5. Record a session-expired notice on `AuthController` (`recordSessionExpired()`) before `signOut()` triggers the router redirect, so `/sign-in` explains why the user was signed out. Clear the notice when the user signs in again.
6. **Never sign out on network errors** (such as `http.ClientException` or `SocketException`). A dropped connection is not a revoked session.

## Implementation Workflow

Copy this checklist to track progress when adding Firebase Auth to a Flutter app:

```text
Task Progress:
- [ ] Verify firebase_options.dart exists (do not re-run flutterfire configure if present)
- [ ] Add firebase_core, firebase_auth, and http dependencies
- [ ] Initialize Firebase and guarded Auth emulator in main()
- [ ] Implement AuthService interface, SignInFailure/SignInException, and FirebaseAuthService
- [ ] Implement AuthController listening to userIdChanges with ready completer and sessionExpiredNotice
- [ ] Wire AuthController as refreshListenable in GoRouter top-level redirect
- [ ] Implement ApiClient with Bearer token injection, single 401 refresh retry, and coalesced sign-out
- [ ] Write unit tests with FakeAuthService and MockClient
- [ ] Run static analysis and tests; fix all errors
```

After implementing, run the verification feedback loop until clean:

```bash
flutter analyze
flutter test
```

Review any analyzer warnings or failing assertions, fix them, and re-run both commands.

## Testing

- **Unit and widget tests:** Implement a `FakeAuthService` backed by a broadcast `StreamController<String?>`, and use `MockClient` from `package:http/testing.dart` for `ApiClient`. Always cover:
  - `AuthController.ready` does not complete before the first stream event.
  - Sign-in and sign-out events update `AuthController` and notify listeners.
  - `ApiClient` sends the `Bearer` ID token.
  - `ApiClient` refreshes a stale token once on `401` and retries.
  - `ApiClient` signs out when the server still rejects after refresh or when refresh returns `null`.
  - Concurrent `401` responses coalesce into a single `signOut()` and single UI notice.
  - Network failures propagate without signing the user out.
- **Integration tests:** Run against the local Auth emulator using `firebase emulators:exec` so tests run hermetically against emulated accounts without touching production data:

```bash
firebase emulators:exec --only auth "flutter test integration_test/auth_test.dart --dart-define=USE_FIREBASE_EMULATOR=true"
```

## Examples

The complete, runnable reference files verified against `firebase_auth` 7.1.0 live in the companion files:

- Read [examples/auth.dart](examples/auth.dart) when copying or adapting the complete `AuthService`, `FirebaseAuthService`, `AuthController`, `ApiClient`, and `useAuthEmulatorInDebug` implementation.
- Read [examples/auth_test.dart](examples/auth_test.dart) when adding the full unit test suite covering all `AuthController` and `ApiClient` edge cases.

### Auth Service, Controller, API Client, and Emulator Setup

```dart
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// What the app needs from authentication. Tests use a fake of this; only
/// [FirebaseAuthService] touches the Firebase SDK.
abstract interface class AuthService {
  /// The signed-in user's id, or null. Emits once at startup, after the
  /// saved session has been restored, and then on every sign-in or sign-out.
  Stream<String?> get userIdChanges;

  /// A token for backend calls, or null when the session is no longer valid.
  Future<String?> idToken({bool forceRefresh = false});

  Future<void> signIn({required String email, required String password});
  Future<void> signOut();
}

enum SignInFailure {
  invalidEmail,
  wrongCredentials,
  userDisabled,
  tooManyAttempts,
  network,
  other,
}

class SignInException implements Exception {
  const SignInException(this.reason);

  final SignInFailure reason;
}

class FirebaseAuthService implements AuthService {
  FirebaseAuthService(this._auth);

  final FirebaseAuth _auth;

  // Codes that mean the session itself has ended.
  static const _sessionEnded = {
    'user-token-expired',
    'user-disabled',
    'user-not-found',
    'invalid-user-token',
  };

  @override
  Stream<String?> get userIdChanges =>
      _auth.authStateChanges().map((user) => user?.uid);

  @override
  Future<String?> idToken({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) return null;
    try {
      return await user.getIdToken(forceRefresh);
    } on FirebaseAuthException catch (e) {
      if (_sessionEnded.contains(e.code)) return null;
      rethrow;
    }
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      // Branch on the code. Messages differ between platforms.
      throw SignInException(switch (e.code) {
        // One answer for all of these, so the UI does not reveal whether
        // an account exists.
        'invalid-credential' ||
        'invalid-login-credentials' ||
        'user-not-found' ||
        'wrong-password' => SignInFailure.wrongCredentials,
        // Format error only; safe to report specifically.
        'invalid-email' => SignInFailure.invalidEmail,
        'user-disabled' => SignInFailure.userDisabled,
        'too-many-requests' => SignInFailure.tooManyAttempts,
        'network-request-failed' => SignInFailure.network,
        _ => SignInFailure.other,
      });
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();
}

/// The app's single answer to "is someone signed in?". It only repeats what
/// the auth stream says; nothing else sets it.
class AuthController extends ChangeNotifier {
  AuthController(AuthService service) {
    _subscription = service.userIdChanges.listen((userId) {
      _userId = userId;
      if (userId != null) _sessionExpiredNotice = null;
      if (!_ready.isCompleted) _ready.complete();
      notifyListeners();
    });
  }

  late final StreamSubscription<String?> _subscription;
  final _ready = Completer<void>();
  String? _userId;
  String? _sessionExpiredNotice;

  /// Completes when the first auth event has arrived. Until then the app
  /// does not know whether a session exists.
  Future<void> get ready => _ready.future;

  String? get userId => _userId;
  bool get isSignedIn => _userId != null;

  /// Message shown on the sign-in screen after a rejected or expired session.
  String? get sessionExpiredNotice => _sessionExpiredNotice;

  void recordSessionExpired([
    String message = 'Your session expired. Sign in again.',
  ]) {
    _sessionExpiredNotice = message;
    notifyListeners();
  }

  void clearSessionExpiredNotice() {
    if (_sessionExpiredNotice == null) return;
    _sessionExpiredNotice = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

/// Thrown when the backend no longer accepts the user's session.
class SessionExpiredException implements Exception {
  const SessionExpiredException();
}

/// Sends backend requests with the user's ID token. Every authenticated call
/// goes through here, so a rejected session is handled the same way everywhere.
class ApiClient {
  ApiClient({
    required http.Client client,
    required AuthService auth,
    void Function()? onSessionExpired,
  }) : _client = client,
       _auth = auth,
       _onSessionExpired = onSessionExpired;

  final http.Client _client;
  final AuthService _auth;
  final void Function()? _onSessionExpired;
  Future<void>? _pendingSignOut;

  Future<http.Response> get(Uri uri) =>
      _send((headers) => _client.get(uri, headers: headers));

  Future<http.Response> post(Uri uri, {Object? body}) =>
      _send((headers) => _client.post(uri, headers: headers, body: body));

  Future<http.Response> _send(
    Future<http.Response> Function(Map<String, String> headers) request,
  ) async {
    var response = await request(await _headers());
    if (response.statusCode != 401) return response;

    // The token may only be stale. Refresh it and try once more.
    response = await request(await _headers(forceRefresh: true));
    if (response.statusCode == 401) await _endSession();
    return response;
  }

  Future<Map<String, String>> _headers({bool forceRefresh = false}) async {
    final token = await _auth.idToken(forceRefresh: forceRefresh);
    if (token == null) {
      await _endSession();
    }
    _pendingSignOut = null;
    return {'authorization': 'Bearer $token'};
  }

  /// Signs out once for a rejected session and notifies the UI why it ended.
  /// Concurrent and delayed 401s share the same sign-out until a new token arrives.
  Future<Never> _endSession() async {
    if (_pendingSignOut == null) {
      _onSessionExpired?.call();
      _pendingSignOut = _auth.signOut();
    }
    await _pendingSignOut;
    throw const SessionExpiredException();
  }
}

/// Points the SDK at the local Auth emulator, in debug builds that ask for it:
/// `flutter run --dart-define=USE_FIREBASE_EMULATOR=true`.
///
/// Call right after `Firebase.initializeApp()` and before any other Auth use.
Future<void> useAuthEmulatorInDebug() async {
  const requested = bool.fromEnvironment('USE_FIREBASE_EMULATOR');
  if (kDebugMode && requested) {
    // On an Android emulator the plugin maps localhost to 10.0.2.2.
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
  }
}
```

### Unit Tests (Shortened)

See [examples/auth_test.dart](examples/auth_test.dart) for the full test suite.

```dart
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'auth.dart';

class FakeAuthService implements AuthService {
  final _controller = StreamController<String?>.broadcast();
  String? token = 'token-1';
  String? refreshedToken = 'token-2';
  int signOuts = 0;
  int refreshes = 0;

  void emit(String? userId) => _controller.add(userId);

  @override
  Stream<String?> get userIdChanges => _controller.stream;

  @override
  Future<String?> idToken({bool forceRefresh = false}) async {
    if (forceRefresh) {
      refreshes++;
      token = refreshedToken;
    }
    return token;
  }

  @override
  Future<void> signIn({required String email, required String password}) async =>
      emit('user-1');

  @override
  Future<void> signOut() async {
    signOuts++;
    token = null;
    emit(null);
  }
}

void main() {
  final uri = Uri.parse('https://api.example.com/orders');

  test('AuthController waits for the first auth event', () async {
    final service = FakeAuthService();
    final auth = AuthController(service);
    addTearDown(auth.dispose);

    var ready = false;
    unawaited(auth.ready.then((_) => ready = true));
    await pumpEventQueue();
    expect(ready, isFalse);

    service.emit(null);
    await auth.ready;
    expect(auth.isSignedIn, isFalse);
  });

  test('ApiClient refreshes a stale token once and retries', () async {
    final service = FakeAuthService();
    final api = ApiClient(
      auth: service,
      client: MockClient((req) async {
        final fresh = req.headers['authorization'] == 'Bearer token-2';
        return http.Response('', fresh ? 200 : 401);
      }),
    );
    expect((await api.get(uri)).statusCode, 200);
    expect(service.refreshes, 1);
    expect(service.signOuts, 0);
  });

  test('ApiClient coalesces concurrent 401s into one sign-out', () async {
    final service = FakeAuthService();
    var expiredCount = 0;
    final api = ApiClient(
      auth: service,
      onSessionExpired: () => expiredCount++,
      client: MockClient((_) async => http.Response('', 401)),
    );
    await Future.wait([
      expectLater(api.get(uri), throwsA(isA<SessionExpiredException>())),
      expectLater(api.post(uri), throwsA(isA<SessionExpiredException>())),
    ]);
    expect(service.signOuts, 1);
    expect(expiredCount, 1);
  });

  test('ApiClient does not sign out on network failure', () async {
    final service = FakeAuthService();
    final api = ApiClient(
      auth: service,
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    await expectLater(api.get(uri), throwsA(isA<http.ClientException>()));
    expect(service.signOuts, 0);
  });
}
```
