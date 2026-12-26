import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/memory_fact.dart';

Map<String, dynamic> _graph() => {
  'memory': <Map<String, dynamic>>[
    {'source': 'memory', 'body': 'The workspace uses Dart.'},
  ],
  'nodes': <Object?>[
    {'kind': 'skill', 'id': 'not-a-memory'},
    {
      'kind': 'memory',
      'id': 'memory:memory:0:0123456789ab',
      'memorySource': 'memory',
    },
  ],
};

void main() {
  test('integrate39: non-Map memory graph node declines whole graph', () {
    expect(MemoryFact.parseGraph(_graph()), hasLength(1));
    for (final junk in <Object?>[null, 'junk', 42, ['nested']]) {
      final graph = _graph();
      (graph['nodes'] as List).add(junk);
      expect(
        () => MemoryFact.parseGraph(graph),
        throwsFormatException,
        reason: 'junk sibling $junk must not be silently dropped',
      );
    }
    expect(
      () => MemoryFact.parseGraph({
        'memory': <Object?>[],
        'nodes': <Object?>['junk'],
      }),
      throwsFormatException,
    );
  });
}
