import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/utils/media_byte_lru.dart';

void main() {
  test('capacity must be positive, bytes non-negative', () {
    expect(
      () => MediaByteLru<String, int>(capacityBytes: 0),
      throwsArgumentError,
    );
    final lru = MediaByteLru<String, int>(capacityBytes: 10);
    expect(() => lru.put('a', 1, -1), throwsArgumentError);
  });

  test('evicts least-recently-used until within budget, oldest first', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    expect(lru.put('a', 1, 40), isTrue);
    expect(lru.put('b', 2, 40), isTrue);
    expect(lru.put('c', 3, 40), isTrue);
    expect(evicted, ['a']);
    expect(lru.totalBytes, 80);
    expect(lru.keysOldestFirst, ['b', 'c']);
    expect(lru.peek('a'), isNull);
  });

  test('get marks MRU, peek does not', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    lru.put('a', 1, 40);
    lru.put('b', 2, 40);
    expect(lru.peek('a'), 1);
    lru.put('c', 3, 40);
    expect(evicted, ['a']);
    expect(lru.get('b'), 2);
    lru.put('d', 4, 40);
    expect(evicted, ['a', 'c']);
    expect(lru.keysOldestFirst, ['b', 'd']);
  });

  test('replace adjusts by delta only and does not report eviction', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    lru.put('a', 1, 60);
    lru.put('b', 2, 40);
    // Growing a by 30 pushes total to 130: b (now oldest) is evicted,
    // the replaced a value is not.
    expect(lru.put('a', 10, 90), isTrue);
    expect(evicted, ['b']);
    expect(lru.totalBytes, 90);
    expect(lru.peek('a'), 10);
    // Shrinking frees budget without evicting anything.
    expect(lru.put('a', 11, 10), isTrue);
    expect(evicted, ['b']);
    expect(lru.totalBytes, 10);
  });

  test('oversize entry bypasses atomically, existing entries untouched', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    lru.put('a', 1, 50);
    expect(lru.put('big', 2, 101), isFalse);
    expect(lru.containsKey('big'), isFalse);
    expect(lru.totalBytes, 50);
    expect(evicted, isEmpty);
    // Exactly capacity fits.
    expect(lru.put('exact', 3, 100), isTrue);
    expect(evicted, ['a']);
    expect(lru.totalBytes, 100);
  });

  test('pinned entries survive; unpin re-runs eviction', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    lru.put('a', 1, 60);
    lru.pin('a');
    // b is unpinned and cannot fit beside pinned a: it bypasses
    // retention (caller keeps its reference), never sits unpinned
    // over budget.
    expect(lru.put('b', 2, 60), isFalse);
    expect(lru.peek('b'), isNull);
    expect(evicted, isEmpty);
    expect(lru.totalBytes, 60);
    // A pinned arrival may hold the soft cap over budget.
    lru.pin('b');
    expect(lru.put('b', 2, 60), isTrue);
    expect(lru.totalBytes, 120);
    lru.unpin('a');
    expect(evicted, ['a']);
    expect(lru.totalBytes, 60);
  });

  test('pin refcount: one unpin of two still protects', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    lru.pin('a');
    lru.pin('a');
    lru.put('a', 1, 60);
    // Unpinned b cannot fit beside pinned a: bypass, no eviction.
    expect(lru.put('b', 2, 60), isFalse);
    lru.unpin('a');
    // Still pinned once: a survives.
    expect(evicted, isEmpty);
    expect(lru.isPinned('a'), isTrue);
    expect(lru.peek('a'), 1);
    lru.unpin('a');
    expect(evicted, isEmpty);
    expect(lru.peek('a'), 1);
    // Extra unpin is a no-op, not a negative count.
    lru.unpin('a');
    expect(lru.pinCount('a'), 0);
  });

  test('pin before put protects the arriving entry', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    lru.put('old', 0, 60);
    lru.pin('new');
    lru.put('new', 1, 60);
    expect(evicted, ['old']);
    expect(lru.peek('new'), 1);
  });

  test('remove drops entry and pins without eviction callback', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    lru.pin('a');
    lru.put('a', 1, 60);
    expect(lru.remove('a'), 1);
    expect(lru.totalBytes, 0);
    expect(lru.pinCount('a'), 0);
    expect(evicted, isEmpty);
    expect(lru.remove('missing'), isNull);
  });

  test('zero-byte entries are retained and never force eviction', () {
    final lru = MediaByteLru<String, int>(capacityBytes: 10);
    expect(lru.put('a', 1, 0), isTrue);
    expect(lru.put('b', 2, 10), isTrue);
    expect(lru.length, 2);
    expect(lru.totalBytes, 10);
  });

  test('replace never evicts a predecessor pinned by another owner', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    final dialog = Object();
    final other = Object();
    lru.put('a', 1, 60, owner: dialog);
    lru.pin('a', owner: dialog);
    // Same-key replace by another owner is refused, predecessor intact.
    expect(lru.put('a', 2, 60, owner: other), isFalse);
    expect(lru.peek('a'), 1);
    expect(lru.totalBytes, 60);
    expect(lru.pinCount('a'), 1);
    expect(evicted, isEmpty);
    // The pinning owner itself may replace its own entry.
    expect(lru.put('a', 3, 60, owner: dialog), isTrue);
    expect(lru.peek('a'), 3);
    // After unpin, another owner may replace again.
    lru.unpin('a', owner: dialog);
    expect(lru.put('a', 4, 60, owner: other), isTrue);
    expect(lru.peek('a'), 4);
    expect(evicted, isEmpty);
  });

  test('remove and unpin by one owner never drop another owner pin', () {
    final lru = MediaByteLru<String, int>(capacityBytes: 100);
    final dialog = Object();
    final other = Object();
    lru.put('a', 1, 60, owner: dialog);
    lru.pin('a', owner: dialog);
    lru.pin('a', owner: other);
    // Other owner unpins only itself.
    lru.unpin('a', owner: other);
    expect(lru.pinCount('a'), 1);
    expect(lru.isPinned('a'), isTrue);
    // Other owner teardown is a no-op: entry and dialog pin intact.
    expect(lru.remove('a', owner: other), isNull);
    expect(lru.peek('a'), 1);
    expect(lru.pinCount('a'), 1);
    // Unpinned b cannot fit beside pinned a.
    expect(lru.put('b', 3, 60), isFalse);
    expect(lru.peek('a'), 1);
    // Dialog unpins; normal eviction/replace resumes, no ping-pong.
    lru.unpin('a', owner: dialog);
    expect(lru.pinCount('a'), 0);
    expect(lru.put('b', 3, 60), isTrue);
    expect(lru.peek('a'), isNull, reason: 'LRU eviction resumes');
    expect(lru.peek('b'), 3);
    // Owner teardown of its own unpinned entry works.
    expect(lru.remove('b'), 3);
    expect(lru.totalBytes, 0);
  });

  test('reviewer repro: pinned 60 of cap 64, unpinned put 25 bypasses', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 64,
      onEvict: (key, _) => evicted.add(key),
    );
    expect(lru.put('a', 1, 60), isTrue);
    lru.pin('a');
    expect(lru.put('b', 2, 25), isFalse);
    expect(lru.containsKey('b'), isFalse);
    expect(lru.totalBytes, 60);
    expect(evicted, isEmpty, reason: 'bypass is not an eviction');
    // After unpin the same put fits by evicting a.
    lru.unpin('a');
    expect(lru.put('b', 2, 25), isTrue);
    expect(evicted, ['a']);
    expect(lru.totalBytes, 25);
  });

  test('pin-before-put is an ownership claim against other owners', () {
    final lru = MediaByteLru<String, int>(capacityBytes: 100);
    final a = Object();
    final b = Object();
    lru.pin('k', owner: a);
    // B's arriving entry must not silently become pinned by A.
    expect(lru.put('k', 2, 60, owner: b), isFalse);
    expect(lru.containsKey('k'), isFalse);
    expect(lru.pinCount('k'), 1);
    // A's own put lands protected.
    expect(lru.put('k', 1, 60, owner: a), isTrue);
    expect(lru.peek('k'), 1);
    // B cannot replace or remove A's pinned entry.
    expect(lru.put('k', 2, 60, owner: b), isFalse);
    expect(lru.remove('k', owner: b), isNull);
    expect(lru.peek('k'), 1);
    // A unpins: B may replace; A teardown then cannot remove B's.
    lru.unpin('k', owner: a);
    expect(lru.put('k', 2, 60, owner: b), isTrue);
    expect(lru.remove('k', owner: a), isNull);
    expect(lru.peek('k'), 2);
    expect(lru.remove('k', owner: b), 2);
  });

  test('bypass is atomic: bystander unpinned entry is not evicted', () {
    // Reviewer repro (round 3): cap 100, pinned p=90, unpinned a=10.
    // put b=20 unpinned cannot fit beside pinned p (20+90 > 100), so
    // it must bypass WITHOUT evicting a in vain.
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    expect(lru.put('p', 1, 90), isTrue);
    lru.pin('p');
    expect(lru.put('a', 2, 10), isTrue);
    expect(lru.totalBytes, 100);
    expect(lru.put('b', 3, 20), isFalse);
    expect(lru.peek('a'), 2, reason: 'bystander survives a bypass');
    expect(lru.peek('p'), 1);
    expect(lru.containsKey('b'), isFalse);
    expect(lru.totalBytes, 100);
    expect(lru.pinCount('p'), 1);
    expect(evicted, isEmpty, reason: 'bypass fires no onEvict');
    // Unpin: the same put now fits by evicting LRU pressure.
    lru.unpin('p');
    expect(lru.put('b', 3, 20), isTrue);
    expect(evicted, ['p']);
    expect(lru.peek('a'), 2);
    expect(lru.peek('b'), 3);
    expect(lru.totalBytes, 30);
  });

  test('bypass is atomic: same-key predecessor is never orphaned', () {
    // Reviewer repro (round 3): cap 100, pinned p=90, predecessor
    // k=10 unpinned. A larger same-key put k=20 cannot fit beside p,
    // so the predecessor must stay retained byte-for-byte instead of
    // being dropped outside the budget with no onEvict/notify.
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    final dialog = Object();
    final peer = Object();
    expect(lru.put('p', 1, 90), isTrue);
    lru.pin('p');
    expect(lru.put('k', 2, 10, owner: dialog), isTrue);
    expect(lru.totalBytes, 100);
    // Same owner, larger replacement: bypass, predecessor intact.
    expect(lru.put('k', 3, 20, owner: dialog), isFalse);
    expect(lru.peek('k'), 2, reason: 'predecessor retained');
    expect(lru.totalBytes, 100);
    expect(evicted, isEmpty);
    // Peer owner, same key: also bypass, predecessor intact.
    expect(lru.put('k', 4, 20, owner: peer), isFalse);
    expect(lru.peek('k'), 2);
    expect(lru.totalBytes, 100);
    expect(evicted, isEmpty);
    // A replacement that fits beside pinned p still lands (10+90).
    expect(lru.put('k', 5, 10, owner: peer), isTrue);
    expect(lru.peek('k'), 5);
    expect(lru.totalBytes, 100);
    expect(evicted, isEmpty);
    // Unpin p: the larger put resumes and evicts p.
    lru.unpin('p');
    expect(lru.put('k', 6, 20, owner: peer), isTrue);
    expect(evicted, ['p']);
    expect(lru.peek('k'), 6);
    expect(lru.totalBytes, 20);
  });

  test('remove no-op still clears the removing owner own pin', () {
    final evicted = <String>[];
    final lru = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    final dialog = Object();
    final peer = Object();
    expect(lru.put('a', 1, 60, owner: dialog), isTrue);
    lru.pin('a', owner: dialog);
    lru.pin('a', owner: peer);
    expect(lru.pinCount('a'), 2);
    // Peer teardown cannot delete dialog's entry, but must not leak
    // the peer's own pin either.
    expect(lru.remove('a', owner: peer), isNull);
    expect(lru.peek('a'), 1);
    expect(lru.pinCount('a'), 1, reason: 'only dialog pin remains');
    expect(lru.isPinned('a'), isTrue);
    expect(evicted, isEmpty);
    // Sole-pinner variant: peer pin is the only thing holding an
    // over-budget entry; peer remove releases it and budget
    // eviction resumes exactly as after unpin.
    final lru2 = MediaByteLru<String, int>(
      capacityBytes: 100,
      onEvict: (key, _) => evicted.add(key),
    );
    expect(lru2.put('x', 1, 60, owner: dialog), isTrue);
    lru2.pin('x', owner: peer);
    lru2.pin('y', owner: peer);
    expect(lru2.put('y', 2, 60, owner: peer), isTrue);
    expect(lru2.totalBytes, 120, reason: 'pinned x holds soft cap');
    expect(lru2.remove('x', owner: peer), isNull);
    expect(lru2.pinCount('x'), 0);
    expect(evicted, ['x'], reason: 'eviction resumes after pin release');
    expect(lru2.peek('y'), 2);
    expect(lru2.totalBytes, 60);
  });
}
