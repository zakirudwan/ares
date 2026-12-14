import 'dart:async';

import '../../src/rust/api/push_root_scan.dart' as rust_scan;
import 'connection_manager.dart';

/// Rust plan failed/malformed: fail loud before any flight/page mutation.
final class SessionBrowserPlanError extends StateError {
  SessionBrowserPlanError(super.message);
}

T _scanPlan<T>(T Function() call) {
  try {
    return call();
  } catch (e) {
    throw SessionBrowserPlanError('session scan plan failed: $e');
  }
}

typedef SessionScanProgress = void Function(List<Session> sessions);

/// Coalesces readers only within the same physical authority revision.
/// Invalidating starts a new flight without replaying an older flight's rows.
class SharedSessionScan {
  final Future<List<Session>> Function(SessionScanProgress publish) read;
  final _flights = <_SessionScanFlight>{};
  _SessionScanFlight? _current;
  var _revision = 0;
  bool _closed = false;
  bool get isClosed => _closed;

  SharedSessionScan(this.read);

  Future<List<Session>> load({
    SessionScanProgress? onProgress,
    void Function(int revision)? onRevision,
  }) async {
    var flight = _current;
    final flightCode = _scanPlan(
      () => rust_scan.scanFlightCode(
        closed: isClosed,
        hasCurrent: flight != null,
        flightRevision: (flight?.revision ?? 0).toDouble(),
        revision: _revision.toDouble(),
      ),
    );
    final wantFlight = isClosed
        ? -1
        : (flight == null || flight.revision != _revision)
        ? 1
        : 0;
    if (flightCode != wantFlight) {
      throw SessionBrowserPlanError('flight code malformed');
    }
    if (flightCode == -1) {
      throw StateError('Session browser is closed');
    }
    if (flightCode == 1) {
      flight = _SessionScanFlight(++_revision);
      final started = flight;
      _current = started;
      _flights.add(started);
      started.result =
          Future<List<Session>>.sync(
            () => read((rows) {
              if (isClosed || !_flights.contains(started)) return;
              started.progress = List.unmodifiable(rows);
              for (final listener in started.listeners.toList()) {
                listener(started.progress!);
              }
            }),
          ).whenComplete(() {
            _flights.remove(started);
            if (identical(_current, started)) _current = null;
          });
    }
    final activeFlight = flight!;
    try {
      // A subscriber inherits the physical read's revision, before any replay.
      // Joining an old read must never promote its cache-write authority.
      onRevision?.call(activeFlight.revision);
      if (onProgress != null) {
        activeFlight.listeners.add(onProgress);
        if (activeFlight.progress case final previous?) onProgress(previous);
      }
      final rows = await activeFlight.result;
      if (isClosed) throw StateError('Session browser is closed');
      return rows;
    } finally {
      if (onProgress != null) activeFlight.listeners.remove(onProgress);
    }
  }

  void invalidate() => _revision++;

  bool isCurrent(int revision) {
    final code = _scanPlan(
      () => rust_scan.scanIsCurrentCode(
        closed: isClosed,
        revision: revision.toDouble(),
        currentRevision: _revision.toDouble(),
      ),
    );
    if (code != (!isClosed && revision == _revision ? 1 : 0)) {
      throw SessionBrowserPlanError('isCurrent code malformed');
    }
    return code == 1;
  }

  void close() {
    _closed = true;
    for (final flight in _flights) {
      flight.listeners.clear();
    }
  }
}

class _SessionScanFlight {
  final int revision;
  final listeners = <SessionScanProgress>{};
  late final Future<List<Session>> result;
  List<Session>? progress;

  _SessionScanFlight(this.revision);
}

/// Both conversation browsers observe the same unfiltered source so legacy
/// cron identities are not lost behind a source=cron request. Server pins
/// need no extra reads: the gateway back-fills every pinned row onto each
/// page, so a complete scan already contains them.
class SessionBrowserLoader {
  final ApiClient api;
  final Future<List<Session>> Function()? sessionsLoader;
  final Future<SessionListPage> Function({required int limit, int offset})?
  readPage;
  late final _owner = SharedSessionScan(_scan);

  SessionBrowserLoader({required this.api, this.sessionsLoader, this.readPage});

  Future<List<Session>> load({
    SessionScanProgress? onProgress,
    void Function(int revision)? onRevision,
  }) => _owner.load(onProgress: onProgress, onRevision: onRevision);

  bool isCurrent(int revision) => _owner.isCurrent(revision);

  void invalidate() => _owner.invalidate();
  bool get _closed => _owner.isClosed;

  Future<List<Session>> _scan(SessionScanProgress publish) async {
    final custom = sessionsLoader;
    if (custom != null) {
      final sessions = await custom();
      publish(sessions);
      return sessions;
    }
    final read = readPage ?? api.getSessionsPage;
    final first = await read(limit: 5, offset: 0);
    if (_closed) throw StateError('Session browser is closed');
    publish(first.sessions);
    const pageSize = 100;
    final all = <String, Session>{};
    var offset = 0;
    var pinBound = 0;
    var zeroNewPages = 0;
    while (!_closed) {
      final page = await read(limit: pageSize, offset: offset);
      if (_closed) throw StateError('Session browser is closed');
      var newRows = 0;
      final pageIds = <String>{};
      for (final session in page.sessions) {
        if (!all.containsKey(session.id) && pageIds.add(session.id)) {
          newRows++;
        }
      }
      final pinsOnPage = page.sessions
          .where((session) => session.pinned)
          .length;
      final pagePlan = _scanPlan(
        () => rust_scan.scanPagePlan(
          newRows: newRows,
          pinsOnPage: pinsOnPage,
          pinBound: pinBound,
          zeroNewPages: zeroNewPages,
          pageSize: pageSize,
        ),
      );
      // Exact payload vs the Dart twin, validated before mutating bounds.
      // Stock appends pins beyond limit and can report has_more=false when
      // pins occupy the base window. Repeated all-pin windows are not EOF.
      final wantPinBound = pinsOnPage > pinBound ? pinsOnPage : pinBound;
      final wantZero = newRows != 0 ? 0 : zeroNewPages + 1;
      final required = wantPinBound == 0 ? 1 : wantPinBound ~/ pageSize + 1;
      final wantBreak = newRows == 0 && wantZero >= required ? 1 : 0;
      if (pagePlan.length != 3 ||
          pagePlan[0] != wantBreak ||
          pagePlan[1] != wantPinBound ||
          pagePlan[2] != wantZero) {
        throw SessionBrowserPlanError('page plan malformed');
      }
      pinBound = pagePlan[1];
      zeroNewPages = pagePlan[2];
      for (final session in page.sessions) {
        all[session.id] = session;
      }
      publish(List.unmodifiable(all.values));
      if (pagePlan[0] == 1) break;
      offset += pageSize;
    }
    if (_closed) throw StateError('Session browser is closed');
    return List.unmodifiable(all.values);
  }

  void close() => _owner.close();
}
