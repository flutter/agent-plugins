// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// A companion file stored alongside a skill's `SKILL.md`.
///
/// Holds supporting content—such as references, runnable examples, scripts, or
/// assets—so `SKILL.md` can stay concise and link to details on demand.
class SkillFile {
  /// Creates a [SkillFile].
  const SkillFile({required this.path, required this.description});

  /// Creates a [SkillFile] from a JSON map.
  factory SkillFile.fromJson(Map<String, dynamic> json) {
    return SkillFile(
      path: json['path'] as String,
      description: json['description'] as String,
    );
  }

  /// The relative POSIX path inside the skill directory, such as
  /// `examples/counter.dart` or `references/migration.md`.
  final String path;

  /// What the file contains, used in prompts so `SKILL.md` tells agents when
  /// to read it.
  final String description;
}

/// Parameters for generating a skill from resources.
class SkillParams {
  /// Creates a new [SkillParams] instance.
  SkillParams({
    required this.name,
    required this.description,
    required this.resources,
    this.instructions,
    this.examplePrompt,
    this.files = const [],
  });

  /// Creates a [SkillParams] instance from a JSON map.
  factory SkillParams.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'] as List?;
    return SkillParams(
      name: json['name'] as String,
      description: json['description'] as String,
      resources: (json['resources'] as List).cast<String>(),
      instructions: json['instructions'] as String?,
      examplePrompt: json['examplePrompt'] as String?,
      files: rawFiles == null
          ? const []
          : rawFiles
                .map((e) => SkillFile.fromJson(e as Map<String, dynamic>))
                .toList(),
    );
  }

  /// The name of the skill.
  final String name;

  /// The description of the skill.
  final String description;

  /// The example prompt for the skill.
  final String? examplePrompt;

  /// Optional instructions for generating the skill.
  final String? instructions;

  /// The resources to fetch content from.
  final List<String> resources;

  /// Companion files in the skill directory that `SKILL.md` should link to.
  final List<SkillFile> files;
}
