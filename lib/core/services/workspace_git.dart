part of 'remote_workspace.dart';

/// Review scopes mirrored from the gateway's `/api/git/review` routes.
/// Branch and last-turn are read-only; only uncommitted changes can be shipped.
enum GitReviewScope {
  uncommitted('uncommitted'),
  branch('branch'),
  lastTurn('lastTurn');

  const GitReviewScope(this.wire);
  final String wire;
}

final class GitReviewFile {
  const GitReviewFile({
    required this.path,
    required this.added,
    required this.removed,
    required this.status,
    required this.staged,
  });

  final String path;
  final int added;
  final int removed;
  final String status;
  final bool staged;
}

final class GitReviewList {
  const GitReviewList({
    required this.files,
    required this.base,
    this.omitted = 0,
  });
  final List<GitReviewFile> files;
  final String? base;

  /// Rows that were not safe to show. One bad row does not fail the read.
  final int omitted;
}

/// Why a whole-list Git action was refused before it changed anything the
/// user had not reviewed.
enum GitReviewScopeFailure {
  /// The uncommitted rows differ from the reviewed list (added, removed,
  /// restaged or with a different status).
  changed,

  /// A row is a whole untracked folder. Its files are never listed one by
  /// one, so acting on it could touch files nobody reviewed.
  untrackedFolder,

  /// The list had rows that could not be shown, so it is not the full tree.
  incomplete,
}

final class GitReviewScopeException implements Exception {
  const GitReviewScopeException(this.reason);
  final GitReviewScopeFailure reason;

  @override
  String toString() => 'GitReviewScopeException(${reason.name})';
}

final class GitRows<T> {
  const GitRows(this.rows, {this.omitted = 0});
  final List<T> rows;
  final int omitted;
}

final class GitWorktreeInfo {
  const GitWorktreeInfo({
    required this.path,
    required this.branch,
    required this.isMain,
    required this.detached,
    required this.locked,
  });

  final String path;
  final String? branch;
  final bool isMain;
  final bool detached;
  final bool locked;
}

final class GitBranchInfo {
  const GitBranchInfo({
    required this.name,
    required this.checkedOut,
    required this.isDefault,
    required this.isRemote,
    required this.worktreePath,
  });

  final String name;
  final bool checkedOut;
  final bool isDefault;
  final bool isRemote;
  final String? worktreePath;
}

final class GitBaseBranch {
  const GitBaseBranch({
    required this.name,
    required this.isRemote,
    required this.isDefault,
  });

  final String name;
  final bool isRemote;
  final bool isDefault;
}

final class GitShipInfo {
  const GitShipInfo({required this.ghReady, required this.prUrl});
  final bool ghReady;
  final String? prUrl;
}

final class GitWorktreeCreated {
  const GitWorktreeCreated({
    required this.path,
    required this.branch,
    required this.repoRoot,
  });

  final String path;
  final String branch;
  final String repoRoot;
}

/// HEAD captured when a turn starts. The key is owner, session and
/// directory, so following into another directory does not keep the old base.
final class GitTurnMemory {
  static const _cap = 8;
  final Map<String, String> _sha = {};
  final List<String> _order = [];

  static String key({
    required String ownerId,
    required String? profile,
    required String sessionId,
    required String cwd,
  }) => '$ownerId\u0000${profile ?? ''}\u0000$sessionId\u0000${cwd.trim()}';

  void remember({
    required String ownerId,
    required String? profile,
    required String sessionId,
    required String cwd,
    required String sha,
  }) {
    final id = key(
      ownerId: ownerId,
      profile: profile,
      sessionId: sessionId,
      cwd: cwd,
    );
    final plan = _rwPlan(
      () => rust_workspace.wgTurnMemoryRemember(
        sameSha: _sha[id] == sha,
        present: _order.contains(id),
        orderLen: _order.length,
      ),
      () {
        if (_sha[id] == sha) return 0;
        final afterRemove = _order.length - (_order.contains(id) ? 1 : 0);
        var evict = 0;
        var len = afterRemove;
        while (len >= _cap) {
          evict++;
          len--;
        }
        return 1 + evict;
      },
      2,
    );
    if (plan == 0) return;
    _order.remove(id);
    for (var i = 1; i < plan; i++) {
      _sha.remove(_order.removeAt(0));
    }
    _order.add(id);
    _sha[id] = sha;
  }

  String? baselineFor({
    required String ownerId,
    required String? profile,
    required String sessionId,
    required String cwd,
  }) =>
      _sha[key(
        ownerId: ownerId,
        profile: profile,
        sessionId: sessionId,
        cwd: cwd,
      )];
}

final gitTurnMemory = GitTurnMemory();

final _gitSha = RegExp(r'^[0-9a-f]{7,64}$');
const _knownGitStatus = {'M', 'A', 'D', 'R', 'C', 'T', 'U', '?'};

/// Git validators run in the Rust port (`rust/src/api/workspace.rs`, same
/// rules); any native-library failure falls back to the Dart originals.
bool _gitRelative(String file) {
  try {
    return rust_workspace.gitRelativeOk(file: file);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _gitRelativeDart(file);
}

bool _gitBranch(String name) {
  try {
    return rust_workspace.gitBranchOk(name: name);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _gitBranchDart(name);
}

String? _gitStatus(String status) {
  try {
    return rust_workspace.gitStatusShown(status: status);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _gitStatusDart(status);
}

bool _commitMessage(String message) {
  try {
    return rust_workspace.commitMessageOk(message: message);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _commitMessageDart(message);
}

/// A commit subject drafted from the files the gateway would commit
/// (Rust port, Dart fallback).
String draftGitCommitMessage(String diff, {String avoid = ''}) {
  try {
    return rust_workspace.draftGitCommitMessage(diff: diff, avoid: avoid);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _draftGitCommitMessageDart(diff, avoid: avoid);
}

/// A repository-relative path Git can return: a leading dot, spaces and a
/// trailing slash are ordinary. Absolute paths, `..` and controls are not.
bool _gitRelativeDart(String file) {
  if (file.isEmpty || file.length > 1024) return false;
  if (file.startsWith('/') || file.startsWith('\\')) return false;
  if (RegExp(r'^[A-Za-z]:[/\\]').hasMatch(file)) return false;
  if (RegExp(r'[\x00-\x1f\x7f]').hasMatch(file)) return false;
  final parts = file.split(RegExp(r'[/\\]'));
  if (parts.last.isEmpty) parts.removeLast();
  if (parts.isEmpty) return false;
  return parts.every((part) => part.isNotEmpty && part != '.' && part != '..');
}

/// `git check-ref-format` rules, including `@` inside a name.
bool _gitBranchDart(String name) {
  if (name.isEmpty || name.length > 200 || name == '@') return false;
  if (name.startsWith('/') ||
      name.endsWith('/') ||
      name.endsWith('.') ||
      name.contains('..') ||
      name.contains('//') ||
      name.contains('@{') ||
      name.contains('\\')) {
    return false;
  }
  if (RegExp(r'[\x00-\x20\x7f~^:?*\[]').hasMatch(name)) return false;
  return name
      .split('/')
      .every(
        (part) =>
            part.isNotEmpty && !part.startsWith('.') && !part.endsWith('.lock'),
      );
}

String? _gitStatusDart(String status) {
  if (_knownGitStatus.contains(status)) return status;
  if (status.length == 1 && RegExp(r'^[A-Za-z]$').hasMatch(status)) {
    return 'changed';
  }
  return null;
}

/// Git porcelain reports a wholly untracked directory as one `dir/` row.
bool _isFolderRow(GitReviewFile file) =>
    file.path.endsWith('/') || file.path.endsWith('\\');

bool _commitMessageDart(String message) {
  final trimmed = message.trim();
  if (trimmed.isEmpty || trimmed.length > 2000) return false;
  return !RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(trimmed);
}

/// A commit subject drafted from the files the gateway would commit.
/// This does not call a model: the diff is only scanned for paths.
String _draftGitCommitMessageDart(String diff, {String avoid = ''}) {
  final files = <String>[];
  for (final line in diff.split('\n')) {
    String? path;
    if (line.startsWith('diff --git ')) {
      final mark = line.lastIndexOf(' b/');
      if (mark >= 0) path = line.substring(mark + 3).trim();
    } else if (line.startsWith('#   ') && !line.startsWith('#   ...')) {
      path = line.substring(4).trim();
    }
    if (path != null && _gitRelativeDart(path) && !files.contains(path)) {
      files.add(path);
    }
  }
  if (files.isEmpty) return '';
  final summary = files.length == 1
      ? 'Update ${files.single}'
      : 'Update ${files.length} files\n\n${files.take(12).join('\n')}';
  return summary == avoid.trim() ? '$summary\n' : summary;
}

String _boundGitCwd(WorkspaceTarget target) {
  final cwd = target.canonicalCwd;
  final gate = _rwPlan(
    () => rust_workspace.wgBoundCwd(
      hasCwd: cwd != null,
      cwdSafe: cwd != null && isSafeWorkspacePath(cwd),
    ),
    () => cwd == null || !isSafeWorkspacePath(cwd) ? 0 : 1,
    1,
  );
  if (gate == 0) {
    _fail(WorkspaceFailure.unbound);
  }
  return cwd!;
}

Future<void> _requireHostGit(WorkspaceTarget target) async {
  final backend = await target.read(WorkspaceRead.terminalBackends);
  final gate = _rwPlan(
    () => rust_workspace.wgRequireHost(
      backendIsMap: backend is Map,
      activeLocal: backend is Map && backend['active'] == 'local',
      bindingBackendNull: target._binding?.backend == null,
      bindingBackendLocal:
          target._binding?.backend != null &&
          target._binding!.backend == 'local',
    ),
    () =>
        backend is! Map ||
            backend['active'] != 'local' ||
            (target._binding?.backend != null &&
                target._binding!.backend != 'local')
        ? 0
        : 1,
    1,
  );
  if (gate == 0) {
    _fail(WorkspaceFailure.unbound);
  }
  await target.verifySession();
}

GitReviewFile? _reviewFile(Object? raw) {
  if (raw is! Map) return null;
  final path = raw['path'];
  final added = raw['added'];
  final removed = raw['removed'];
  final status = raw['status'];
  final staged = raw['staged'];
  final rowOk =
      path is String &&
      _gitRelative(path) &&
      added is int &&
      added >= 0 &&
      removed is int &&
      removed >= 0 &&
      status is String &&
      staged is bool;
  final shown = rowOk ? _gitStatus(status as String) : null;
  final gate = _rwPlan(
    () => rust_workspace.wgReviewFileGate(
      isMap: true,
      pathOk: path is String && _gitRelative(path),
      addedOk: added is int && added >= 0,
      removedOk: removed is int && removed >= 0,
      statusIsString: status is String,
      stagedIsBool: staged is bool,
      statusShown: rowOk && shown != null,
    ),
    () =>
        path is! String ||
            !_gitRelative(path) ||
            added is! int ||
            added < 0 ||
            removed is! int ||
            removed < 0 ||
            status is! String ||
            staged is! bool
        ? 0
        : _gitStatus(status) == null
        ? 2
        : 1,
    2,
  );
  if (gate != 1) return null;
  return GitReviewFile(
    path: path as String,
    added: added as int,
    removed: removed as int,
    status: shown!,
    staged: staged as bool,
  );
}

/// Records HEAD for this session directory when a turn becomes busy.
/// Failure is ignored: a directory that is not a local repository has no
/// last-turn baseline, and the turn itself is not delayed.
Future<void> captureGitTurnBaseline({
  required RemoteWorkspaceOwner owner,
  required String sessionId,
}) async {
  if (sessionId.isEmpty) return;
  final pane = owner.pane();
  try {
    final target = await pane.bind(owner.route(storedSessionId: sessionId));
    final cwd = target.canonicalCwd;
    if (cwd == null) return;
    final sha = await target.gitRevParseHead();
    if (sha == null) return;
    gitTurnMemory.remember(
      ownerId: owner.connectionId,
      profile: owner.profile,
      sessionId: sessionId,
      cwd: cwd,
      sha: sha,
    );
  } on WorkspaceException {
    return;
  } finally {
    pane.close();
  }
}

extension SessionGit on WorkspaceTarget {
  Future<String?> gitRevParseHead() => _withOwner(() async {
    final cwd = _boundGitCwd(this);
    await _requireHostGit(this);
    final raw = await _get(
      ['git', 'review', 'rev-parse'],
      {'path': cwd, 'ref': 'HEAD'},
    );
    if (raw is! Map || !raw.containsKey('sha')) _fail(WorkspaceFailure.invalid);
    final sha = raw['sha'];
    if (sha == null) return null;
    if (sha is! String || !_gitSha.hasMatch(sha)) {
      _fail(WorkspaceFailure.invalid);
    }
    return sha;
  }, session: true);

  Future<GitReviewList> gitReviewList({
    required GitReviewScope scope,
    String? base,
  }) => _withOwner(() async {
    final cwd = _boundGitCwd(this);
    final scopeGate = _rwPlan(
      () => rust_workspace.wgScopeBaseGate(
        scope: scope.index,
        hasBase: base != null,
        baseShaOk: base != null && _gitSha.hasMatch(base),
      ),
      () => scope == GitReviewScope.lastTurn
          ? (base == null || !_gitSha.hasMatch(base) ? 1 : 0)
          : (base != null ? 1 : 0),
      1,
    );
    if (scopeGate == 1) _fail(WorkspaceFailure.invalid);
    await _requireHostGit(this);
    final raw = await _get(
      ['git', 'review', 'list'],
      {'path': cwd, 'scope': scope.wire, 'base': ?base},
    );
    final reported = raw is Map ? raw['base'] : null;
    final listGate = _rwPlan(
      () => rust_workspace.wgListGate(
        isMap: raw is Map,
        filesIsList: raw is Map && raw['files'] is List,
        reportedNull: reported == null,
        reportedOk:
            reported != null &&
            reported is String &&
            _gitSha.hasMatch(reported),
      ),
      () => raw is! Map || raw['files'] is! List
          ? 1
          : reported != null &&
                (reported is! String || !_gitSha.hasMatch(reported))
          ? 1
          : 0,
      1,
    );
    if (listGate == 1) _fail(WorkspaceFailure.invalid);
    final files = <GitReviewFile>[];
    var omitted = 0;
    for (final row in (raw as Map)['files'] as List) {
      final file = _reviewFile(row);
      if (file == null) {
        omitted++;
      } else {
        files.add(file);
      }
    }
    return GitReviewList(
      files: List.unmodifiable(files),
      base: reported as String?,
      omitted: omitted,
    );
  }, session: true);

  Future<String> gitReviewDiff({
    required String file,
    required GitReviewScope scope,
    String? base,
    bool staged = false,
  }) => _withOwner(() async {
    final diffPreGate = _rwPlan(
      () => rust_workspace.wgDiffGate(
        phase: 0,
        fileOk: _gitRelative(file),
        scope: scope.index,
        hasBase: base != null,
        baseShaOk: base != null && _gitSha.hasMatch(base),
        isMap: false,
        diffIsString: false,
      ),
      () => !_gitRelative(file)
          ? 1
          : scope == GitReviewScope.lastTurn
          ? (base == null || !_gitSha.hasMatch(base) ? 1 : 0)
          : (base != null ? 1 : 0),
      1,
    );
    if (diffPreGate == 1) _fail(WorkspaceFailure.invalid);
    final cwd = _boundGitCwd(this);
    await _requireHostGit(this);
    final raw = await _get(
      ['git', 'review', 'diff'],
      {
        'path': cwd,
        'file': file,
        'scope': scope.wire,
        'staged': staged ? 'true' : 'false',
        'base': ?base,
      },
    );
    final diffGate = _rwPlan(
      () => rust_workspace.wgDiffGate(
        phase: 1,
        fileOk: false,
        scope: 0,
        hasBase: false,
        baseShaOk: false,
        isMap: raw is Map,
        diffIsString: raw is Map && raw['diff'] is String,
      ),
      () => raw is! Map || raw['diff'] is! String ? 1 : 0,
      1,
    );
    if (diffGate == 1) _fail(WorkspaceFailure.invalid);
    return (raw as Map)['diff'] as String;
  }, session: true);

  Future<({String diff, String recent})> gitCommitContext() =>
      _withOwner(() async {
        final cwd = _boundGitCwd(this);
        await _requireHostGit(this);
        final raw = await _get(
          ['git', 'review', 'commit-context'],
          {'path': cwd},
        );
        if (raw is! Map || raw['diff'] is! String || raw['recent'] is! String) {
          _fail(WorkspaceFailure.invalid);
        }
        return (diff: raw['diff'] as String, recent: raw['recent'] as String);
      }, session: true);

  Future<GitShipInfo> gitShipInfo() => _withOwner(() async {
    final cwd = _boundGitCwd(this);
    await _requireHostGit(this);
    final raw = await _get(['git', 'review', 'ship-info'], {'path': cwd});
    final pr = raw is Map ? raw['pr'] : null;
    final shipGate = _rwPlan(
      () => rust_workspace.wgShipGate(
        isMap: raw is Map,
        ghReadyIsBool: raw is Map && raw['ghReady'] is bool,
        prNull: pr == null,
        prOk:
            pr != null &&
            pr is Map &&
            pr['url'] is String &&
            (pr['url'] as String).isNotEmpty,
      ),
      () => raw is! Map || raw['ghReady'] is! bool
          ? 1
          : pr == null
          ? 2
          : pr is! Map || pr['url'] is! String || (pr['url'] as String).isEmpty
          ? 1
          : 0,
      2,
    );
    if (shipGate == 1) _fail(WorkspaceFailure.invalid);
    if (shipGate == 2) {
      return GitShipInfo(ghReady: (raw as Map)['ghReady'] as bool, prUrl: null);
    }
    return GitShipInfo(
      ghReady: (raw as Map)['ghReady'] as bool,
      prUrl: (pr as Map)['url'] as String,
    );
  }, session: true);

  Future<GitRows<GitWorktreeInfo>> gitWorktreeRows() => _withOwner(() async {
    final cwd = _boundGitCwd(this);
    await _requireHostGit(this);
    final raw = await _get(['git', 'worktrees'], {'path': cwd});
    final rowsGate = _rwPlan(
      () => rust_workspace.wgRowsGate(
        isMap: raw is Map,
        rowsIsList: raw is Map && raw['worktrees'] is List,
      ),
      () => raw is! Map || raw['worktrees'] is! List ? 1 : 0,
      1,
    );
    if (rowsGate == 1) {
      _fail(WorkspaceFailure.invalid);
    }
    return _keep(((raw as Map)['worktrees'] as List).map(_worktree));
  }, session: true);

  Future<List<GitWorktreeInfo>> gitWorktrees() async =>
      (await gitWorktreeRows()).rows;

  Future<GitRows<GitBranchInfo>> gitBranchRows() => _withOwner(() async {
    final cwd = _boundGitCwd(this);
    await _requireHostGit(this);
    final raw = await _get(['git', 'branches'], {'path': cwd});
    final rowsGate = _rwPlan(
      () => rust_workspace.wgRowsGate(
        isMap: raw is Map,
        rowsIsList: raw is Map && raw['branches'] is List,
      ),
      () => raw is! Map || raw['branches'] is! List ? 1 : 0,
      1,
    );
    if (rowsGate == 1) {
      _fail(WorkspaceFailure.invalid);
    }
    return _keep(((raw as Map)['branches'] as List).map(_branch));
  }, session: true);

  Future<List<GitBranchInfo>> gitBranches() async =>
      (await gitBranchRows()).rows;

  Future<GitRows<GitBaseBranch>> gitBaseBranchRows() => _withOwner(() async {
    final cwd = _boundGitCwd(this);
    await _requireHostGit(this);
    final raw = await _get(['git', 'base-branches'], {'path': cwd});
    final rowsGate = _rwPlan(
      () => rust_workspace.wgRowsGate(
        isMap: raw is Map,
        rowsIsList: raw is Map && raw['branches'] is List,
      ),
      () => raw is! Map || raw['branches'] is! List ? 1 : 0,
      1,
    );
    if (rowsGate == 1) {
      _fail(WorkspaceFailure.invalid);
    }
    return _keep(((raw as Map)['branches'] as List).map(_baseBranch));
  }, session: true);

  Future<List<GitBaseBranch>> gitBaseBranches() async =>
      (await gitBaseBranchRows()).rows;

  Future<void> gitStage({String? file}) => _mutate('review/stage', file: file);

  Future<void> gitUnstage({String? file}) =>
      _mutate('review/unstage', file: file);

  Future<void> gitRevert({String? file}) =>
      _mutate('review/revert', file: file);

  Future<void> gitCommit({required String message, bool push = false}) =>
      _mutate('review/commit', message: message, push: push);

  Future<void> gitPush() => _mutate('review/push');

  /// Stages exactly the reviewed, unstaged paths, one `file` request each.
  /// Never sends the no-file form, which runs `git add -A` on the gateway.
  Future<void> gitStageReviewed(GitReviewList reviewed) async {
    await _requireReviewed(reviewed);
    for (final file in reviewed.files) {
      if (!file.staged) await gitStage(file: file.path);
    }
  }

  /// Discards exactly the reviewed paths, one `file` request each. The
  /// no-file form runs `git checkout HEAD -- .` and `git clean -fd -- .`,
  /// which would also delete untracked files created after the review.
  Future<void> gitRevertReviewed(GitReviewList reviewed) async {
    await _requireReviewed(reviewed);
    for (final file in reviewed.files) {
      await gitRevert(file: file.path);
    }
  }

  /// Commits (and optionally pushes) only what was reviewed.
  ///
  /// The gateway commits the index, or runs `git add -A` when nothing is
  /// staged. So when nothing is staged this stages each reviewed path by
  /// name and then confirms the index holds exactly those paths before the
  /// commit request leaves. A file that appears later stays untracked.
  Future<void> gitCommitReviewed(
    GitReviewList reviewed, {
    required String message,
    bool push = false,
  }) async {
    final messageGate = _rwPlan(
      () => rust_workspace.wgCommitReviewedGate(
        phase: 0,
        messageOk: _commitMessage(message),
        anyStaged: false,
        omittedPositive: false,
        lengthMatches: false,
        allStagedListed: false,
      ),
      () => !_commitMessage(message) ? 1 : 0,
      1,
    );
    if (messageGate == 1) _fail(WorkspaceFailure.invalid);
    await _requireReviewed(reviewed);
    final stagedGate = _rwPlan(
      () => rust_workspace.wgCommitReviewedGate(
        phase: 1,
        messageOk: false,
        anyStaged: reviewed.files.any((file) => file.staged),
        omittedPositive: false,
        lengthMatches: false,
        allStagedListed: false,
      ),
      () => reviewed.files.any((file) => file.staged) ? 1 : 0,
      1,
    );
    if (stagedGate == 0) {
      for (final file in reviewed.files) {
        await gitStage(file: file.path);
      }
      final now = await gitReviewList(scope: GitReviewScope.uncommitted);
      final paths = {for (final file in reviewed.files) file.path};
      final confirmGate = _rwPlan(
        () => rust_workspace.wgCommitReviewedGate(
          phase: 2,
          messageOk: false,
          anyStaged: false,
          omittedPositive: now.omitted > 0,
          lengthMatches: now.files.length == paths.length,
          allStagedListed: now.files.every(
            (file) => file.staged && paths.contains(file.path),
          ),
        ),
        () =>
            now.omitted > 0 ||
                now.files.length != paths.length ||
                !now.files.every(
                  (file) => file.staged && paths.contains(file.path),
                )
            ? 1
            : 0,
        1,
      );
      if (confirmGate == 1) {
        throw const GitReviewScopeException(GitReviewScopeFailure.changed);
      }
    }
    await gitCommit(message: message, push: push);
  }

  /// Re-reads the uncommitted list and refuses unless it still matches the
  /// reviewed rows exactly (path, status and staged state).
  Future<void> _requireReviewed(GitReviewList reviewed) async {
    final preGate = _rwPlan(
      () => rust_workspace.wgRequireReviewedPre(
        omittedPositive: reviewed.omitted > 0,
        filesEmpty: reviewed.files.isEmpty,
        anyFolder: reviewed.files.any(_isFolderRow),
      ),
      () => reviewed.omitted > 0
          ? 1
          : reviewed.files.isEmpty
          ? 2
          : reviewed.files.any(_isFolderRow)
          ? 3
          : 0,
      3,
    );
    if (preGate == 1) {
      throw const GitReviewScopeException(GitReviewScopeFailure.incomplete);
    }
    if (preGate == 2) {
      throw const GitReviewScopeException(GitReviewScopeFailure.changed);
    }
    if (preGate == 3) {
      throw const GitReviewScopeException(
        GitReviewScopeFailure.untrackedFolder,
      );
    }
    final now = await gitReviewList(scope: GitReviewScope.uncommitted);
    String key(GitReviewFile file) =>
        '${file.path}\u0000${file.status}\u0000${file.staged}';
    final before = {for (final file in reviewed.files) key(file)};
    final after = {for (final file in now.files) key(file)};
    final matchGate = _rwPlan(
      () => rust_workspace.wgRequireReviewedMatch(
        nowOmittedPositive: now.omitted > 0,
        beforeLenMatches: before.length == reviewed.files.length,
        afterLenMatches: after.length == now.files.length,
        lengthsEqual: before.length == after.length,
        containsAll: before.containsAll(after),
      ),
      () => now.omitted > 0
          ? 1
          : before.length != reviewed.files.length ||
                after.length != now.files.length ||
                before.length != after.length ||
                !before.containsAll(after)
          ? 2
          : 0,
      2,
    );
    if (matchGate == 1) {
      throw const GitReviewScopeException(GitReviewScopeFailure.incomplete);
    }
    if (matchGate == 2) {
      throw const GitReviewScopeException(GitReviewScopeFailure.changed);
    }
  }

  Future<String> gitCreatePullRequest() => _withOwner(() async {
    final ship = await gitShipInfo();
    // Stock pushes before it tries gh, so this must not be called unready.
    final shipGate = _rwPlan(
      () => rust_workspace.wgCreatePrGate(
        phase: 0,
        ghReady: ship.ghReady,
        hasPrUrl: ship.prUrl != null,
        isMap: false,
        urlOk: false,
      ),
      () => !ship.ghReady
          ? 0
          : ship.prUrl != null
          ? 1
          : 2,
      2,
    );
    if (shipGate == 0) _fail(WorkspaceFailure.denied);
    if (shipGate == 1) return ship.prUrl!;
    final raw = await _post('review/create-pr', const {});
    final resultGate = _rwPlan(
      () => rust_workspace.wgCreatePrGate(
        phase: 1,
        ghReady: false,
        hasPrUrl: false,
        isMap: raw is Map,
        urlOk:
            raw is Map &&
            raw['url'] is String &&
            (raw['url'] as String).isNotEmpty,
      ),
      () =>
          raw is! Map || raw['url'] is! String || (raw['url'] as String).isEmpty
          ? 1
          : 0,
      1,
    );
    if (resultGate == 1) _fail(WorkspaceFailure.invalid);
    return (raw as Map)['url'] as String;
  }, session: true);

  Future<GitWorktreeCreated> gitWorktreeAdd({
    String? name,
    String? branch,
    String? base,
    String? existingBranch,
  }) => _withOwner(() async {
    final addGate = _rwPlan(
      () => rust_workspace.wgWorktreeAddGate(
        hasExisting: existingBranch != null,
        hasName: name != null,
        hasBranch: branch != null,
        hasBase: base != null,
        existingOk: existingBranch != null && _gitBranch(existingBranch),
        nameOk: name != null && _gitBranch(name),
        branchOk: branch != null && _gitBranch(branch),
        baseOk: base != null && _gitBranch(base),
      ),
      () {
        if (existingBranch != null) {
          if (name != null || branch != null || base != null) return 1;
          if (!_gitBranch(existingBranch)) return 1;
        } else {
          if (name != null && !_gitBranch(name)) return 1;
          if (branch != null && !_gitBranch(branch)) return 1;
          if (base != null && !_gitBranch(base)) return 1;
        }
        return 0;
      },
      1,
    );
    if (addGate == 1) _fail(WorkspaceFailure.invalid);
    final raw = await _post('worktree/add', {
      'name': ?name,
      'branch': ?branch,
      'base': ?base,
      'existingBranch': ?existingBranch,
    });
    final path = raw is Map ? raw['path'] : null;
    final created = raw is Map ? raw['branch'] : null;
    final root = raw is Map ? raw['repoRoot'] : null;
    final resultGate = _rwPlan(
      () => rust_workspace.wgWorktreeAddResult(
        isMap: raw is Map,
        pathOk: path is String && isSafeWorkspacePath(path),
        branchOk: created is String && _gitBranch(created),
        rootOk: root is String && isSafeWorkspacePath(root),
      ),
      () =>
          raw is! Map ||
              path is! String ||
              !isSafeWorkspacePath(path) ||
              created is! String ||
              !_gitBranch(created) ||
              root is! String ||
              !isSafeWorkspacePath(root)
          ? 1
          : 0,
      1,
    );
    if (resultGate == 1) _fail(WorkspaceFailure.invalid);
    return GitWorktreeCreated(
      path: path as String,
      branch: created as String,
      repoRoot: root as String,
    );
  }, session: true);

  Future<void> gitWorktreeRemove({
    required String worktreePath,
    bool force = false,
  }) => _withOwner(() async {
    final pathGate = _rwPlan(
      () => rust_workspace.wgWorktreeRemoveGate(
        phase: 0,
        pathSafe: isSafeWorkspacePath(worktreePath),
        equalsCanonical: worktreePath == canonicalCwd,
        knownNonMain: false,
      ),
      () => !isSafeWorkspacePath(worktreePath) || worktreePath == canonicalCwd
          ? 1
          : 0,
      1,
    );
    if (pathGate == 1) _fail(WorkspaceFailure.invalid);
    final known = await gitWorktrees();
    final knownGate = _rwPlan(
      () => rust_workspace.wgWorktreeRemoveGate(
        phase: 1,
        pathSafe: false,
        equalsCanonical: false,
        knownNonMain: known.any(
          (tree) => tree.path == worktreePath && !tree.isMain,
        ),
      ),
      () => !known.any((tree) => tree.path == worktreePath && !tree.isMain)
          ? 1
          : 0,
      1,
    );
    if (knownGate == 1) _fail(WorkspaceFailure.mismatch);
    await _post('worktree/remove', {
      'worktreePath': worktreePath,
      'force': force,
    });
  }, session: true);

  Future<void> gitSwitchBranch(String branch) => _withOwner(() async {
    final branchGate = _rwPlan(
      () => rust_workspace.wgSwitchGate(
        phase: 0,
        branchOk: _gitBranch(branch),
        isMap: false,
        branchMatches: false,
      ),
      () => !_gitBranch(branch) ? 1 : 0,
      1,
    );
    if (branchGate == 1) _fail(WorkspaceFailure.invalid);
    final raw = await _post('branch/switch', {'branch': branch});
    final resultGate = _rwPlan(
      () => rust_workspace.wgSwitchGate(
        phase: 1,
        branchOk: false,
        isMap: raw is Map,
        branchMatches: raw is Map && raw['branch'] == branch,
      ),
      () => raw is! Map || raw['branch'] != branch ? 1 : 0,
      1,
    );
    if (resultGate == 1) _fail(WorkspaceFailure.invalid);
  }, session: true);

  Future<void> _mutate(
    String operation, {
    String? file,
    String? message,
    bool push = false,
  }) => _withOwner(() async {
    final mutatePlan = _rwPlan(
      () => rust_workspace.wgMutatePlan(
        hasFile: file != null,
        fileOk: file != null && _gitRelative(file),
        hasMessage: message != null,
        messageOk: message != null && _commitMessage(message),
        isFileOp:
            operation == 'review/stage' ||
            operation == 'review/unstage' ||
            operation == 'review/revert',
        isCommit: operation == 'review/commit',
        isPush: operation == 'review/push',
      ),
      () {
        if (file != null && !_gitRelative(file)) return 0;
        if (message != null && !_commitMessage(message)) return 0;
        if (operation == 'review/stage' ||
            operation == 'review/unstage' ||
            operation == 'review/revert') {
          return 1;
        } else if (operation == 'review/commit') {
          return 2;
        } else if (operation != 'review/push') {
          return 0;
        }
        return 3;
      },
      3,
    );
    if (mutatePlan == 0) _fail(WorkspaceFailure.invalid);
    final fields = <String, Object?>{};
    if (mutatePlan == 1) {
      if (file != null) fields['file'] = file;
    } else if (mutatePlan == 2) {
      fields['message'] = message!.trim();
      fields['push'] = push;
    }
    await _post(operation, fields);
  }, session: true);

  Future<Object?> _post(String operation, Map<String, Object?> fields) async {
    final cwd = _boundGitCwd(this);
    await _requireHostGit(this);
    final raw = await _owner._dashboard.workspaceGitPost(
      operation: operation,
      profile: effectiveProfile,
      check: checkCurrent,
      body: {'path': cwd, ...fields},
    );
    final requested = fields['worktreePath'];
    final postGate = _rwPlan(
      () => rust_workspace.wgPostResult(
        opKind:
            operation == 'review/create-pr' ||
                operation == 'worktree/add' ||
                operation == 'branch/switch'
            ? 0
            : operation == 'worktree/remove'
            ? 1
            : 2,
        isMap: raw is Map,
        removedMatches: raw is Map && raw['removed'] == requested,
        okTrue: raw is Map && raw['ok'] == true,
      ),
      () =>
          operation == 'review/create-pr' ||
              operation == 'worktree/add' ||
              operation == 'branch/switch'
          ? 0
          : operation == 'worktree/remove'
          ? (raw is! Map || raw['removed'] != requested ? 1 : 0)
          : (raw is! Map || raw['ok'] != true ? 1 : 0),
      1,
    );
    if (postGate == 1) _fail(WorkspaceFailure.invalid);
    return raw;
  }
}

GitRows<T> _keep<T>(Iterable<T?> rows) {
  final kept = <T>[];
  var omitted = 0;
  for (final row in rows) {
    if (row == null) {
      omitted++;
    } else {
      kept.add(row);
    }
  }
  return GitRows(List.unmodifiable(kept), omitted: omitted);
}

GitWorktreeInfo? _worktree(Object? raw) {
  if (raw is! Map) return null;
  final path = raw['path'];
  final branch = raw['branch'];
  final gate = _rwPlan(
    () => rust_workspace.wgWorktreeRow(
      isMap: true,
      pathOk: path is String && isSafeWorkspacePath(path),
      branchNull: branch == null,
      branchOk: branch != null && branch is String && _gitBranch(branch),
      flagsAreBool:
          raw['isMain'] is bool &&
          raw['detached'] is bool &&
          raw['locked'] is bool,
    ),
    () =>
        path is! String ||
            !isSafeWorkspacePath(path) ||
            (branch != null && (branch is! String || !_gitBranch(branch))) ||
            raw['isMain'] is! bool ||
            raw['detached'] is! bool ||
            raw['locked'] is! bool
        ? 0
        : 1,
    1,
  );
  if (gate == 0) return null;
  return GitWorktreeInfo(
    path: path,
    branch: branch as String?,
    isMain: raw['isMain'] as bool,
    detached: raw['detached'] as bool,
    locked: raw['locked'] as bool,
  );
}

GitBranchInfo? _branch(Object? raw) {
  if (raw is! Map) return null;
  final name = raw['name'];
  final worktree = raw['worktreePath'];
  final gate = _rwPlan(
    () => rust_workspace.wgBranchRow(
      isMap: true,
      nameOk: name is String && _gitBranch(name),
      flagsAreBool:
          raw['checkedOut'] is bool &&
          raw['isDefault'] is bool &&
          raw['isRemote'] is bool,
      worktreeNull: worktree == null,
      worktreeOk:
          worktree != null &&
          worktree is String &&
          isSafeWorkspacePath(worktree),
    ),
    () =>
        name is! String ||
            !_gitBranch(name) ||
            raw['checkedOut'] is! bool ||
            raw['isDefault'] is! bool ||
            raw['isRemote'] is! bool ||
            (worktree != null &&
                (worktree is! String || !isSafeWorkspacePath(worktree)))
        ? 0
        : 1,
    1,
  );
  if (gate == 0) return null;
  return GitBranchInfo(
    name: name,
    checkedOut: raw['checkedOut'] as bool,
    isDefault: raw['isDefault'] as bool,
    isRemote: raw['isRemote'] as bool,
    worktreePath: worktree as String?,
  );
}

GitBaseBranch? _baseBranch(Object? raw) {
  if (raw is! Map) return null;
  final name = raw['name'];
  final gate = _rwPlan(
    () => rust_workspace.wgBaseRow(
      isMap: true,
      nameOk: name is String && _gitBranch(name),
      flagsAreBool: raw['isRemote'] is bool && raw['isDefault'] is bool,
    ),
    () =>
        name is! String ||
            !_gitBranch(name) ||
            raw['isRemote'] is! bool ||
            raw['isDefault'] is! bool
        ? 0
        : 1,
    1,
  );
  if (gate == 0) return null;
  return GitBaseBranch(
    name: name,
    isRemote: raw['isRemote'] as bool,
    isDefault: raw['isDefault'] as bool,
  );
}
