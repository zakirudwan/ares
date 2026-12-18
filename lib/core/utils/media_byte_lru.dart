import 'dart:collection';

/// Byte-budget LRU for retained media bytes, with pin refcounts.
///
/// Pure Dart state machine (no Rust twin by design, recorded exception):
/// eviction order, pinning and budget accounting are covered by mutant
/// tests instead.
///
/// Semantics:
/// - [put] inserts/replaces atomically: replacing a key adjusts the byte
///   total by the delta only, and the replaced value is NOT reported to
///   `onEvict` (the caller already owns that transition).
/// - An entry larger than [capacityBytes] bypasses retention entirely:
///   it is not stored, existing entries are untouched, and [put] returns
///   false. The caller keeps using its own reference for the action.
/// - After every mutation, least-recently-used unpinned entries are
///   evicted (reported via `onEvict`, oldest first) until the total is
///   within budget or only pinned entries remain. Pinned entries may
///   legitimately hold the total over budget until unpinned.
/// - [pin]/[unpin] are refcounted per key and may precede [put] (an
///   action pins before its download lands). [unpin] re-runs eviction.
/// - [get] and [put] mark the key most-recently-used; [peek] does not.
/// - [remove] drops an entry without `onEvict` (explicit owner teardown)
///   and clears its pin count.
class MediaByteLru<K, V> {
  MediaByteLru({required this.capacityBytes, this.onEvict}) {
    if (capacityBytes <= 0) {
      throw ArgumentError.value(capacityBytes, 'capacityBytes');
    }
  }

  final int capacityBytes;
  final void Function(K key, V value)? onEvict;

  // Insertion order = LRU order (oldest first); access re-inserts.
  final LinkedHashMap<K, _Entry<V>> _entries = LinkedHashMap<K, _Entry<V>>();
  final Map<K, int> _pins = <K, int>{};
  int _totalBytes = 0;

  int get totalBytes => _totalBytes;
  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;
  bool containsKey(K key) => _entries.containsKey(key);
  int pinCount(K key) => _pins[key] ?? 0;
  bool isPinned(K key) => pinCount(key) > 0;

  /// Keys oldest-first (eviction order), for tests/diagnostics.
  List<K> get keysOldestFirst => _entries.keys.toList(growable: false);

  V? peek(K key) => _entries[key]?.value;

  V? get(K key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _entries[key] = entry;
    return entry.value;
  }

  /// Store [value] accounting [bytes]. Returns false when the entry
  /// bypasses retention because it alone exceeds the budget.
  bool put(K key, V value, int bytes) {
    if (bytes < 0) throw ArgumentError.value(bytes, 'bytes');
    if (bytes > capacityBytes) return false;
    final replaced = _entries.remove(key);
    if (replaced != null) _totalBytes -= replaced.bytes;
    _entries[key] = _Entry<V>(value, bytes);
    _totalBytes += bytes;
    _evictExcess(protect: key);
    return _entries.containsKey(key);
  }

  void pin(K key) => _pins[key] = pinCount(key) + 1;

  void unpin(K key) {
    final count = pinCount(key);
    if (count <= 1) {
      _pins.remove(key);
    } else {
      _pins[key] = count - 1;
    }
    if (count > 0) _evictExcess();
  }

  V? remove(K key) {
    _pins.remove(key);
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _totalBytes -= entry.bytes;
    return entry.value;
  }

  void clear() {
    _entries.clear();
    _pins.clear();
    _totalBytes = 0;
  }

  void _evictExcess({K? protect}) {
    if (_totalBytes <= capacityBytes) return;
    // Collect first: onEvict may re-enter (notify listeners) and must
    // observe a consistent map.
    final evicted = <(K, V)>[];
    for (final key in _entries.keys.toList(growable: false)) {
      if (_totalBytes <= capacityBytes) break;
      if (key == protect || isPinned(key)) continue;
      final entry = _entries.remove(key)!;
      _totalBytes -= entry.bytes;
      evicted.add((key, entry.value));
    }
    for (final (key, value) in evicted) {
      onEvict?.call(key, value);
    }
  }
}

final class _Entry<V> {
  const _Entry(this.value, this.bytes);

  final V value;
  final int bytes;
}
