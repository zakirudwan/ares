import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/gateway_insight.dart';

import '../services/delegated_task_history.dart';
import '../../src/rust/api/auto_delegated.dart' as rust_ad;

/// Rust-only fail-loud: native failure/decline is a contract breach.
class DelegatedTaskPlanError extends StateError {
  DelegatedTaskPlanError(super.message);
}

/// Owns only bounded, read-only history requests and its retry timer. The
/// parent owns activity events; neither side owns/controls a child runtime.
class DelegatedTaskController extends ChangeNotifier {
  DelegatedTaskController({
    required GatewaySubagentActivity task,
    required this.history,
    // Keep the public named argument separate from mutable controller state.
    // ignore: prefer_initializing_formals
  }) : _task = task;
  final TaskHistorySource history;
  final _TaskHistoryWindow _window = _TaskHistoryWindow();
  GatewaySubagentActivity _task;
  GatewaySubagentActivity get task => _task;
  List<Map<String, dynamic>> get rows => List.unmodifiable(_window.rows);
  int get olderOffset => _window.olderOffset;
  bool get hasOlder => _window.hasOlder;
  bool loading = false;
  bool loadingOlder = false;
  TaskHistoryProblem? error;
  TaskHistoryProblem? unavailable;
  TaskHistoryProblem? limitation;
  String? _canonicalSessionId;
  String? get canonicalSessionId => _canonicalSessionId;
  bool get hasRead => _hasRead;
  bool _hasRead = false;
  bool _closed = false;
  bool _foreground = true;
  bool _started = false;
  int _generation = 0;
  int _finalRetries = 0;
  bool _refreshQueued = false;
  Future<void>? _flight;
  Timer? _timer;

  void start() {
    int code;
    try {
      code = rust_ad.delegatedStartCode(closed: _closed, started: _started);
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (code != 0 && code != 1) throw DelegatedTaskPlanError('decline $code');
    if (code != 1) return;
    _started = true;
    unawaited(refresh());
  }

  void updateTask(GatewaySubagentActivity next) {
    final wasComplete = _task.isComplete;
    final oldChild = _task.latestChildSessionId ?? _task.childSessionId;
    final merged = _task.merge(next);
    int code;
    try {
      code = rust_ad.delegatedUpdateCode(
        closed: _closed,
        matches: _task.matchesTask(next),
        wasComplete: wasComplete,
        isComplete: merged.isComplete,
        childChanged:
            oldChild != (merged.latestChildSessionId ?? merged.childSessionId),
      );
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (code < 0 || code > 2) throw DelegatedTaskPlanError('decline $code');
    if (code == 0) return;
    _task = merged;
    if (code == 2) {
      _generation++;
      _finalRetries = 0;
      _timer?.cancel();
      _queueRefresh();
    }
    if (!_closed) notifyListeners();
  }

  void setForeground(bool foreground) {
    int code;
    try {
      code = rust_ad.delegatedForegroundCode(
        closed: _closed,
        same: _foreground == foreground,
        foreground: foreground,
        started: _started,
      );
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (code < 0 || code > 2) throw DelegatedTaskPlanError('decline $code');
    if (code == 0) return;
    _foreground = foreground;
    _generation++;
    _timer?.cancel();
    if (code == 2) _queueRefresh();
  }

  void _queueRefresh() {
    int code;
    try {
      code = rust_ad.delegatedQueueCode(
        foreground: _foreground,
        closed: _closed,
        hasFlight: _flight != null,
      );
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (code < 0 || code > 2) throw DelegatedTaskPlanError('decline $code');
    if (code == 1) {
      _refreshQueued = true;
    } else if (code == 2) {
      unawaited(refresh());
    }
  }

  Future<void> refresh() => _read(older: false);
  Future<void> loadOlder() => _read(older: true);

  Future<void> _read({required bool older}) {
    final flight = _flight;
    final childId = GatewaySubagentActivity.opaqueId(_task.childSessionId);
    int code;
    try {
      code = rust_ad.delegatedReadGateCode(
        closed: _closed,
        foreground: _foreground,
        hasFlight: flight != null,
        older: older,
        hasOlder: _window.hasOlder,
        hasChild: childId != null,
      );
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (code < 0 || code > 3) throw DelegatedTaskPlanError('decline $code');
    if (code == 1 && flight == null) {
      throw DelegatedTaskPlanError('gate flight missing');
    }
    if (code == 3 && childId == null) {
      throw DelegatedTaskPlanError('gate child missing');
    }
    if (code == 0) return Future.value();
    if (code == 1) return flight!;
    if (code == 2) {
      unavailable = TaskHistoryProblem.missingReference;
      notifyListeners();
      return Future.value();
    }
    // Reserve the flight synchronously, including notification re-entrancy.
    final completer = Completer<void>();
    _flight = completer.future;
    final generation = _generation;
    _refreshQueued = false;
    loading = !older;
    loadingOlder = older;
    error = null;
    unavailable = null;
    _timer?.cancel();
    try {
      notifyListeners();
    } catch (_) {
      _flight = null;
      loading = false;
      loadingOlder = false;
      if (!completer.isCompleted) completer.complete();
      rethrow;
    }
    unawaited(
      _performRead(childId!, older: older, generation: generation).whenComplete(
        () {
          try {
            _flight = null;
            if (!_closed) {
              loading = false;
              loadingOlder = false;
              notifyListeners();
              if (_refreshQueued && _foreground) {
                _refreshQueued = false;
                unawaited(refresh());
              } else {
                _schedule();
              }
            }
          } finally {
            if (!completer.isCompleted) completer.complete();
          }
        },
      ),
    );
    return completer.future;
  }

  Future<void> _performRead(
    String childId, {
    required bool older,
    required int generation,
  }) async {
    if (_closed || !_foreground || generation != _generation) return;
    try {
      final page = await history.fetch(
        childId,
        older ? _window.olderOffset : 0,
        latestChildId: _task.latestChildSessionId,
        currentSessionId: _canonicalSessionId,
      );
      if (_closed || !_foreground || generation != _generation) return;
      if (page.rows.any((row) => taskRowId(row) == null)) {
        throw const TaskHistoryUnavailable(
          TaskHistoryProblem.missingRowIdentity,
        );
      }
      int accept;
      try {
        accept = rust_ad.delegatedAcceptCode(
          older: older,
          offsetIsZero: page.offset == 0,
        );
      } catch (e) {
        throw DelegatedTaskPlanError('native failure: $e');
      }
      if (accept != 0 && accept != 1) {
        throw DelegatedTaskPlanError('decline $accept');
      }
      if (_canonicalSessionId != page.sessionId) {
        // Commit identity, generation and coverage together, after proof. Keep
        // durable rows only when their previous segment is on this path.
        bool retain;
        try {
          final retainCode = rust_ad.delegatedRetainCode(
            canonicalIsNull: _canonicalSessionId == null,
            lineageContains: page.lineage.contains(_canonicalSessionId),
          );
          if (retainCode != 0 && retainCode != 1) {
            throw DelegatedTaskPlanError('decline $retainCode');
          }
          retain = retainCode == 1;
        } on DelegatedTaskPlanError {
          rethrow;
        } catch (e) {
          throw DelegatedTaskPlanError('native failure: $e');
        }
        _window.resetSegment(retainRows: retain);
        _canonicalSessionId = page.sessionId;
        _generation++;
      }
      if (accept == 1) {
        _window.acceptOlder(page.rows);
      } else {
        _window.acceptRecent(page.rows);
      }
      limitation = page.limitation;
      _hasRead = true;
      _finalRetries = 0;
    } on TaskHistoryUnavailable catch (failure) {
      if (_closed || !_foreground || generation != _generation) return;
      unavailable = failure.reason;
    } on DelegatedTaskPlanError {
      rethrow;
    } catch (failure) {
      if (_closed || !_foreground || generation != _generation) return;
      error = failure is TaskHistoryReadFailure
          ? failure.reason
          : TaskHistoryProblem.refreshFailed;
      _finalRetries++;
    }
  }

  void _schedule() {
    int code;
    try {
      code = rust_ad.delegatedScheduleCode(
        started: _started,
        foreground: _foreground,
        closed: _closed,
        hasUnavailable: unavailable != null,
        limitationPartial: limitation == TaskHistoryProblem.partialCompression,
        isComplete: _task.isComplete,
        hasError: error != null,
        finalRetries: _finalRetries,
      );
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (code != 0 && code != 1) {
      throw DelegatedTaskPlanError('decline $code');
    }
    _timer?.cancel();
    if (code == 1) {
      _timer = Timer(const Duration(seconds: 2), () => unawaited(refresh()));
    }
  }

  @override
  void dispose() {
    // Plain fence: cleanup is never plan-gated.
    if (_closed) return;
    _closed = true;
    _generation++;
    _refreshQueued = false;
    _timer?.cancel();
    history.close();
    super.dispose();
  }
}

/// OFFSET pages can slide even during an explicit older read. Count unique
/// durable rows covered by this scan, not raw page sizes plus later head growth:
/// the latter double-counts a growth-induced overlap and skips older rows.
/// Retained rows beyond a disjoint latest-page gap are not scan coverage until
/// an explicit older read reaches them again.
class _TaskHistoryWindow {
  final _byId = <int, Map<String, dynamic>>{};
  Set<int> _coveredIds = {};
  bool hasOlder = false;
  int get olderOffset => _coveredIds.length;
  List<Map<String, dynamic>> get rows {
    final ids = _byId.keys.toList()..sort();
    return [for (final id in ids) _byId[id]!];
  }

  void resetSegment({required bool retainRows}) {
    if (!retainRows) _byId.clear();
    _coveredIds = {};
    hasOlder = false;
  }

  void acceptRecent(List<Map<String, dynamic>> page) {
    final ids = page.map((row) => taskRowId(row)!).toSet();
    int code;
    try {
      code = rust_ad.delegatedRecentCode(
        pageLen: page.length,
        idsEmpty: ids.isEmpty,
        intersectionEmpty: _coveredIds.intersection(ids).isEmpty,
      );
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (code < 0 || code > 3) throw DelegatedTaskPlanError('decline $code');
    if (code & 1 != 0) {
      _coveredIds = ids;
    } else {
      _coveredIds.addAll(ids);
    }
    if (code & 2 != 0) hasOlder = true;
    _merge(page);
  }

  void acceptOlder(List<Map<String, dynamic>> page) {
    final int olderCode;
    try {
      olderCode = rust_ad.delegatedOlderCode(pageLen: page.length);
    } catch (e) {
      throw DelegatedTaskPlanError('native failure: $e');
    }
    if (olderCode != 0 && olderCode != 1) {
      throw DelegatedTaskPlanError('decline $olderCode');
    }
    hasOlder = olderCode == 1;
    _coveredIds.addAll(page.map((row) => taskRowId(row)!));
    _merge(page);
  }

  void _merge(List<Map<String, dynamic>> page) {
    for (final row in page) {
      _byId[taskRowId(row)!] = row;
    }
  }
}
