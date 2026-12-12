import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/rust_fallback_counter.dart';

void main() {
  setUp(RustFallbackCounter.reset);
  tearDown(RustFallbackCounter.reset);

  test('records module x reason as int keys only', () {
    RustFallbackCounter.record(
      RustFallbackModule.canonicalWire,
      RustFallbackReason.declineNeg,
    );
    RustFallbackCounter.record(
      RustFallbackModule.canonicalWire,
      RustFallbackReason.declineNeg,
    );
    RustFallbackCounter.record(
      RustFallbackModule.sessionsSidebar,
      RustFallbackReason.latchOn,
    );

    final snapshot = RustFallbackCounter.snapshot;
    expect(
      snapshot[RustFallbackModule.canonicalWire.index * 16 +
          RustFallbackReason.declineNeg.index],
      2,
    );
    expect(
      snapshot[RustFallbackModule.sessionsSidebar.index * 16 +
          RustFallbackReason.latchOn.index],
      1,
    );
    expect(snapshot.length, 2);
  });

  test('snapshot is unmodifiable and reset clears', () {
    RustFallbackCounter.record(
      RustFallbackModule.ws,
      RustFallbackReason.nativeThrow,
    );
    expect(() => RustFallbackCounter.snapshot[0] = 1, throwsUnsupportedError);
    RustFallbackCounter.reset();
    expect(RustFallbackCounter.snapshot, isEmpty);
  });

  test('enum indexes stay append-only stable', () {
    expect(RustFallbackModule.canonicalWire.index, 0);
    expect(RustFallbackModule.capabilityPages.index, 8);
    expect(RustFallbackModule.modelAdmin.index, 9);
    expect(RustFallbackModule.sessionsSidebar.index, 10);
    expect(RustFallbackReason.declineNeg.index, 0);
    expect(RustFallbackReason.codeThrow.index, 7);
  });
}
