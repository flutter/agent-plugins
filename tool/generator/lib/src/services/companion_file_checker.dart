// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/skill_params.dart';

/// Matches fenced code blocks using backticks or tildes.
final RegExp _fencedCodeBlockPattern = RegExp(
  r'(^|\n)[ \t]{0,3}(`{3,}|~{3,})[^\n]*\n[\s\S]*?\n[ \t]{0,3}\2[ \t]*(?=\n|$)',
);

/// Matches inline code spans wrapped in one or more backticks.
final RegExp _inlineCodeSpanPattern = RegExp(r'(`+)([\s\S]*?)\1');

/// Matches Markdown links and images in `[text](destination)` form.
final RegExp _markdownLinkPattern = RegExp(r'\[[^\]]*\]\(([^)]+)\)');

/// Matches reference-style link definitions in `[label]: destination` form.
final RegExp _referenceLinkDefinitionPattern = RegExp(
  r'(?:^|\n)[ \t]{0,3}\[[^\]]+\]:\s*([^\s\n]+)',
);

/// Matches URI schemes like `https:` or `mailto:` (2+ chars to avoid Windows drive letters).
final RegExp _uriSchemePattern = RegExp('^[a-zA-Z][a-zA-Z0-9+.-]+:');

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

/// Extracts normalized relative file paths linked from [markdown].
///
/// Ignores code blocks, inline code, `#anchor` links, and external URLs.
/// Strips optional link titles, query strings, and `#fragment` suffixes.
Set<String> extractRelativeMarkdownLinks(String markdown) {
  final withoutCode = markdown
      .replaceAll(_fencedCodeBlockPattern, '\n')
      .replaceAll(_inlineCodeSpanPattern, '');

  final targets = <String>{};

  void addTarget(String rawDestination) {
    final trimmed = rawDestination.trim();
    if (trimmed.isEmpty) return;

    // Unwrap `<path>` destinations, or drop an optional title after whitespace.
    var target = trimmed;
    if (target.startsWith('<')) {
      final closeIndex = target.indexOf('>');
      if (closeIndex == -1) return;
      target = target.substring(1, closeIndex).trim();
    } else {
      target = target.split(RegExp(r'\s+')).first;
    }

    if (target.isEmpty || target.startsWith('#')) return;
    if (_uriSchemePattern.hasMatch(target)) return;

    final pathOnly = target.split('#').first.split('?').first;
    if (pathOnly.isEmpty) return;

    targets.add(p.posix.normalize(pathOnly));
  }

  for (final match in _markdownLinkPattern.allMatches(withoutCode)) {
    addTarget(match.group(1)!);
  }
  for (final match in _referenceLinkDefinitionPattern.allMatches(withoutCode)) {
    addTarget(match.group(1)!);
  }
  return targets;
}

/// Validates companion file links in [skillMarkdown] against [skillDir].
///
/// Returns a list of issues, or an empty list if valid. Every relative link
/// must resolve to an existing file inside [skillDir], and every declared file
/// in [companionFiles] must exist and be linked from [skillMarkdown].
List<String> checkCompanionFiles({
  required String skillMarkdown,
  required Directory skillDir,
  required List<SkillFile> companionFiles,
}) {
  final issues = <String>[];
  final canonicalSkillDir = p.canonicalize(skillDir.path);
  final linkedTargets = extractRelativeMarkdownLinks(skillMarkdown);

  for (final target in linkedTargets) {
    if (p.posix.isAbsolute(target) || p.isAbsolute(target)) {
      issues.add('Relative link "$target" must not be an absolute path.');
      continue;
    }
    final resolvedPath = p.canonicalize(
      p.joinAll([canonicalSkillDir, ...p.posix.split(target)]),
    );
    if (resolvedPath != canonicalSkillDir &&
        !p.isWithin(canonicalSkillDir, resolvedPath)) {
      issues.add('Relative link "$target" escapes the skill directory.');
      continue;
    }
    if (!File(resolvedPath).existsSync() &&
        !Directory(resolvedPath).existsSync()) {
      issues.add('Relative link "$target" does not exist in ${skillDir.path}.');
    }
  }

  for (final file in companionFiles) {
    final normalized = p.posix.normalize(file.path);
    final resolvedPath = p.canonicalize(
      p.joinAll([canonicalSkillDir, ...p.posix.split(normalized)]),
    );
    if (!p.isWithin(canonicalSkillDir, resolvedPath) ||
        !File(resolvedPath).existsSync()) {
      issues.add(
        'Declared companion file "$normalized" does not exist in ${skillDir.path}.',
      );
    }
    if (!linkedTargets.contains(normalized)) {
      issues.add(
        'Declared companion file "$normalized" is not linked from SKILL.md.',
      );
    }
  }

  return issues;
}
