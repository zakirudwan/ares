import '../../src/rust/api/projects_root.dart' as rust_projects_root;
import 'connection_manager.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ProjectsRootResolverPlanError extends StateError {
  ProjectsRootResolverPlanError(super.message);
}

T _resolverPlan<T>(T Function() call) {
  try {
    return call();
  } on ProjectsRootResolverPlanError {
    rethrow;
  } catch (err) {
    throw ProjectsRootResolverPlanError('plan failed: $err');
  }
}

/// Where the effective Projects root came from.
enum ProjectsRootSource {
  /// The dashboard reported a `locked_root`. A hosted/container dashboard can
  /// only write inside that root, so it is the Projects root — and it outranks
  /// any local preference, which is why the UI shows it read-only.
  locked,

  /// The user configured a root for this connection and the dashboard is not
  /// locked.
  configured,

  /// Nothing configured: the server's conventional `<home>/Projects`, which is
  /// exactly what the app used before this setting existed.
  serverDefault,

  /// The dashboard could not be read, so no root is known. Callers degrade
  /// (stay folderless, show "unavailable") rather than guess a path.
  unavailable,
}

/// The resolved Projects root plus everything the UI needs to explain it.
class ProjectsRootResolution {
  /// The absolute root to use, or `null` when [source] is
  /// [ProjectsRootSource.unavailable].
  final String? path;
  final ProjectsRootSource source;

  /// The dashboard's `locked_root`, when it reported one.
  final String? lockedRoot;

  /// The conventional `<home>/Projects` for this server, when its browse home
  /// is known. Shown as the placeholder/reset target in the editor.
  final String? serverDefault;

  /// Why the dashboard read failed, when it did.
  final Object? error;

  const ProjectsRootResolution({
    required this.path,
    required this.source,
    this.lockedRoot,
    this.serverDefault,
    this.error,
  });

  bool get isLocked => source == ProjectsRootSource.locked;
}

/// Resolves which server-side directory new Project folders live under.
///
/// The precedence is fixed and deliberate:
///
///  1. the dashboard's `locked_root` (a server lock always wins),
///  2. the per-connection [configuredRoot] the user opted into,
///  3. the server's conventional `<home>/Projects`.
///
/// Only one existing server interface is used: `GET /api/files`, the same
/// managed-files route the folder provisioner already probes with. Its
/// `locked_root` and `path` fields are the only facts consulted.
class ProjectsRootResolver {
  final DashboardClient dashboard;

  /// A validated absolute path, or `null` to keep the server default.
  final String? configuredRoot;

  /// Read the current saved preference for every operation. A retained
  /// workspace must not keep the value captured before the editor was opened.
  final String? Function()? readConfiguredRoot;

  const ProjectsRootResolver({
    required this.dashboard,
    this.configuredRoot,
    this.readConfiguredRoot,
  });

  Future<ProjectsRootResolution> resolve() async {
    final Map<String, dynamic> res;
    try {
      res = await dashboard.apiGet('files');
    } catch (error) {
      // No readable dashboard means no root; the caller degrades instead of
      // inventing one. A configured preference is NOT used here: without the
      // dashboard answer we cannot know whether the server is locked, and a
      // local preference must never outrank a lock we failed to read.
      return ProjectsRootResolution(
        path: null,
        source: ProjectsRootSource.unavailable,
        error: error,
      );
    }
    final locked = res['locked_root'];
    final home = res['path'];
    // Configured callback read only when no usable locked root outranks it.
    final lockedUsable = locked is String && locked.trim().isNotEmpty;
    String? configuredRead;
    if (!lockedUsable) {
      configuredRead = readConfiguredRoot == null
          ? configuredRoot
          : readConfiguredRoot!();
    }
    final serverDefault = home is String && home.trim().isNotEmpty
        ? '${trimTrailingSlash(home.trim())}/Projects'
        : null;
    final ProjectsRootResolution want;
    if (lockedUsable) {
      final lockedRoot = trimTrailingSlash(locked.trim());
      want = ProjectsRootResolution(
        path: lockedRoot,
        source: ProjectsRootSource.locked,
        lockedRoot: lockedRoot,
        serverDefault: serverDefault,
      );
    } else if (configuredRead?.trim().isNotEmpty == true) {
      want = ProjectsRootResolution(
        path: trimTrailingSlash(configuredRead!.trim()),
        source: ProjectsRootSource.configured,
        serverDefault: serverDefault,
      );
    } else if (serverDefault != null) {
      want = ProjectsRootResolution(
        path: serverDefault,
        source: ProjectsRootSource.serverDefault,
        serverDefault: serverDefault,
      );
    } else {
      want = const ProjectsRootResolution(
        path: null,
        source: ProjectsRootSource.unavailable,
      );
    }
    final plan = _resolverPlan(
      () => rust_projects_root.projectsRootPlan(
        lockedRoot: locked is String ? locked : '',
        home: home is String ? home : '',
        configuredRoot: lockedUsable ? '' : (configuredRead ?? ''),
      ),
    );
    // Decline sah: non-ASCII whitespace/FEFF keeps Dart trim.
    if (plan.length == 1 && plan.single == '-1') {
      const ws = {
        0x85,
        0xa0,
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
        0x200a,
        0x2028,
        0x2029,
        0x202f,
        0x205f,
        0x3000,
        0xfeff,
      };
      final inputs = [
        if (locked is String) locked,
        if (home is String) home,
        if (!lockedUsable) configuredRead ?? '',
      ];
      if (!inputs.any((v) => v.codeUnits.any(ws.contains))) {
        throw ProjectsRootResolverPlanError('resolver declined plain input');
      }
      return want;
    }
    final wantPlan = [
      '${want.source.index}',
      want.path ?? '',
      want.lockedRoot ?? '',
      want.serverDefault ?? '',
    ];
    if (plan.length != 4 ||
        plan.asMap().entries.any((e) => e.value != wantPlan[e.key])) {
      throw ProjectsRootResolverPlanError('resolver mismatch');
    }
    return want;
  }

  /// Drops trailing `/` (and `\`) separators without emptying a bare root.
  static String trimTrailingSlash(String path) {
    var end = path.length;
    while (end > 1 && (path[end - 1] == '/' || path[end - 1] == r'\')) {
      end--;
    }
    return path.substring(0, end);
  }
}
