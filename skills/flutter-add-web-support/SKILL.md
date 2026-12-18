---
name: flutter-add-web-support
description: Makes an existing Flutter mobile app work well in a web browser, including web-safe code, a URL and browser tab title for every screen, real links and selectable text, and an installable PWA manifest. Use when adding the web platform to an app, shipping a Flutter app on the web, or fixing refresh, back button, deep link, or copy and paste behavior in a browser.
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:48:51 GMT
---
# Adding Web Support to a Flutter App

## Contents

- [Task Workflow](#task-workflow)
- [Enabling the Web Platform](#enabling-the-web-platform)
- [Making Code Web-Safe](#making-code-web-safe)
- [Designing URL-Driven Navigation](#designing-url-driven-navigation)
- [Setting Browser Tab Titles](#setting-browser-tab-titles)
- [Implementing Real Links and Selectable Text](#implementing-real-links-and-selectable-text)
- [Supporting Browser Input and Window Sizes](#supporting-browser-input-and-window-sizes)
- [Configuring Installability and Caching](#configuring-installability-and-caching)
- [Verifying in the Browser and Tests](#verifying-in-the-browser-and-tests)

## Task Workflow

Copy this checklist to track progress when adding web support to an existing Flutter app:

```text
Web Support Progress:
- [ ] 1. Add web/ scaffolding and update template metadata in index.html and manifest.json
- [ ] 2. Audit dependencies and remove dart:io, Isolate, and legacy JS interop usage
- [ ] 3. Run `flutter build web` -> review errors -> fix until compilation succeeds
- [ ] 4. Configure URL-driven declarative routing, path URL strategy, and 404 handling
- [ ] 5. Implement centralized route-driven browser tab titles
- [ ] 6. Replace link-like navigation with `Link` and wrap page bodies in `SelectionArea`
- [ ] 7. Verify desktop/browser input (hover, cursors, focus, scrollbars) and responsive layout
- [ ] 8. Confirm PWA manifest metadata and remove any legacy service worker code
- [ ] 9. Verify in Chrome (deep links, reload, back/forward, titles, text selection, new-tab links)
- [ ] 10. Add widget tests for tab titles and deep links -> run `flutter test` -> fix failures
```

## Enabling the Web Platform

Add the `web/` directory (`index.html`, `manifest.json`, icons) without modifying existing Dart code:

```bash
flutter create . --platforms web
```

Run and build commands:
- **Debug in Chrome**: `flutter run -d chrome` (or `flutter run -d chrome --wasm`)
- **Production release**: `flutter build web` (or `flutter build web --wasm`)

Replace template placeholders immediately:
- In `web/index.html`: update `<title>` and `<meta name="description" content="...">`.
- In `web/manifest.json`: update `name`, `short_name`, and `description` with the app's real branding.

## Making Code Web-Safe

Browser environments lack native OS APIs, file systems, and Dart isolates. Apply these rules across the codebase:

- **Eliminate `dart:io` from web code**: Calling `Platform.isAndroid`, `Platform.isIOS`, or other `Platform.is*` getters throws `UnsupportedError` on the web, and no local file system exists. Use `kIsWeb` and `defaultTargetPlatform` from `package:flutter/foundation.dart` for runtime platform checks.
- **Use conditional imports for divergent implementations**: Check `dart.library.js_interop` (not `dart.library.html` or `dart.library.js`, which are unsupported under WebAssembly):
  ```dart
  import 'platform_stub.dart'
      if (dart.library.js_interop) 'platform_web.dart'
      if (dart.library.io) 'platform_io.dart';
  ```
- **Audit plugins**: Verify every plugin in `pubspec.yaml` lists Web support on pub.dev. Replace unsupported plugins or guard their usage behind `kIsWeb` and conditional imports.
- **Remove isolates on web**: Dart `Isolate` APIs are unsupported on the web. Run lightweight work asynchronously on the main event loop or use browser Web Workers via JS interop if offloading is required.
- **Use modern JS interop**: Access browser APIs exclusively through `package:web` and `dart:js_interop`. Do not import deprecated libraries (`dart:html`, `dart:js`, `dart:js_util`, or `package:js`).

**Discovery feedback loop**: Run `flutter build web` (and `flutter build web --no-deprecated-js-interop` on Flutter 3.50+ to catch legacy interop) and launch `flutter run -d chrome`. Review compiler import trees and runtime errors, fix or guard each unsupported import/plugin, and re-run until both build and startup succeed cleanly.

## Designing URL-Driven Navigation

Users expect to reload any page, share its URL, and use browser back/forward buttons.

- **Use declarative routing**: Follow the `flutter-setup-declarative-routing` skill to configure the router itself.
- **Give every stayable screen its own path**: Every screen a user can remain on must map to a route path.
- **Build screens from URL parameters alone**: Pass resource IDs in path or query parameters (e.g., `/items/:id`) and fetch or resolve data from the ID. Do not pass in-memory model objects via `extra` or constructor arguments as the sole data source, because doing so breaks reloads and deep links.
- **Update the address bar on navigation**: With `go_router`, navigate with `context.go(...)`. Avoid `Navigator.push` or `context.push` for addressable screens because imperative pushes do not update the browser URL bar by default (`GoRouter.optionURLReflectsImperativeAPIs` defaults to `false`).
- **Handle unknown routes and IDs**: Render a dedicated not-found page for unmatched paths and for valid paths whose ID does not resolve to a record.
- **Use path URLs instead of `#` fragments**:
  1. Add `flutter_web_plugins` as an SDK dependency in `pubspec.yaml`:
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
       runApp(const MyApp());
     }
     ```
  3. Configure the production web server to rewrite unknown paths to `/index.html`, excluding static assets (e.g., `/assets/**`, `/canvaskit/**`, `/icons/**`, `/main.dart.*`) so missing assets return a real `404`.
  4. If hosting at a non-root subpath (e.g., `example.com/app/`), set `<base href="/app/">` in `web/index.html`.

## Setting Browser Tab Titles

On the web, `Title` (created by `MaterialApp.title` or `onGenerateTitle`) sets the browser tab title. Relying on a single app-wide title leaves every tab and history entry identical. Placing a `Title` widget inside each screen also fails on back navigation because `Title` only updates when first built or when its `title` property changes.

**Required pattern**: Compute and apply the tab title from one central place on every navigation event.

Read [examples/web_app.dart](examples/web_app.dart) for the complete reference implementation before wiring up titles.

### With `go_router`

Listen to `router.routerDelegate` and call `SystemChrome.setApplicationSwitcherDescription`. Guard against the initial frame before the router matches the first URL:

```dart
const appTitle = 'Demo Shop';
const _brandColor = Color(0xFF3F51B5);

String pageTitle(GoRouterState state) => switch (state.name) {
  'help' => 'Help | $appTitle',
  'helpTopic' => '${state.pathParameters['topic']} help | $appTitle',
  _ => appTitle,
};

// Inside the root app State:
@override
void initState() {
  super.initState();
  widget.router.routerDelegate.addListener(_updateTitle);
}

@override
void dispose() {
  widget.router.routerDelegate.removeListener(_updateTitle);
  super.dispose();
}

void _updateTitle() {
  final router = widget.router;
  if (router.routerDelegate.currentConfiguration.isEmpty) return;
  SystemChrome.setApplicationSwitcherDescription(
    ApplicationSwitcherDescription(
      label: pageTitle(router.state),
      primaryColor: _brandColor.toARGB32(),
    ),
  );
}
```

### Without a Router Package

Attach a `NavigatorObserver` and call `SystemChrome.setApplicationSwitcherDescription` inside `didPush`, `didPop`, `didReplace`, and `didRemove` using the active route's `settings.name`.

If the app is localized, compute localized page titles using the active `AppLocalizations`.

## Implementing Real Links and Selectable Text

### Real Anchor Links

For navigation that web users expect to behave like a hyperlink (help topics, legal pages, navigation items, external sites), use `Link` from `package:url_launcher/link.dart` instead of plain `onPressed` / `onTap` handlers:

```dart
import 'package:url_launcher/link.dart';

Link(
  uri: Uri.parse('/help/shipping'), // Works for in-app Router paths and external https:// URLs
  builder: (context, followLink) =>
      TextButton(onPressed: followLink, child: const Text('Shipping')),
)
```

On the web, `Link` renders a real HTML anchor so browsers preview the URL on hover, support middle-click/Ctrl-click to open in a new tab, and expose "Copy link address". After adding in-app `Link` widgets, follow at least one on every platform the app ships on to verify navigation works everywhere.

### Selectable Text

Flutter text is not selectable by default. Wrap the body of each page in `SelectionArea` so users can highlight and copy text:

```dart
Scaffold(
  appBar: AppBar(title: Text(heading)),
  body: SelectionArea(
    child: ListView(
      children: [
        const Text('Orders ship within two business days.'),
        SelectionContainer.disabled(
          child: ElevatedButton(onPressed: onAction, child: const Text('Continue')),
        ),
      ],
    ),
  ),
)
```

Wrap interactive controls or decorative labels that should not be included in drag-selections with `SelectionContainer.disabled`. See [examples/web_app.dart](examples/web_app.dart) for a complete page combining `SelectionArea` and `Link`.

## Supporting Browser Input and Window Sizes

Desktop and mobile browsers introduce pointer, keyboard, and arbitrary viewport sizes:

- **Hover & cursors**: Verify Material widgets show hover highlights and pointer cursors. For custom interactive widgets, wrap them in `MouseRegion(cursor: SystemMouseCursors.click, ...)` and handle `onEnter`/`onExit`.
- **Scrollbars**: Ensure primary scrollable views display usable scrollbars on desktop/web (`Scrollbar` with `thumbVisibility: true` where persistent scrollbars are expected).
- **Keyboard focus & tab traversal**: Verify interactive controls show visible focus indicators and follow logical Tab order. Wrap custom controls in `FocusableActionDetector` and group multi-column forms or panels with `FocusTraversalGroup`.
- **Responsive window resizing**: Confirm layouts adapt smoothly from narrow phone-sized browser windows to wide desktop windows. Follow the `flutter-build-responsive-layout` skill for breakpoint and layout patterns.

## Configuring Installability and Caching

### Make the App Installable (PWA)

A web app is installable when served over HTTPS (or `localhost` / `127.0.0.1`) and its HTML links a valid manifest (`<link rel="manifest" href="manifest.json">`) containing:
- `name` (and/or `short_name`)
- `start_url`
- `display` (e.g., `"standalone"`)
- `icons` including both `192x192` and `512x512` PNGs
- `prefer_related_applications` set to `false` or omitted

`flutter create . --platforms web` generates `web/manifest.json` and default icons. Replace placeholder names/icons with real values and confirm `web/index.html` links `manifest.json`.

### Do Not Add a Caching Service Worker by Default

A service worker is **not** required for PWA installability, and Flutter no longer generates or registers a caching service worker.

- **If offline support is NOT an explicit requirement**: Do not write a custom caching service worker; hand-written caches frequently serve stale app versions.
- **Clean up legacy initialization code**: Remove deprecated `serviceWorkerVersion` variables, `navigator.serviceWorker.register('flutter_service_worker.js')`, `serviceWorkerSettings`, and `_flutter.loader.loadEntrypoint()` from `web/index.html` or custom `web/flutter_bootstrap.js`. Use `<script src="flutter_bootstrap.js" async></script>` (or `_flutter.loader.load()` in custom bootstrap scripts).
- **Handle cache busting with HTTP headers and content hashing**: Build with `flutter build web --web-content-hash` (Flutter 3.50+). Configure server `Cache-Control` headers so `index.html`, `flutter_bootstrap.js`, and `404.html` revalidate (`max-age=0, must-revalidate`) while hashed `assets/**` and `main.dart.*.+(js|wasm|mjs)` are cached immutably (`public, max-age=31536000, immutable`).
- **If offline support IS explicitly required**: Use standard tooling (such as Workbox) fed by `build/web/precache_manifest.json` generated by `--web-content-hash`.

## Verifying in the Browser and Tests

Run the following verification loop before finishing:

1. **Build check**: Confirm `flutter build web` completes without errors or unsupported-import warnings.
2. **Manual browser checks in Chrome** (`flutter run -d chrome` or serving `build/web`):
   - Open a nested page's URL directly in the address bar and confirm it renders without prior navigation state.
   - Reload the nested page and verify it restores cleanly.
   - Click browser Back and Forward and verify both screen content and the browser tab title update on every transition.
   - Drag-select and copy body text.
   - Hover over a `Link` to confirm the URL preview, and open it in a new tab.
3. **Automated widget tests**: Read [examples/web_app_test.dart](examples/web_app_test.dart) and add tests covering:
   - Tab title updates on forward navigation and back navigation (mocking `SystemChannels.platform` for `SystemChrome.setApplicationSwitcherDescription`).
   - Opening a nested deep link via `initialLocation` and verifying both the rendered screen and its tab title.
   - Following an in-app `Link` (verifying `Link.uri` and simulating the `pushRouteInformation` platform message on `flutter/navigation`).
4. **Run tests**: Execute `flutter test` -> review failures -> fix -> re-run until all tests pass.
