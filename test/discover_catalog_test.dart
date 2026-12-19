import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/discover_catalog.dart';

void main() {
  group('DiscoverCatalog.fromResult', () {
    test('parses valid entries, preserves order', () {
      final c = DiscoverCatalog.fromResult({
        'schema': 1,
        'items': [
          {
            'id': 'alpha',
            'kind': 'skill',
            'name': 'Alpha',
            'description': 'First',
            'category': 'Tools',
            'tags': ['x', 'X', 'y'],
            'author': 'Ann',
            'version': '1.0',
            'source': 'ann/alpha',
          },
          {'id': 'beta', 'kind': 'plugin', 'name': 'Beta'},
        ],
      });
      expect(c.entries.map((e) => e.id), ['alpha', 'beta']);
      expect(c.entries.first.tags, ['x', 'y']);
      expect(c.dropped, 0);
      expect(c.truncated, isFalse);
    });

    test('envelope errors fail loud', () {
      expect(() => DiscoverCatalog.fromResult(null), throwsFormatException);
      expect(
        () => DiscoverCatalog.fromResult({'schema': 2, 'items': []}),
        throwsFormatException,
      );
      expect(
        () => DiscoverCatalog.fromResult({'schema': 1, 'items': 'x'}),
        throwsFormatException,
      );
    });

    test('malformed rows dropped and counted, never coerced', () {
      final c = DiscoverCatalog.fromResult({
        'schema': 1,
        'items': [
          {'id': '../evil', 'kind': 'skill', 'name': 'Evil'},
          {'id': 'ok', 'kind': 'unknown', 'name': 'Nope'},
          {'id': 'ok2', 'kind': 'skill', 'name': 42},
          {'id': 'ok3', 'kind': 'skill', 'name': '   '},
          'not-a-map',
          {'id': 'good', 'kind': 'connector', 'name': 'Good'},
          {'id': 'GOOD', 'kind': 'connector', 'name': 'Dupe'},
        ],
      });
      expect(c.entries.map((e) => e.id), ['good']);
      expect(c.dropped, 6);
    });

    test('strips bidi/control and truncates by runes', () {
      final c = DiscoverCatalog.fromResult({
        'schema': 1,
        'items': [
          {
            'id': 'a',
            'kind': 'skill',
            'name': 'Safe\u202eName\u0000',
            'description': 'x' * 600,
          },
        ],
      });
      expect(c.entries.single.name, 'Safe Name');
      expect(c.entries.single.description.runes.length, 500);
      expect(c.entries.single.description.endsWith('…'), isTrue);
    });

    test('caps entries and flags truncation', () {
      final c = DiscoverCatalog.fromResult({
        'schema': 1,
        'items': [
          for (var i = 0; i < 600; i++)
            {'id': 'e$i', 'kind': 'skill', 'name': 'Entry $i'},
        ],
      });
      expect(c.entries.length, DiscoverCatalog.maxEntries);
      expect(c.truncated, isTrue);
    });

    test('entries and tags are unmodifiable', () {
      final c = DiscoverCatalog.fromResult({
        'schema': 1,
        'items': [
          {
            'id': 'a',
            'kind': 'skill',
            'name': 'A',
            'tags': ['t'],
          },
        ],
      });
      expect(() => c.entries.add(c.entries.single), throwsUnsupportedError);
      expect(() => c.entries.single.tags.add('u'), throwsUnsupportedError);
    });

    test('filter is local and deterministic', () {
      final c = DiscoverCatalog.fromResult({
        'schema': 1,
        'items': [
          {'id': 'a', 'kind': 'skill', 'name': 'Alpha', 'category': 'Tools'},
          {'id': 'b', 'kind': 'plugin', 'name': 'Beta', 'author': 'alpha-fan'},
        ],
      });
      expect(c.filter('ALPHA').map((e) => e.id), ['a', 'b']);
      expect(c.filter('', kind: DiscoverKind.plugin).map((e) => e.id), ['b']);
      expect(c.filter('zzz'), isEmpty);
    });
  });
}
