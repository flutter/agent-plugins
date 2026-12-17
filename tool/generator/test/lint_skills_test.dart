// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:skills/src/models/skill_params.dart';
import 'package:skills/src/services/companion_file_checker.dart';
import 'package:skills_lint/skills_lint.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

const String _expectedSkillsShSchema =
    'https://skills.sh/schemas/skills.sh.schema.json';
const int _maxGroupTitleLength = 30;

void _validateGroupTitle(Object? title) {
  expect(
    title,
    isA<String>()
        .having((s) => s.trim(), 'trimmed title', isNotEmpty)
        .having(
          (s) => s.length,
          'length',
          lessThanOrEqualTo(_maxGroupTitleLength),
        ),
  );
}

void _validateGroupDescription(Object? description) {
  expect(
    description,
    isA<String>().having((s) => s.trim(), 'trimmed description', isNotEmpty),
  );
}

Set<String> _collectUniqueGroupedSkills(List<Map<String, Object?>> groups) {
  final groupedSkills = <String>{};
  for (final group in groups) {
    final skills = (group['skills'] as List<Object?>).cast<String>();
    expect(skills, isNotEmpty);
    for (final skill in skills) {
      expect(
        groupedSkills.add(skill),
        isTrue,
        reason: 'Duplicate skill "$skill" in skills.sh.json',
      );
    }
  }
  return groupedSkills;
}

void main() {
  test('skills.sh.json and README.md match flutter-* skills in skills/', () async {
    final currentPath = Directory.current.path;
    final repoRoot = currentPath.endsWith(p.join('tool', 'generator'))
        ? Directory.current.parent.parent
        : Directory.current;

    // 1. Collect all local flutter-* skill directories in skills/ (excluding
    // synced dart-* skills, which are canonical in dart-lang/skills).
    final skillsDir = Directory(p.join(repoRoot.path, 'skills'));
    expect(skillsDir.existsSync(), isTrue);

    final actualFlutterSkills = skillsDir
        .listSync()
        .whereType<Directory>()
        .map((d) => p.basename(d.path))
        .where((name) => name.startsWith('flutter-'))
        .toSet();
    expect(actualFlutterSkills, isNotEmpty);

    // 2. Parse skills.sh.json and validate its local properties (this performs
    // a string comparison against _expectedSkillsShSchema and makes no HTTP or
    // network calls).
    final skillsShFile = File(p.join(repoRoot.path, 'skills.sh.json'));
    expect(skillsShFile.existsSync(), isTrue);

    final skillsShJson =
        jsonDecode(skillsShFile.readAsStringSync()) as Map<String, Object?>;
    expect(skillsShJson[r'$schema'], _expectedSkillsShSchema);

    // The skills.sh schema sets additionalProperties: false, so unknown keys
    // (such as a misspelled "groups") make skills.sh ignore the file.
    expect(
      skillsShJson.keys,
      everyElement(isIn([r'$schema', 'groupings', 'notGrouped'])),
    );

    // Setting notGrouped to "bottom" instructs skills.sh to render any skill
    // not listed in "groupings" (including previously deleted/renamed skill
    // slugs retained in skills.sh install telemetry and synced dart-* copies)
    // under
    // its built-in "Other skills" heading at the bottom of the repository page
    // (the schema only accepts "top" or "bottom", and does not
    // support a custom label).
    expect(skillsShJson['notGrouped'], 'bottom');
    expect(skillsShJson.keys.last, 'notGrouped');

    // 3. Validate each group's title, description, and unique skill
    // identifiers, and ensure that all grouped skills exist as flutter-*
    // directories in skills/ (without typos or missing skills).
    final groups = (skillsShJson['groupings'] as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(groups, isNotEmpty);

    for (final group in groups) {
      expect(
        group.keys,
        everyElement(isIn(['title', 'description', 'skills'])),
      );
      _validateGroupTitle(group['title']);
      _validateGroupDescription(group['description']);
    }

    final groupedSkills = _collectUniqueGroupedSkills(groups);
    expect(groupedSkills, equals(actualFlutterSkills));

    // 4. Verify the Available Skills table in README.md lists the exact same
    // set of flutter-* skills.
    final readmeFile = File(p.join(repoRoot.path, 'README.md'));
    expect(readmeFile.existsSync(), isTrue);
    final readmeMatches = RegExp(
      r'\| \[([^\]]+)\]\(skills/\1/SKILL\.md\) \|',
    ).allMatches(readmeFile.readAsStringSync());
    final readmeSkills = readmeMatches.map((m) => m.group(1)!).toSet();
    expect(readmeSkills, equals(actualFlutterSkills));

    // 5. Verify every companion file declared in resources/flutter_skills.yaml
    // exists and is linked from SKILL.md (relative/absolute link linting across
    // all skills is handled by skills_lint below).
    final configFile = File(
      p.join(repoRoot.path, 'resources', 'flutter_skills.yaml'),
    );
    expect(configFile.existsSync(), isTrue);
    final yamlList = loadYaml(configFile.readAsStringSync()) as YamlList;
    for (final entry in yamlList) {
      final skill = SkillParams.fromJson(
        jsonDecode(jsonEncode(entry)) as Map<String, dynamic>,
      );
      if (skill.files.isEmpty) continue;
      final skillDir = Directory(p.join(skillsDir.path, skill.name));
      final skillFile = File(p.join(skillDir.path, 'SKILL.md'));
      if (!skillFile.existsSync()) continue;
      final issues = <String>[];
      final checkLogger = Logger.detached('companion_check')..level = Level.ALL;
      final sub = checkLogger.onRecord.listen((r) => issues.add(r.message));
      try {
        await checkCompanionFiles(
          skillMarkdown: skillFile.readAsStringSync(),
          skillDir: skillDir,
          companionFiles: skill.files,
          logger: checkLogger,
        );
      } finally {
        await sub.cancel();
      }
      expect(
        issues,
        isEmpty,
        reason:
            'Companion file checks failed for ${skill.name}:\n${issues.join('\n')}',
      );
    }
  });

  test('Run skills linter', () async {
    final lintErrors = <String>[];
    Logger.root.level = Level.ALL;
    final subscription = Logger.root.onRecord.listen((record) {
      if (record.level >= Level.WARNING) {
        lintErrors.add('${record.level.name}: ${record.message}');
      }
      printOnFailure('${record.level.name}: ${record.message}');
    });

    final originalDir = Directory.current;
    final isGenerator = originalDir.path.endsWith(p.join('tool', 'generator'));
    final isRoot = File(
      p.join(originalDir.path, 'tool', 'generator', 'skills_lint.yaml'),
    ).existsSync();

    if (!isGenerator && isRoot) {
      Directory.current = Directory(
        p.join(originalDir.path, 'tool', 'generator'),
      );
    }

    try {
      final configFile = File('skills_lint.yaml');
      expect(
        configFile.existsSync(),
        isTrue,
        reason:
            'skills_lint.yaml configuration file must exist in ${Directory.current.path}',
      );

      final skills = Directory(
        p.join('..', '..', 'skills'),
      ).listSync().whereType<Directory>();
      expect(
        skills,
        isNotEmpty,
        reason: 'Expected skills directory to contain skills.',
      );

      final config = await ConfigParser.loadConfig();
      expect(
        config.parsingErrors,
        isEmpty,
        reason: 'skills_lint.yaml must not contain parsing errors.',
      );
      expect(
        config.directoryConfigs,
        isNotEmpty,
        reason: 'Configuration directoryConfigs should not be empty.',
      );

      final isValid = await validateSkills(config: config);
      expect(
        isValid,
        isTrue,
        reason:
            'Skills linting failed with the following issues:\n${lintErrors.join('\n')}',
      );
    } finally {
      if (!isGenerator && isRoot) {
        Directory.current = originalDir;
      }
      await subscription.cancel();
    }
  });
}
