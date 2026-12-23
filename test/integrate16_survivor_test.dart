// Integrate16 test-only survivor pins: literal caps and exact
// boundaries that constant-on-both-sides tests could not catch.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/live_change_refresher.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';

bool _p(String method, Map<String, dynamic> params, {String id = 'r1'}) =>
    ngServerRequestParseable(method: method, id: id, params: params);

void main() {
  test('prompt field cap is literal 8192 runes', () {
    expect(ngPromptFieldCapRunes, 8192);
    expect(_p('approval', {'command': 'x' * 8192}), isTrue);
    expect(_p('approval', {'command': 'x' * 8193}), isFalse);
  });

  test('kind oversize declines, exact cap accepts with command', () {
    expect(_p('approval', {'kind': 'x' * 8193, 'command': 'ls'}), isFalse);
    expect(_p('approval', {'kind': 'x' * 8192, 'command': 'ls'}), isTrue);
  });

  test('qid blank and 257 decline, 256 accepts', () {
    Map<String, dynamic> q(String qid) => {
      'questions': [
        {'qid': qid, 'question': 'Pick?'},
      ],
    };
    expect(_p('clarify', q('  ')), isFalse);
    expect(_p('clarify', q('q' * 256)), isTrue);
    expect(_p('clarify', q('q' * 257)), isFalse);
  });

  test('64 exact accepts: clarify questions, client.tool args, beat lists', () {
    expect(
      _p('clarify', {
        'questions': [
          for (var i = 0; i < 64; i++) {'qid': 'q$i', 'question': 'Q$i?'},
        ],
      }),
      isTrue,
    );
    expect(
      _p('clarify', {
        'questions': [
          for (var i = 0; i < 65; i++) {'qid': 'q$i', 'question': 'Q$i?'},
        ],
      }),
      isFalse,
      reason: '65 clarify questions decline',
    );
    expect(
      _p('client.tool', {
        'toolset': 'phone',
        'tool': 'tap',
        'args': {for (var i = 0; i < 64; i++) 'k$i': i},
      }),
      isTrue,
    );
    expect(
      _p('client.tool', {
        'toolset': 'phone',
        'tool': 'tap',
        'args': {for (var i = 0; i < 65; i++) 'k$i': i},
      }),
      isFalse,
    );
    // Tier 4 (integrate18): entries must be judgeable shapes, so
    // the 64-exact boundary uses valid entries per key.
    List<Object?> entries(String key, int n) => [
      for (var i = 0; i < n; i++)
        if (key == 'options') {'id': 'o$i', 'label': 'O$i'} else 's$i',
    ];
    for (final key in ['options', 'plugins', 'suggested']) {
      // Tier 6 (integrate20): a suggested List is only valid on
      // the connectors beat; on name it declines per-beat.
      final beat = key == 'suggested' ? 'connectors' : 'name';
      expect(
        _p('setup_beat', {
          'beat': beat,
          'card': {key: entries(key, 64)},
        }),
        isTrue,
        reason: key,
      );
      expect(
        _p('setup_beat', {
          'beat': beat,
          'card': {key: entries(key, 65)},
        }),
        isFalse,
        reason: key,
      );
    }
  });

  test('setup_beat empty id declines', () {
    expect(_p('setup_beat', {'beat': 'name'}, id: ''), isFalse);
    expect(_p('setup_beat', {'beat': 'name'}, id: 'r1'), isTrue);
  });

  test('deduper default capacity is literal 256', () {
    final deduper = BroadcastIdDeduper();
    expect(deduper.maxEntries, 256);
    for (var i = 0; i < 256; i++) {
      expect(deduper.accept('id-$i'), isTrue);
    }
    expect(deduper.accept('id-0'), isFalse);
    expect(deduper.accept('id-256'), isTrue);
    // Oldest evicted by the 257th distinct id.
    expect(deduper.accept('id-0'), isTrue);
  });
}
