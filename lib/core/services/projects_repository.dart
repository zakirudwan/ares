/// Offline-aware access to the server-owned Hermes Projects.
///
/// Sits between the UI and [ProjectsGatewayClient]:
///
/// - the gateway stays the source of truth;
/// - the last good listing is cached per connection so the app opens with
///   content instead of a spinner, clearly marked as stale;
/// - mutations apply optimistically and roll back on failure;
/// - an older gateway degrades to a labelled compatibility mode rather than
///   an error screen;
/// - local Spaces can be *previewed* against server Projects without writing
///   anything, which is the safe first half of the migration.
library;

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/hermes_project.dart';
import '../models/project_sessions_tree.dart';
import '../models/projects_tree_overview.dart';
import '../models/session.dart';
import 'chat_space_store.dart';
import 'project_folder_provisioner.dart';
import 'projects_gateway_client.dart';
import '../../src/rust/api/projects_repository.dart' as rust_pr;
import '../../src/rust/api/projects_signin.dart' as rust_ps;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _prNativeFailed = false;
void _prNoteFailure(Object error) {
  if (_prNativeFailed) return;
  _prNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _prNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _prNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _prPlan(Object Function() call, int Function() fallback, int max) {
  if (_prNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _prNoteFailure(e);
    return fallback();
  }
}

int? _psCode(int Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    return null;
  }
}

/// Whether this gateway offers the native `projects.*` family.
enum ProjectsSupport {
  /// Not probed yet.
  unknown,

  /// The gateway answers `projects.*`.
  native,

  /// The gateway predates Projects; local grouping remains the only option.
  unsupported,
}

/// An immutable snapshot the UI can render directly.
class ProjectsView {
  final List<HermesProject> projects;
  final List<HermesProject> archived;
  final String? activeId;
  final ProjectsSupport support;

  /// True when these projects came from the cache rather than a live read.
  final bool isStale;

  /// The failure that forced the fallback to cache, if any.
  final Object? error;

  const ProjectsView({
    this.projects = const [],
    this.archived = const [],
    this.activeId,
    this.support = ProjectsSupport.unknown,
    this.isStale = false,
    this.error,
  });

  static const empty = ProjectsView();

  bool get isEmpty {
    final code = _psCode(
      () => rust_ps.projectsViewEmptyCode(
        projects: projects.length,
        archived: archived.length,
      ),
    );
    return code != null ? code == 1 : (projects.isEmpty && archived.isEmpty);
  }

  HermesProject? get activeProject {
    final index = _psCode(
      () => rust_ps.projectsActiveIndex(
        ids: [for (final p in projects) p.id],
        activeId: activeId ?? '',
        hasActive: activeId != null,
      ),
    );
    if (index != null) return index >= 0 ? projects[index] : null;
    for (final project in projects) {
      if (project.id == activeId) return project;
    }
    return null;
  }

  ProjectsView copyWith({
    List<HermesProject>? projects,
    List<HermesProject>? archived,
    String? activeId,
    bool clearActiveId = false,
    ProjectsSupport? support,
    bool? isStale,
    Object? error,
    bool clearError = false,
  }) {
    return ProjectsView(
      projects: projects ?? this.projects,
      archived: archived ?? this.archived,
      activeId: clearActiveId ? null : (activeId ?? this.activeId),
      support: support ?? this.support,
      isStale: isStale ?? this.isStale,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// One local Space matched (or not) against the server Projects.
class SpaceMigrationEntry {
  final ChatSpace space;

  /// The server Project this Space maps onto, or null when it must be created.
  final HermesProject? matchedProject;

  /// How many local chats are assigned to this Space.
  final int sessionCount;

  const SpaceMigrationEntry({
    required this.space,
    required this.matchedProject,
    required this.sessionCount,
  });

  bool get needsCreation =>
      _prPlan(
        () => rust_pr.prMigrationNeedsCreation(
          hasMatched: matchedProject != null,
        ),
        () => matchedProject == null ? 1 : 0,
        1,
      ) ==
      1;
}

/// What a completed migration actually did.
class SpaceMigrationResult {
  /// Spaces turned into new server Projects.
  final int createdProjects;

  /// Spaces the server already carried under the same (normalized) name.
  final int alreadyLinked;

  /// Chats now owned by their server Project.
  final int linkedSessions;

  /// Chats whose assignment failed or whose gateway predates the binding RPC.
  final int unlinkedSessions;

  /// Space or `space/session` → the error that stopped it.
  final Map<String, Object> failures;

  const SpaceMigrationResult({
    required this.createdProjects,
    required this.alreadyLinked,
    required this.linkedSessions,
    required this.unlinkedSessions,
    required this.failures,
  });

  /// Complete means every Project exists and every assigned chat moved.
  bool get isComplete {
    final code = _psCode(
      () => rust_ps.migrationCompleteCode(
        failures: failures.length,
        unlinked: unlinkedSessions,
      ),
    );
    return code != null
        ? code == 1
        : (failures.isEmpty && unlinkedSessions == 0);
  }
}

/// A read-only description of what a Spaces migration *would* do.
class SpaceMigrationPlan {
  final List<SpaceMigrationEntry> entries;

  const SpaceMigrationPlan(this.entries);

  bool get isEmpty => entries.isEmpty;

  List<int>? get _planCounts {
    try {
      RustLib.init().catchError((Object _) {});
      final counts = rust_ps.migrationPlanCounts(
        matched: [for (final e in entries) !e.needsCreation],
        sessionCounts: [for (final e in entries) e.sessionCount],
      );
      return counts.length == 2 && counts[0] >= 0 ? counts : null;
    } catch (_) {
      return null;
    }
  }

  int get projectsToCreate =>
      _planCounts?[0] ?? entries.where((entry) => entry.needsCreation).length;

  int get sessionsToLink =>
      _planCounts?[1] ??
      entries.fold(0, (total, entry) => total + entry.sessionCount);
}

/// One project's chats, as an immutable snapshot the UI can render directly.
///
/// Deliberately separate from [ProjectsView]: opening a project must never be
/// able to disturb the Projects list. A gateway that serves `projects.list`
/// but predates `projects.project_sessions` reports [ProjectsSupport
/// .unsupported] *here* while the pane behind it keeps working.
class ProjectSessionsView {
  final String projectId;

  /// The server's own project → repo → lane grouping, when it answered one.
  final ProjectSessionsTree? tree;

  /// Every chat in the project, flattened in server order.
  final List<Session> sessions;

  final ProjectsSupport support;

  /// True when these chats came from an earlier read that a failure has since
  /// left unrefreshed.
  final bool isStale;

  /// The failure that prevented a live read, if any.
  final Object? error;

  const ProjectSessionsView({
    required this.projectId,
    this.tree,
    this.sessions = const [],
    this.support = ProjectsSupport.unknown,
    this.isStale = false,
    this.error,
  });

  bool get isEmpty => sessions.isEmpty;
}

/// A Project was registered but its existing folder could not be attached.
///
/// Reported rather than swallowed: Hermes derives project membership from a
/// chat's working directory, so a Project with no folder cannot hold the chats
/// the user expected to adopt. [project] is the record that really was created,
/// so the caller can point the user at it instead of implying nothing happened.
class ProjectFolderAdoptionException implements Exception {
  final HermesProject project;
  final String path;

  const ProjectFolderAdoptionException(this.project, this.path);

  @override
  String toString() =>
      'ProjectFolderAdoptionException(${project.id}): '
      'the folder $path was not attached';
}

class _OptimisticProjectsMutation {
  final ProjectsView baseline;
  final String? projectId;
  final bool changesActiveId;

  const _OptimisticProjectsMutation({
    required this.baseline,
    this.projectId,
    this.changesActiveId = false,
  });
}

/// Repository over the gateway Projects family.
class ProjectsRepository {
  final ProjectsGatewayClient client;
  final SharedPreferences preferences;
  final String connectionId;

  /// Optional folder auto-provisioner for name-only creates.
  ///
  /// When set, a Project created without any folder gets a provisioned
  /// directory bound as its primary — the phone cannot pick folders the
  /// way Desktop does, and a folderless Project cannot hold chats on
  /// gateways without direct assignment. The provisioner chooses a fresh,
  /// unguessable candidate and returns it only after verifying its independent
  /// marker is uncontested. This provides practical collision resistance
  /// without treating the host's non-atomic mkdir as proof of creation.
  final ProjectFolderProvisioner? folderProvisioner;

  final _controller = StreamController<ProjectsView>.broadcast();
  ProjectsView _current = ProjectsView.empty;
  int _pendingCreateSequence = 0;
  int _stateRevision = 0;
  int _refreshGeneration = 0;
  bool _closed = false;

  /// Cache writes are serialized across repository instances as well as
  /// within one instance. A workspace disposed during a slow write must not
  /// overwrite a newer repository for the same connection.
  static final Map<String, Future<void>> _cacheWriteTails = {};

  /// Destructive/list-wide mutations are serialized so a later optimistic
  /// operation never captures an earlier operation's unconfirmed state as its
  /// rollback baseline. Creates stay concurrent and reconcile by placeholder.
  Future<void> _mutationTail = Future<void>.value();
  _OptimisticProjectsMutation? _optimisticMutation;

  /// Last good drill-in per project, so re-entering one opens with content.
  final _sessionsCache = <String, ProjectSessionsView>{};

  /// In-flight drill-in reads, so two opens racing each other share one call.
  final _sessionsInFlight = <String, Future<ProjectSessionsView>>{};
  int _sessionPlacementRevision = 0;

  /// Set once the gateway proves it predates `projects.project_sessions`.
  bool _sessionsUnsupported = false;

  ProjectsTreeOverview? _overviewCache;
  int _overviewCacheGeneration = 0;
  int _overviewGeneration = 0;
  bool _overviewUnsupported = false;

  ProjectsRepository({
    required this.client,
    required this.preferences,
    required this.connectionId,
    this.folderProvisioner,
  });

  /// Emits after every state change, including optimistic ones.
  Stream<ProjectsView> get changes => _controller.stream;

  ProjectsView get current => _current;

  String get _cacheKey => 'projects_cache_v1_$connectionId';

  /// Reads the cached listing without touching the network.
  ///
  /// Always marked stale: the app may show it instantly, but must not present
  /// it as confirmed server state.
  Future<ProjectsView> loadCached() async {
    final cached = _readCache();
    _emit(cached);
    return cached;
  }

  /// Refreshes from the gateway, falling back to cache on transport failure.
  Future<ProjectsView> refresh() async {
    final requestStart = _current;
    final requestRevision = _stateRevision;
    final generation = ++_refreshGeneration;
    try {
      final snapshot = await client.list();
      if (_prPlan(
            () => rust_pr.prRefreshApply(
              closed: _closed,
              generationEq: generation == _refreshGeneration,
              revisionEq: requestRevision == _stateRevision,
            ),
            () =>
                !_closed &&
                    generation == _refreshGeneration &&
                    requestRevision == _stateRevision
                ? 1
                : 0,
            1,
          ) ==
          0) {
        return _current;
      }
      final view = _reconcileSnapshot(snapshot, requestStart: requestStart);
      _emit(view);
      await _queueCacheWrite(view);
      return view;
    } on ProjectsUnsupportedException {
      if (_prPlan(
            () => rust_pr.prRefreshApply(
              closed: _closed,
              generationEq: generation == _refreshGeneration,
              revisionEq: requestRevision == _stateRevision,
            ),
            () =>
                !_closed &&
                    generation == _refreshGeneration &&
                    requestRevision == _stateRevision
                ? 1
                : 0,
            1,
          ) ==
          0) {
        return _current;
      }
      // Not a failure: this gateway simply has no Projects. Keep the surface
      // calm and let the caller offer local grouping instead.
      return _emit(const ProjectsView(support: ProjectsSupport.unsupported));
    } catch (error) {
      if (_prPlan(
            () => rust_pr.prRefreshApply(
              closed: _closed,
              generationEq: generation == _refreshGeneration,
              revisionEq: requestRevision == _stateRevision,
            ),
            () =>
                !_closed &&
                    generation == _refreshGeneration &&
                    requestRevision == _stateRevision
                ? 1
                : 0,
            1,
          ) ==
          0) {
        return _current;
      }
      // Disk is only a bootstrap fallback. Once this repository has usable
      // state, replacing it with an older cache can undo a confirmed mutation
      // whose write is still queued behind another repository instance.
      final fallbackPlan = _prPlan(
        () => rust_pr.prRefreshFallback(
          supportUnknown: requestStart.support == ProjectsSupport.unknown,
          isEmpty: requestStart.isEmpty,
          hasActive: requestStart.activeId != null,
          currentSupportUnknown: _current.support == ProjectsSupport.unknown,
        ),
        () =>
            (requestStart.support != ProjectsSupport.unknown ||
                    !requestStart.isEmpty ||
                    requestStart.activeId != null
                ? 1
                : 0) |
            (_current.support != ProjectsSupport.unknown ? 2 : 0),
        3,
      );
      final fallback = fallbackPlan & 1 != 0 ? requestStart : _readCache();
      return _emit(
        fallback.copyWith(
          support: fallbackPlan & 2 != 0 ? _current.support : fallback.support,
          isStale: true,
          error: error,
        ),
      );
    }
  }

  /// Reads the server's cheap all-Project tree used for card counts and Inbox.
  ///
  /// Older gateways may support `projects.list` without this sibling method;
  /// that degrades only the extra metadata, never the Projects list itself.
  /// A successful result, even an empty one, confirms membership. Unsupported,
  /// failed, closed or superseded reads without a newer accepted snapshot
  /// throw instead: unknown membership must never classify every chat as unfiled.
  Future<ProjectsTreeOverview> overview({bool refresh = false}) async {
    final cached = _overviewCache;
    final gate = _prPlan(
      () => rust_pr.prOverviewGate(
        closed: _closed,
        supportUnsupported: _current.support == ProjectsSupport.unsupported,
        overviewUnsupported: _overviewUnsupported,
        refresh: refresh,
        hasCache: cached != null,
      ),
      () => _closed
          ? 0
          : (_current.support == ProjectsSupport.unsupported ||
                    _overviewUnsupported
                ? 1
                : (!refresh && cached != null ? 2 : 3)),
      3,
    );
    if (gate == 0) throw StateError('Projects repository is closed');
    if (gate == 1) {
      throw const ProjectsUnsupportedException(
        'projects.tree',
        'This Hermes gateway does not support project membership metadata',
      );
    }
    if (gate == 2) return cached!;
    final generation = ++_overviewGeneration;
    final placementRevision = _sessionPlacementRevision;
    try {
      final overview = await client.tree();
      // A later refresh can complete first. Never let an older tree replace
      // the shared counts/placement cache or leak back to a waiting caller.
      final newer = _newerOverview(generation);
      final apply = _prPlan(
        () => rust_pr.prOverviewApply(
          closed: _closed,
          generationEq: generation == _overviewGeneration,
          hasNewer: newer != null,
          placementEq: placementRevision == _sessionPlacementRevision,
        ),
        () => _closed
            ? 0
            : (generation == _overviewGeneration
                  ? 1
                  : (newer != null
                        ? 2
                        : (placementRevision != _sessionPlacementRevision
                              ? 3
                              : 4))),
        4,
      );
      if (apply == 0) throw StateError('Projects repository is closed');
      if (apply == 2) return newer!;
      if (apply == 3) return this.overview(refresh: true);
      if (apply == 4) {
        throw StateError('Project membership read was superseded');
      }
      _overviewCache = overview;
      _overviewCacheGeneration = generation;
      return overview;
    } on ProjectsUnsupportedException {
      final newer = _newerOverview(generation);
      final plan = _prPlan(
        () => rust_pr.prOverviewUnsupported(
          closed: _closed,
          generationEq: generation == _overviewGeneration,
          hasNewer: newer != null,
        ),
        () =>
            (!_closed && generation == _overviewGeneration ? 1 : 0) |
            (newer != null ? 2 : 0),
        3,
      );
      if (plan & 1 != 0) {
        _overviewUnsupported = true;
        _overviewCache = null;
      }
      if (plan & 2 != 0 && _newerOverview(generation) != null) {
        return _newerOverview(generation)!;
      }
      rethrow;
    } catch (_) {
      // Stale errors have no more authority than stale successes. Only a
      // snapshot accepted after this request began can replace its result;
      // the older cached tree is not proof of current membership.
      final newer = _newerOverview(generation);
      if (_prPlan(
            () => rust_pr.prOverviewCatch(hasNewer: newer != null),
            () => newer != null ? 1 : 0,
            1,
          ) ==
          1) {
        return newer!;
      }
      rethrow;
    }
  }

  ProjectsTreeOverview? _newerOverview(int generation) =>
      _prPlan(
            () => rust_pr.prNewerOverview(
              closed: _closed,
              cacheGeneration: _overviewCacheGeneration,
              generation: generation,
              hasCache: _overviewCache != null,
            ),
            () =>
                !_closed &&
                    _overviewCacheGeneration > generation &&
                    _overviewCache != null
                ? 1
                : 0,
            1,
          ) ==
          1
      ? _overviewCache
      : null;

  Future<HermesProject> create(
    String name, {
    bool select = false,
    String? idea,
  }) =>
      _prPlan(
            () => rust_pr.prCreatePlan(select: select),
            () => select ? 1 : 0,
            1,
          ) ==
          1
      ? _serializeMutation(() => _create(name, select: true, idea: idea))
      : _create(name, select: false, idea: idea);

  /// Registers an already-existing server directory as a Project.
  ///
  /// This is the adoption half of issue #232: a folder the TUI (or a human)
  /// created never appears in `projects.list`, because a Project is a record,
  /// not a directory. Adoption uses only the existing creation contract —
  /// `projects.create` with `primary_path`, falling back to
  /// `projects.add_folder` when the gateway's create does not echo the folder
  /// back — and never provisions a new directory.
  ///
  /// Throws [ProjectFolderAdoptionException] when the Project was created but
  /// no folder could be attached: stock Project membership follows the working
  /// folder, so a folderless destination is reported rather than claimed as a
  /// success. The created Project is still emitted, because it really exists.
  Future<HermesProject> adoptFolder({
    required String name,
    required String path,
    bool select = false,
  }) {
    final folder = path.trim();
    final pathCode = _prPlan(
      () => rust_pr.prAdoptPathCode(
        trimmedEmpty: folder.isEmpty,
        startsSlash: folder.startsWith('/'),
      ),
      () => folder.isEmpty ? 1 : (!folder.startsWith('/') ? 2 : 0),
      2,
    );
    if (pathCode == 1) {
      throw ArgumentError.value(path, 'path', 'A folder path is required');
    }
    if (pathCode == 2) {
      throw ArgumentError.value(
        path,
        'path',
        'An absolute folder path is required',
      );
    }
    return _serializeMutation(
      () => _create(name, select: select, adoptPath: folder),
    );
  }

  Future<HermesProject> _create(
    String name, {
    required bool select,
    String? adoptPath,
    String? idea,
  }) async {
    _requireSupported();
    final trimmed = name.trim();
    final pendingSequence = _pendingCreateSequence++;
    final placeholder = HermesProject(
      id: 'pending:${DateTime.now().microsecondsSinceEpoch}:$pendingSequence',
      slug: trimmed.toLowerCase().replaceAll(RegExp(r'\s+'), '-'),
      name: trimmed,
    );
    _emit(
      _current.copyWith(
        projects: [..._current.projects, placeholder],
        clearError: true,
      ),
    );

    late HermesProject created;
    var folderless = false;
    try {
      created = await client.create(
        name: trimmed,
        description: idea,
        primaryPath: adoptPath,
        folders: adoptPath == null ? const [] : [adoptPath],
        use: select,
      );
      final folderPlan = _prPlan(
        () => rust_pr.prCreateFolder(
          hasAdoptPath: adoptPath != null,
          workingDirNull: created.workingDirectory == null,
          foldersEmpty: created.folders.isEmpty,
          hasProvisioner: folderProvisioner != null,
        ),
        () => adoptPath != null
            ? (created.workingDirectory == null ? 1 : 0)
            : (created.folders.isEmpty && folderProvisioner != null ? 2 : 0),
        2,
      );
      if (adoptPath != null) {
        // Adoption: bind the existing folder, never provision a new one. Some
        // gateways accept `primary_path` without echoing a folder row back, so
        // close the gap with the existing add_folder contract.
        if (folderPlan == 1) {
          try {
            created = await client.addFolder(
              id: created.id,
              path: adoptPath,
              label: created.name,
              isPrimary: true,
            );
          } catch (_) {
            // Reported below: the Project exists, the folder did not attach.
          }
        }
        folderless =
            _prPlan(
              () => rust_pr.prCreateFolderless(
                hasAdoptPath: true,
                workingDirNull: created.workingDirectory == null,
              ),
              () => created.workingDirectory == null ? 1 : 0,
              1,
            ) ==
            1;
      } else if (folderPlan == 2) {
        // Name-only create: bind the fresh, unguessable candidate only after
        // the provisioner verifies its independent marker is uncontested.
        // A provisioning or bind failure must not undo the create — the
        // Project exists and stays folderless (honest, and the user can
        // add a folder later); only the auto-home is lost.
        final folder = await folderProvisioner!.provision(created.slug);
        if (folder != null) {
          try {
            created = await client.addFolder(
              id: created.id,
              path: folder,
              label: created.name,
              isPrimary: true,
            );
          } catch (_) {}
        }
      }
    } catch (_) {
      // Remove only this request's placeholder. Rolling back to the snapshot
      // captured at request start would erase sibling creates that completed
      // while this request was in flight.
      _emit(
        _current.copyWith(
          projects: [
            for (final project in _current.projects)
              if (project.id != placeholder.id) project,
          ],
        ),
      );
      rethrow;
    }

    // Reconcile against the latest state, not the snapshot captured when the
    // request started. Another create may have completed while this one was in
    // flight; replacing only our own placeholder preserves that server record
    // and any still-pending siblings. If a refresh already surfaced [created],
    // replace it in place instead of duplicating it.
    final projects = <HermesProject>[];
    var createdAlreadyPresent = false;
    for (final project in _current.projects) {
      final row = _prPlan(
        () => rust_pr.prCreateRow(
          isPlaceholder: project.id == placeholder.id,
          isCreated: project.id == created.id,
        ),
        () => project.id == placeholder.id
            ? 0
            : (project.id == created.id ? 1 : 2),
        2,
      );
      if (row == 0) continue;
      if (row == 1) {
        projects.add(created);
        createdAlreadyPresent = true;
      } else {
        projects.add(project);
      }
    }
    if (!createdAlreadyPresent) projects.add(created);

    final view = _current.copyWith(
      projects: projects,
      activeId: select ? created.id : null,
      clearError: true,
    );
    _emit(view);
    await _queueCacheWrite(view);
    if (folderless) {
      // Never claim success for a folderless destination: stock Project
      // membership follows the working folder, so chats would not land here.
      throw ProjectFolderAdoptionException(created, adoptPath!);
    }
    return created;
  }

  Future<HermesProject> rename(String id, String name) =>
      _serializeMutation(() => _rename(id, name));

  Future<HermesProject> _rename(String id, String name) async {
    _requireSupported();
    final previous = _current;
    _optimisticMutation = _OptimisticProjectsMutation(
      baseline: previous,
      projectId: id,
    );
    final trimmed = name.trim();
    _emit(
      previous.copyWith(
        projects: _renamed(previous.projects, id, trimmed),
        archived: _renamed(previous.archived, id, trimmed),
      ),
    );

    try {
      final updated = await client.rename(id: id, name: trimmed);
      final latest = _current;
      final view = latest.copyWith(
        projects: _replaced(latest.projects, id, updated),
        archived: _replaced(latest.archived, id, updated),
        clearError: true,
      );
      _emit(view);
      _optimisticMutation = null;
      await _queueCacheWrite(view);
      return updated;
    } catch (_) {
      if (_prPlan(
            () => rust_pr.prRollbackGate(
              hasOptimistic: _optimisticMutation != null,
            ),
            () => _optimisticMutation != null ? 1 : 0,
            1,
          ) ==
          0) {
        rethrow;
      }
      // Roll back only this target if our optimistic name is still visible.
      // A sibling create or a newer mutation must remain untouched.
      final original = _projectIn(previous, id);
      final latest = _current;
      if (_prPlan(
            () => rust_pr.prRenameRollback(
              hasOriginal: original != null,
              nameEq:
                  original != null && _projectIn(latest, id)?.name == trimmed,
            ),
            () => original != null && _projectIn(latest, id)?.name == trimmed
                ? 1
                : 0,
            1,
          ) ==
          1) {
        _emit(
          latest.copyWith(
            projects: _replaced(latest.projects, id, original!),
            archived: _replaced(latest.archived, id, original),
          ),
        );
      }
      final rollback = _current;
      _optimisticMutation = null;
      await _queueCacheWrite(rollback);
      rethrow;
    }
  }

  /// Archives a project (reversible), or restores it when [restore] is true.
  Future<void> archive(String id, {bool restore = false}) =>
      _serializeMutation(() => _archive(id, restore: restore));

  Future<void> _archive(String id, {required bool restore}) async {
    _requireSupported();
    final previous = _current;
    _optimisticMutation = _OptimisticProjectsMutation(
      baseline: previous,
      projectId: id,
    );
    _emit(_locallyArchived(previous, id, restore: restore));

    try {
      final snapshot = await client.archive(id, restore: restore);
      final view = _reconcileSnapshot(
        snapshot,
        requestStart: previous,
        authoritativeIds: {id},
      );
      _emit(view);
      _optimisticMutation = null;
      await _queueCacheWrite(view);
    } catch (_) {
      if (_prPlan(
            () => rust_pr.prRollbackGate(
              hasOptimistic: _optimisticMutation != null,
            ),
            () => _optimisticMutation != null ? 1 : 0,
            1,
          ) ==
          0) {
        rethrow;
      }
      final rollback = _restoreProject(_current, previous, id);
      _emit(rollback);
      _optimisticMutation = null;
      await _queueCacheWrite(rollback);
      rethrow;
    }
  }

  /// Hard-deletes one Project while preserving its conversations.
  ///
  /// The Gateway cascades only Project metadata and assignment rows; chat
  /// sessions remain stored and therefore fall back to Unassigned. The list is
  /// updated optimistically and fully restored if the server rejects the write.
  Future<void> delete(String id) => _serializeMutation(() => _delete(id));

  Future<void> _delete(String id) async {
    _requireSupported();
    final previous = _current;
    _optimisticMutation = _OptimisticProjectsMutation(
      baseline: previous,
      projectId: id,
      changesActiveId: previous.activeId == id,
    );
    final optimistic = previous.copyWith(
      projects: [
        for (final project in previous.projects)
          if (project.id != id) project,
      ],
      archived: [
        for (final project in previous.archived)
          if (project.id != id) project,
      ],
      clearActiveId: previous.activeId == id,
      clearError: true,
    );
    _emit(optimistic);

    try {
      final snapshot = await client.delete(id);
      final view = _reconcileSnapshot(
        snapshot,
        requestStart: previous,
        authoritativeIds: {id},
      );
      _sessionsCache.remove(id);
      _emit(view);
      _optimisticMutation = null;
      await _queueCacheWrite(view);
    } catch (_) {
      if (_prPlan(
            () => rust_pr.prRollbackGate(
              hasOptimistic: _optimisticMutation != null,
            ),
            () => _optimisticMutation != null ? 1 : 0,
            1,
          ) ==
          0) {
        rethrow;
      }
      final rollback = _restoreProject(
        _current,
        previous,
        id,
        restoreActiveId: true,
      );
      _emit(rollback);
      _optimisticMutation = null;
      await _queueCacheWrite(rollback);
      rethrow;
    }
  }

  /// Moves one chat into [projectId] by re-homing its workspace.
  ///
  /// Stock-gateway-only path: the chat's cwd is re-pointed at the target
  /// project's folder via `session.workspace.move` — the one RPC stock
  /// Hermes ships for this, and how the desktop files chats (membership
  /// is derived from cwd). `projects.assign_session` is deliberately
  /// NOT attempted: it never shipped upstream, so trying it first only
  /// adds a doomed round-trip and a capability assumption.
  ///
  /// [storedSessionKey] is the gateway's stored key for the chat (falls
  /// back to [sessionId] when the binding is unknown). Returns a reason
  /// string when the move is impossible (un-file on a cwd-derived model,
  /// or a target Project with no folder to re-home into); throws only on
  /// a real gateway failure so the caller can offer a retry.
  Future<String?> moveSessionToProject(
    String sessionId,
    String? projectId, {
    String? storedSessionKey,
  }) async {
    _requireSupported();
    final target = projectId == null ? null : _findProject(projectId);
    final folder = target?.workingDirectory?.trim() ?? '';
    final movePlan = _prPlan(
      () => rust_pr.prMoveGate(
        hasProjectId: projectId != null,
        targetFound: target != null,
        folderEmpty: folder.isEmpty,
      ),
      () => projectId == null ? 0 : (target == null || folder.isEmpty ? 1 : 2),
      2,
    );
    if (movePlan == 0) {
      // There is no stock RPC to un-file a chat: its project is wherever
      // its cwd points. Say so instead of failing with a generic error.
      return 'This gateway files chats by working folder and cannot move a '
          'chat back to Unassigned.';
    }
    if (movePlan == 1) {
      return 'That Project has no folder to move the chat into. Add a '
          'folder to it first.';
    }
    await client.moveSessionWorkspace(
      sessionKey:
          _prPlan(
                () => rust_pr.prMoveKey(
                  storedNonempty: storedSessionKey?.trim().isNotEmpty ?? false,
                ),
                () => (storedSessionKey?.trim().isNotEmpty ?? false) ? 1 : 0,
                1,
              ) ==
              1
          ? storedSessionKey!.trim()
          : sessionId,
      cwd: folder,
    );
    // A move changes source and destination, potentially including auto-folder
    // nodes. Fence pending reads as well as clearing the cached trees.
    _sessionPlacementRevision++;
    _sessionsCache.clear();
    _sessionsInFlight.clear();
    _overviewGeneration++;
    _overviewCache = null;
    return null;
  }

  HermesProject? _findProject(String id) {
    for (final project in _current.projects) {
      if (project.id == id) return project;
    }
    for (final project in _current.archived) {
      if (project.id == id) return project;
    }
    return null;
  }

  static HermesProject? _projectIn(ProjectsView view, String id) {
    for (final project in view.projects) {
      if (project.id == id) return project;
    }
    for (final project in view.archived) {
      if (project.id == id) return project;
    }
    return null;
  }

  static List<HermesProject> _replaced(
    List<HermesProject> projects,
    String id,
    HermesProject replacement,
  ) => [
    for (final project in projects)
      if (project.id == id) replacement else project,
  ];

  /// Applies an authoritative server snapshot without erasing state produced
  /// by another mutation that completed while this request was in flight.
  ProjectsView _reconcileSnapshot(
    ProjectsSnapshot snapshot, {
    required ProjectsView requestStart,
    Set<String> authoritativeIds = const {},
  }) {
    final latest = _current;
    final active = List<HermesProject>.from(snapshot.active);
    final archived = List<HermesProject>.from(snapshot.archived);
    final startById = {
      for (final project in [
        ...requestStart.projects,
        ...requestStart.archived,
      ])
        project.id: project,
    };
    final startArchivedIds = {
      for (final project in requestStart.archived) project.id,
    };
    final latestIds = {
      for (final project in [...latest.projects, ...latest.archived])
        project.id,
    };

    void remove(String id) {
      active.removeWhere((project) => project.id == id);
      archived.removeWhere((project) => project.id == id);
    }

    void preserve(HermesProject project, {required bool isArchived}) {
      remove(project.id);
      (isArchived ? archived : active).add(project);
    }

    // Preserve decisions keep the wasArchived asymmetry between the two
    // lists; equality/prefix flags are computed here, guarded.
    int preservePlan(HermesProject project, bool inArchivedList) {
      final atStart = startById[project.id];
      return _prPlan(
        () => rust_pr.prReconcilePreserve(
          authoritative: authoritativeIds.contains(project.id),
          inArchivedList: inArchivedList,
          pendingPrefix: project.id.startsWith('pending:'),
          atStartPresent: atStart != null,
          sameProject: atStart != null && _sameProject(atStart, project),
          startArchived:
              atStart != null && startArchivedIds.contains(project.id),
        ),
        () {
          if (authoritativeIds.contains(project.id)) return 0;
          final changed =
              atStart != null &&
              (!_sameProject(atStart, project) ||
                  startArchivedIds.contains(project.id) != inArchivedList);
          if (project.id.startsWith('pending:') || atStart == null || changed) {
            return inArchivedList ? 2 : 1;
          }
          return 0;
        },
        2,
      );
    }

    for (final project in latest.projects) {
      if (preservePlan(project, false) == 1) {
        preserve(project, isArchived: false);
      }
    }
    for (final project in latest.archived) {
      if (preservePlan(project, true) == 2) {
        preserve(project, isArchived: true);
      }
    }
    // A refresh can begin after an optimistic mutation has already changed
    // [_current]. In that case requestStart contains the optimistic value too,
    // so the ordinary before/after comparison cannot identify it. Keep the
    // overlay visible until its serialized server write settles.
    final optimistic = _optimisticMutation;
    final optimisticId = optimistic?.projectId;
    final optimisticProject = optimisticId == null
        ? null
        : _projectIn(latest, optimisticId);
    final optimisticPlan = _prPlan(
      () => rust_pr.prReconcileOptimistic(
        hasOptimisticId: optimisticId != null,
        authoritative:
            optimisticId != null && authoritativeIds.contains(optimisticId),
        projectFound: optimisticProject != null,
        inArchived:
            optimisticId != null &&
            latest.archived.any((item) => item.id == optimisticId),
      ),
      () {
        if (optimisticId == null || authoritativeIds.contains(optimisticId)) {
          return 0;
        }
        if (optimisticProject == null) return 1;
        return latest.archived.any((item) => item.id == optimisticId) ? 3 : 2;
      },
      3,
    );
    if (optimisticPlan == 1) {
      remove(optimisticId!);
    } else if (optimisticPlan >= 2) {
      preserve(optimisticProject!, isArchived: optimisticPlan == 3);
    }
    // Preserve a concurrent deletion of any project other than the target
    // owned by this response.
    for (final id in startById.keys) {
      if (_prPlan(
            () => rust_pr.prReconcileRemove(
              authoritative: authoritativeIds.contains(id),
              latestContains: latestIds.contains(id),
            ),
            () => !authoritativeIds.contains(id) && !latestIds.contains(id)
                ? 1
                : 0,
            1,
          ) ==
          1) {
        remove(id);
      }
    }

    final activeId =
        _prPlan(
              () => rust_pr.prActiveSource(
                changesActiveId: optimistic?.changesActiveId == true,
                latestActiveEqStart: latest.activeId == requestStart.activeId,
              ),
              () =>
                  optimistic?.changesActiveId == true ||
                      latest.activeId != requestStart.activeId
                  ? 1
                  : 0,
              1,
            ) ==
            1
        ? latest.activeId
        : snapshot.activeId;
    return latest.copyWith(
      projects: active,
      archived: archived,
      activeId: activeId,
      clearActiveId: activeId == null,
      support: ProjectsSupport.native,
      isStale: false,
      clearError: true,
    );
  }

  static ProjectsView _restoreProject(
    ProjectsView latest,
    ProjectsView previous,
    String id, {
    bool restoreActiveId = false,
  }) {
    final projects = [
      for (final project in latest.projects)
        if (project.id != id) project,
    ];
    final archived = [
      for (final project in latest.archived)
        if (project.id != id) project,
    ];
    final previousProjectIndex = previous.projects.indexWhere(
      (project) => project.id == id,
    );
    final previousArchivedIndex = previous.archived.indexWhere(
      (project) => project.id == id,
    );
    final restorePlan = _prPlan(
      () => rust_pr.prRestorePlan(
        previousProjectIndex: previousProjectIndex,
        previousArchivedIndex: previousArchivedIndex,
        restoreActiveId: restoreActiveId,
      ),
      () =>
          (previousProjectIndex >= 0
              ? 1
              : (previousArchivedIndex >= 0 ? 2 : 0)) |
          (restoreActiveId ? 4 : 0),
      7,
    );
    if (restorePlan & 3 == 1) {
      projects.insert(
        previousProjectIndex.clamp(0, projects.length),
        previous.projects[previousProjectIndex],
      );
    } else if (restorePlan & 3 == 2) {
      archived.insert(
        previousArchivedIndex.clamp(0, archived.length),
        previous.archived[previousArchivedIndex],
      );
    }
    final activeId = restorePlan & 4 != 0 ? previous.activeId : latest.activeId;
    return latest.copyWith(
      projects: projects,
      archived: archived,
      activeId: activeId,
      clearActiveId: activeId == null,
    );
  }

  static bool _sameProject(HermesProject left, HermesProject right) =>
      jsonEncode(_projectToJson(left)) == jsonEncode(_projectToJson(right));

  Future<T> _serializeMutation<T>(Future<T> Function() mutation) {
    final next = _mutationTail.then((_) => mutation());
    _mutationTail = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return next;
  }

  ProjectsView _confirmedCacheView(ProjectsView view) {
    final optimistic = _optimisticMutation;
    final plan = _prPlan(
      () => rust_pr.prConfirmedCache(
        hasOptimistic: optimistic != null,
        hasProjectId: optimistic?.projectId != null,
        changesActiveId: optimistic?.changesActiveId == true,
      ),
      () => optimistic == null
          ? 0
          : ((optimistic.projectId != null ? 1 : 0) |
                (optimistic.changesActiveId ? 2 : 0)),
      3,
    );
    if (plan == 0 && optimistic == null) return view;
    var confirmed = view;
    final projectId = optimistic!.projectId;
    if (plan & 1 != 0) {
      confirmed = _restoreProject(confirmed, optimistic.baseline, projectId!);
    }
    if (plan & 2 != 0) {
      confirmed = confirmed.copyWith(
        activeId: optimistic.baseline.activeId,
        clearActiveId: optimistic.baseline.activeId == null,
      );
    }
    return confirmed;
  }

  Future<void> setActive(String? id) =>
      _serializeMutation(() => _setActive(id));

  Future<void> _setActive(String? id) async {
    _requireSupported();
    final previous = _current;
    _optimisticMutation = _OptimisticProjectsMutation(
      baseline: previous,
      changesActiveId: true,
    );
    _emit(previous.copyWith(activeId: id, clearActiveId: id == null));

    try {
      final activeId = await client.setActive(id);
      final view = _current.copyWith(
        activeId: activeId,
        clearActiveId: activeId == null,
        clearError: true,
      );
      _emit(view);
      _optimisticMutation = null;
      await _queueCacheWrite(view);
    } catch (_) {
      if (_prPlan(
            () => rust_pr.prRollbackGate(
              hasOptimistic: _optimisticMutation != null,
            ),
            () => _optimisticMutation != null ? 1 : 0,
            1,
          ) ==
          0) {
        rethrow;
      }
      final latest = _current;
      var rollback = latest;
      if (_prPlan(
            () => rust_pr.prSetActiveRollback(
              latestActiveEq: latest.activeId == id,
            ),
            () => latest.activeId == id ? 1 : 0,
            1,
          ) ==
          1) {
        rollback = latest.copyWith(
          activeId: previous.activeId,
          clearActiveId: previous.activeId == null,
        );
        _emit(rollback);
      }
      _optimisticMutation = null;
      await _queueCacheWrite(rollback);
      rethrow;
    }
  }

  /// Describes how local Spaces map onto server Projects.
  ///
  /// Purely read-only: nothing is created, linked, or deleted. The user sees
  /// this plan before any migration runs, and the local store stays intact
  /// until the server read-back confirms every assignment.
  SpaceMigrationPlan planMigration(ChatSpaceState state) {
    String normalize(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

    // Active projects only: matching a Space to an ARCHIVED project would
    // report 'already linked' while landing the chats in a bucket the
    // user cannot see in the active list. An archived name is treated as
    // free — the migration creates/uses the active project instead.
    final byName = <String, HermesProject>{
      for (final project in _current.projects) normalize(project.name): project,
    };

    final counts = <String, int>{};
    for (final spaceId in state.assignments.values) {
      counts[spaceId] = (counts[spaceId] ?? 0) + 1;
    }

    return SpaceMigrationPlan([
      for (final space in state.spaces)
        SpaceMigrationEntry(
          space: space,
          matchedProject: byName[normalize(space.name)],
          sessionCount: counts[space.id] ?? 0,
        ),
    ]);
  }

  /// Executes the plan described by [planMigration].
  ///
  /// Gated behind step 7 of Phase 0 (real Gateway smoke test on a device),
  /// which passed once the preview rendered correctly against a live gateway.
  ///
  /// Three properties this must keep:
  ///
  /// * **Idempotent.** Matching is by normalized name, so a second run creates
  ///   nothing. A user who taps twice must not end up with duplicate projects.
  /// * **Non-destructive.** The local Spaces store is never cleared. It is the
  ///   only record of the user's grouping until the server can hold chat →
  ///   project links, and a partial migration that wiped it would lose data
  ///   that cannot be reconstructed.
  /// * **Honest.** A failure part-way keeps what already succeeded and reports
  ///   the rest in [SpaceMigrationResult.failures] rather than throwing away
  ///   the successful writes or claiming a clean run.
  Future<SpaceMigrationResult> migrateSpaces(ChatSpaceState state) async {
    // A legacy gateway must fail loudly: silently no-opping would let the UI
    // report a migration that never happened.
    _requireSupported();

    final plan = planMigration(state);
    var created = 0;
    var matched = 0;
    var linkedSessions = 0;
    var unlinkedSessions = 0;
    final failures = <String, Object>{};

    for (final entry in plan.entries) {
      HermesProject target;
      if (_prPlan(
            () => rust_pr.prMigrationEntry(
              stage: 0,
              hasMatched: entry.matchedProject != null,
              folderEmpty: false,
            ),
            () => entry.matchedProject != null ? 1 : 0,
            3,
          ) ==
          1) {
        target = entry.matchedProject!;
        matched++;
      } else {
        try {
          // `use: false` — migrating is bookkeeping, not navigation. Stealing
          // the active project would move the user somewhere they didn't ask
          // to go.
          target = await create(entry.space.name, select: false);
          created++;
        } catch (error) {
          failures[entry.space.name] = error;
          unlinkedSessions += entry.sessionCount;
          continue;
        }
      }

      final sessionIds = state.assignments.entries
          .where((assignment) => assignment.value == entry.space.id)
          .map((assignment) => assignment.key);
      for (final sessionId in sessionIds) {
        // Stock path: re-home the chat's cwd to the target Project's folder
        // (`session.workspace.move`) — the gateway derives membership from
        // cwd, so the move IS the assignment. No `projects.assign_session`
        // round-trip: that RPC never shipped upstream.
        final folder = target.workingDirectory?.trim() ?? '';
        if (_prPlan(
              () => rust_pr.prMigrationEntry(
                stage: 1,
                hasMatched: entry.matchedProject != null,
                folderEmpty: folder.isEmpty,
              ),
              () => folder.isEmpty ? 3 : 2,
              3,
            ) ==
            3) {
          unlinkedSessions++;
          failures['${entry.space.name}/$sessionId'] = StateError(
            'Project ${entry.space.name} has no folder to re-home chats into.',
          );
          continue;
        }
        try {
          await client.moveSessionWorkspace(sessionKey: sessionId, cwd: folder);
          linkedSessions++;
        } catch (error) {
          unlinkedSessions++;
          failures['${entry.space.name}/$sessionId'] = error;
        }
      }
    }

    return SpaceMigrationResult(
      createdProjects: created,
      alreadyLinked: matched,
      linkedSessions: linkedSessions,
      unlinkedSessions: unlinkedSessions,
      failures: failures,
    );
  }

  /// The chats inside one project, as the server groups them.
  ///
  /// Cached per project: re-entering a project shows the previous contents
  /// immediately and costs no request unless [refresh] is set. A failure never
  /// discards chats already read — losing the list because the socket blinked
  /// is worse than showing it behind an offline notice.
  Future<ProjectSessionsView> projectSessions(
    String id, {
    bool refresh = false,
  }) async {
    final cached = _sessionsCache[id];
    final inFlight = _sessionsInFlight[id];
    // A gateway already proven to lack the family, or the drill-in method
    // itself, is never probed again: the answer cannot change without a
    // reconnect, and every wasted round trip is a slower project screen.
    final gate = _prPlan(
      () => rust_pr.prSessionsGate(
        hasCached: cached != null,
        refresh: refresh,
        supportUnsupported: _current.support == ProjectsSupport.unsupported,
        sessionsUnsupported: _sessionsUnsupported,
        hasInFlight: inFlight != null,
      ),
      () => cached != null && !refresh
          ? 0
          : (_current.support == ProjectsSupport.unsupported ||
                    _sessionsUnsupported
                ? 1
                : (inFlight != null ? 2 : 3)),
      3,
    );
    if (gate == 0) return cached!;
    if (gate == 1) {
      return ProjectSessionsView(
        projectId: id,
        support: ProjectsSupport.unsupported,
        sessions: cached?.sessions ?? const [],
        tree: cached?.tree,
      );
    }
    if (gate == 2) return inFlight!;

    final request = _readProjectSessions(id, cached, _sessionPlacementRevision);
    _sessionsInFlight[id] = request;
    try {
      return await request;
    } finally {
      if (identical(_sessionsInFlight[id], request)) {
        _sessionsInFlight.remove(id);
      }
    }
  }

  Future<ProjectSessionsView> _readProjectSessions(
    String id,
    ProjectSessionsView? cached,
    int placementRevision,
  ) async {
    try {
      final tree = await client.projectSessions(id);
      final apply = _prPlan(
        () => rust_pr.prSessionsApply(
          kind: 0,
          closed: _closed,
          placementEq: placementRevision == _sessionPlacementRevision,
        ),
        () => !_closed && placementRevision != _sessionPlacementRevision
            ? 0
            : (_closed ? 2 : 1),
        4,
      );
      if (apply == 0) {
        return projectSessions(id, refresh: true);
      }
      final view = ProjectSessionsView(
        projectId: id,
        tree: tree,
        sessions: _sessionsOf(tree),
        support: ProjectsSupport.native,
      );
      if (apply == 1) _sessionsCache[id] = view;
      return view;
    } on ProjectsUnsupportedException {
      final apply = _prPlan(
        () => rust_pr.prSessionsApply(
          kind: 1,
          closed: _closed,
          placementEq: placementRevision == _sessionPlacementRevision,
        ),
        () =>
            !_closed && placementRevision != _sessionPlacementRevision ? 0 : 3,
        4,
      );
      if (apply == 0) {
        return projectSessions(id, refresh: true);
      }
      // Only this call is missing. The Projects list stays exactly as it is:
      // flipping the whole pane into compatibility mode would hide server
      // projects the gateway serves perfectly well. The unsupported mark is
      // set even when closed, as before.
      _sessionsUnsupported = true;
      return ProjectSessionsView(
        projectId: id,
        support: ProjectsSupport.unsupported,
        sessions: cached?.sessions ?? const [],
        tree: cached?.tree,
      );
    } catch (error) {
      if (_prPlan(
            () => rust_pr.prSessionsApply(
              kind: 2,
              closed: _closed,
              placementEq: placementRevision == _sessionPlacementRevision,
            ),
            () => !_closed && placementRevision != _sessionPlacementRevision
                ? 0
                : 4,
            4,
          ) ==
          0) {
        return projectSessions(id, refresh: true);
      }
      return ProjectSessionsView(
        projectId: id,
        tree: cached?.tree,
        sessions: cached?.sessions ?? const [],
        support: _current.support,
        isStale: cached != null,
        error: error,
      );
    }
  }

  /// The chats to render for [tree].
  ///
  /// Lane grouping is preferred because it is what the server ranked, but a
  /// project whose chats carry no repo/cwd produces no lanes at all while the
  /// server still lists them in `previewSessions`. Showing "no chats yet" then
  /// would be a lie the user cannot resolve from the phone.
  static List<Session> _sessionsOf(ProjectSessionsTree? tree) {
    final grouped = tree?.allSessions ?? const <Session>[];
    final source = _prPlan(
      () => rust_pr.prSessionsSource(
        hasTree: tree != null,
        groupedNonempty: grouped.isNotEmpty,
      ),
      () => tree == null ? 0 : (grouped.isNotEmpty ? 1 : 2),
      2,
    );
    return switch (source) {
      0 => const [],
      1 => grouped,
      _ => tree!.previewSessions,
    };
  }

  Future<void> close() async {
    final pendingCacheWrite = _cacheWriteTails[_cacheKey];
    final gate = _prPlan(
      () => rust_pr.prCloseGate(
        closed: _closed,
        hasPendingWrite: pendingCacheWrite != null,
      ),
      () => _closed ? 0 : (pendingCacheWrite != null ? 1 : 2),
      2,
    );
    if (gate == 0) return;
    _closed = true;
    _refreshGeneration++;
    _stateRevision++;
    if (gate == 1) await pendingCacheWrite;
    await _controller.close();
  }

  void _requireSupported() {
    if (_prPlan(
          () => rust_pr.prRequireSupported(
            supportUnsupported: _current.support == ProjectsSupport.unsupported,
          ),
          () => _current.support == ProjectsSupport.unsupported ? 1 : 0,
          1,
        ) ==
        1) {
      throw const ProjectsUnsupportedException(
        'projects',
        'This Hermes gateway does not support server-side projects',
      );
    }
  }

  static List<HermesProject> _renamed(
    List<HermesProject> projects,
    String id,
    String name,
  ) {
    return [
      for (final project in projects)
        if (project.id == id)
          HermesProject(
            id: project.id,
            slug: project.slug,
            name: name.trim(),
            description: project.description,
            icon: project.icon,
            color: project.color,
            boardSlug: project.boardSlug,
            primaryPath: project.primaryPath,
            archived: project.archived,
            createdAt: project.createdAt,
            folders: project.folders,
          )
        else
          project,
    ];
  }

  static ProjectsView _locallyArchived(
    ProjectsView view,
    String id, {
    required bool restore,
  }) {
    if (_prPlan(
          () => rust_pr.prArchivePlan(restore: restore),
          () => restore ? 1 : 0,
          1,
        ) ==
        1) {
      final restored = view.archived.where((p) => p.id == id).toList();
      return view.copyWith(
        projects: [...view.projects, ...restored],
        archived: view.archived.where((p) => p.id != id).toList(),
      );
    }
    final removed = view.projects.where((p) => p.id == id).toList();
    return view.copyWith(
      projects: view.projects.where((p) => p.id != id).toList(),
      archived: [...view.archived, ...removed],
    );
  }

  ProjectsView _emit(ProjectsView view) {
    final plan = _prPlan(
      () => rust_pr.prEmitClose(
        closed: _closed,
        controllerClosed: _controller.isClosed,
      ),
      () => _closed ? 0 : (_controller.isClosed ? 2 : 1),
      2,
    );
    if (plan == 0) return _current;
    _current = view;
    _stateRevision++;
    if (plan == 1) _controller.add(view);
    return view;
  }

  ProjectsView _readCache() {
    final raw = preferences.getString(_cacheKey);
    try {
      final decoded = raw == null || raw.isEmpty ? null : jsonDecode(raw);
      if (_prPlan(
            () => rust_pr.prCacheCode(
              hasRaw: raw != null,
              rawEmpty: raw?.isEmpty ?? false,
              decodedIsMap: decoded is Map,
            ),
            () => raw != null && raw.isNotEmpty && decoded is Map ? 1 : 0,
            1,
          ) ==
          0) {
        return const ProjectsView(isStale: true);
      }
      final map = Map<String, dynamic>.from(decoded);
      final snapshot = ProjectsSnapshot.fromJson({
        'projects': map['projects'],
        'active_id': map['active_id'],
      });
      return ProjectsView(
        projects: snapshot.active,
        archived: snapshot.archived,
        activeId: snapshot.activeId,
        support: ProjectsSupport.native,
        isStale: true,
      );
    } catch (_) {
      // A corrupt cache must never block the app; drop it silently.
      return const ProjectsView(isStale: true);
    }
  }

  Future<void> _writeCache(ProjectsView view) async {
    final payload = jsonEncode({
      'projects': [
        for (final project in [...view.projects, ...view.archived])
          if (_prPlan(
                () => rust_pr.prCacheRow(
                  pendingPrefix: project.id.startsWith('pending:'),
                ),
                () => project.id.startsWith('pending:') ? 1 : 0,
                1,
              ) ==
              0)
            _projectToJson(project),
      ],
      'active_id': view.activeId,
    });
    await preferences.setString(_cacheKey, payload);
  }

  Future<void> _queueCacheWrite(ProjectsView view) {
    if (_prPlan(
          () => rust_pr.prQueuePlan(closed: _closed),
          () => !_closed ? 1 : 0,
          1,
        ) ==
        0) {
      return Future<void>.value();
    }
    // Snapshot the confirmed projection now. By the time an earlier queued
    // write completes, the optimistic operation may already have settled.
    final confirmed = _confirmedCacheView(view);
    final key = _cacheKey;
    final previous = _cacheWriteTails[key] ?? Future<void>.value();
    final write = previous.then((_) => _writeCache(confirmed));
    final tail = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _cacheWriteTails[key] = tail;
    tail.whenComplete(() {
      if (identical(_cacheWriteTails[key], tail)) _cacheWriteTails.remove(key);
    }).ignore();
    return write;
  }

  static Map<String, dynamic> _projectToJson(HermesProject project) => {
    'id': project.id,
    'slug': project.slug,
    'name': project.name,
    'description': project.description,
    'icon': project.icon,
    'color': project.color,
    'board_slug': project.boardSlug,
    'primary_path': project.primaryPath,
    'archived': project.archived,
    'created_at': project.createdAt,
    'folders': [
      for (final folder in project.folders)
        {
          'path': folder.path,
          'label': folder.label,
          'is_primary': folder.isPrimary,
          'added_at': folder.addedAt,
        },
    ],
  };
}
