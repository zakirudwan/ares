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
///   `onEvict` (the caller already owns that transition). Exceptions,
///   all returning false with existing state untouched and the caller
///   keeping its own (unretained) reference: (a) the key is pinned by
///   a *different* owner — whether an entry already exists (pinned
///   predecessor stays byte-for-byte intact) or the pin precedes any
///   put (the pin is an ownership claim; another owner's arriving
///   entry must not silently become pinned-by/protected-for the
///   first owner, nor be replaced by it later); (b) the new entry is
///   unpinned and cannot fit because pinned entries hold the budget —
///   it bypasses retention instead of sitting unpinned over budget.
/// - An entry larger than [capacityBytes] bypasses retention entirely:
///   it is not stored, existing entries are untouched, and [put] returns
///   false. The caller keeps using its own reference for the action.
/// - After every mutation, least-recently-used unpinned entries are
///   evicted (reported via `onEvict`, oldest first) until the total is
///   within budget or only pinned entries remain.
/// - The budget is a *soft cap* for pinned work only: pinned entries
///   may legitimately hold the total over budget until unpinned, and
///   a refused put is held by its caller outside the budget until
///   that caller is done. Unpinned retention never exceeds the cap:
///   an unpinned put that cannot fit after evicting every other
///   unpinned entry bypasses (returns false, no `onEvict`).
/// - [pin]/[unpin] are refcounted per (key, owner) and may precede
///   [put] (an action pins before its download lands). One owner's
///   pins never protect or expose another owner's entry, and no
///   owner's teardown can drop another owner's pin. [unpin] re-runs
///   eviction.
/// - [get] and [put] mark the key most-recently-used; [peek] does not.
/// - [remove] is owner-scoped teardown: it drops only the removing
///   owner's own entry (and that owner's pins) without `onEvict`. If
///   the entry is pinned by another owner, or owned by another owner,
///   [remove] is a no-op returning null — one owner's teardown can
///   never delete a live dialog's entry. With no entry it clears
///   only the removing owner's pins.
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

  /// Pins per key, refcounted per owner identity. Owners that do not
  /// pass one share [_defaultOwner], preserving the simple API.
  final Map<K, Map<Object, int>> _pins = <K, Map<Object, int>>{};
  static final Object _defaultOwner = Object();
  int _totalBytes = 0;

  int get totalBytes => _totalBytes;
  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;
  bool containsKey(K key) => _entries.containsKey(key);

  /// Total pins on [key] across all owners.
  int pinCount(K key) =>
      _pins[key]?.values.fold<int>(0, (sum, count) => sum + count) ?? 0;
  bool isPinned(K key) => pinCount(key) > 0;

  bool _pinnedByOther(K key, Object owner) =>
      _pins[key]?.entries.any(
        (entry) => !identical(entry.key, owner) && entry.value > 0,
      ) ??
      false;

  /// Keys oldest-first (eviction order), for tests/diagnostics.
  List<K> get keysOldestFirst => _entries.keys.toList(growable: false);

  V? peek(K key) => _entries[key]?.value;

  V? get(K key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _entries[key] = entry;
    return entry.value;
  }

  /// Store [value] accounting [bytes] for [owner]. Returns false when
  /// the entry bypasses retention (see class doc): it alone exceeds
  /// the budget, the key is pinned by a different owner (existing
  /// predecessor or pin-before-put claim), or it is unpinned and
  /// cannot fit alongside pinned entries.
  bool put(K key, V value, int bytes, {Object? owner}) {
    if (bytes < 0) throw ArgumentError.value(bytes, 'bytes');
    if (bytes > capacityBytes) return false;
    final who = owner ?? _defaultOwner;
    if (_pinnedByOther(key, who)) return false;
    final replaced = _entries.remove(key);
    if (replaced != null) _totalBytes -= replaced.bytes;
    _entries[key] = _Entry<V>(value, bytes, who);
    _totalBytes += bytes;
    _evictExcess(protect: key);
    if (_totalBytes > capacityBytes && !isPinned(key)) {
      // Only pinned entries (plus this unpinned one) remain over
      // budget: bypass instead of retaining unpinned over the cap.
      // No onEvict: the caller still owns and uses its reference.
      final self = _entries.remove(key)!;
      _totalBytes -= self.bytes;
      return false;
    }
    return _entries.containsKey(key);
  }

  void pin(K key, {Object? owner}) {
    final owners = _pins.putIfAbsent(key, () => <Object, int>{});
    final who = owner ?? _defaultOwner;
    owners[who] = (owners[who] ?? 0) + 1;
  }

  void unpin(K key, {Object? owner}) {
    final owners = _pins[key];
    if (owners == null) return;
    final who = owner ?? _defaultOwner;
    final count = owners[who] ?? 0;
    if (count == 0) return;
    if (count <= 1) {
      owners.remove(who);
      if (owners.isEmpty) _pins.remove(key);
    } else {
      owners[who] = count - 1;
    }
    _evictExcess();
  }

  /// Drop [owner]'s own entry for [key] and only [owner]'s pins on
  /// it. No-op (null) when another owner pins or owns the entry: a
  /// peer's teardown never deletes a live dialog's bytes.
  V? remove(K key, {Object? owner}) {
    final who = owner ?? _defaultOwner;
    final entry = _entries[key];
    if (entry != null &&
        (_pinnedByOther(key, who) || !identical(entry.owner, who))) {
      return null;
    }
    final owners = _pins[key];
    if (owners != null) {
      owners.remove(who);
      if (owners.isEmpty) _pins.remove(key);
    }
    if (entry == null) return null;
    _entries.remove(key);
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
  const _Entry(this.value, this.bytes, this.owner);

  final V value;
  final int bytes;
  final Object owner;
}
