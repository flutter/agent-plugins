// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:skills_lint/skills_lint.dart';

import '../models/skill_params.dart';

/// Link validation rules from `skills_lint` to run on `SKILL.md`.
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

/// Checks a skill's companion files and `SKILL.md` links, logging any issues.
///
/// Validates Markdown links in [skillDir] and verifies that every file in
/// [companionFiles] exists on disk and is referenced in [skillMarkdown].
Future<void> checkCompanionFiles({
  required String skillMarkdown,
  required Directory skillDir,
  required List<SkillFile> companionFiles,
  required Logger logger,
  Level logLevel = Level.WARNING,
  String? logPrefix,
}) async {
  final prefix = logPrefix ?? '';
  void logIssue(String issue) => logger.log(logLevel, '$prefix$issue');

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
      logIssue(error.message);
    }
  }

  for (final file in companionFiles) {
    if (!isValidCompanionFilePath(file.path)) {
      logIssue(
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
      logIssue('Declared companion file "$normalized" does not exist.');
    }
    if (!skillMarkdown.contains(normalized)) {
      logIssue(
        'Declared companion file "$normalized" is not linked from SKILL.md.',
      );
    }
  }
}
