// Integrate35: a profiles roster with any non-Map entry is malformed as a
// whole: the picker returns no names and the resolver throws, before the
// local/remote filter or name validation runs.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/agent_mentions.dart';
import 'package:hermes_android/core/composer/mention_mode.dart';

Matcher _throwsInvalidRoster() => throwsA(
  isA<FormatException>().having(
    (e) => e.message,
    'message',
    'Invalid agent roster',
  ),
);

void main() {
  final baseRows = <Map<String, dynamic>>[
    {'name': 'zaki'},
    {'name': 'default'},
    {'name': 'zeta', 'remoteSource': true},
    {'name': 'remote-one', 'connectionId': 'c1'},
  ];

  test('picker/resolver reject non-Map entries at start/end fail closed', () {
    final junks = <Object?>[
      42,
      null,
      'junk',
      <String>['nested'],
    ];
    for (final junk in junks) {
      for (final rows in <List<Object?>>[
        [junk, ...baseRows],
        [...baseRows, junk],
        [junk, ...baseRows, junk],
      ]) {
        final roster = <String, dynamic>{'profiles': rows};
        expect(
          mentionNamesFromRoster(roster),
          isEmpty,
          reason: 'picker $rows',
        );
        expect(
          () => resolveAgentMentionProfiles('@zaki', roster),
          _throwsInvalidRoster(),
          reason: 'resolver $rows',
        );
      }
    }
  });

  test('picker/resolver decline remote rows plus junk', () {
    for (final rows in <List<Object?>>[
      [
        42,
        {'name': 'zeta', 'remoteSource': true},
        {'name': 'remote-one', 'connectionId': 'c1'},
      ],
      [
        {'name': 'zeta', 'remoteSource': true},
        {'name': 'remote-one', 'connectionId': 'c1'},
        'junk',
      ],
      [
        {'name': 'zeta', 'remoteSource': true},
        42,
        {'name': 'remote-one', 'connectionId': 'c1'},
      ],
    ]) {
      final roster = <String, dynamic>{'profiles': rows};
      expect(mentionNamesFromRoster(roster), isEmpty, reason: '$rows');
      expect(
        () => resolveAgentMentionProfiles('@zeta @remote-one', roster),
        _throwsInvalidRoster(),
        reason: '$rows',
      );
    }
  });

  test('invalid names inside Map rows are still skipped', () {
    final roster = <String, dynamic>{
      'profiles': [
        {'name': 'zaki'},
        {'name': 'bad name'},
        {'name': ''},
        {'name': 7},
        {'name': 'a/b'},
        {'name': 'default'},
      ],
    };
    expect(mentionNamesFromRoster(roster), ['zaki', 'hermes']);
    final rows = resolveAgentMentionProfiles(
      '@zaki @hermes @bad name @a/b',
      roster,
    );
    expect([for (final row in rows) row['name']], ['zaki', 'default']);
  });

  test('valid normal roster keeps filters, duplicates, alias and cap', () {
    final roster = <String, dynamic>{
      'profiles': [
        {'name': 'default'},
        {'name': 'zaki'},
        {'name': 'Zaki'},
        {'name': 'alpha'},
        {'name': 'zeta', 'remoteSource': true},
        {'name': 'remote-one', 'connectionId': 'c1'},
        {'name': 'bad name'},
      ],
    };
    expect(mentionNamesFromRoster(roster), ['hermes', 'alpha']);
    final rows = resolveAgentMentionProfiles(
      '@hermes @alpha @zeta @remote-one',
      roster,
    );
    expect([for (final row in rows) row['name']], ['default', 'alpha']);

    final many = <String, dynamic>{
      'profiles': [
        for (var i = 0; i < 300; i++) {'name': 'agent$i'},
      ],
    };
    final names = mentionNamesFromRoster(many);
    expect(names, hasLength(maxMentionRosterNames));
    expect(names.first, 'agent0');
    expect(names.last, 'agent255');
    final capped = resolveAgentMentionProfiles(
      [for (var i = 0; i < 6; i++) '@agent$i'].join(' '),
      many,
    );
    expect(capped, hasLength(maxResolvedMentions));
    expect(
      [for (final row in capped) row['name']],
      ['agent0', 'agent1', 'agent2', 'agent3'],
    );
  });

  test('plan keeps no targets and outgoing text intact on declined roster', () {
    const text = '@zaki tolong cek build ini, teks harus utuh.';
    final roster = <String, dynamic>{
      'profiles': [
        42,
        {'name': 'zaki'},
        null,
        'junk',
        <String>['nested'],
      ],
    };
    for (final mode in MentionDispatchMode.values) {
      final plan = planMentionSend(
        mode: mode,
        text: text,
        roster: roster,
      );
      expect(plan.mentionedTargets, isEmpty, reason: mode.storageValue);
      expect(plan.dispatchTargets, isEmpty, reason: mode.storageValue);
      expect(plan.outgoingText, text, reason: mode.storageValue);
      expect(
        plan.effectiveMode,
        MentionDispatchMode.insertOnly,
        reason: mode.storageValue,
      );
    }
  });
}
