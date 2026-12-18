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
    lru.put('b', 2, 60);
    // a pinned, b just stored: over budget is held, nothing evicted.
    expect(evicted, isEmpty);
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
    lru.put('b', 2, 60);
    lru.unpin('a');
    // Still pinned once: a survives, the unpinned b is evicted instead.
    expect(evicted, ['b']);
    expect(lru.isPinned('a'), isTrue);
    expect(lru.peek('a'), 1);
    lru.unpin('a');
    expect(evicted, ['b']);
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
}
