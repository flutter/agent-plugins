---
name: flutter-use-http-package
description: Use the `http` package to call a REST API from a Flutter app and handle timeouts, network failures, and error responses. Use when adding or fixing code that sends HTTP requests with `package:http`.
metadata:
  model: models/gemini-4-neon
  last_modified: Tue, 15 Dec 2026 17:34:13 GMT
---
# Implementing HTTP Networking in Flutter

## Contents
- [Setup and Platform Permissions](#setup-and-platform-permissions)
- [Service Architecture and Client Lifecycle](#service-architecture-and-client-lifecycle)
- [Building Requests, Timeouts, and Cancellation](#building-requests-timeouts-and-cancellation)
- [Parsing Responses and Typed Errors](#parsing-responses-and-typed-errors)
- [Retries and Bounded Polling](#retries-and-bounded-polling)
- [Connecting to the UI Layer](#connecting-to-the-ui-layer)
- [Testing with MockClient](#testing-with-mockclient)
- [Implementation Workflow](#implementation-workflow)
- [Reference Examples](#reference-examples)

## Setup and Platform Permissions

Add `package:http` (1.5.0 or later for `AbortableRequest`) and import it with an alias:

```bash
flutter pub add http
```

```dart
import 'package:http/http.dart' as http;
```

Configure platform network access before issuing requests:
- **Android**: Add `<uses-permission android:name="android.permission.INTERNET" />` inside `<manifest>` in `android/app/src/main/AndroidManifest.xml`.
- **macOS**: Add the network client entitlement to **both** `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`. Edit the files directly rather than relying on the Xcode capabilities UI. Without this entry, requests fail with `SocketException: Connection failed (OS Error: Operation not permitted)`:

```xml
<key>com.apple.security.network.client</key>
<true/>
```

- **HTTPS only**: Always use `https` URLs. Android 9 (API 28) and later block cleartext `http` traffic by default.

## Service Architecture and Client Lifecycle

Isolate all HTTP traffic in stateless service classes (one service per API). Each service method wraps one endpoint and returns a typed Dart model.

- Inject `http.Client` through the service constructor. Never call top-level `http.get()` or `http.post()` functions, because they cannot be replaced cleanly in tests.
- Keep `http.Request` construction and `http.Response` handling inside the service. Views and view models call a repository or the service, never `package:http` directly.
- Create a single `http.Client()` (and the API service) inside a stateful app root widget's `initState()`, and call `close()` in `dispose()`. Do not construct an undisposed `http.Client()` or API service in `main()` and pass it into `runApp()`, which leaks sockets and triggers undisposed-instance lints.

```dart
class App extends StatefulWidget {
  const App({super.key});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late final ReadingApi _api;

  @override
  void initState() {
    super.initState();
    _api = ReadingApi(http.Client(), host: 'api.example.com', token: token);
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HomeScreen(api: _api);
}
```

## Building Requests, Timeouts, and Cancellation

`package:http` does not time out requests by default, and shortcut methods (`client.get()`, `client.post()`) cannot be aborted. Use `http.AbortableRequest` with `client.send()` on every request.

- Build URLs with `Uri.https(host, path, queryParameters)` so path segments and query parameters are encoded safely.
- Set `Accept: application/json` and the API's `Authorization` header.
- For JSON bodies, set `Content-Type: application/json` and encode with `jsonEncode(...)` (or `bodyBytes = utf8.encode(jsonEncode(...))`). Never pass a `Map` directly as `body`, because `package:http` encodes maps as `application/x-www-form-urlencoded` form fields.
- Use the HTTP method documented by the API: `POST` to create, `PUT` or `PATCH` to update, `DELETE` to remove.
- Enforce a time limit with a `Completer<void>` and `Timer` wired to `abortTrigger`, then cancel the timer in `finally` to avoid retaining the completer past completion. Do not rely on `Future.timeout()` alone; it stops awaiting, but the underlying transfer keeps running.
- Reuse the same `abortTrigger` (or race a timeout with a caller-supplied `Future<void>? cancel`) to abort in-flight requests when a user leaves a screen.

```dart
final timedOut = Completer<void>();
final timer = Timer(timeout, timedOut.complete);

final request = http.AbortableRequest(
    method,
    Uri.https(host, '/v1/$path', queryParameters),
    abortTrigger: timedOut.future,
  )
  ..headers['Accept'] = 'application/json'
  ..headers['Authorization'] = 'Bearer $token';

if (body != null) {
  request
    ..headers['Content-Type'] = 'application/json'
    ..bodyBytes = utf8.encode(jsonEncode(body));
}

try {
  final response = await http.Response.fromStream(await client.send(request));
  // Validate statusCode and decode bodyBytes here.
} finally {
  timer.cancel();
}
```

## Parsing Responses and Typed Errors

Check the response before decoding, validate JSON shapes explicitly, and report every failure with a clear type. Never return `null` to signal an error.

1. **Check `statusCode` first**: Accept only the success codes documented by the API (typically `200..299`). Do not decode error bodies as domain data.
2. **Handle empty bodies**: Skip JSON decoding when `response.bodyBytes.isEmpty` (for example, `204 No Content` on `DELETE`).
3. **Decode UTF-8 explicitly**: Decode with `jsonDecode(utf8.decode(response.bodyBytes))`. `response.body` falls back to Latin-1 if the server omits a charset and the content type is not `application/json`.
4. **Validate JSON shape with patterns**: In `fromJson`, match the expected structure using a Dart pattern and throw `FormatException` when it does not match.

```dart
factory Reading.fromJson(Object? json) {
  if (json case {'id': final String id, 'status': final String status}) {
    final parsed = ReadingStatus.values.asNameMap()[status];
    if (parsed != null) return Reading(id: id, status: parsed);
  }
  throw const FormatException('Unexpected reading JSON');
}
```

Map all four failure modes to app-owned exception types (such as a `sealed class ApiException implements Exception`) inside the service, preserving HTTP status codes:

1. **Time limit / cancellation**: `on http.RequestAbortedException` -> `RequestTimeoutException`. **Catch this before `http.ClientException`** because `RequestAbortedException` is a subtype of `ClientException`.
2. **No response (offline, DNS, dropped socket)**: `on http.ClientException` -> `NetworkException`.
3. **Non-success status code**: `StatusException(response.statusCode)`.
4. **Malformed JSON or unexpected shape**: `on FormatException` -> `BadResponseException`.

- Always use typed `on` clauses. Never use a bare `catch`, and never catch `Error`.
- **Conditional rule**: If the codebase already uses a `Result<T>` pattern (`Ok` / `Error`), return `Result.error(apiException)` from the service instead of throwing.

## Retries and Bounded Polling

Keep retry and polling policies in the data layer (service or repository), never in widgets.

### Retries

Wrap the injected `http.Client` with `RetryClient` from `package:http/retry.dart` for safe, idempotent requests only.
- By default, `RetryClient` retries only `503` up to 3 times (500 ms initial delay, 1.5x backoff) and does **not** retry thrown exceptions unless `whenError` is provided.
- Retry `GET` (and safe idempotent endpoints like `DELETE` when appropriate) on `502`, `503`, `504`, and `http.ClientException`.
- **Never auto-retry `POST`**: The first attempt may have already succeeded on the server, creating duplicate records. Keep a direct reference to the inner `client` for non-idempotent requests.
- `RetryClient` automatically forwards `RequestAbortedException` without retrying.

```dart
final retryingClient = RetryClient.withDelays(
  client,
  const [Duration(milliseconds: 500), Duration(seconds: 1), Duration(seconds: 2)],
  when: (response) => const {502, 503, 504}.contains(response.statusCode),
  whenError: (error, _) => error is http.ClientException,
);
```

### Bounded Polling

- Implement polling loops in the service or repository, never inside `build()`.
- Wait a fixed `interval` between attempts, return immediately on a terminal state, and throw a timeout exception after `maxAttempts`.
- Stop polling when the requesting screen is closed (for example, by passing a cancellation `Future<void>` or checking a cancellation flag before each delay and request).

## Connecting to the UI Layer

- Start initial loads from a view model or `initState()`, never from `build()`.
- While a submit action is running, disable the submit button (or guard the command with a `running` flag) to prevent duplicate requests.
- In the view model, catch `on Exception`, store the error in UI state, and render an error message with a retry action. Uncaught exceptions thrown from button callbacks (`onPressed`) are forwarded to `PlatformDispatcher` and are not shown to the user.
- When using `FutureBuilder`, handle all three states explicitly: `snapshot.hasData`, `snapshot.hasError`, and the loading fallback.
- **Background JSON parsing**: Only for very large JSON payloads (where parsing risks exceeding the 16 ms frame budget), offload decoding with `compute(parseItems, utf8.decode(response.bodyBytes))` using a top-level or static function. Do not pass `http.Response` or `Future` objects across isolates.

## Testing with MockClient

Test the service without a live server by injecting `MockClient` from `package:http/testing.dart`.

Cover all five scenarios:
1. **Success**: Valid 2xx response parses into the expected model; verify URI, method, headers, and encoded JSON body.
2. **Error status code**: Non-2xx response throws `StatusException` with the status code (and verify `POST` is called once, not retried).
3. **Network failure**: Handler throws `http.ClientException` -> service throws `NetworkException`.
4. **Timeout / abort**: `MockClient` does not abort automatically; use `MockClient.streaming` to await `(request as http.Abortable).abortTrigger` and throw `http.RequestAbortedException(request.url)` -> service throws `RequestTimeoutException`.
5. **Malformed body**: 2xx response with invalid JSON or wrong shape -> service throws `BadResponseException`.

## Implementation Workflow

Copy and track this checklist when implementing a new HTTP integration:

```text
Task Progress:
- [ ] 1. Add `package:http` and configure Android/macOS permissions
- [ ] 2. Define typed models with pattern-validated `fromJson` and sealed `ApiException` types
- [ ] 3. Implement stateless API service accepting `http.Client`, using `AbortableRequest` timeouts and `RetryClient` for safe methods only
- [ ] 4. Instantiate and dispose the `http.Client` / service in the stateful app root widget
- [ ] 5. Wire view model / UI with loading, error + retry, data states, and disabled submit button while running
- [ ] 6. Add `MockClient` unit tests for success, error status, `ClientException`, timeout, and malformed JSON
- [ ] 7. Run `flutter analyze` and `flutter test`, then fix all issues
```

### Verification Feedback Loop

After implementing or modifying the service, UI integration, and tests:
1. Run `flutter analyze`.
2. Run `flutter test`.
3. If either command reports warnings, lints (such as undisposed clients), or test failures, fix the root cause and re-run both commands until both pass with zero issues.

## Reference Examples

Read the tested worked examples in this skill directory when implementing or verifying the full pattern:

- Read [examples/reading_api.dart](examples/reading_api.dart) for a complete, tested REST API service demonstrating `sealed class ApiException`, pattern-validated `fromJson`, `AbortableRequest` timeouts, `RetryClient.withDelays` restricted to safe methods (`GET`/`DELETE`), empty-body handling, and bounded polling.
- Read [examples/reading_api_test.dart](examples/reading_api_test.dart) when writing unit tests to see how to assert non-retried `POST` errors with `MockClient` and simulate `AbortableRequest` timeouts with `MockClient.streaming`.
