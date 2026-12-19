---
name: dart-use-doc-examples
description: "Reference example code in dartdoc documentation comments and markdown files using the {@example} directive, with #region <name>, #endregion and #hide markers."
---

# Using Examples in Documentation

## Contents
*   [1. The `{@example}` Directive](#1-the-example-directive)
*   [2. Using Regions](#2-using-regions)
*   [3. Placement of example code](#3-placement-of-example-code)
*   [4. Examples in markdown files](#4-examples-in-markdown-files)
*   [5. Verification](#5-verification)

When putting example code in documentation, prefer to write the examples as standalone `.dart` files and reference their contents with the `{@example}` directive.
This is better than inline example code, because standalone dart files are analyzed and linted, ensuring example code is maintained.

## 1. The `{@example}` Directive
The `{@example}` directive parses an external file and resolves it into a fenced Markdown code block in the generated documentation.

**Syntax:** `/// {@example <path>[#<region>] [lang=LANGUAGE] [indent=keep|strip]}`

*   **`<path>`**: The path to the file. A leading `/` evaluates from the package root. Otherwise, it is relative to the current file.
*   **`lang`**: The language for the markdown fence. Auto-detected from the file extension (e.g., `dart`), but can be explicit (e.g., `lang=text`).
*   **`indent`**: `strip` (default) aggressively removes shared leading indentation from the code block.

*Bad (inline example code):*
```dart
/// Makes a client service request to the backend.
///
/// ```dart
/// final client = Client();
/// await client.get(Uri.parse('https://example.com'));
/// ```
```

*Good (reference example code from a file):*
```dart
/// Makes a client service request to the backend.
///
/// {@example /example/client_request.dart}
```

The `{@example <path>}` directive is a block-directive and should be on its own line. The `<path>` is a URI relative to the current file,
it may use `../`, but may not reach outside the _package root_ (the folder containing `pubspec.yaml`).
If the `<path>` starts with `/`, it is relative to _package root_, this is often the preferred manner to reference example files.

> [!NOTE]
> The `<path>` uses forward slashes as separators on all platforms and URI encoded characters like `%20` to encode space.
> Absolute URIs (like `https://...`) are not supported.

## 2. Using Regions
An example file often contains license headers, imports, setup, or `void main()` wrappers that you don't want in the documentation.
You can extract a specific _region_ of code by appending `#<region_name>` to the `{@example}` directive path, and wrapping that code
with `#region <region_name>` and `#endregion` comments in the target file.

**Dart Code (e.g., `/example/client.dart`):**
```dart
import 'package:http/http.dart';

Future<void> main() async {
  // #region request_snippet
  final client = Client();
  await client.get(Uri.parse('https://example.com'));
  // #endregion request_snippet
}
```

> [!NOTE]
> The `<region_name>` is only required on the `#region <region_name>` tag.
> Writing `#endregion <region_name>` as above is merely good practice.

**Dartdoc Usage:**
```dart
/// Connects the client to the server and sends a request.
///
/// {@example /example/client.dart#request_snippet}
```

Regions can be closed and reopened (using the same region name), this can be used to hide a block of code in the middle of a region.
To hide a single line use `#hide`.

**Dart Code with region (e.g., `/example/client.dart`):**
```dart
import 'package:http/http.dart';

Future<void> main() async {
  // #region request_snippet
  // Make a request
  final client = Client(); // #hide
  // #endregion request_snippet
  startFakeServer()
    ..domain = 'example.com';
  // #region request_snippet
  await client.get(Uri.parse('https://example.com'));
  // #endregion request_snippet
}
```

**Dartdoc Usage:**
```dart
/// Connects the client to the server and sends a request.
///
/// {@example /example/client.dart#request_snippet}
```

Fenced code block rendered by `dartdoc`:
```dart
// Make a request
await client.get(Uri.parse('https://example.com'));
```

> [!NOTE]
> `#hide`, `#region`, and `#endregion` markers are only processed (and removed) when referencing a specific region (e.g., `{@example file.dart#region_name}`).
> If referencing an entire file (e.g., `{@example file.dart}`) these markers are ignored and the file is embedded as it appears (including any `// #hide` markers).

The `#region <region_name>`, `#endregion` and `#hide` markers are format-agnostic, and will be processed as text.
Meaning they can appear in Dart, YAML, HTML comments (`<!-- #region -->`) or inside strings (granted using region markers in strings is discouraged).

## 3. Placement of example code

These are guidelines for where to place example code.

 * (A) Dedicated file in `example/`, like `example/say_hello.dart`:
   * Suitable for small simple examples (like call function and print results).
   * Pros: Easy for a user to run the example file on their machine (or dartpad.dev).
   * Cons: Nothing tests that the example does what it claims when executed.

 * (B) Region in a `test/` file, like `test/example/request_example_test.dart`:
    ```dart
    import 'package:test/test.dart';
    import 'package:http/http.dart';

    void main() {
      test('request example.com', () async {
        final client = Client();
        // #region request_snippet
        await client.get(Uri.parse('https://example.com'));
        // #endregion request_snippet
      });
    }
    ```
   * Suitable for complex examples that have setup and where testing is warranted.
   * Pros: Package author will be testing the example code with `dart test` (typically also in CI).
   * Cons: Package consumers can't easily run the example code.

 * (C) Dedicated example app in `example/`, like `example/my_demo_app/`:
   * Suitable when an example is a full app (like a flutter app) or needs dependencies the root package doesn't want.
   * Pros: Enables high fidelity examples, easy for users to run on their machine (or dartpad.dev).
   * Cons: An example app might need its own test suite (like `example/my_demo_app/test/`), which you might want to run in CI.

`dart analyze` will run analysis on all files in a project, so (A), (B) and (C) all get static analysis errors and lints surfaced.
This helps ensure that example code stays up-to-date as the package API changes. In many cases (A) is the simplest way to write examples.
The biggest downside of doing (A) is that nothing tests the examples.

Use your best judgement to decide where to put an example (A), (B) or (C).
Regardless of where you put it, you'll often put it in a different top-level folder than the code referencing it,
so prefer using package root relative `/` paths in `{@example /...}` directives.

## 4. Examples in markdown files
Similar to `{@example}` in documentation comments, you can use `package:snippets` to embed examples from external files in a markdown file.
One simply writes a _fenced markdown code block_ with `@example <path>[#<region>]` in the _info-string_, as illustrated below:

~~~md
```dart @example /example/example.dart#greeting
final message = 'Hello, world!';
print(message);
```
~~~

Then run `dart run snippets@ update` which will update the contents of the _fenced code block_ in the file on disk.
(if doing this, consider using `dart run snippets@ validate` in CI. Note `dart run snippets@` is a _global run_, so no dependency is needed).

See also: https://pub.dev/packages/snippets

## 5. Verification
After injecting examples:
1.  Run `dart analyze` on the example files to ensure there are no analysis errors.
2.  (Optional) Run `dart doc` to verify that dartdoc successfully parsed the directive without throwing a "Failed to read file" or "missing region" warning.
3.  (If applicable) Run `dart run snippets@ validate` to verify that examples in markdown files are up-to-date.
