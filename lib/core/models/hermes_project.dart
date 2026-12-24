/// Hermes Project records exposed by the Gateway `projects.*` JSON-RPC family.
///
/// These mirror `hermes_cli/projects_db.py` (`Project.to_dict` and
/// `ProjectFolder.to_dict`) so Android reads the same server-owned workspace
/// Hermes Desktop reads, instead of a client-only organization store.
library;

import '../../src/rust/api/project_record.dart' as rust_project;

/// Rust plan disagreed with the exact Dart twin or native call failed.
final class HermesProjectPlanError extends StateError {
  HermesProjectPlanError(super.message);
}

T _hpPlan<T>(T Function() call) {
  try {
    return call();
  } on HermesProjectPlanError {
    rethrow;
  } catch (_) {
    throw HermesProjectPlanError('project plan failed');
  }
}

bool _hpLoneSurrogate(String value) {
  final units = value.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xDC00 ||
          units[i + 1] > 0xDFFF) {
        return true;
      }
      i++;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

/// One workspace folder attached to a [HermesProject].
class ProjectFolder {
  final String path;
  final String? label;
  final bool isPrimary;
  final int? addedAt;

  const ProjectFolder({
    required this.path,
    this.label,
    this.isPrimary = false,
    this.addedAt,
  });

  factory ProjectFolder.fromJson(Map<String, dynamic> json) {
    final path = _trimmedString(json['path']);
    if (path == null) {
      throw const FormatException('A project folder requires a path');
    }
    return ProjectFolder(
      path: path,
      label: _trimmedString(json['label']),
      isPrimary: _flag(json['is_primary'], 'is_primary'),
      addedAt: _asInt(json['added_at']),
    );
  }
}

/// A server-owned Hermes Project: a named, multi-folder workspace.
class HermesProject {
  final String id;
  final String slug;
  final String name;
  final String? description;
  final String? icon;
  final String? color;
  final String? boardSlug;
  final String? primaryPath;
  final bool archived;
  final int? createdAt;
  final List<ProjectFolder> folders;

  const HermesProject({
    required this.id,
    required this.slug,
    required this.name,
    this.description,
    this.icon,
    this.color,
    this.boardSlug,
    this.primaryPath,
    this.archived = false,
    this.createdAt,
    this.folders = const [],
  });

  factory HermesProject.fromJson(Map<String, dynamic> json) {
    final id = _trimmedString(json['id']);
    if (id == null) {
      throw const FormatException('A project record requires an id');
    }
    final name = _trimmedString(json['name']) ?? id;
    final rawFolders = json['folders'];
    // Tier 10 F4: a present non-list folders / non-map entry
    // was silently dropped, narrowing the workspace; decline.
    if (rawFolders != null &&
        (rawFolders is! List || rawFolders.any((folder) => folder is! Map))) {
      throw const FormatException('Project folders must be a list of maps');
    }
    return HermesProject(
      id: id,
      slug: _trimmedString(json['slug']) ?? id,
      name: name,
      description: _trimmedString(json['description']),
      icon: _trimmedString(json['icon']),
      color: _trimmedString(json['color']),
      boardSlug: _trimmedString(json['board_slug']),
      primaryPath: _trimmedString(json['primary_path']),
      archived: _flag(json['archived'], 'archived'),
      createdAt: _asInt(json['created_at']),
      folders: rawFolders is List
          ? rawFolders
                .whereType<Map>()
                .map(
                  (folder) =>
                      ProjectFolder.fromJson(Map<String, dynamic>.from(folder)),
                )
                .toList(growable: false)
          : const [],
    );
  }

  /// Ephemeral selection for a new chat, never a project-record update.
  HermesProject inLane(String path) =>
      HermesProject(id: id, slug: slug, name: name, primaryPath: path);

  /// The folder Hermes treats as this project's working directory, when known.
  String? get workingDirectory {
    final firstPrimary = folders.indexWhere((folder) => folder.isPrimary);
    final wantIndex = primaryPath != null
        ? -2
        : folders.isEmpty
        ? -1
        : firstPrimary >= 0
        ? firstPrimary
        : 0;
    final index = _hpPlan(
      () => rust_project.projectWorkingDirIndex(
        hasPrimaryPath: primaryPath != null,
        primaryFlags: [for (final folder in folders) folder.isPrimary],
      ),
    );
    if (index != wantIndex) {
      throw HermesProjectPlanError('working dir index mismatch');
    }
    if (index == -2) return primaryPath;
    if (index == -1) return null;
    return folders[index].path;
  }
}

/// The full `projects.list` payload: every project plus the selected one.
class ProjectsSnapshot {
  final List<HermesProject> projects;

  /// The gateway's active project, or `null` when nothing is selected or the
  /// reported id no longer resolves to a known project.
  final String? activeId;

  const ProjectsSnapshot({required this.projects, this.activeId});

  factory ProjectsSnapshot.fromJson(Map<String, dynamic> json) {
    final rawProjects = json['projects'];
    if (rawProjects != null &&
        (rawProjects is! List ||
            rawProjects.any((project) => project is! Map))) {
      throw const FormatException('Projects must be a list of maps');
    }
    final projects = rawProjects is List
        ? rawProjects
              .whereType<Map>()
              .map(
                (project) =>
                    HermesProject.fromJson(Map<String, dynamic>.from(project)),
              )
              .toList(growable: false)
        : const <HermesProject>[];
    final rawActiveId = _trimmedString(json['active_id']);
    final wantIndex = rawActiveId == null
        ? -1
        : projects.indexWhere((project) => project.id == rawActiveId);
    final ids = [for (final project in projects) project.id];
    final int index;
    if (ids.any(_hpLoneSurrogate) || _hpLoneSurrogate(rawActiveId ?? '')) {
      index = wantIndex;
    } else {
      index = _hpPlan(
        () => rust_project.projectActiveIndex(
          ids: ids,
          activePresent: rawActiveId != null,
          active: rawActiveId ?? '',
        ),
      );
      if (index != wantIndex) {
        throw HermesProjectPlanError('active index mismatch');
      }
    }
    final activeId = index >= 0 ? rawActiveId : null;
    return ProjectsSnapshot(projects: projects, activeId: activeId);
  }

  static const empty = ProjectsSnapshot(projects: []);

  List<HermesProject> get active => _filter(false);

  List<HermesProject> get archived => _filter(true);

  List<HermesProject> _filter(bool wantArchived) {
    final wantIndices = [
      for (var i = 0; i < projects.length; i++)
        if (projects[i].archived == wantArchived) i,
    ];
    final indices = _hpPlan(
      () => rust_project.projectFilterIndices(
        archived: [for (final project in projects) project.archived],
        wantArchived: wantArchived,
      ),
    );
    if (indices.length != wantIndices.length ||
        !List.generate(
          indices.length,
          (i) => indices[i] == wantIndices[i],
        ).every((ok) => ok)) {
      throw HermesProjectPlanError('filter indices mismatch');
    }
    return [for (final i in indices) projects[i]];
  }

  HermesProject? get activeProject {
    final id = activeId;
    if (id == null) return null;
    for (final project in projects) {
      if (project.id == id) return project;
    }
    return null;
  }
}

const _hpNonAsciiWhitespace = {
  0x0085,
  0x00A0,
  0x1680,
  0x2000,
  0x2001,
  0x2002,
  0x2003,
  0x2004,
  0x2005,
  0x2006,
  0x2007,
  0x2008,
  0x2009,
  0x200A,
  0x2028,
  0x2029,
  0x202F,
  0x205F,
  0x3000,
};

String? _trimmedString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  final want = trimmed.isEmpty ? null : trimmed;
  // Dart trim also strips FEFF / non-ASCII whitespace hiding behind
  // ASCII whitespace; Rust only trims ASCII, so those stay Dart plain.
  final asciiTrimmed = value.replaceAll(
    RegExp(r'^[\t\n\v\f\r ]+|[\t\n\v\f\r ]+$'),
    '',
  );
  if (_hpLoneSurrogate(value) ||
      asciiTrimmed.startsWith('\uFEFF') ||
      asciiTrimmed.endsWith('\uFEFF') ||
      (asciiTrimmed.isNotEmpty &&
          (_hpNonAsciiWhitespace.contains(asciiTrimmed.runes.first) ||
              _hpNonAsciiWhitespace.contains(asciiTrimmed.runes.last)))) {
    return want;
  }
  final plan = _hpPlan(() => rust_project.projectTrimmedPlan(value: value));
  if (plan.isEmpty) {
    // Decline only when a non-ASCII White_Space rune is present.
    if (!value.runes.any(_hpNonAsciiWhitespace.contains)) {
      throw HermesProjectPlanError('trim decline w/o trigger');
    }
    return want;
  }
  if (plan.length != 1) {
    throw HermesProjectPlanError('trim plan mismatch');
  }
  final got = plan.single.isEmpty ? null : plan.single;
  if (got != want) {
    throw HermesProjectPlanError('trim plan mismatch');
  }
  return got;
}

int? _asInt(Object? value) {
  // Tier 10 (integrate24) F4: a non-finite or >2^53 timestamp
  // threw/saturated in toInt(); it is absent instead.
  if (value is num && value.isFinite && value.abs() <= 9007199254740991) {
    return value.toInt();
  }
  return null;
}

/// Tier 10 F4: a present non-bool flag was silently read as
/// false (an archived project reappearing as active, a primary
/// folder demoted); decline like a missing id/path.
bool _flag(Object? value, String field) {
  if (value == null) return false;
  if (value is bool) return value;
  throw FormatException('A project $field flag must be a bool');
}
