---
name: flutter-setup-declarative-routing
description: Configure `MaterialApp.router` using a package like `go_router` for advanced URL-based navigation. Use when developing web applications or mobile apps that require specific deep linking and browser history support, or when routes must be guarded (for example pages for signed-in users).
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:51:33 GMT
---
# Configuring Declarative Routing and Deep Linking in Flutter

## Contents

- [Routing Architecture and Defaults](#routing-architecture-and-defaults)
- [Guarding Routes with Reactive Redirects](#guarding-routes-with-reactive-redirects)
- [Setup Workflow](#setup-workflow)
- [Platform Deep Linking Configuration](#platform-deep-linking-configuration)
- [Examples](#examples)

## Routing Architecture and Defaults

Default to `go_router` with `MaterialApp.router` (or `CupertinoApp.router`) for apps that require deep links, web URL synchronization, nested navigation shells, or route guards. Routing packages like `go_router` are declarative and consistently reconstruct the same screen stack when a deep link arrives.

Choose the routing mechanism based on the navigation need:

- **Deep-linkable screens, web apps, and guarded flows**: Use `GoRouter` and `context.go()` / `context.goNamed()`.
- **Ephemeral, non-deep-linkable overlays** (dialogs, bottom sheets, transient modals): Use `Navigator.push()` / `showDialog()` alongside `GoRouter`. Note that removing a page-backed `GoRoute` also removes any pageless routes above it.
- **Avoid `MaterialApp.routes` named routes**: They always push on top of the current stack on deep links and break the web browser forward button.

### Core `GoRouter` Patterns

- **Path and query parameters**: Define segments with `:param` and read them via `state.pathParameters['param']` and `state.uri.queryParameters['key']`.
- **Child routes**: Nest `GoRoute` entries inside a parent route's `routes` list (omit leading `/` on child paths) to stack screens with automatic back navigation.
- **Persistent shells**: Use `ShellRoute` for shared chrome (such as a `BottomNavigationBar`), or `StatefulShellRoute.indexedStack` with `StatefulShellBranch` to preserve per-tab navigation state and switch tabs with `navigationShell.goBranch(index)`.
- **Custom transitions**: Provide `pageBuilder` returning `CustomTransitionPage` with `key: state.pageKey` and a `transitionsBuilder`.
- **Error handling**: Provide `errorBuilder` / `errorPageBuilder`, or `onException` (which supersedes error builders) to handle unmatched URLs and `GoException`.
- **State restoration**: Supply `restorationScopeId` on `MaterialApp.router`, `GoRouter`, and any `ShellRoute`/`StatefulShellRoute`/`StatefulShellBranch`, and pass `restorationId` to pages built by `pageBuilder`.
- **Back navigation prevention**: Do not use `PopScope` or `WillPopScope` on page-backed `GoRouter` routes; use `go_router` exit/guard APIs instead.

## Guarding Routes with Reactive Redirects

*Verified against `go_router` 18.2.0. Top-level `redirect` with `refreshListenable` has used this form since `go_router` 5.*

Read [examples/auth_guard.dart](examples/auth_guard.dart) when implementing route protection, and read [examples/auth_guard_test.dart](examples/auth_guard_test.dart) when writing unit and widget tests for redirect logic and reactive auth state transitions.

Apply these rules regardless of your auth state source:

1. **Guard in the router, not in widgets or buttons**: Deep links, typed web URLs, browser back/forward navigation, and restored navigation state bypass buttons and open routes directly. Use `GoRouter.redirect`, which runs before every navigation.
2. **Extract a plain redirect function**: Express the decision as a pure function of current state and requested `Uri` returning a target path or `null` to allow navigation. This lets you unit test every case without instantiating a router.
3. **Protect by default**: Maintain an explicit set of public paths and treat every other path as protected so newly added routes are never accidentally exposed.
4. **React to state changes with `refreshListenable`**: Pass a `Listenable` representing auth state to `GoRouter.refreshListenable`. Whenever it notifies, `GoRouter` re-runs `redirect`, moving signed-out users off protected pages and advancing signed-in users without any navigation call in sign-in or sign-out handlers.
   - If your auth state is a `Stream`, wrap it in a small `ChangeNotifier` that listens to the stream, calls `notifyListeners()`, and cancels the `StreamSubscription` in `dispose()`.
   - Do **not** use `GoRouterRefreshStream`; it was removed in `go_router` 5.
5. **Prevent redirect loops**: Never redirect from the sign-in path to itself, and return `null` when the user is already on an allowed route. `redirectLimit` (default `5`) only converts a loop into an error screen.
6. **Preserve and validate the return destination**: Attach the requested location as a query parameter (e.g., `from`) when redirecting to sign-in, and redirect back after sign-in. Accept only in-app paths starting with a single `/` (reject `//`, external schemes, and the sign-in path itself) to prevent open-redirect vulnerabilities.
7. **Wait for unknown startup state**: If auth state loads asynchronously at startup, await it before creating `GoRouter` or route to a splash path until the state resolves. Do not evaluate access rules against an uninitialized default.
8. **Enforce authorization on the server**: A router redirect hides UI screens; it does not secure data. Validate permissions on every backend request.
9. **Choosing `redirect` vs. `onEnter`**: `onEnter` (`go_router` 16.3.0+) runs once per navigation before `redirect` and returns `Allow` or `Block` to cancel navigation without going elsewhere. Keep using `redirect` for auth flows that send signed-out users to a sign-in page.

## Setup Workflow

Copy this checklist to track progress:

```markdown
Task Progress:
- [ ] 1. Create or open Flutter project and add `go_router`
- [ ] 2. Configure `GoRouter` and wire `MaterialApp.router`
- [ ] 3. Add reactive auth redirect guard (if routes require authentication)
- [ ] 4. Configure platform deep linking (iOS / Android / Web)
- [ ] 5. Validate routes, guards, and deep links; fix any errors
```

### Step 1: Project and Dependencies

- **If creating a new app**:
  ```bash
  flutter create deeplink_cookbook
  cd deeplink_cookbook
  flutter pub add go_router material_ui
  ```
- **If updating an existing app**:
  ```bash
  flutter pub add go_router material_ui
  ```

### Step 2: Wire `GoRouter`

Define top-level and nested `GoRoute` entries in `lib/main.dart` (or a dedicated router module) and pass the `GoRouter` instance to `MaterialApp.router(routerConfig: router)`. For gradual migration from `Navigator`, start with `/` in `GoRouter` and convert screens to `GoRoute` incrementally.

### Step 3: Add Reactive Route Guards (If Applicable)

Implement a pure redirect function and connect your auth `Listenable` via `refreshListenable`. Follow [examples/auth_guard.dart](examples/auth_guard.dart) and mirror the test coverage in [examples/auth_guard_test.dart](examples/auth_guard_test.dart).

### Step 4: Configure Platforms

Apply the required configuration from [Platform Deep Linking Configuration](#platform-deep-linking-configuration) for each target platform.

### Step 5: Validate and Iterate

Run the validation loop until all checks pass:

1. Run `flutter test` to verify pure redirect logic and widget-level `refreshListenable` navigation.
2. Open Flutter DevTools -> **Deep Links** tab (supports both Android and iOS since Flutter 3.27) and import the project to verify manifest, entitlements, and hosted domain association files.
3. Test deep link dispatch on targets:
   - **Android**: `adb shell 'am start -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d "https://<web-domain>/details"' <package-name>`
   - **iOS Simulator**: `xcrun simctl openurl booted https://<web-domain>/details`
   - **Web**: Run `flutter run -d chrome` and test direct URL entry plus browser back/forward buttons.
4. Review errors, fix configuration or route definitions, and re-run validation.

## Platform Deep Linking Configuration

### Flutter Deep Link Flag (Android and iOS)

Starting in Flutter 3.27, Flutter's default deep link handler is enabled by default.

- **If using Flutter < 3.27 with `go_router`**: Manually opt in.
  - iOS (`ios/Runner/Info.plist`): `<key>FlutterDeepLinkingEnabled</key><true/>` (or `YES`).
  - Android (`AndroidManifest.xml` inside `<activity>`): `<meta-data android:name="flutter_deeplinking_enabled" android:value="true" />`.
- **If using a third-party deep link plugin** (such as `app_links`): Opt out of Flutter's default handler to prevent conflicts.
  - iOS (`ios/Runner/Info.plist`): `<key>FlutterDeepLinkingEnabled</key><false/>` (or `NO`).
  - Android (`AndroidManifest.xml` inside `<activity>`): `<meta-data android:name="flutter_deeplinking_enabled" android:value="false" />`.

### iOS Universal Links

1. **Add Associated Domains**:
   - In Xcode: open `ios/Runner.xcworkspace`, select top-level **Runner** -> **Runner** target -> **Signing & Capabilities** -> **+ Capability** -> **Associated Domains**, and add `applinks:<web-domain>`.
   - Or edit `ios/Runner/Runner.entitlements` inside `<dict>`:
     ```xml
     <key>com.apple.developer.associated-domains</key>
     <array>
       <string>applinks:example.com</string>
     </array>
     ```
2. **Host `apple-app-site-association`** (JSON format, **no `.json` extension**) at `https://<web-domain>/.well-known/apple-app-site-association`, using `<team-id>.<bundle-id>` for `appIDs`:
   ```json
   {
     "applinks": {
       "details": [
         {
           "appIDs": ["S8QB4VV633.com.example.deeplinkCookbook"],
           "components": [{ "/": "/*" }]
         }
       ]
     }
   }
   ```

### Android App Links

1. **Update `android/app/src/main/AndroidManifest.xml`** inside the `.MainActivity` `<activity>` tag:
   ```xml
   <intent-filter android:autoVerify="true">
     <action android:name="android.intent.action.VIEW" />
     <category android:name="android.intent.category.DEFAULT" />
     <category android:name="android.intent.category.BROWSABLE" />
     <data android:scheme="http" android:host="example.com" />
     <data android:scheme="https" />
   </intent-filter>
   ```
2. **Host `assetlinks.json`** at `https://<web-domain>/.well-known/assetlinks.json` with your Android `package_name` and signing key `sha256_cert_fingerprints` (from Play Console App Integrity or `keytool -list -v -keystore <path>`):
   ```json
   [{
     "relation": ["delegate_permission/common.handle_all_urls"],
     "target": {
       "namespace": "android_app",
       "package_name": "com.example.deeplink_cookbook",
       "sha256_cert_fingerprints": ["FF:2A:CF:..."]
     }
   }]
   ```

### Web URL Strategy

By default, Flutter web reads deep links from the URL hash fragment (`/#/path/to/app/screen`). To use clean path URLs (`/path/to/app/screen`):

1. Add the SDK dependency in `pubspec.yaml`:
   ```yaml
   dependencies:
     flutter:
       sdk: flutter
     flutter_web_plugins:
       sdk: flutter
   ```
2. Call `usePathUrlStrategy()` before `runApp`:
   ```dart
   import 'package:flutter_web_plugins/url_strategy.dart';

   void main() {
     usePathUrlStrategy();
     runApp(MaterialApp.router(routerConfig: router));
   }
   ```
3. Configure your web server to rewrite unknown paths to `index.html`, and update `<base href="/subpath/">` in `web/index.html` if hosting at a non-root path.

## Examples

### Basic Declarative Router (`lib/main.dart`)

```dart
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

void main() => runApp(MaterialApp.router(routerConfig: router));

/// Handles '/' and '/details'.
final router = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => Scaffold(
        appBar: AppBar(title: const Text('Home Screen')),
      ),
      routes: [
        GoRoute(
          path: 'details',
          builder: (_, _) => Scaffold(
            appBar: AppBar(title: const Text('Details Screen')),
          ),
        ),
      ],
    ),
  ],
);
```

### Reactive Auth Redirect Guard ([examples/auth_guard.dart](examples/auth_guard.dart))

```dart
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

const signInPath = '/sign-in';

/// Paths anyone may open. Everything else needs a signed-in user, so a new
/// route is protected unless it is added here.
const _publicPaths = {'/', signInPath};

/// Decides where a navigation should end up. Returns null to let it through.
///
/// A plain function, so it can be unit tested without a router.
String? authRedirect({required bool signedIn, required Uri location}) {
  final atSignIn = location.path == signInPath;

  if (!signedIn) {
    if (_publicPaths.contains(location.path)) return null;
    // Remember where the user was going.
    return Uri(
      path: signInPath,
      queryParameters: {'from': location.toString()},
    ).toString();
  }

  if (atSignIn) return _inAppPath(location.queryParameters['from']) ?? '/';
  return null;
}

/// Accepts only paths inside the app, so a crafted link cannot send the user
/// to another site after sign-in.
String? _inAppPath(String? from) {
  if (from == null || !from.startsWith('/') || from.startsWith('//')) {
    return null;
  }
  final uri = Uri.tryParse(from);
  if (uri == null || uri.path == signInPath) return null;
  return from;
}

/// Builds the router. [auth] tells it when to run [authRedirect] again and
/// [isSignedIn] reads the current answer.
GoRouter buildRouter({
  required Listenable auth,
  required bool Function() isSignedIn,
  required List<RouteBase> routes,
}) {
  return GoRouter(
    routes: routes,
    // Runs before every navigation: taps, deep links, browser URLs, and
    // restored state.
    redirect: (context, state) =>
        authRedirect(signedIn: isSignedIn(), location: state.uri),
    // Runs the redirect again whenever the auth state changes, so signing
    // out leaves a protected page without any widget navigating.
    refreshListenable: auth,
  );
}
```

### Guard Unit and Widget Tests ([examples/auth_guard_test.dart](examples/auth_guard_test.dart))

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'auth_guard.dart';

void main() {
  group('authRedirect', () {
    String? go(String location, {required bool signedIn}) =>
        authRedirect(signedIn: signedIn, location: Uri.parse(location));

    test('protects routes by default and preserves in-app return path', () {
      expect(go('/', signedIn: false), isNull);
      expect(
        go('/orders/7?tab=items', signedIn: false),
        '/sign-in?from=%2Forders%2F7%3Ftab%3Ditems',
      );
      expect(
        go('/sign-in?from=%2Forders%2F7%3Ftab%3Ditems', signedIn: true),
        '/orders/7?tab=items',
      );
      expect(
        go('/sign-in?from=https%3A%2F%2Fevil.example', signedIn: true),
        '/',
      );
      expect(go('/sign-in?from=%2F%2Fevil.example', signedIn: true), '/');
    });
  });

  testWidgets('the router follows sign-in and sign-out', (tester) async {
    final signedIn = ValueNotifier(false);
    addTearDown(signedIn.dispose);

    Widget page(String name) => Text(name, textDirection: TextDirection.ltr);
    final router = buildRouter(
      auth: signedIn,
      isSignedIn: () => signedIn.value,
      routes: [
        GoRoute(path: '/', builder: (_, _) => page('home')),
        GoRoute(path: signInPath, builder: (_, _) => page('sign-in')),
        GoRoute(path: '/orders/:id', builder: (_, _) => page('order')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      WidgetsApp.router(routerConfig: router, color: const Color(0xFF000000)),
    );

    router.go('/orders/7');
    await tester.pumpAndSettle();
    expect(find.text('sign-in'), findsOneWidget);

    signedIn.value = true;
    await tester.pumpAndSettle();
    expect(find.text('order'), findsOneWidget);

    signedIn.value = false;
    await tester.pumpAndSettle();
    expect(find.text('sign-in'), findsOneWidget);
  });
}
```
