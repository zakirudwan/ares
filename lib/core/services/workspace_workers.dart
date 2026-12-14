part of 'remote_workspace.dart';

/// Profile-wide discovery names *stored* conversations, including ones this
/// socket has never attached. Counts are not authority to control anything.
final class WorkspaceWorkerGroup {
  WorkspaceWorkerGroup._(
    this._source,
    this.route,
    this.children,
    this.background,
  ) : _binding = _source._socket.workspaceBinding(route.storedSessionId!);

  final WorkspaceTarget _source;
  final WorkspaceRoute route;
  final int children;
  final int background;
  final WorkspaceRuntime? _binding;
  bool get attached => _binding != null;

  Future<WorkspaceTarget> bind(WorkspacePane pane) async {
    void check() {
      _source.checkCurrent();
      if (!attached) _fail(WorkspaceFailure.unbound);
      if (!identical(
        _source._socket.workspaceBinding(route.storedSessionId!),
        _binding,
      )) {
        _fail(WorkspaceFailure.stale);
      }
    }

    check();
    final target = await pane.bind(route);
    check();
    if (!identical(target._socket, _source._socket) ||
        !identical(target._binding, _binding)) {
      _fail(WorkspaceFailure.stale);
    }
    return target;
  }
}

enum WorkerSteerReceipt { queued, rejected }

/// Issued only by subagent.list on an attached parent. No API accepts a child
/// locator from a widget, transcript, delegation, or a different target.
final class WorkspaceWorker {
  WorkspaceWorker._(this._parent, this.id, Map row)
    : goal = row['goal'] as String?,
      status = row['status'] as String?,
      _accepting = row['accepting_steer'] as bool?,
      _startedAt = row['started_at'] as num?,
      _delegation = row['delegation_id'] as String?;

  final WorkspaceTarget _parent;
  final String id;
  final String? goal, status, _delegation;
  final bool? _accepting;
  final num? _startedAt;
  bool get canSteer {
    final statusText = status ?? '';
    // Status ber-surrogate tak berpasangan tak menyeberang FFI dan
    // tak bisa sama dengan 'running'/'queued'.
    if (_rwUnpairedSurrogate(statusText)) return false;
    return _rwCode(
          () => rust_worker.workerCanSteerCode(
            accepting: _accepting == null ? -1 : (_accepting == true ? 1 : 0),
            status: statusText,
          ),
          1,
        ) ==
        1;
  }

  Future<WorkerSteerReceipt> steer(
    String instruction,
  ) => _parent._withOwner(() async {
    final String text;
    if (_rwUnpairedSurrogate(instruction)) {
      text = instruction.trim();
    } else {
      final plan = _rwPlanCall(
        () => rust_worker.workerSteerTextPlan(text: instruction),
      );
      if (plan.length == 2 && plan.first == '1') {
        if (plan[1] != instruction.trim()) {
          throw _RwPlanError('workerSteerTextPlan payload');
        }
        text = plan[1];
      } else if (plan.length == 1 && plan.first == '0') {
        text = '';
      } else if (plan.length == 1 && plan.first == '-1') {
        // Decline sah: non-ASCII, trim Unicode Dart berkuasa.
        if (!instruction.codeUnits.any((c) => c > 127)) {
          throw _RwPlanError('workerSteerTextPlan decline');
        }
        text = instruction.trim();
      } else {
        throw _RwPlanError('workerSteerTextPlan payload');
      }
    }
    if (text.isEmpty) _fail(WorkspaceFailure.invalid);
    if (!canSteer) _fail(WorkspaceFailure.unbound);
    // A dialog may have remained open across a child exit or ID reuse. Read
    // the exact parent's list again. The host still makes the atomic decision:
    // visibility (including via durable lineage) doesn't prove ownership.
    final current = await _parent._readWorkers();
    if (!current.any(
      (w) =>
          w.id == id &&
          w.canSteer &&
          w._startedAt == _startedAt &&
          w._delegation == _delegation,
    )) {
      _fail(WorkspaceFailure.stale);
    }
    await _parent.verifySession();
    final result = await _parent._rpc('subagent.steer', {
      'session_id': _parent.runtimeSessionId!,
      'subagent_id': id,
      'text': text,
    });
    if (result['subagent_id'] != id || result['text'] != text) {
      _fail(WorkspaceFailure.invalid);
    }
    final receiptStatus = result['status'];
    final receiptText = receiptStatus is String ? receiptStatus : '';
    if (_rwUnpairedSurrogate(receiptText)) {
      _fail(WorkspaceFailure.invalid);
    }
    return switch (_rwCode(
      () => rust_worker.workerSteerReceiptCode(status: receiptText),
      2,
    )) {
      0 => WorkerSteerReceipt.queued,
      1 => WorkerSteerReceipt.rejected,
      _ => _fail(WorkspaceFailure.invalid),
    };
  }, live: true);
}

extension WorkspaceWorkers on WorkspaceTarget {
  Future<List<WorkspaceWorkerGroup>> workerGroups() => _withOwner(() async {
    if (route.storedSessionId != null) _fail(WorkspaceFailure.mismatch);
    final result = await _rpc('subagent.roster', {});
    final rows = result['sessions'];
    if (rows is! List) _fail(WorkspaceFailure.invalid);
    final ids = <String>{};
    return List.unmodifiable(
      rows.map((row) {
        if (row is! Map) _fail(WorkspaceFailure.invalid);
        final id = _workerId(row['session_id'], ids);
        final children = row['subagents'], background = row['background'];
        final countsOk =
            _rwCode(
              () => rust_worker.workerCountsCode(
                childrenIsInt: children is int,
                children: children is int ? children.toDouble() : 0,
                backgroundIsInt: background is int,
                background: background is int ? background.toDouble() : 0,
              ),
              1,
            ) ==
            1;
        if (!countsOk) {
          _fail(WorkspaceFailure.invalid);
        }
        return WorkspaceWorkerGroup._(
          this,
          _owner.route(storedSessionId: id),
          children,
          background,
        );
      }),
    );
  });

  Future<List<WorkspaceWorker>> workers() =>
      _withOwner(_readWorkers, live: true);

  Future<List<WorkspaceWorker>> _readWorkers() async {
    final result = await _rpc('subagent.list', {
      'session_id': runtimeSessionId!,
    });
    final rows = result['subagents'];
    if (rows is! List) _fail(WorkspaceFailure.invalid);
    final ids = <String>{};
    return List.unmodifiable(
      rows.map((row) {
        if (row is! Map) _fail(WorkspaceFailure.invalid);
        return WorkspaceWorker._(this, _workerId(row['subagent_id'], ids), row);
      }),
    );
  }
}

String _workerId(Object? value, Set<String> seen) {
  if (value is String && !_rwUnpairedSurrogate(value)) {
    final code = _rwSignedCode(
      () => rust_worker.workerIdCode(
        id: value,
        seenContains: seen.contains(value),
      ),
      -1,
      1,
    );
    if (code >= 0) {
      if (code != 1 || !seen.add(value)) {
        _fail(WorkspaceFailure.invalid);
      }
      return value;
    }
    // Decline sah: id non-ASCII, validasi plain di bawah berkuasa.
    if (!value.codeUnits.any((c) => c > 127)) {
      throw _RwPlanError('workerIdCode decline');
    }
  }
  if (value is! String ||
      value.isEmpty ||
      value.trim() != value ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(value) ||
      !seen.add(value)) {
    _fail(WorkspaceFailure.invalid);
  }
  return value;
}
