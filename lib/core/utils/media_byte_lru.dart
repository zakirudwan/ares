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
///   that caller is done. Unpinned retention never exceeds the cap.
///   An unpinned put is admitted only when it fits alongside the
///   pinned bytes of *other* keys (`bytes + pinnedBytesElsewhere <=
///   capacityBytes`); that fit is checked BEFORE any mutation, so a
///   bypassing put touches nothing: no other unpinned entry is
///   evicted in vain, a same-key predecessor is never dropped into
///   orphanhood outside the budget, and `onEvict` never fires for a
///   put that retains nothing.
/// - [pin]/[unpin] are refcounted per (key, owner) and may precede
///   [put] (an action pins before its download lands). One owner's
///   pins never protect or expose another owner's entry, and no
///   owner's teardown can drop another owner's pin. [unpin] re-runs
///   eviction.
/// - [get] and [put] mark the key most-recently-used; [peek] does not.
/// - [remove] is owner-scoped teardown: it drops only the removing
///   owner's own entry (and that owner's pins) without `onEvict`. If
///   the entry is pinned by another owner, or owned by another owner,
///   the entry and other owners' pins are untouched and [remove]
///   returns null — one owner's teardown can never delete a live
///   dialog's entry — but the removing owner's *own* pins on the key
///   are still cleared (teardown must not leak its own pin), and
///   eviction re-runs exactly as after [unpin]. With no entry it
///   clears only the removing owner's pins.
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
    if (!isPinned(key)) {
      // Atomic fit pre-check, before ANY mutation: an unpinned entry
      // is retained only if it fits beside the pinned bytes of other
      // keys (evicting every other unpinned entry can free at most
      // the rest). Checking after inserting/evicting would evict
      // bystanders in vain and orphan a same-key predecessor outside
      // the budget with no onEvict. A self-pinned put (pin-before-put
      // claim or own pinned predecessor) may hold the soft cap, so
      // it skips this gate; its replace delta is handled below.
      var pinnedElsewhere = 0;
      for (final entry in _entries.entries) {
        if (entry.key == key) continue;
        if (isPinned(entry.key)) pinnedElsewhere += entry.value.bytes;
      }
      if (bytes + pinnedElsewhere > capacityBytes) return false;
    }
    final replaced = _entries.remove(key);
    if (replaced != null) _totalBytes -= replaced.bytes;
    _entries[key] = _Entry<V>(value, bytes, who);
    _totalBytes += bytes;
    _evictExcess(protect: key);
    if (_totalBytes > capacityBytes && !isPinned(key)) {
      // Defensive only: the fit pre-check makes this unreachable
      // unless an onEvict callback re-entered and mutated pins or
      // entries mid-put. Bypass rather than retain unpinned over
      // the cap; no onEvict for the caller's own reference.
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
  /// it. When another owner pins or owns the entry the entry itself
  /// is untouched (null): a peer's teardown never deletes a live
  /// dialog's bytes. The removing owner's own pins are cleared on
  /// every path, so teardown never leaks its own pin.
  V? remove(K key, {Object? owner}) {
    final who = owner ?? _defaultOwner;
    final entry = _entries[key];
    final owners = _pins[key];
    if (owners != null) {
      owners.remove(who);
      if (owners.isEmpty) _pins.remove(key);
    }
    if (entry != null &&
        (_pinnedByOther(key, who) || !identical(entry.owner, who))) {
      // Entry survives; releasing our pin may expose it (or others)
      // to the budget, exactly as unpin would.
      _evictExcess();
      return null;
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
