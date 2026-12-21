// Integrate13 P2 scan cap: parse paths in remote_bots must not
// scan/copy giant gateway strings to enforce a small cap. Bounded
// _runesExceed/_runeCountUpTo replace .runes.length comparisons,
// _cappedRosterText skips trim-space by index over a bounded slice,
// and identities get a code-unit length precheck before any trim.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';

void main() {
  final giant = 'x' * 200000;

  test('capped roster text: giant, padded, astral', () {
    final profile = BotRosterProfile.fromJson({
      'name': 'agent-1',
      'model': giant,
      'description': '${' ' * 50000}hello${' ' * 50000}',
      'display_name': '😀' * 300,
    });
    expect(profile.model.runes.length, 200);
    expect(profile.description, 'hello');
    expect(profile.displayName.runes.length, 200);
    expect(profile.displayName, '😀' * 200, reason: 'no split surrogate');
  });

  test('capped roster text trims NBSP and U+3000 padding', () {
    final profile = BotRosterProfile.fromJson({
      'name': 'agent-1',
      'description': '\u00a0\u3000hello\u3000\u00a0',
      'display_name': '\u3000\u00a0Agent\u00a0\u3000',
    });
    expect(profile.description, 'hello');
    expect(profile.displayName, 'Agent');
    final blank = BotRosterProfile.fromJson({
      'name': 'agent-1',
      'description': '\u00a0\u3000',
    });
    expect(blank.description, '', reason: 'NBSP/U+3000 only is blank');
  });

  test('meta sanitizer drops giant string/key, keeps small entries', () {
    final clean = BotRosterProfile.sanitizeLook({
      'title': giant,
      giant: 'v',
      'pinned': true,
      'custom': {'nested': giant, 'ok': 'yes'},
    });
    expect(clean.containsKey('title'), isFalse);
    expect(clean['pinned'], isTrue);
    expect(clean['custom'], {'ok': 'yes'});
  });

  test('identity precheck: giant session/install ids degrade', () {
    expect(BotRosterSession.tryFromJson({'id': giant}), isNull);
    expect(
      BotRosterSession.tryFromJson({'id': giant, 'session_id': 'sess-1'})?.id,
      'sess-1',
      reason: 'giant candidate skipped, alias wins',
    );
    final roster = BotRoster.fromJson({
      'profiles': [
        {'name': 'agent-1'},
      ],
      'install_id': giant,
    });
    expect(roster.installId, isNull);
    final padded = BotRoster.fromJson({
      'profiles': [
        {'name': 'agent-1'},
      ],
      'install_id': ' ${'i' * 201} ',
    });
    expect(padded.installId, isNull);
  });

  test('giant profile name fails roster, never truncated', () {
    expect(
      () => BotRosterProfile.fromJson({'name': giant}),
      throwsA(isA<WorkspaceException>()),
    );
    expect(
      () => BotRosterProfile.fromJson({'name': 'n' * 201}),
      throwsA(isA<WorkspaceException>()),
      reason: 'just over the 200-rune identity cap',
    );
    expect(BotRosterSession.tryFromJson({'id': 's' * 201}), isNull);
    expect(BotRosterSession.tryFromJson({'id': 's' * 200})?.id, 's' * 200);
  });

  test('structural pin: bounded helpers, no unbounded runes.length', () {
    final source = File(
      'lib/core/services/remote_bots.dart',
    ).readAsStringSync();
    expect(source, contains('bool _runesExceed('));
    expect(source, contains('int _runeCountUpTo('));
    // The only .runes.length left is inside _runeCountUpTo's
    // length<=cap short-circuit, where the scan is cap-bounded.
    final occurrences = '.runes.length'.allMatches(source).length;
    expect(occurrences, 1);
    final helper = source.substring(
      source.indexOf('int _runeCountUpTo'),
      source.indexOf('bool _runesExceed'),
    );
    expect(helper, contains('.runes.length'));
    expect(helper, contains('value.length <= cap'));
    // _cappedRosterText never trims the raw string.
    final capped = source.substring(
      source.indexOf('String _cappedRosterText'),
      source.indexOf('final class BotRosterSession'),
    );
    expect(capped, isNot(contains('.trim()')));
    expect(capped, contains('maxLength * 2'));
    // Identity length prechecks precede trim.
    expect(source, contains('value.length <= 512'));
    expect(source, contains('id.length <= maxInstallIdLength * 2'));
    expect(source, contains('name.length > 400'));
  });
}
