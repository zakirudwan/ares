import '../../src/rust/api/preview_barrier.dart' as rust_barrier;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ConnectionBarrierPlanError extends StateError {
  ConnectionBarrierPlanError(super.message);
}

T _barrierPlan<T>(T Function() call) {
  try {
    return call();
  } on ConnectionBarrierPlanError {
    rethrow;
  } catch (err) {
    throw ConnectionBarrierPlanError('plan failed: $err');
  }
}

/// Process-local ownership of saved-account transactions, shared by every
/// manager/controller. Metadata fingerprints alone cannot see a secure write
/// that has started but not committed. Native consent is separately revoked
/// before those writes and native enable tickets fence already-dispatched IPC.
class ConnectionMutationBarrier {
  ConnectionMutationBarrier._();

  static final _epochs = <String, Object>{};
  static final _pending = <String, int>{};
  static final _listeners = <void Function()>{};

  static void addListener(void Function() listener) => _listeners.add(listener);
  static void removeListener(void Function() listener) =>
      _listeners.remove(listener);

  static Object? capture(String id) => _epochs[id];
  static bool isPending(String id) => _pending.containsKey(id);

  static bool isCurrent(String id, Object? epoch) =>
      !isPending(id) && identical(_epochs[id], epoch);

  static ConnectionMutationLease begin(Iterable<String> connections) {
    final ids = connections.toSet();
    // Pre-validate every begin+release plan before mutating epoch/pending.
    final counts = <String, int>{};
    for (final id in ids) {
      final present = _pending.containsKey(id);
      final count = _pending[id] ?? 0;
      final next = _barrierPlan(
        () => rust_barrier.barrierBeginCount(present: present, count: count),
      );
      if (next != count + 1) {
        throw ConnectionBarrierPlanError('barrier begin mismatch: $next');
      }
      final release = _barrierPlan(
        () => rust_barrier.barrierReleasePlan(count: next),
      );
      if (release.length != 2 ||
          release[0] != next - 1 ||
          release[1] != (next - 1 == 0 ? 1 : 0)) {
        throw ConnectionBarrierPlanError('barrier release mismatch: $release');
      }
      counts[id] = next;
    }
    for (final id in ids) {
      _epochs[id] = Object();
      _pending[id] = counts[id]!;
    }
    for (final listener in _listeners.toList()) {
      try {
        listener();
      } catch (_) {
        // Observers are best-effort: a failed authority read is not revocation.
        // Keep delivering without blocking the caller's storage/recovery path
        // or losing its release lease. Do not surface sensitive observer errors.
      }
    }
    return ConnectionMutationLease._(ids);
  }
}

/// Held through credential verification, metadata commit and attempted rollback.
/// Reference counts keep overlapping mutations from releasing a sibling's gate.
class ConnectionMutationLease {
  ConnectionMutationLease._(this.connections);
  final Set<String> connections;
  bool _released = false;

  void release() {
    if (_released) return;
    _released = true;
    // Release is plain cleanup (validated exact at begin): never PlanError
    // in a finally, never mask the action error or skip tail cleanup.
    for (final id in connections) {
      final remaining = ConnectionMutationBarrier._pending[id]! - 1;
      if (remaining == 0) {
        ConnectionMutationBarrier._pending.remove(id);
      } else {
        ConnectionMutationBarrier._pending[id] = remaining;
      }
    }
  }
}
