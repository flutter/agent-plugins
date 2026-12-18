---
name: flutter-setup-localization
description: Add `flutter_localizations` and `intl` dependencies, enable "generate true" in `pubspec.yaml`, and create an `l10n.yaml` configuration file. Use when initializing localization support for a new Flutter project, or when localizing an existing app (finding every user-facing string, adding languages, and adding a language picker whose choice persists).
metadata:
  model: models/gemini-4-neon
  last_modified: Mon, 14 Dec 2026 15:48:48 GMT
---
# Internationalizing Flutter Apps

## Contents
- [Setup and Configuration](#setup-and-configuration)
- [Authoring ARB Messages](#authoring-arb-messages)
- [Auditing and Extracting Strings](#auditing-and-extracting-strings)
- [Runtime Locale Switching and Persistence](#runtime-locale-switching-and-persistence)
- [Layout, RTL, and Platform Configuration](#layout-rtl-and-platform-configuration)
- [Verification Workflow](#verification-workflow)
- [Examples](#examples)

## Setup and Configuration

### 1. Add Dependencies and Enable Generation
Run the following commands to add the localization SDK package and `intl`, then install them:

```bash
flutter pub add flutter_localizations --sdk=flutter
flutter pub add intl:any
flutter pub get
```

Enable code generation in `pubspec.yaml`:

```yaml
dependencies:
  flutter:
    sdk: flutter
  flutter_localizations:
    sdk: flutter
  intl: any

flutter:
  generate: true
```

### 2. Configure `l10n.yaml`
Create `l10n.yaml` in the project root:

```yaml
arb-dir: lib/l10n
template-arb-file: app_en.arb
output-localization-file: app_localizations.dart
untranslated-messages-file: l10n_untranslated.json
```

Apply these rules to `l10n.yaml`:
- **Never set `synthetic-package`**. `package:flutter_gen` has been removed, and `synthetic-package: true` causes an error.
- Set `output-dir` only when generating Dart files outside `arb-dir`.
- Import generated classes directly from source (e.g., `import 'l10n/app_localizations.dart';`), never from `package:flutter_gen/gen_l10n/...`.
- Use `nullable-getter: false` to avoid `!` on `AppLocalizations.of(context)`.
- Use `preferred-supported-locales: [en_US]` when the default fallback locale should not be alphabetical.
- Use `use-escaping: true` if messages contain literal `{`, `}`, or `'`.

Run `flutter gen-l10n` (or `flutter pub get`) after editing `l10n.yaml` or any `.arb` file.

### 3. Configure App Delegates Conditionally
Inspect the app's imports before configuring `localizationsDelegates`:

- **If the app imports `package:material_ui/material_ui.dart` (Flutter 3.50+)**:
  - `GlobalMaterialLocalizations` comes from `material_ui`.
  - Pass `localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates]`.
  - Do **not** import `package:flutter_localizations/flutter_localizations.dart` in the same file without `show`/`hide` (causes `ambiguous_import`).
  - Do **not** use `AppLocalizations.localizationsDelegates` while it still references deprecated delegates. If the generated file triggers `deprecated_member_use`, add `header: '// ignore_for_file: deprecated_member_use'` to `l10n.yaml` and re-run `flutter gen-l10n`.
- **If the app imports `package:cupertino_ui/cupertino_ui.dart`**:
  - Pass `localizationsDelegates: [AppLocalizations.delegate, ...GlobalCupertinoLocalizations.delegates]`. If the app also uses Material widgets from `material_ui`, use `...GlobalMaterialLocalizations.delegates` instead.
- **If the app uses `WidgetsApp`**:
  - Import `package:flutter_localizations/flutter_localizations.dart show GlobalWidgetsLocalizations;` and pass `[AppLocalizations.delegate, GlobalWidgetsLocalizations.delegate]`.

For all app types:
- Pass `supportedLocales: AppLocalizations.supportedLocales` instead of a hand-written list so locales never drift from the `.arb` files.
- Use `onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle` instead of a static `title` string.
- For multi-variant languages (e.g., Simplified/Traditional Chinese), use `Locale.fromSubtags` with `languageCode`, `scriptCode`, and `countryCode` (e.g., `zh_Hans_CN`, `zh_Hant_TW`) and matching ARB filenames.

## Authoring ARB Messages

Follow these rules in the template ARB file (`app_en.arb`) and all translated ARB files:

- **One message per meaning**: Never reuse a key solely because the English text matches. A word used as a button verb and as a screen heading often translates differently in other languages.
- **Contextual keys and metadata**: Name keys after location and role (e.g., `cartCheckoutButton`, `settingsTitle`). Include a `description` on every template entry explaining UI context to translators.
- **Complete placeholder metadata**: Declare `type` and `example` for every placeholder.
- **Whole sentences only**: Never concatenate translated fragments or append units in Dart code. Express the entire sentence in one message using placeholders, `plural`, or `select` so each language controls word order and grammar.
- **Plurals**: Use ICU plural syntax with a `num` placeholder (`=0`, `=1`, `=2`, `few`, `many`, `other`; `other` is required).
- **Selects**: Use ICU `select` with a `String` placeholder for gender or discrete variants. Case matching is case-sensitive and falls back to `other`.
- **Numbers and currencies**: Use `int`, `double`, or `num` placeholders with a `NumberFormat` `format` (`compact`, `compactCurrency`, `compactSimpleCurrency`, `compactLong`, `currency`, `decimalPattern`, `decimalPatternDigits`, `decimalPercentPattern`, `percentPattern`, `scientificPattern`, `simpleCurrency`) and `optionalParameters` (e.g., `decimalDigits`).
- **Dates and times**: Use `DateTime` placeholders with a `DateFormat` skeleton `format` (e.g., `yMd`, `yMMMd`, `jm`, `Hm`).
- **Escaping**: With `use-escaping: true`, wrap literal `{...}` in single quotes (`'{literal}'`) and double single quotes (`''`) for a literal apostrophe.

## Auditing and Extracting Strings

Do not stop at the primary screens. Audit every file under `lib/` before considering the app localized.

### 1. Check All Text Sources
Inspect every widget, dialog, bottom sheet, snackbar, and loading, empty, and error state for:
- `Text` and `TextSpan`
- `InputDecoration` (`labelText`, `hintText`, `helperText`, `errorText`, `prefixText`, `suffixText`)
- Form field validator error messages
- Button, tab, chip, and menu labels
- `tooltip`, `semanticLabel`, and `Semantics(label: ...)`
- App title (`onGenerateTitle`)
- Interpolated or concatenated strings (counts, units, durations, prices)

### 2. Decouple Context-Free Layers
View models, repositories, services, enums, and models lack a `BuildContext`. Never hardcode user-facing strings or store English error messages in those layers. Return a typed enum or sealed error class from the logic layer, then map it to `AppLocalizations` in the UI layer.

### 3. Format Values for the Locale
Format all displayed numbers, currencies, percentages, dates, and times using ARB placeholder formats or `intl`'s `NumberFormat` / `DateFormat` with the active locale (`Localizations.localeOf(context).toLanguageTag()`). Never call `.toString()` or build manual date/currency strings.

### 4. Exclude Non-User-Facing Strings
Leave keys, route paths, JSON field names, analytics/log messages, and user- or server-generated content untouched.

### 5. Run the Search-and-Extract Loop
Work from a search rather than memory:
1. Search `lib/` for string literals (`'` and `"`, excluding `import`/`export`/`part` directives and generated `l10n/` files).
2. Move each user-facing literal into `app_en.arb` with a contextual key and `description`, add translations to every locale ARB file, and replace the literal with `AppLocalizations.of(context)!.<key>`.
3. Repeat the search until only non-user-facing literals remain.

## Runtime Locale Switching and Persistence

When the app lets users choose a language:
1. **Lift state above the app widget**: Hold `Locale?` in an app-level controller (e.g., `ChangeNotifier` or `ValueNotifier<Locale?>`) and pass it to `MaterialApp.locale` or `CupertinoApp.locale`. Use `null` to represent "follow system language".
2. **Build the picker dynamically**: Populate language options from `AppLocalizations.supportedLocales` (plus a "System default" option for `null`). Display each language in its own native name (e.g., `English`, `Español`, `العربية`), not translated into the current UI language.
3. **Persist on every change**: Store `locale.toLanguageTag()` via `shared_preferences` (or remove the key when set to `null`).
4. **Preload before `runApp`**: Call `WidgetsFlutterBinding.ensureInitialized()`, read the stored language tag, and construct the controller before calling `runApp` so the first frame renders in the saved language without a flash.
5. **Validate stored values**: Match the stored tag against `AppLocalizations.supportedLocales` and ignore unrecognized or removed locales (fall back to `null`).

## Layout, RTL, and Platform Configuration

- **Direction-aware layout**: Replace left/right APIs with directional equivalents so RTL locales (e.g., Arabic, Hebrew) mirror automatically:
  - `EdgeInsetsDirectional` instead of `EdgeInsets.only(left: ..., right: ...)`
  - `AlignmentDirectional` instead of `Alignment`
  - `PositionedDirectional` instead of `Positioned(left: ..., right: ...)`
  - `TextAlign.start` / `TextAlign.end` instead of `TextAlign.left` / `TextAlign.right`
- **Text expansion and overflow**: Translations are often 30–50% longer than English. Avoid fixed-width containers around text; wrap flexible text in `Expanded`/`Flexible` and verify every screen for `RenderFlex` overflow in all supported locales.
- **Scoped overrides**: Use `Localizations.override(context: context, locale: ..., child: Builder(...))` only when a specific subtree must render in a different locale from the app.
- **iOS Xcode project**: Register all supported languages in `ios/Runner.xcodeproj` (select `Runner` project -> **Info** tab -> **Localizations** -> `+`) so the App Store and iOS system dialogs recognize the app's supported locales.

## Verification Workflow

Copy this checklist to track localization progress:

```markdown
Task Progress:
- [ ] Add `flutter_localizations` and `intl` dependencies; enable `generate: true` in `pubspec.yaml`
- [ ] Create `l10n.yaml` (no `synthetic-package`) and template/locale `.arb` files
- [ ] Configure `localizationsDelegates` (matching `material_ui` vs `flutter/material.dart`), `supportedLocales`, and `onGenerateTitle`
- [ ] Search `lib/` for string literals and extract all user-facing strings (including dialogs, validators, tooltips, semantics, and error/empty states)
- [ ] Refactor context-free layers to return typed enums/errors mapped in the UI
- [ ] Replace manual number, currency, date, and plural formatting with ARB/`intl`
- [ ] Implement and persist user locale switching (preloaded before `runApp`)
- [ ] Audit RTL directional widgets, overflow, and iOS Xcode localizations
- [ ] Run validation loop and widget tests
```

Execute this validation loop until all checks pass with zero errors:
1. Run `flutter gen-l10n` and inspect `l10n_untranslated.json` (and CLI output). Every supported locale must have zero untranslated messages.
2. Run `flutter analyze` to catch `ambiguous_import`, `deprecated_member_use`, or missing localization getters.
3. Run `flutter test` including:
   - A widget test that pumps main screens with `locale` set to a non-template locale and asserts template-language strings are absent.
   - A persistence test using `SharedPreferences.setMockInitialValues` that saves a locale, rebuilds the app from the stored preferences, and verifies the saved locale is active.

## Examples

### Template ARB with Placeholders, Plurals, Formatting, and Selects

```json
{
  "@@locale": "en",
  "appTitle": "ShopMate",
  "@appTitle": {
    "description": "Application title shown by the OS task switcher"
  },
  "cartItemCount": "{count, plural, =0{Your cart is empty} =1{1 item in cart} other{{count} items in cart}}",
  "@cartItemCount": {
    "description": "Summary of items currently in the shopping cart",
    "placeholders": {
      "count": {
        "type": "num",
        "format": "compact"
      }
    }
  },
  "orderTotal": "Total: {amount}",
  "@orderTotal": {
    "description": "Formatted order total in the checkout summary",
    "placeholders": {
      "amount": {
        "type": "double",
        "format": "simpleCurrency",
        "optionalParameters": {
          "decimalDigits": 2
        }
      }
    }
  },
  "deliveryDate": "Arrives on {date}",
  "@deliveryDate": {
    "description": "Estimated delivery date on the order detail screen",
    "placeholders": {
      "date": {
        "type": "DateTime",
        "format": "yMMMd"
      }
    }
  },
  "roleGreeting": "{role, select, admin{Welcome, Admin} member{Welcome back} other{Welcome, Guest}}",
  "@roleGreeting": {
    "description": "Header greeting tailored to the signed-in user's role",
    "placeholders": {
      "role": {
        "type": "String"
      }
    }
  }
}
```

### Persisted Locale Controller and App Wiring (`material_ui`)

```dart
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'l10n/app_localizations.dart';

class LocaleController extends ValueNotifier<Locale?> {
  LocaleController(this._prefs, Locale? initialLocale) : super(initialLocale);

  static const _storageKey = 'app_locale';
  final SharedPreferences _prefs;

  static Future<LocaleController> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedTag = prefs.getString(_storageKey);
    final initial = _matchSupportedLocale(savedTag);
    return LocaleController(prefs, initial);
  }

  static Locale? _matchSupportedLocale(String? tag) {
    if (tag == null) return null;
    for (final locale in AppLocalizations.supportedLocales) {
      if (locale.toLanguageTag() == tag) return locale;
    }
    return null;
  }

  Future<void> setLocale(Locale? locale) async {
    value = locale;
    if (locale == null) {
      await _prefs.remove(_storageKey);
    } else {
      await _prefs.setString(_storageKey, locale.toLanguageTag());
    }
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final localeController = await LocaleController.load();
  runApp(MyApp(localeController: localeController));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.localeController});

  final LocaleController localeController;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale?>(
      valueListenable: localeController,
      builder: (context, locale, _) {
        return MaterialApp(
          locale: locale,
          onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomeScreen(localeController: localeController),
        );
      },
    );
  }
}
```

### Localization and Persistence Widget Tests

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_app/l10n/app_localizations.dart';
import 'package:my_app/main.dart';

void main() {
  testWidgets('renders non-template locale without template text', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = await LocaleController.load();
    await controller.setLocale(const Locale('es'));

    await tester.pumpWidget(MyApp(localeController: controller));
    await tester.pumpAndSettle();

    expect(find.text('Your cart is empty'), findsNothing);
    expect(find.text('Tu carrito está vacío'), findsOneWidget);
  });

  testWidgets('restores persisted locale on app restart', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final firstController = await LocaleController.load();
    await firstController.setLocale(const Locale('es'));

    // Simulate restart by loading a new controller from the same store.
    final restartedController = await LocaleController.load();
    await tester.pumpWidget(MyApp(localeController: restartedController));
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(HomeScreen));
    expect(Localizations.localeOf(context), const Locale('es'));
  });
}
```
