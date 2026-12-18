import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/latest_wins_throttle.dart';

void main() {
  test('interval must be positive', () {
    expect(
      () => LatestWinsThrottle<int>(
        execute: (_) async {},
        interval: Duration.zero,
      ),
      throwsArgumentError,
    );
    expect(
      () => LatestWinsThrottle<int>(
        execute: (_) async {},
        interval: const Duration(milliseconds: -1),
      ),
      throwsArgumentError,
    );
  });

  test('storm coalesces to leading + latest trailing, final order wins', () {
    fakeAsync((async) {
      final executed = <int>[];
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async => executed.add(value),
      );
      final outcomes = <ThrottleOutcome>[];
      for (var i = 0; i < 50; i++) {
        unawaited(throttle.submit(i).then((r) => outcomes.add(r.outcome)));
      }
      async.flushMicrotasks();
      // Leading edge only; the other 49 collapse into one pending slot.
      expect(executed, [0]);
      expect(throttle.hasPending, isTrue);
      async.elapse(const Duration(milliseconds: 99));
      expect(executed, [0]);
      async.elapse(const Duration(milliseconds: 1));
      async.flushMicrotasks();
      expect(executed, [0, 49]);
      expect(outcomes.where((o) => o == ThrottleOutcome.applied).length, 2);
      expect(outcomes.where((o) => o == ThrottleOutcome.superseded).length, 48);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('not a debounce: continuous submissions still execute on cadence', () {
    fakeAsync((async) {
      final executed = <int>[];
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async => executed.add(value),
      );
      // Submit every 50 ms forever: a debounce would never fire, a
      // throttle fires at 0, 100, 200, ... with the latest value.
      for (var i = 0; i < 10; i++) {
        unawaited(throttle.submit(i));
        async.elapse(const Duration(milliseconds: 50));
        async.flushMicrotasks();
      }
      expect(executed, [0, 1, 3, 5, 7, 9]);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('in-flight gate: pending waits for execution, max one at a time', () {
    fakeAsync((async) {
      final executed = <int>[];
      final gate = Completer<void>();
      var concurrent = 0;
      var maxConcurrent = 0;
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async {
          concurrent++;
          maxConcurrent = concurrent > maxConcurrent
              ? concurrent
              : maxConcurrent;
          executed.add(value);
          if (value == 0) await gate.future;
          concurrent--;
        },
      );
      final first = throttle.submit(0);
      unawaited(throttle.submit(1));
      final last = throttle.submit(2);
      async.flushMicrotasks();
      // Cooldown expires while 0 is still in flight: nothing else runs.
      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(executed, [0]);
      gate.complete();
      async.flushMicrotasks();
      expect(executed, [0, 2]);
      expect(maxConcurrent, 1);
      ThrottleOutcome? firstOutcome;
      ThrottleOutcome? lastOutcome;
      unawaited(first.then((r) => firstOutcome = r.outcome));
      unawaited(last.then((r) => lastOutcome = r.outcome));
      async.flushMicrotasks();
      expect(firstOutcome, ThrottleOutcome.applied);
      expect(lastOutcome, ThrottleOutcome.applied);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('execution error reports failed and never locks the throttle', () {
    fakeAsync((async) {
      final executed = <int>[];
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async {
          executed.add(value);
          if (value == 0) throw StateError('native seek failed');
        },
      );
      ThrottleResult? failed;
      unawaited(throttle.submit(0).then((r) => failed = r));
      ThrottleResult? pending;
      unawaited(throttle.submit(1).then((r) => pending = r));
      async.flushMicrotasks();
      expect(failed?.outcome, ThrottleOutcome.failed);
      expect(failed?.error, isA<StateError>());
      async.elapse(const Duration(milliseconds: 100));
      async.flushMicrotasks();
      expect(executed, [0, 1]);
      expect(pending?.outcome, ThrottleOutcome.applied);
      // Still usable after the failure and after the window.
      async.elapse(const Duration(milliseconds: 100));
      ThrottleResult? after;
      unawaited(throttle.submit(2).then((r) => after = r));
      async.flushMicrotasks();
      expect(executed, [0, 1, 2]);
      expect(after?.outcome, ThrottleOutcome.applied);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('synchronous executor throw is a failed outcome, not a throw', () {
    fakeAsync((async) {
      final throttle = LatestWinsThrottle<int>(
        execute: (value) => throw StateError('sync'),
      );
      ThrottleResult? result;
      unawaited(throttle.submit(0).then((r) => result = r));
      async.flushMicrotasks();
      expect(result?.outcome, ThrottleOutcome.failed);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('flush runs pending immediately, joins in-flight, resets window', () {
    fakeAsync((async) {
      final executed = <int>[];
      final gate = Completer<void>();
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async {
          executed.add(value);
          if (value == 0) await gate.future;
        },
      );
      unawaited(throttle.submit(0));
      unawaited(throttle.submit(1));
      var flushed = false;
      unawaited(throttle.flush().then((_) => flushed = true));
      async.flushMicrotasks();
      expect(executed, [0]);
      expect(flushed, isFalse);
      gate.complete();
      async.flushMicrotasks();
      // Pending ran without waiting out the 100 ms cooldown.
      expect(executed, [0, 1]);
      expect(flushed, isTrue);
      // Window was reset: the next submission leads immediately.
      unawaited(throttle.submit(2));
      async.flushMicrotasks();
      expect(executed, [0, 1, 2]);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('flush with nothing pending joins in-flight only', () {
    fakeAsync((async) {
      final gate = Completer<void>();
      final throttle = LatestWinsThrottle<int>(execute: (value) => gate.future);
      unawaited(throttle.submit(0));
      var flushed = false;
      unawaited(throttle.flush().then((_) => flushed = true));
      async.flushMicrotasks();
      expect(flushed, isFalse);
      gate.complete();
      async.flushMicrotasks();
      expect(flushed, isTrue);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('cancelPending supersedes pending, keeps in-flight and window', () {
    fakeAsync((async) {
      final executed = <int>[];
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async => executed.add(value),
      );
      unawaited(throttle.submit(0));
      ThrottleResult? cancelled;
      unawaited(throttle.submit(1).then((r) => cancelled = r));
      throttle.cancelPending();
      async.flushMicrotasks();
      expect(cancelled?.outcome, ThrottleOutcome.superseded);
      async.elapse(const Duration(milliseconds: 100));
      async.flushMicrotasks();
      expect(executed, [0]);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('dispose cancels pending+timer, joins in-flight, is idempotent', () {
    fakeAsync((async) {
      final executed = <int>[];
      final gate = Completer<void>();
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async {
          executed.add(value);
          if (value == 0) await gate.future;
        },
      );
      unawaited(throttle.submit(0));
      ThrottleResult? pending;
      unawaited(throttle.submit(1).then((r) => pending = r));
      var disposed = false;
      unawaited(throttle.dispose().then((_) => disposed = true));
      async.flushMicrotasks();
      expect(pending?.outcome, ThrottleOutcome.disposed);
      expect(disposed, isFalse);
      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(executed, [0]);
      gate.complete();
      async.flushMicrotasks();
      expect(disposed, isTrue);
      // Idempotent, and late submissions report disposed instead of
      // throwing or executing.
      var again = false;
      unawaited(throttle.dispose().then((_) => again = true));
      ThrottleResult? late;
      unawaited(throttle.submit(2).then((r) => late = r));
      async.flushMicrotasks();
      expect(again, isTrue);
      expect(late?.outcome, ThrottleOutcome.disposed);
      expect(executed, [0]);
    });
  });

  test(
    'committed pending survives cancelPending; joinCommitted applies it',
    () {
      fakeAsync((async) {
        final executed = <int>[];
        final gate = Completer<void>();
        final throttle = LatestWinsThrottle<int>(
          execute: (value) async {
            executed.add(value);
            if (value == 0) await gate.future;
          },
        );
        unawaited(throttle.submit(0));
        ThrottleResult? committed;
        unawaited(
          throttle.submit(7, committed: true).then((r) => committed = r),
        );
        async.flushMicrotasks();
        expect(throttle.hasCommittedPending, isTrue);
        // Pause/play/background intent: must not drop the committed value.
        throttle.cancelPending();
        var joined = false;
        unawaited(throttle.joinCommitted().then((_) => joined = true));
        async.flushMicrotasks();
        expect(executed, [0]);
        expect(joined, isFalse);
        gate.complete();
        async.flushMicrotasks();
        // Final value applied (cooldown bypassed) before the join returns.
        expect(executed, [0, 7]);
        expect(committed?.outcome, ThrottleOutcome.applied);
        expect(joined, isTrue);
        unawaited(throttle.dispose());
        async.flushMicrotasks();
      });
    },
  );

  test('flush commits the pending value; newer submit still wins', () {
    fakeAsync((async) {
      final executed = <int>[];
      final gate = Completer<void>();
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async {
          executed.add(value);
          if (value == 0) await gate.future;
        },
      );
      unawaited(throttle.submit(0));
      ThrottleResult? first;
      unawaited(throttle.submit(1).then((r) => first = r));
      // flush() is the only mark-committed path (no public
      // commitPending): it commits the snapshot pending value.
      var flushed = false;
      unawaited(throttle.flush().then((_) => flushed = true));
      expect(throttle.hasCommittedPending, isTrue);
      // Latest-wins: a newer scrub value replaces even a committed one;
      // the replacement is uncommitted until its own scrub end.
      ThrottleResult? second;
      unawaited(throttle.submit(2).then((r) => second = r));
      async.flushMicrotasks();
      expect(first?.outcome, ThrottleOutcome.superseded);
      expect(throttle.hasCommittedPending, isFalse);
      throttle.cancelPending();
      async.flushMicrotasks();
      expect(second?.outcome, ThrottleOutcome.superseded);
      gate.complete();
      async.flushMicrotasks();
      expect(executed, [0]);
      expect(flushed, isTrue);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('flush snapshot: later gated submit is not awaited or chased', () {
    fakeAsync((async) {
      final executed = <int>[];
      final gates = <int, Completer<void>>{};
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async {
          executed.add(value);
          await gates[value]?.future;
        },
      );
      gates[0] = Completer<void>();
      gates[2] = Completer<void>();
      ThrottleResult? first;
      unawaited(throttle.submit(0).then((r) => first = r));
      ThrottleResult? committed;
      unawaited(throttle.submit(1, committed: true).then((r) => committed = r));
      var flushed = false;
      unawaited(throttle.flush().then((_) => flushed = true));
      // Newer intent submitted after the flush call, gated forever
      // until released: the older flush must not wait for it.
      ThrottleResult? later;
      unawaited(throttle.submit(2).then((r) => later = r));
      async.flushMicrotasks();
      expect(executed, [0]);
      gates[0]!.complete();
      async.flushMicrotasks();
      // 1 was superseded by 2 (latest wins); flush snapshot settled
      // even though 2 is still gated in flight.
      expect(first?.outcome, ThrottleOutcome.applied);
      expect(committed?.outcome, ThrottleOutcome.superseded);
      expect(executed, [0, 2]);
      expect(flushed, isTrue);
      expect(later, isNull);
      gates[2]!.complete();
      async.flushMicrotasks();
      expect(later?.outcome, ThrottleOutcome.applied);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('joinCommitted snapshot: committed submit after barrier not chased', () {
    fakeAsync((async) {
      final executed = <int>[];
      final gate = Completer<void>();
      final throttle = LatestWinsThrottle<int>(
        execute: (value) async {
          executed.add(value);
          if (value == 0) await gate.future;
        },
      );
      unawaited(throttle.submit(0));
      var joined = false;
      unawaited(throttle.joinCommitted().then((_) => joined = true));
      // Committed seek submitted after the pause barrier started: the
      // barrier joins only the in-flight snapshot work.
      ThrottleResult? later;
      unawaited(throttle.submit(5, committed: true).then((r) => later = r));
      async.flushMicrotasks();
      expect(joined, isFalse);
      gate.complete();
      async.flushMicrotasks();
      expect(joined, isTrue);
      expect(executed, [0]);
      // The later committed value still applies on its own cadence.
      async.elapse(const Duration(milliseconds: 100));
      async.flushMicrotasks();
      expect(executed, [0, 5]);
      expect(later?.outcome, ThrottleOutcome.applied);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });

  test('executor disposed signal is disposed, never applied or failed', () {
    fakeAsync((async) {
      var sync = true;
      final throttle = LatestWinsThrottle<int>(
        execute: (value) {
          if (sync) throw const ThrottleDisposedException();
          return Future<void>.error(const ThrottleDisposedException());
        },
      );
      ThrottleResult? first;
      unawaited(throttle.submit(0).then((r) => first = r));
      async.flushMicrotasks();
      expect(first?.outcome, ThrottleOutcome.disposed);
      sync = false;
      async.elapse(const Duration(milliseconds: 100));
      ThrottleResult? second;
      unawaited(throttle.submit(1).then((r) => second = r));
      async.flushMicrotasks();
      expect(second?.outcome, ThrottleOutcome.disposed);
      unawaited(throttle.dispose());
      async.flushMicrotasks();
    });
  });
}
