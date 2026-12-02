---
description: Use standalone material_ui and cupertino_ui packages for Material Design and Cupertino APIs in Flutter code instead of legacy SDK imports.
trigger: glob
globs: "**/*.dart"
---

# Use Standalone Material and Cupertino Packages

Material Design and Cupertino libraries live in the standalone `material_ui` and `cupertino_ui` packages, separate from the core `flutter` SDK package.

When writing or editing Flutter `.dart` code:

1. **Material Design (`material_ui`)**:
   - Add `material_ui` to `pubspec.yaml` (`flutter pub add material_ui`) if not already present.
   - Import `package:material_ui/material_ui.dart`. Do not import `package:flutter/material.dart`.

2. **Cupertino (`cupertino_ui`)**:
   - Add `cupertino_ui` to `pubspec.yaml` (`flutter pub add cupertino_ui`) if not already present.
   - Import `package:cupertino_ui/cupertino_ui.dart`. Do not import `package:flutter/cupertino.dart`.

3. **Core Widgets**:
   - When a file only uses design-agnostic framework APIs (such as `Widget`, `StatelessWidget`, `BuildContext`, `Key`, or layout primitives), import `package:flutter/widgets.dart` instead of adding a design package import.

4. **Localization Delegates**:
   - Import `GlobalMaterialLocalizations` from `package:material_ui/material_ui.dart` (typically via `GlobalMaterialLocalizations.delegates`) and `GlobalCupertinoLocalizations` from `package:cupertino_ui/cupertino_ui.dart` (typically via `GlobalCupertinoLocalizations.delegates`).
   - Do not import `GlobalMaterialLocalizations` or `GlobalCupertinoLocalizations` from `package:flutter_localizations/flutter_localizations.dart`. Use `flutter_localizations` only for `GlobalWidgetsLocalizations` and SDK localization tooling.

5. **Scope and Older SDK Projects**:
   - Skip this rule for pure Dart packages without Flutter UI.
   - If making targeted edits in a project pinned to an older Flutter SDK that still uses `package:flutter/material.dart` or `package:flutter/cupertino.dart`, avoid mixing types from those legacy SDK libraries with `material_ui` or `cupertino_ui` types in the same widget subtree unless migrating the project.
