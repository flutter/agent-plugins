// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:skills_lint/skills_lint.dart';

import '../models/skill_params.dart';

const _linkRuleIds = {'check-relative-paths', 'check-absolute-paths'};

/// Returns whether [filePath] is a valid companion file path.
///
/// Requires a relative POSIX path inside the skill directory. Rejects empty or
/// untrimmed paths, backslashes, absolute paths, `.` or `..` segments, and
/// `SKILL.md` itself.
bool isValidCompanionFilePath(String filePath) {
  final trimmed = filePath.trim();
  if (trimmed.isEmpty || trimmed != filePath) return false;
  if (trimmed.contains('\\')) return false;
  if (p.posix.isAbsolute(trimmed)) return false;

  final segments = p.posix.split(trimmed);
  if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) return false;

  final normalized = p.posix.normalize(trimmed);
  if (normalized.toLowerCase() == 'skill.md') return false;
  return true;
}

/// Validates companion files and `SKILL.md` links in [skillDir].
///
/// Delegates Markdown link parsing, relative-path existence, `within-skill`
/// containment, and absolute-path checks to `package:skills_lint`, and checks
/// that every declared file in [companionFiles] has a valid path, exists on
/// disk, and is referenced in [skillMarkdown].
Future<List<String>> checkCompanionFiles({
  required String skillMarkdown,
  required Directory skillDir,
  required List<SkillFile> companionFiles,
}) async {
  final issues = <String>[];

  final validator = Validator(
    ruleConfigs: {
      'check-relative-paths': RuleConfig(
        severity: AnalysisSeverity.error,
        parameters: CustomRuleParameters(const {'within-skill': true}),
      ),
      'check-absolute-paths': const RuleConfig(
        severity: AnalysisSeverity.error,
      ),
    },
  );
  final result = await validator.validate(skillDir);
  for (final error in result.validationErrors) {
    if (_linkRuleIds.contains(error.ruleId)) {
      issues.add(error.message);
    }
  }

  for (final file in companionFiles) {
    if (!isValidCompanionFilePath(file.path)) {
      issues.add(
        'Invalid companion file path "${file.path}": must be a relative path '
        'inside the skill directory.',
      );
      continue;
    }
    final normalized = p.posix.normalize(file.path);
    final fileOnDisk = File(
      p.joinAll([skillDir.path, ...p.posix.split(normalized)]),
    );
    if (!fileOnDisk.existsSync()) {
      issues.add('Declared companion file "$normalized" does not exist.');
    }
    if (!skillMarkdown.contains(normalized)) {
      issues.add(
        'Declared companion file "$normalized" is not linked from SKILL.md.',
      );
    }
  }

  return issues;
}
