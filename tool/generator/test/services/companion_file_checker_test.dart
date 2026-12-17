// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:skills/src/models/skill_params.dart';
import 'package:skills/src/services/companion_file_checker.dart';
import 'package:test/test.dart';

void main() {
  group('isValidCompanionFilePath', () {
    test('accepts relative POSIX paths inside a skill directory', () {
      expect(isValidCompanionFilePath('examples/sample.dart'), isTrue);
      expect(isValidCompanionFilePath('references/guide.md'), isTrue);
      expect(isValidCompanionFilePath('scripts/check.sh'), isTrue);
      expect(isValidCompanionFilePath('assets/diagram.svg'), isTrue);
    });

    test('rejects invalid, escaping, absolute, or SKILL.md paths', () {
      expect(isValidCompanionFilePath(''), isFalse);
      expect(isValidCompanionFilePath(' examples/a.dart'), isFalse);
      expect(isValidCompanionFilePath('/etc/passwd'), isFalse);
      expect(isValidCompanionFilePath('../other/file.md'), isFalse);
      expect(isValidCompanionFilePath('examples/../secret.md'), isFalse);
      expect(isValidCompanionFilePath('./examples/a.dart'), isFalse);
      expect(isValidCompanionFilePath(r'examples\a.dart'), isFalse);
      expect(isValidCompanionFilePath('SKILL.md'), isFalse);
      expect(isValidCompanionFilePath('skill.md'), isFalse);
    });
  });

  group('extractRelativeMarkdownLinks', () {
    test('extracts relative links and ignores code, anchors, and URLs', () {
      const markdown = '''
# Skill

See [the example](examples/sample.dart) and [details](references/details.md#section "Title").
Also see [angle](<assets/schema.json?v=1>) and [same doc](#contents).
External [docs](https://docs.flutter.dev) and [mail](mailto:test@example.com).
Inline code `[ignored](examples/inline.dart)` should be skipped.
Inline code with nested backticks ``[ignored](examples/inline2.dart) ` bar`` should be skipped.
Reference-style [ref-link][ref] should be extracted.

[ref]: examples/ref.dart

```markdown
[fenced](examples/fenced.dart)
```
''';

      expect(
        extractRelativeMarkdownLinks(markdown),
        equals({
          'examples/sample.dart',
          'references/details.md',
          'assets/schema.json',
          'examples/ref.dart',
        }),
      );
    });
  });

  group('checkCompanionFiles', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('companion_checker_test');
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    test('returns no issues when all declared files exist and are linked', () {
      File(p.join(tempDir.path, 'examples', 'demo.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('void main() {}');

      final issues = checkCompanionFiles(
        skillMarkdown:
            '# Demo\n\nSee [demo](examples/demo.dart), [examples](examples/), and [root](.).\n',
        skillDir: tempDir,
        companionFiles: const [
          SkillFile(path: 'examples/demo.dart', description: 'Demo'),
        ],
      );

      expect(issues, isEmpty);
    });

    test('reports broken, escaping, absolute, missing, and unlinked files', () {
      File(p.join(tempDir.path, 'references', 'unused.md'))
        ..createSync(recursive: true)
        ..writeAsStringSync('# Unused');

      final issues = checkCompanionFiles(
        skillMarkdown: '''
# Demo

- [missing](examples/missing.dart)
- [escape](../outside.md)
- [abs](/tmp/file.md)
''',
        skillDir: tempDir,
        companionFiles: const [
          SkillFile(path: 'references/unused.md', description: 'Unused'),
          SkillFile(path: 'scripts/absent.sh', description: 'Absent'),
        ],
      );

      expect(
        issues,
        containsAll([
          contains('Relative link "examples/missing.dart" does not exist'),
          contains(
            'Relative link "../outside.md" escapes the skill directory.',
          ),
          contains(
            'Relative link "/tmp/file.md" must not be an absolute path.',
          ),
          contains(
            'Declared companion file "references/unused.md" is not linked',
          ),
          contains(
            'Declared companion file "scripts/absent.sh" does not exist',
          ),
          contains('Declared companion file "scripts/absent.sh" is not linked'),
        ]),
      );
    });
  });
}
