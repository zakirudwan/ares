import 'package:flutter/foundation.dart' show visibleForTesting;

/// Live-path modules whose Rust wrappers report fallback reasons.
///
/// Append-only: indexes are the stable wire/test identity of a module, so
/// never reorder or remove a value.
enum RustFallbackModule {
  canonicalWire,
  nextgenGateway,
  ws,
  connectionManager,
  dashboard,
  hermesSignIn,
  chatController,
  bots,
  capabilityPages,
  modelAdmin,
  sessionsSidebar,
}

/// Why a Rust wrapper ran its Dart fallback (or changed its latch).
///
/// Append-only, like [RustFallbackModule]. Reasons are coarse classes only:
/// no error text, ids, or secrets ever reach the counter.
enum RustFallbackReason {
  declineNeg,
  outOfRange,
  nativeThrow,
  initFailed,
  latchOn,
  latchOff,
  boolThrow,
  codeThrow,
}

/// Minimal in-memory fallback counter for proving, during a live run, that
/// the Rust core answered instead of the Dart fallbacks.
///
/// Keys and values are plain ints (`module.index * 16 + reason.index`), so a
/// snapshot can be logged or asserted without carrying any text from the
/// failing call. Counting never throws and never blocks the fallback.
abstract final class RustFallbackCounter {
  static final Map<int, int> _counts = <int, int>{};

  static void record(RustFallbackModule module, RustFallbackReason reason) {
    final key = module.index * 16 + reason.index;
    _counts[key] = (_counts[key] ?? 0) + 1;
  }

  /// Snapshot of nonzero counters, keyed by `module.index * 16 +
  /// reason.index`.
  @visibleForTesting
  static Map<int, int> get snapshot => Map<int, int>.unmodifiable(_counts);

  @visibleForTesting
  static void reset() => _counts.clear();
}
