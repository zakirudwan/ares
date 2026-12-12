/// Authenticated, per-pane access to a remote Hermes workspace. See
/// docs/remote-workspace-contract.md before adding an operation.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' hide Int64List;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;
import 'package:uuid/uuid.dart';

import 'bot_display_rfb.dart';
import 'connection_manager.dart';
import 'connection_mutation_barrier.dart';
import 'portable_profile_bundle.dart';
import 'host_operations.dart';
import 'ws_client.dart';
import 'preview_peer.dart';
import '../history/foreign_session.dart';
import '../history/fork_lineage.dart';
import '../history/transcript_redaction.dart';
import '../utils/rust_fallback_counter.dart';
import '../../src/rust/api/redaction.dart' as rust_redaction;
import '../../src/rust/api/slug.dart' as rust_slug;
import '../../src/rust/api/workspace.dart' as rust_workspace;
import '../../src/rust/api/kanban.dart' as rust_kanban;
import '../../src/rust/api/profile_license.dart' as rust_profile;
import '../../src/rust/api/managed_ssh.dart' as rust_ssh;
import '../../src/rust/api/workspace_discovery.dart' as rust_discovery;
import '../../src/rust/api/worker_owner.dart' as rust_worker;
import '../../src/rust/api/kanban_bots.dart' as rust_kb;
import '../../src/rust/api/remote_host_ops.dart' as rust_rho;
import '../../src/rust/frb_generated.dart';

export 'host_operations.dart';

part 'remote_preview.dart';

part 'remote_workspace_fleet.dart';
part 'remote_managed_ssh.dart';
part 'workspace_discovery.dart';
part 'workspace_project_settings.dart';
part 'workspace_files.dart';
part 'workspace_git.dart';
part 'remote_profile_admin.dart';
part 'remote_agent_transfer.dart';
part 'remote_host_ops.dart';

part 'workspace_workers.dart';
part 'workspace_queue.dart';
part 'session_history.dart';

part 'remote_workspace_terminal.dart';
part 'remote_kanban.dart';
part 'remote_bots.dart';

/// Each entry is a particular operation, not permission for a whole family.
enum WorkspaceRead {
  profiles,
  defaultDirectory,
  gitStatus,
  pendingApprovals,
  processes,
  dashboardPlugins,
  terminalBackends,
  hostTerminalTicket,
}

enum WorkspaceFailure {
  stale,
  mismatch,
  unbound,
  unsupported,
  denied,
  ineligible,
  unavailable,
  invalid,
  insecure,
}

final class WorkspaceException implements Exception {
  const WorkspaceException(this.reason);
  final WorkspaceFailure reason;
  @override
  String toString() => 'Remote workspace: ${reason.name}';
}

Never _fail(WorkspaceFailure why) => throw WorkspaceException(why);

/// Mint on the originating owner when rendering a row, not after a click or
/// confirmation. The opaque issuer is intentionally not serialisable.
typedef WorkspaceRoute = ({
  Object issuer,
  String connectionId,
  String? profile,
  String? storedSessionId,
});

typedef _StoredWorkspace = ({String profile, String? cwd, int? generation});

/// One per *constructed* gateway, not per globally selected saved ID.
final class RemoteWorkspaceOwner {
  RemoteWorkspaceOwner({
    required this.connectionId,
    required this.expectedBaseUrl,
    required String? profile,
    required this._dashboard,
    required this._connect,
    required this._ownsSocket,
  }) : profile =
           _rwPlan(
                 () => rust_workspace.rwOwnerProfilePick(
                   hasProfile: profile != null,
                   trimEmpty: profile != null && profile.trim().isEmpty,
                 ),
                 () => profile?.trim().isEmpty == true ? 0 : 1,
                 1,
               ) ==
               0
           ? null
           : profile?.trim(),
       _account = ConnectionMutationBarrier.capture(connectionId),
       _closed = ConnectionMutationBarrier.isPending(connectionId);

  final String connectionId;
  final String expectedBaseUrl;
  final String? profile;
  final DashboardClient _dashboard;
  final Future<WsClient> Function() _connect;
  final bool Function(WsClient) _ownsSocket;

  final Object? _account;
  bool _closed;

  WorkspacePane pane() => WorkspacePane._(this);
  final Object _issuer = Object();
  final _targetObservers = <void Function()>{};
  WorkspaceRoute route({String? storedSessionId}) => (
    issuer: _issuer,
    connectionId: connectionId,
    profile: profile,
    storedSessionId: storedSessionId,
  );

  /// Retained host shells still to close when this owner closes. Each entry
  /// closes one shell through the dashboard alone, without a pane or socket.
  final _shellReleases = <Future<void> Function()>{};

  /// Whether this owner's dashboard origin may carry a gateway host terminal.
  /// The same rule [WorkspacePane.bind] and the terminal upgrade enforce.
  bool get canOpenHostTerminal =>
      _rwPlan(
        () => rust_workspace.rwCanHostTerminal(
          baseUrlEqual: expectedBaseUrl == _dashboard.baseUrl,
          secureOrigin:
              expectedBaseUrl == _dashboard.baseUrl &&
              secureHostTerminalOrigin(_dashboard.baseUrl),
        ),
        () =>
            expectedBaseUrl == _dashboard.baseUrl &&
                secureHostTerminalOrigin(_dashboard.baseUrl)
            ? 1
            : 0,
        1,
      ) ==
      1;

  /// Closes the owner. Returns null when no retained shell needed closing;
  /// otherwise a future that settles once every close request has finished
  /// or timed out. Keep the dashboard client open until it settles.
  Future<void>? close() {
    final closeMask = _rwPlan(
      () => rust_workspace.rwOwnerCloseMask(
        closed: _closed,
        releasesEmpty: _shellReleases.isEmpty,
      ),
      () => (_closed ? 0 : 1) | ((_closed || _shellReleases.isEmpty) ? 2 : 0),
      3,
    );
    final releases = closeMask & 1 == 0
        ? const <Future<void> Function()>[]
        : [..._shellReleases];
    _shellReleases.clear();
    // Start each release before the owner is marked closed.
    final pending = [
      for (final release in releases)
        Future.sync(release).then<void>((_) {}, onError: (Object _) {}),
    ];
    _closed = true;
    for (final changed in List.of(_targetObservers)) {
      try {
        changed();
      } catch (_) {
        /* Observer failure must not prevent close. */
      }
    }
    WorkspaceKanban._cancelNudge(this);
    if (closeMask & 2 != 0) return null;
    return Future.wait(
      pending,
    ).timeout(const Duration(seconds: 15), onTimeout: () => const []);
  }

  void _check() {
    final gate = _rwPlan(
      () => rust_workspace.rwOwnerCheck(
        closed: _closed,
        accountCurrent: ConnectionMutationBarrier.isCurrent(
          connectionId,
          _account,
        ),
      ),
      () =>
          _closed ||
              !ConnectionMutationBarrier.isCurrent(connectionId, _account)
          ? 1
          : 0,
      1,
    );
    if (gate == 1) {
      _fail(WorkspaceFailure.stale);
    }
  }
}

/// The route owns this handle. Call [invalidate] synchronously when leaving
/// the route; [bind] also invalidates its previous result before the first await.
final class WorkspacePane {
  WorkspacePane._(this._owner);
  final RemoteWorkspaceOwner _owner;
  Object _selection = Object();
  bool _closed = false;
  void invalidate() => _selection = Object();
  void close() {
    _closed = true;
    invalidate();
  }

  /// The stored row can move before the live binding hears about it.
  /// Resume is the only receipt that replaces that binding; it is not a
  /// general command channel. A dropped socket becomes [WorkspaceFailure],
  /// not an exception that leaves the caller busy.
  Future<void> adoptMovedWorkspace(WorkspaceRoute route) {
    void check() {
      final gate = _rwPlan(
        () => rust_workspace.rwAdoptRouteGate(
          ownerStale:
              _owner._closed ||
              !ConnectionMutationBarrier.isCurrent(
                _owner.connectionId,
                _owner._account,
              ),
          paneClosed: _closed,
          mismatch:
              !identical(route.issuer, _owner._issuer) ||
              route.connectionId != _owner.connectionId ||
              route.profile != _owner.profile ||
              route.storedSessionId == null,
        ),
        () {
          _owner._check();
          if (_closed) _fail(WorkspaceFailure.stale);
          return !identical(route.issuer, _owner._issuer) ||
                  route.connectionId != _owner.connectionId ||
                  route.profile != _owner.profile ||
                  route.storedSessionId == null
              ? 2
              : 0;
        },
        2,
      );
      if (gate == 1) _fail(WorkspaceFailure.stale);
      if (gate == 2) _fail(WorkspaceFailure.mismatch);
    }

    return _guard(check, () async {
      final socket = await _owner._connect();
      if (!_owner._ownsSocket(socket)) _fail(WorkspaceFailure.stale);
      final reply = await socket.send('session.resume', {
        'session_id': route.storedSessionId,
        'omit_messages': true,
        'defer_history': true,
        'source': 'desktop',
      });
      final result = reply['result'];
      final info = result is Map ? result['info'] : null;
      final cwd = info is Map ? info['cwd'] : null;
      final replyGate = _rwPlan(
        () => rust_workspace.rwAdoptReplyGate(
          hasError: reply['error'] != null,
          cwdIsString: cwd is String,
          cwdSafe: cwd is String && isSafeWorkspacePath(cwd),
        ),
        () =>
            reply['error'] != null ||
                cwd is! String ||
                !isSafeWorkspacePath(cwd)
            ? 1
            : 0,
        1,
      );
      if (replyGate == 1) {
        _fail(WorkspaceFailure.unavailable);
      }
    });
  }

  Future<WorkspaceTarget> bind(
    WorkspaceRoute route, {
    String? expectedCwd,
  }) async {
    final selected = _selection = Object();
    WsClient? pinned;
    int? epoch;
    void check() {
      _owner._check();
      if (_closed ||
          !identical(selected, _selection) ||
          (pinned != null &&
              (pinned!.socketEpoch != epoch || !_owner._ownsSocket(pinned!)))) {
        _fail(WorkspaceFailure.stale);
      }
    }

    return _guard(check, () async {
      final routeMismatch =
          !identical(route.issuer, _owner._issuer) ||
          route.connectionId != _owner.connectionId ||
          route.profile != _owner.profile ||
          route.profile != _owner._dashboard.gatewayProfile ||
          _owner.expectedBaseUrl != _owner._dashboard.baseUrl;
      final routeGate = _rwPlan(
        () => rust_workspace.rwBindRouteGate(
          mismatch: routeMismatch,
          secureOrigin:
              !routeMismatch &&
              secureHostTerminalOrigin(_owner._dashboard.baseUrl),
        ),
        () => routeMismatch
            ? 1
            : !secureHostTerminalOrigin(_owner._dashboard.baseUrl)
            ? 2
            : 0,
        2,
      );
      if (routeGate == 1) _fail(WorkspaceFailure.mismatch);
      if (routeGate == 2) _fail(WorkspaceFailure.insecure);
      final id = route.storedSessionId;
      final idGate = _rwPlan(
        () => rust_workspace.rwBindIdGate(
          hasId: id != null,
          idInvalid:
              id != null &&
              (id.isEmpty ||
                  id == '.' ||
                  id == '..' ||
                  id.trim() != id ||
                  RegExp(r'[/\\%?#\x00-\x1f\x7f]').hasMatch(id)),
          hasExpectedCwd: expectedCwd != null,
        ),
        () =>
            id != null &&
                (id.isEmpty ||
                    id == '.' ||
                    id == '..' ||
                    id.trim() != id ||
                    RegExp(r'[/\\%?#\x00-\x1f\x7f]').hasMatch(id))
            ? 1
            : id == null && expectedCwd != null
            ? 2
            : 0,
        2,
      );
      if (idGate == 1) _fail(WorkspaceFailure.invalid);
      if (idGate == 2) _fail(WorkspaceFailure.unbound);
      final ws = pinned = await _owner._connect();
      epoch = ws.socketEpoch;
      final socketGate = _rwPlan(
        () => rust_workspace.rwBindSocketGate(
          stale:
              _owner._closed ||
              !ConnectionMutationBarrier.isCurrent(
                _owner.connectionId,
                _owner._account,
              ) ||
              _closed ||
              !identical(selected, _selection) ||
              (pinned != null &&
                  (pinned!.socketEpoch != epoch ||
                      !_owner._ownsSocket(pinned!))),
          baseUrlEqual:
              !(_owner._closed ||
                  !ConnectionMutationBarrier.isCurrent(
                    _owner.connectionId,
                    _owner._account,
                  ) ||
                  _closed ||
                  !identical(selected, _selection) ||
                  (pinned != null &&
                      (pinned!.socketEpoch != epoch ||
                          !_owner._ownsSocket(pinned!)))) &&
              ws.baseUrl == _owner._dashboard.baseUrl,
        ),
        () {
          check();
          return ws.baseUrl != _owner._dashboard.baseUrl ? 2 : 0;
        },
        2,
      );
      if (socketGate == 1) _fail(WorkspaceFailure.stale);
      if (socketGate == 2) _fail(WorkspaceFailure.mismatch);
      final ready = await ws.waitForGatewayReady();
      check();
      Future<_StoredWorkspace> readRow() async {
        final Object? raw;
        try {
          raw = await _owner._dashboard.workspaceJson(
            ['sessions', id!],
            query: {'profile': ?route.profile},
            check: check,
          );
        } on DashboardHttpException catch (e) {
          if (e.statusCode == 404) _fail(WorkspaceFailure.unbound);
          rethrow;
        }
        final rowGate = _rwPlan(
          () => rust_workspace.rwReadRowGate(
            isMap: raw is Map,
            idMatches: raw is Map && raw['id'] == id,
            profileIsString: raw is Map && raw['profile'] is String,
            profileEmpty:
                raw is Map &&
                raw['profile'] is String &&
                (raw['profile'] as String).isEmpty,
            routeProfileMismatch:
                raw is Map &&
                route.profile != null &&
                raw['profile'] != route.profile,
            cwdNull: raw is Map && raw['cwd'] == null,
            cwdOk:
                raw is Map &&
                raw['cwd'] != null &&
                raw['cwd'] is String &&
                _canonicalPath(raw['cwd'] as String),
          ),
          () =>
              raw is! Map ||
                  raw['id'] != id ||
                  raw['profile'] is! String ||
                  (raw['profile'] as String).isEmpty ||
                  (route.profile != null && raw['profile'] != route.profile)
              ? 1
              : raw['cwd'] != null &&
                    (raw['cwd'] is! String ||
                        !_canonicalPath(raw['cwd'] as String))
              ? 2
              : 0,
          2,
        );
        if (rowGate == 1) _fail(WorkspaceFailure.mismatch);
        final cwd = (raw as Map)['cwd'];
        if (rowGate == 2) {
          _fail(WorkspaceFailure.invalid);
        }
        return (
          profile: raw['profile'] as String,
          cwd: cwd as String?,
          generation: raw['git_metadata_generation'] as int?,
        );
      }

      final row = id == null ? null : await readRow();
      if (expectedCwd != null && expectedCwd != row?.cwd) {
        _fail(WorkspaceFailure.mismatch);
      }
      final target = WorkspaceTarget._(
        _owner,
        route,
        ws,
        check,
        row,
        id == null ? null : ws.workspaceBinding(id),
        readRow,
        WsClient.readyFrameHasSessionAuthority(ready),
      );
      target.checkCurrent();
      return target;
    });
  }
}

/// No current-selection lookup, URL, arbitrary method, auth header or command
/// is accepted by the feature surface. Separate panes can hold separate targets.
final class WorkspaceTarget {
  WorkspaceTarget._(
    this._owner,
    this.route,
    this._socket,
    this._check,
    this._row,
    this._binding,
    this._readRow,
    this.sessionAuthority,
  );
  final RemoteWorkspaceOwner _owner;
  final WorkspaceRoute route;
  final WsClient _socket;
  final void Function() _check;
  final _StoredWorkspace? _row;
  final Future<_StoredWorkspace> Function() _readRow;
  final WorkspaceRuntime? _binding;
  bool? _guardedSavePresent;
  String? get runtimeSessionId => _binding?.runtimeId;
  final bool sessionAuthority;
  String? get canonicalCwd => _row?.cwd;
  String? get effectiveProfile => _row?.profile ?? route.profile;

  /// Synchronous admission/consumer fence, including socket and live binding.
  void checkCurrent() {
    // Pane/selection/socket fence: identity facts only Dart can see.
    // It must run unconditionally; the Rust gate below decides
    // binding/profile/cwd and cannot observe a pane invalidation.
    _check();
    final id = route.storedSessionId;
    final gate = _rwPlan(
      () => rust_workspace.rwTargetCurrent(
        ownerStale:
            _owner._closed ||
            !ConnectionMutationBarrier.isCurrent(
              _owner.connectionId,
              _owner._account,
            ),
        hasId: id != null,
        bindingIdentical:
            id != null && identical(_socket.workspaceBinding(id), _binding),
        hasBinding: _binding != null,
        profileMismatch:
            _binding != null &&
            _binding.profile != null &&
            _binding.profile != effectiveProfile,
        cwdMismatch:
            _binding != null &&
            _binding.cwd != null &&
            _binding.cwd != canonicalCwd,
      ),
      () {
        if (id != null && !identical(_socket.workspaceBinding(id), _binding)) {
          _fail(WorkspaceFailure.stale);
        }
        return _binding != null &&
                ((_binding.profile != null &&
                        _binding.profile != effectiveProfile) ||
                    (_binding.cwd != null && _binding.cwd != canonicalCwd))
            ? 2
            : 0;
      },
      2,
    );
    if (gate == 1) _fail(WorkspaceFailure.stale);
    if (gate == 2) _fail(WorkspaceFailure.mismatch);
  }

  /// Observe this exact target becoming stale, including same-owner runtime
  /// replacement. Cleanup detaches from the captured socket, never a successor.
  void Function() observeInvalidation(void Function() invalidated) {
    var active = true;
    void changed() {
      final gate = _rwPlan(
        () => rust_workspace.rwObserveInvalidation(
          active: active,
          isCurrent: active && isCurrent,
        ),
        () => active && !isCurrent ? 1 : 0,
        1,
      );
      if (gate == 1) {
        active = false;
        invalidated();
      }
    }

    final detach = _socket.observeWorkspaceBindings(changed);
    _owner._targetObservers.add(changed);
    changed();
    return () {
      active = false;
      detach();
      _owner._targetObservers.remove(changed);
    };
  }

  /// Refresh the authenticated session owner before an independently confirmed
  /// operation. Not a server-side CAS or authority to mutate anything.
  Future<void> verifySession() => _guard(checkCurrent, () async {
    final rowGate = _rwPlan(
      () => rust_workspace.rwVerifySession(
        phase: 0,
        hasRow: _row != null,
        rowEqual: false,
      ),
      () => _row == null ? 1 : 0,
      1,
    );
    if (rowGate == 1) _fail(WorkspaceFailure.unbound);
    final read = await _readRow();
    final compareGate = _rwPlan(
      () => rust_workspace.rwVerifySession(
        phase: 1,
        hasRow: false,
        rowEqual: read == _row,
      ),
      () => read != _row ? 1 : 0,
      1,
    );
    if (compareGate == 1) _fail(WorkspaceFailure.mismatch);
  });

  bool get isCurrent {
    try {
      checkCurrent();
      return true;
    } on WorkspaceException {
      return false;
    }
  }

  /// Negotiate only the requested read (or terminal-ticket availability, by
  /// explicit user action). Null = validated success; a denial is not absence.
  Future<WorkspaceFailure?> probe(WorkspaceRead operation) async {
    try {
      await read(operation);
      return null;
    } on WorkspaceException catch (e) {
      return e.reason;
    }
  }

  // Kept library-private: typed feature methods can share custody and fencing
  // without exposing a raw RPC name, credential or REST path to renderers.
  Future<Object?> _get(
    List<String> segments, [
    Map<String, String> params = const {},
  ]) {
    if (params.containsKey('profile')) _fail(WorkspaceFailure.mismatch);
    return _owner._dashboard.workspaceJson(
      segments,
      check: checkCurrent,
      query: {...params, 'profile': ?effectiveProfile},
    );
  }

  Future<Map<String, dynamic>> _rpc(
    String method,
    Map<String, dynamic> params, {
    bool bindProfile = true,
  }) async {
    checkCurrent();
    final preGate = _rwPlan(
      () => rust_workspace.rwRpcGate(
        phase: 0,
        hasProfileKey: params.containsKey('profile'),
        hasError: false,
        missingRpc: false,
        deniedCode: false,
        resultIsMap: false,
      ),
      () => params.containsKey('profile') ? 1 : 0,
      1,
    );
    if (preGate == 1) _fail(WorkspaceFailure.mismatch);
    final response = await _socket.send(method, {
      ...params,
      if (bindProfile) 'profile': ?effectiveProfile,
    }, includeProfile: false);
    checkCurrent();
    final error = response['error'];
    final errorGate = _rwPlan(
      () => rust_workspace.rwRpcGate(
        phase: 1,
        hasProfileKey: false,
        hasError: error != null,
        missingRpc: error is Map && _missingRpcMethod(error),
        deniedCode: error is Map && const {401, 403}.contains(error['code']),
        resultIsMap: false,
      ),
      () => error == null
          ? 0
          : error is Map && _missingRpcMethod(error)
          ? 1
          : error is Map && const {401, 403}.contains(error['code'])
          ? 2
          : 3,
      3,
    );
    if (errorGate == 1) _fail(WorkspaceFailure.unsupported);
    if (errorGate == 2) _fail(WorkspaceFailure.denied);
    if (errorGate == 3) _fail(WorkspaceFailure.unavailable);
    final result = response['result'];
    final resultGate = _rwPlan(
      () => rust_workspace.rwRpcGate(
        phase: 2,
        hasProfileKey: false,
        hasError: false,
        missingRpc: false,
        deniedCode: false,
        resultIsMap: result is Map<String, dynamic>,
      ),
      () => result is! Map<String, dynamic> ? 1 : 0,
      1,
    );
    if (resultGate == 1) _fail(WorkspaceFailure.invalid);
    return result as Map<String, dynamic>;
  }

  /// Desktop's `isMissingRpcMethod`: the code decides (`-32601`); a refusal
  /// without a code is judged by its message. A gateway that has no handler
  /// for a method is "not available here", never a failure to report raw.
  static bool _missingRpcMethod(Map<dynamic, dynamic> error) {
    final code = error['code'];
    final message = code == null
        ? error['message']?.toString().toLowerCase() ?? ''
        : '';
    final gate = _rwPlan(
      () => rust_workspace.rwMissingRpc(
        codeIsMissing: code == -32601,
        codePresent: code != null,
        messageMethodNotFound:
            code == null && message.contains('method not found'),
        messageUnknownMethod:
            code == null && message.contains('unknown method'),
      ),
      () {
        if (code == -32601) return 1;
        if (code != null) return 0;
        final fallbackMessage =
            error['message']?.toString().toLowerCase() ?? '';
        return fallbackMessage.contains('method not found') ||
                fallbackMessage.contains('unknown method')
            ? 1
            : 0;
      },
      1,
    );
    return gate == 1;
  }

  Future<T> _withOwner<T>(
    Future<T> Function() operation, {
    bool session = false,
    bool live = false,
  }) => _guard(checkCurrent, () async {
    final mask = _rwPlan(
      () => rust_workspace.rwWithOwnerMask(
        live: live,
        session: session,
        runtimeNull: live && runtimeSessionId == null,
      ),
      () => live && runtimeSessionId == null
          ? 2
          : session || live
          ? 1
          : 0,
      2,
    );
    if (mask == 2) _fail(WorkspaceFailure.unbound);
    if (mask == 1) await verifySession();
    checkCurrent();
    final value = await operation();
    if (mask == 1) await verifySession();
    return value;
  });

  Future<Object?> read(WorkspaceRead operation) {
    final readMask = _rwPlan(
      () => rust_workspace.rwReadPlan(op: operation.index),
      () =>
          (operation == WorkspaceRead.gitStatus ? 1 : 0) |
          (operation == WorkspaceRead.pendingApprovals ||
                  operation == WorkspaceRead.processes
              ? 2
              : 0),
      3,
    );
    return _withOwner(
      () async {
        Object? value;
        switch (operation) {
          case WorkspaceRead.profiles:
            final result = await _rpc('profiles.list', {
              'include_sessions': false,
            });
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: 0,
                    a: result['profiles'] is List,
                    b:
                        result['profiles'] is List &&
                        (result['profiles'] as List).every(
                          (r) => r is Map && r['name'] is String,
                        ),
                    c: false,
                  ),
                  () =>
                      result['profiles'] is! List ||
                          !(result['profiles'] as List).every(
                            (r) => r is Map && r['name'] is String,
                          )
                      ? 1
                      : 0,
                  1,
                ) ==
                1) {
              _fail(WorkspaceFailure.invalid);
            }
            value = result;
          case WorkspaceRead.pendingApprovals:
          case WorkspaceRead.processes:
            final approvals = operation == WorkspaceRead.pendingApprovals;
            final result = await _rpc(
              approvals ? 'approval.pending' : 'process.list',
              {'session_id': runtimeSessionId},
            );
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: operation.index,
                    a: result[approvals ? 'approvals' : 'processes'] is List,
                    b: false,
                    c: false,
                  ),
                  () => result[approvals ? 'approvals' : 'processes'] is! List
                      ? 1
                      : 0,
                  1,
                ) ==
                1) {
              _fail(WorkspaceFailure.invalid);
            }
            value = result;
          case WorkspaceRead.defaultDirectory:
            final result = await _get(['fs', 'default-cwd']);
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: 1,
                    a: result is Map,
                    b: result is Map && result['cwd'] is String,
                    c:
                        result is Map &&
                        result['cwd'] is String &&
                        _canonicalPath(result['cwd'] as String),
                  ),
                  () =>
                      result is! Map ||
                          result['cwd'] is! String ||
                          !_canonicalPath(result['cwd'] as String)
                      ? 1
                      : 0,
                  1,
                ) ==
                1) {
              _fail(WorkspaceFailure.invalid);
            }
            value = result;
          case WorkspaceRead.dashboardPlugins:
            final result = await _get(['dashboard', 'plugins']);
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: 5,
                    a: result is List,
                    b:
                        result is List &&
                        result.every((r) => r is Map && r['name'] is String),
                    c: false,
                  ),
                  () =>
                      result is! List ||
                          !result.every((r) => r is Map && r['name'] is String)
                      ? 1
                      : 0,
                  1,
                ) ==
                1) {
              _fail(WorkspaceFailure.invalid);
            }
            value = result;
          case WorkspaceRead.terminalBackends:
            final result = await _get(['tools', 'terminal', 'backends']);
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: 6,
                    a: result is Map,
                    b: result is Map && result['active'] is String,
                    c: result is Map && result['backends'] is List,
                  ),
                  () =>
                      result is! Map ||
                          result['active'] is! String ||
                          result['backends'] is! List
                      ? 1
                      : 0,
                  1,
                ) ==
                1) {
              _fail(WorkspaceFailure.invalid);
            }
            value = result;
          case WorkspaceRead.gitStatus:
            final cwd = canonicalCwd;
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: 2,
                    a: false,
                    b: false,
                    c:
                        cwd == null ||
                        (_binding?.backend != null &&
                            _binding!.backend != 'local'),
                  ),
                  () =>
                      cwd == null ||
                          (_binding?.backend != null &&
                              _binding!.backend != 'local')
                      ? 2
                      : 0,
                  2,
                ) ==
                2) {
              _fail(WorkspaceFailure.unbound);
            }
            // /api/git is a host path, not the executor's SSH/container filesystem.
            final backend = await _get(['tools', 'terminal', 'backends']);
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: 2,
                    a: false,
                    b: false,
                    c: backend is! Map || backend['active'] != 'local',
                  ),
                  () => backend is! Map || backend['active'] != 'local' ? 2 : 0,
                  2,
                ) ==
                2) {
              _fail(WorkspaceFailure.unbound);
            }
            await verifySession();
            final result = await _get(['git', 'status'], {'path': cwd!});
            if (_rwPlan(
                  () => rust_workspace.rwReadResultGate(
                    op: 2,
                    a: result == null,
                    b:
                        result != null &&
                        result is Map &&
                        result['files'] is List &&
                        result['changed'] is int,
                    c: false,
                  ),
                  () =>
                      result != null &&
                          (result is! Map ||
                              result['files'] is! List ||
                              result['changed'] is! int)
                      ? 1
                      : 0,
                  2,
                ) ==
                1) {
              _fail(WorkspaceFailure.invalid);
            }
            value = result;
          case WorkspaceRead.hostTerminalTicket:
            // Do not open a shell to discover support, nor give a ticket to UI.
            value = await _owner._dashboard.workspaceJson(
              ['webapp', 'socket-ticket'],
              query: {'socket': 'host-terminal'},
              check: checkCurrent,
              mintHostTerminalTicket: true,
            );
        }
        return value;
      },
      session: readMask & 1 != 0,
      live: readMask & 2 != 0,
    );
  }
}

bool _rustWorkspaceInitStarted = false;

bool _rwNativeFailed = false;
void _rwNoteFailure(Object error) {
  if (_rwNativeFailed) return;
  _rwNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _rwNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _rwNativeFailed = false;
      });
}

/// Shared latch for the remote_workspace library parts (remote_kanban,
/// workspace_git, remote_workspace). Rust plan code validated to 0..max
/// before any side effect; decline (-1), out-of-range, or a native
/// failure runs the verbatim Dart fallback lazily.
int _rwPlan(Object Function() call, int Function() fallback, int max) {
  if (_rwNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _rwNoteFailure(e);
    return fallback();
  }
}

void _rustWorkspaceFallbackInit() {
  if (!_rustWorkspaceInitStarted) {
    _rustWorkspaceInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Kanban/bots Rust decisions (`rust/src/api/kanban_bots.rs`): any
/// native-library failure falls back to the Dart original at the call site.
int? _kbCode(int Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    RustFallbackCounter.record(
      RustFallbackModule.bots,
      RustFallbackReason.codeThrow,
    );
    return null;
  }
}

List<int>? _kbIndices(List<int> Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    RustFallbackCounter.record(
      RustFallbackModule.bots,
      RustFallbackReason.nativeThrow,
    );
    return null;
  }
}

/// Validates a keep-index plan: strictly increasing indices in range.
bool _kbIndicesValid(List<int> plan, int len) {
  var prev = -1;
  for (final i in plan) {
    if (i <= prev || i >= len) return false;
    prev = i;
  }
  return true;
}

double? _kbDouble(double Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    return null;
  }
}

int? _kbCount(int Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f().toInt();
  } catch (_) {
    return null;
  }
}

/// Workspace path safety runs in the Rust port
/// (`rust/src/api/workspace.rs`, same rules); any native-library failure
/// falls back to the Dart original below.
bool isSafeWorkspacePath(String path) {
  try {
    return rust_workspace.isSafeWorkspacePath(path: path);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _isSafeWorkspacePathDart(path);
}

/// One trailing separator is the same directory (Rust port, Dart fallback).
String normalizeWorkspaceCwd(String path) {
  try {
    return rust_workspace.normalizeWorkspaceCwd(path: path);
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _normalizeWorkspaceCwdDart(path);
}

/// File operations accept literal host-native absolute paths, never URLs,
/// network-device names, escaped separators, or Windows alternate streams.
bool _isSafeWorkspacePathDart(String path) {
  if (!_canonicalPath(path) || path.startsWith(r'\\') || path.contains('%')) {
    return false;
  }
  final windows = !path.startsWith('/');
  final rest = windows ? path.substring(3) : path.substring(1);
  if (!windows && rest.contains(r'\')) return false;
  if (rest.contains(':')) return false;
  return rest
      .split(RegExp(r'[/\\]'))
      .every(
        (s) =>
            s.trim() == s &&
            (!windows ||
                (!s.endsWith('.') &&
                    !RegExp(
                      r'^(?:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)',
                      caseSensitive: false,
                    ).hasMatch(s))),
      );
}

/// One trailing separator is the same directory. Anything else stays untouched
/// so an ambiguous path is still rejected rather than repaired.
String _normalizeWorkspaceCwdDart(String path) {
  if (path.length > 1 && (path.endsWith('/') || path.endsWith(r'\'))) {
    final stripped = path.substring(0, path.length - 1);
    if (!stripped.endsWith(':') && !stripped.endsWith(r'\')) return stripped;
  }
  return path;
}

/// An absolute server spelling, not a client-side realpath. Reject ambiguous
/// components (including the upstream second-decode fallback) instead of fixing them.
bool _canonicalPath(String path) {
  try {
    final code = rust_discovery.canonicalPathCode(path: path);
    if (code >= 0) return code == 1;
  } catch (_) {
    _rustWorkspaceFallbackInit();
  }
  return _canonicalPathDart(path);
}

bool _canonicalPathDart(String path) {
  if (path.isEmpty ||
      path.trim() != path ||
      RegExp(r'[\x00-\x1f\x7f]|%[0-9a-fA-F]{2}').hasMatch(path)) {
    return false;
  }
  final drive = RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
  final unc = path.startsWith(r'\\');
  if (!drive && !unc && !path.startsWith('/')) return false;
  if (path.startsWith('//') ||
      path.startsWith(r'\\?\') ||
      path.startsWith(r'\\.\')) {
    return false;
  }
  final components = drive || unc
      ? path.split(RegExp(r'[\\/]'))
      : path.split('/');
  if (unc &&
      (components.length < 4 ||
          components[2].isEmpty ||
          components[3].isEmpty)) {
    return false;
  }
  final rest = components.skip(unc ? 2 : 1).toList();
  if (rest.length == 1 && rest.single.isEmpty) return true;
  return rest.every((part) => part.isNotEmpty && part != '.' && part != '..');
}

Future<T> _guard<T>(void Function() check, Future<T> Function() run) async {
  check();
  try {
    final value = await run();
    check();
    return value;
  } catch (error) {
    check(); // Never surface an old owner's error on the replacement route.
    final map = _rwPlan(
      () => rust_workspace.rwGuardMap(
        isWorkspaceOrKanban:
            error is WorkspaceException ||
            error is KanbanActionRefusedException ||
            error is KanbanBoardNotFoundException,
        isDashboardHttp: error is DashboardHttpException,
        deniedStatus:
            error is DashboardHttpException &&
            const {401, 403}.contains(error.statusCode),
        unsupportedStatus:
            error is DashboardHttpException &&
            const {404, 405, 501}.contains(error.statusCode),
        isFormatOrType: error is FormatException || error is TypeError,
      ),
      () =>
          error is WorkspaceException ||
              error is KanbanActionRefusedException ||
              error is KanbanBoardNotFoundException
          ? 0
          : error is DashboardHttpException &&
                const {401, 403}.contains(error.statusCode)
          ? 1
          : error is DashboardHttpException &&
                const {404, 405, 501}.contains(error.statusCode)
          ? 2
          : error is FormatException || error is TypeError
          ? 3
          : 4,
      4,
    );
    if (map == 0) rethrow;
    if (map == 1) _fail(WorkspaceFailure.denied);
    if (map == 2) _fail(WorkspaceFailure.unsupported);
    if (map == 3) _fail(WorkspaceFailure.invalid);
    _fail(WorkspaceFailure.unavailable);
  }
}
