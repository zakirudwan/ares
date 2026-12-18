import 'dart:async';

/// Outcome of one submitted value. [LatestWinsThrottle.submit] never
/// completes with an error: failures are reported as [failed] so callers
/// (e.g. a slider drag) cannot produce unhandled async errors.
enum ThrottleOutcome { applied, superseded, failed, disposed }

/// Thrown by an executor that can no longer run because its owner is
/// closed. The submission completes as [ThrottleOutcome.disposed],
/// never as a fake [ThrottleOutcome.applied] and never as a failure.
final class ThrottleDisposedException implements Exception {
  const ThrottleDisposedException();
}

/// Result of one [LatestWinsThrottle.submit] call.
final class ThrottleResult {
  const ThrottleResult(this.outcome, [this.error, this.stackTrace]);

  final ThrottleOutcome outcome;
  final Object? error;
  final StackTrace? stackTrace;

  bool get applied => outcome == ThrottleOutcome.applied;
}

/// Leading+trailing throttle with latest-wins coalescing.
///
/// This is a throttle, NOT a debounce: the cooldown window is anchored at
/// the start of an execution and is never reset by later submissions, so a
/// continuous storm still executes at a fixed cadence (first value
/// immediately, then the latest pending value once per [interval]).
///
/// Invariants:
/// - At most one execution is in flight and at most one value is pending.
/// - A pending value replaced by a newer submission completes as
///   [ThrottleOutcome.superseded]; the newest value always wins.
/// - An execution error completes that submission as
///   [ThrottleOutcome.failed] and never locks the throttle: a pending
///   value still runs afterwards.
/// - A submission may be *committed* ([submit] with `committed: true`,
///   [commitPending], or [flush]): the user has settled on that value
///   (scrub end, semantics step, position restore). Committed pending
///   values are never dropped by [cancelPending] — a later pause/play/
///   background intent must [joinCommitted] and let the final position
///   apply before its own native command. Only a newer submission
///   (latest-wins) or [dispose] can replace a committed value.
/// - [flush] is an explicit barrier: it commits and cancels the
///   cooldown, runs the pending value as soon as any in-flight
///   execution finishes, and completes only when nothing is running or
///   pending. Flushing resets the cooldown window (the next submission
///   may run immediately).
/// - [dispose] cancels the pending value ([ThrottleOutcome.disposed])
///   and the timer, then joins the in-flight execution. Submissions
///   after dispose complete as disposed, never throw.
///
/// Stateful timing/coalescing has no Rust twin by design (recorded
/// exception): it is pure `dart:async` and covered by fake_async tests.
class LatestWinsThrottle<T> {
  LatestWinsThrottle({
    required this._execute,
    this.interval = const Duration(milliseconds: 100),
  }) {
    if (interval <= Duration.zero) {
      throw ArgumentError.value(interval, 'interval', 'must be positive');
    }
  }

  final Future<void> Function(T value) _execute;
  final Duration interval;

  bool _disposed = false;
  bool _running = false;
  Timer? _cooldown;
  _Pending<T>? _pending;
  Future<void>? _inFlight;
  Future<void>? _disposing;

  bool get isDisposed => _disposed;
  bool get isRunning => _running;
  bool get hasPending => _pending != null;
  bool get hasCommittedPending => _pending?.committed ?? false;

  Future<ThrottleResult> submit(T value, {bool committed = false}) {
    if (_disposed) {
      return Future<ThrottleResult>.value(
        const ThrottleResult(ThrottleOutcome.disposed),
      );
    }
    if (!_running && _cooldown == null && _pending == null) {
      final completer = Completer<ThrottleResult>();
      _run(value, completer, startCooldown: true);
      return completer.future;
    }
    final replaced = _pending;
    final pending = _Pending<T>(value, committed: committed);
    _pending = pending;
    replaced?.completer.complete(
      const ThrottleResult(ThrottleOutcome.superseded),
    );
    return pending.completer.future;
  }

  /// Marks the pending value committed: it must apply (see class doc).
  /// No-op when nothing is pending.
  void commitPending() {
    _pending?.committed = true;
  }

  /// Drops an *uncommitted* pending value (completes as superseded)
  /// without touching an in-flight execution, the cooldown window, or
  /// a committed pending value. Used when a newer intent (pause/play/
  /// background) makes an uncommitted queued value stale; a committed
  /// final position survives and is joined via [joinCommitted].
  void cancelPending() {
    final pending = _pending;
    if (pending == null || pending.committed) return;
    _pending = null;
    pending.completer.complete(
      const ThrottleResult(ThrottleOutcome.superseded),
    );
  }

  /// Completes when no execution is in flight. Never errors.
  Future<void> joinInFlight() => _inFlight ?? Future<void>.value();

  /// Barrier for committed work only: joins any in-flight execution
  /// and runs a committed pending value as soon as it finishes
  /// (bypassing the cooldown), completing when no committed value is
  /// left. An uncommitted pending value is left for the cooldown
  /// timer; callers drop it first with [cancelPending] when stale.
  /// Pause/play/background commands await this before their native
  /// command so a committed final position applies first. Never
  /// errors; after [dispose] it only joins the in-flight execution.
  Future<void> joinCommitted() async {
    while (!_disposed && (_running || hasCommittedPending)) {
      if (!_running && _pending != null) {
        final pending = _pending!;
        _pending = null;
        _run(pending.value, pending.completer, startCooldown: false);
      }
      await joinInFlight();
    }
    if (_disposed) await joinInFlight();
  }

  /// Barrier: run the pending value now (after any in-flight execution)
  /// and complete when quiescent. Resets the cooldown window.
  Future<void> flush() async {
    commitPending();
    _cooldown?.cancel();
    _cooldown = null;
    while (!_disposed && (_running || _pending != null)) {
      if (!_running && _pending != null) {
        final pending = _pending!;
        _pending = null;
        _run(pending.value, pending.completer, startCooldown: false);
      }
      await joinInFlight();
    }
    if (_disposed) await joinInFlight();
    // A pending value started by _afterExecution during this flush may
    // have armed a fresh cooldown; the barrier resets the window.
    if (!_running && _pending == null) {
      _cooldown?.cancel();
      _cooldown = null;
    }
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    _cooldown?.cancel();
    _cooldown = null;
    final pending = _pending;
    _pending = null;
    pending?.completer.complete(const ThrottleResult(ThrottleOutcome.disposed));
    await joinInFlight();
  }

  void _run(
    T value,
    Completer<ThrottleResult> completer, {
    required bool startCooldown,
  }) {
    _running = true;
    if (startCooldown && !_disposed) {
      _cooldown?.cancel();
      _cooldown = Timer(interval, _cooldownExpired);
    }
    final Future<void> execution;
    try {
      execution = _execute(value);
    } on ThrottleDisposedException {
      _running = false;
      completer.complete(const ThrottleResult(ThrottleOutcome.disposed));
      _afterExecution();
      return;
    } catch (error, stackTrace) {
      // A synchronous throw is an execution failure, not a caller error.
      _running = false;
      completer.complete(
        ThrottleResult(ThrottleOutcome.failed, error, stackTrace),
      );
      _afterExecution();
      return;
    }
    final settled = execution.then<void>(
      (_) {
        _running = false;
        completer.complete(const ThrottleResult(ThrottleOutcome.applied));
        _afterExecution();
      },
      onError: (Object error, StackTrace stackTrace) {
        _running = false;
        completer.complete(
          error is ThrottleDisposedException
              ? const ThrottleResult(ThrottleOutcome.disposed)
              : ThrottleResult(ThrottleOutcome.failed, error, stackTrace),
        );
        _afterExecution();
      },
    );
    _inFlight = settled;
    unawaited(
      settled.then((_) {
        if (identical(_inFlight, settled)) _inFlight = null;
      }),
    );
  }

  void _cooldownExpired() {
    _cooldown = null;
    if (_disposed || _running) return;
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    _run(pending.value, pending.completer, startCooldown: true);
  }

  void _afterExecution() {
    if (_disposed || _running) return;
    // Cooldown still active: the timer will run the pending value.
    if (_cooldown != null) return;
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    _run(pending.value, pending.completer, startCooldown: true);
  }
}

final class _Pending<T> {
  _Pending(this.value, {this.committed = false});

  final T value;
  bool committed;
  final Completer<ThrottleResult> completer = Completer<ThrottleResult>();
}
