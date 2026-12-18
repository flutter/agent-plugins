// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import 'package:logging/logging.dart';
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

  group('checkCompanionFiles', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('companion_checker_test');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('passes when all declared files exist and are linked', () async {
      final skillDir = Directory(p.join(tempDir.path, 'my-skill'))
        ..createSync();
      File(p.join(skillDir.path, 'examples', 'sample.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('void main() {}');
      const md =
          '---\nname: my-skill\ndescription: Demo.\n---\n# Skill\n\nSee [sample](examples/sample.dart).\n';
      File(p.join(skillDir.path, 'SKILL.md')).writeAsStringSync(md);

      final records = <LogRecord>[];
      final testLogger = Logger.detached('test')..level = Level.ALL;
      final sub = testLogger.onRecord.listen(records.add);
      addTearDown(sub.cancel);

      await checkCompanionFiles(
        skillMarkdown: md,
        skillDir: skillDir,
        companionFiles: const [
          SkillFile(path: 'examples/sample.dart', description: 'Sample.'),
        ],
        logger: testLogger,
      );
      expect(records, isEmpty);
    });

    test(
      'reports missing files, unlinked files, broken links, and escapes',
      () async {
        final skillDir = Directory(p.join(tempDir.path, 'my-skill'))
          ..createSync();
        File(p.join(tempDir.path, 'outside.md')).writeAsStringSync('secret');
        File(p.join(skillDir.path, 'examples', 'unlinked.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('void main() {}');

        const md = '''
---
name: my-skill
description: Demo.
---
# Skill

See [missing](references/missing.md) and [escape](../outside.md).
''';
        File(p.join(skillDir.path, 'SKILL.md')).writeAsStringSync(md);

        final records = <LogRecord>[];
        final testLogger = Logger.detached('test')..level = Level.ALL;
        final sub = testLogger.onRecord.listen(records.add);
        addTearDown(sub.cancel);

        await checkCompanionFiles(
          skillMarkdown: md,
          skillDir: skillDir,
          companionFiles: const [
            SkillFile(path: 'examples/unlinked.dart', description: 'Unlinked.'),
            SkillFile(path: 'references/absent.md', description: 'Absent.'),
            SkillFile(path: '../bad.md', description: 'Escapes.'),
          ],
          logger: testLogger,
          logLevel: Level.SEVERE,
          logPrefix: '  Validation Failed: ',
        );

        expect(records.every((r) => r.level == Level.SEVERE), isTrue);
        expect(
          records.map((r) => r.message),
          containsAll([
            allOf(
              startsWith('  Validation Failed: '),
              contains('references/missing.md'),
            ),
            allOf(
              startsWith('  Validation Failed: '),
              contains('../outside.md'),
            ),
            '  Validation Failed: Declared companion file "examples/unlinked.dart" is not linked from SKILL.md.',
            '  Validation Failed: Declared companion file "references/absent.md" does not exist.',
            allOf(
              startsWith('  Validation Failed: '),
              contains('Invalid companion file path "../bad.md"'),
            ),
          ]),
        );
      },
    );
  });
}
