// Integrate13 P2: botSaveLook meta save must not silently drop an
// intended field. Forbidden image/pet/chat keys are stripped from
// both the patch and the stored base; an intended patch field that
// does not survive sanitizing, or is evicted by the merged-record
// caps, fails the save (zero configure calls in botSaveLook, pinned
// structurally below); explicit-null clearing writes persist.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';

void main() {
  group('botLookPatchFields', () {
    test('forbidden image/pet/chat stripped from patch, save still ok', () {
      final plan = botLookPatchFields({
        'title': 'One',
        'image': 'data:image/png;base64,AAAA',
        'pet': {'kind': 'cat'},
        'chat': {'session': 's1'},
      });
      expect(plan.ok, isTrue);
      expect(plan.fields, {'title': 'One'});
    });

    test('intended field dropped by sanitizer fails the plan', () {
      for (final patch in <Map<String, dynamic>>[
        {'title': 'x' * 501},
        {'pinned': double.infinity},
        {
          'custom': {'nested': 'y' * 501},
        },
        {'k' * 65: 'v'},
      ]) {
        expect(botLookPatchFields(patch).ok, isFalse, reason: '$patch');
      }
    });

    test('explicit null is intended and survives', () {
      final plan = botLookPatchFields({'sectionId': null, 'sectionName': null});
      expect(plan.ok, isTrue);
      expect(plan.fields, {'sectionId': null, 'sectionName': null});
    });

    test('remove keys are not intended fields', () {
      final plan = botLookPatchFields({'title': 'x' * 501}, remove: {'title'});
      expect(plan.ok, isTrue);
    });
  });

  group('botLookMergedRecord', () {
    test('forbidden keys stripped from base too', () {
      final merged = botLookMergedRecord(
        {
          'title': 'Old',
          'image': 'data:...',
          'pet': 'cat',
          'chat': {'session': 's1'},
        },
        {'pinned': true},
      );
      expect(merged, {'title': 'Old', 'pinned': true});
    });

    test('forbidden keys stripped from fields too, not just base', () {
      final merged = botLookMergedRecord(
        {'title': 'Old'},
        {
          'image': 'data:image/png;base64,AAAA',
          'pet': {'kind': 'cat'},
          'chat': {'session': 's1'},
          'pinned': true,
        },
      );
      expect(merged, {'title': 'Old', 'pinned': true});
      final onlyForbidden = botLookMergedRecord(
        {'title': 'Old'},
        {'image': 'data:...', 'pet': 'cat', 'chat': 's1'},
      );
      expect(onlyForbidden, {
        'title': 'Old',
      }, reason: 'forbidden-only fields merge to the base, not null');
    });

    test('explicit-null field persists over a filed base', () {
      final merged = botLookMergedRecord(
        {'sectionId': 'sec-a', 'sectionName': 'A'},
        {'sectionId': null, 'sectionName': null},
      );
      expect(merged, {'sectionId': null, 'sectionName': null});
      expect(merged!.containsKey('sectionId'), isTrue);
    });

    test('merged eviction of an intended field returns null', () {
      final base = {for (var i = 0; i < 64; i++) 'k$i': 'v'};
      final merged = botLookMergedRecord(base, {'newkey': 'x'});
      expect(merged, isNull, reason: 'entry cap evicts the new field');
    });

    test('remove keys dropped, other fields intact', () {
      final merged = botLookMergedRecord(
        {'title': 'Old', 'pinned': true},
        {'title': 'New'},
        remove: {'pinned'},
      );
      expect(merged, {'title': 'New'});
    });
  });

  test('botSaveLook fails before configure on a bad plan/eviction', () {
    final source = File(
      'lib/core/services/remote_bots.dart',
    ).readAsStringSync();
    final start = source.indexOf('Future<BotLookSave> botSaveLook');
    final body = source.substring(start, start + 3000);
    final planFail = body.indexOf('if (!plan.ok) return BotLookSave.failed;');
    final roster = body.indexOf('botRoster(');
    final mergedFail = body.indexOf(
      'if (merged == null) return BotLookSave.failed;',
    );
    final configure = body.indexOf('botProfileConfigure(');
    expect(planFail, greaterThanOrEqualTo(0));
    expect(planFail, lessThan(roster), reason: 'zero network on bad patch');
    expect(mergedFail, greaterThanOrEqualTo(0));
    expect(mergedFail, lessThan(configure), reason: 'zero configure');
  });
}
