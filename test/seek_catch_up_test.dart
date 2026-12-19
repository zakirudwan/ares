import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/seek_catch_up.dart';

bool reached({
  required int position,
  required int target,
  required int origin,
  int duration = 10000,
  bool playing = true,
}) => seekCatchUpReached(
  positionMs: position,
  targetMs: target,
  originMs: origin,
  durationMs: duration,
  playing: playing,
);

void main() {
  test(
    'forward seek: stale position holds, approach and overshoot release',
    () {
      // Origin 0, target 8000, threshold 250 (5% of 10 s capped).
      expect(reached(position: 0, target: 8000, origin: 0), isFalse);
      expect(reached(position: 7000, target: 8000, origin: 0), isFalse);
      expect(reached(position: 7749, target: 8000, origin: 0), isFalse);
      expect(reached(position: 7750, target: 8000, origin: 0), isTrue);
      expect(reached(position: 8000, target: 8000, origin: 0), isTrue);
      // Playing overshoot past the target never sticks.
      expect(reached(position: 9500, target: 8000, origin: 0), isTrue);
      expect(
        reached(position: 9500, target: 8000, origin: 0, playing: false),
        isTrue,
      );
    },
  );

  test(
    'backward seek: stale origin holds, approach and undershoot release',
    () {
      // Origin 8000, target 2000.
      expect(reached(position: 8000, target: 2000, origin: 8000), isFalse);
      expect(reached(position: 7900, target: 2000, origin: 8000), isFalse);
      expect(reached(position: 2250, target: 2000, origin: 8000), isTrue);
      expect(reached(position: 2000, target: 2000, origin: 8000), isTrue);
      // Landed below the target.
      expect(reached(position: 500, target: 2000, origin: 8000), isTrue);
    },
  );

  test('backward playing overshoot releases, paused above-target holds', () {
    // Landed at 2000, sparse emits: first seen at 4000 while playing.
    expect(reached(position: 4000, target: 2000, origin: 8000), isTrue);
    // Same position paused: retained target is the correct display.
    expect(
      reached(position: 4000, target: 2000, origin: 8000, playing: false),
      isFalse,
    );
    // Small backward seek played past its origin: never stuck.
    expect(reached(position: 8300, target: 7600, origin: 8000), isTrue);
    // Paused exactly at target releases (no emit needed beyond it).
    expect(
      reached(position: 2000, target: 2000, origin: 8000, playing: false),
      isTrue,
    );
  });

  test('short media threshold is relative, not a flat 250 ms', () {
    // 2 s clip: threshold 100 ms. Position 0 is 200 ms from a 200 ms
    // target and must not catch up.
    expect(
      reached(position: 0, target: 200, origin: 0, duration: 2000),
      isFalse,
    );
    expect(
      reached(position: 100, target: 200, origin: 0, duration: 2000),
      isTrue,
    );
    // Long media: threshold capped at 250 ms, not 5% of an hour.
    expect(
      reached(
        position: 1000000 - 300,
        target: 1000000,
        origin: 0,
        duration: 3600000,
      ),
      isFalse,
    );
    expect(
      reached(
        position: 1000000 - 250,
        target: 1000000,
        origin: 0,
        duration: 3600000,
      ),
      isTrue,
    );
    expect(reached(position: 0, target: 0, origin: 0, duration: 0), isFalse);
  });

  test('stationary seek releases at or past the target only', () {
    expect(reached(position: 4000, target: 4000, origin: 4000), isTrue);
    expect(reached(position: 4500, target: 4000, origin: 4000), isTrue);
    expect(reached(position: 3000, target: 4000, origin: 4000), isFalse);
  });
}
