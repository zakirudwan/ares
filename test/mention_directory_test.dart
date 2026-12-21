// Integrate13 behaviour tests for the dormant mention_directory
// leaf (spec: helper lane mention-face-tes, 21 Des 2026). Pins
// MentionBot getters, matchMentionBots buckets/guards,
// mentionShowsPicture, directory sort/exclude/collision, refresh
// throttle/single-flight/error/backoff, picture fetching, and
// Pantheon precedence. No wiring is changed.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/agent_activity.dart';
import 'package:hermes_android/core/bots/mention_directory.dart';
import 'package:hermes_android/core/bots/pantheon.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/ws_client.dart' show JsonRpcError;
import 'package:shared_preferences/shared_preferences.dart';

BotRosterProfile _profile(
  String name, {
  String description = '',
  String model = '',
  String? canonical,
  String? worker,
  List<BotRosterSession> sessions = const [],
  Map<String, dynamic> look = const {},
  Map<String, dynamic> aresMeta = const {},
  double lastActive = 0,
}) => BotRosterProfile(
  name: name,
  path: '/p/$name',
  isDefault: name == 'default',
  description: description,
  model: model,
  canonicalSessionId: canonical,
  workerSessionId: worker,
  sessions: sessions,
  look: look,
  aresMeta: aresMeta,
  lastActive: lastActive,
);

MentionBot _bot(BotRosterProfile profile, {String? canonicalHandle}) =>
    MentionBot(
      profile: profile,
      pantheon: const PantheonLook(god: 'zeus'),
      canonicalHandle: canonicalHandle,
    );

Map<String, dynamic> _row(
  String name, {
  double lastActive = 0,
  bool hasAvatar = false,
  Map<String, dynamic>? ares,
  String? canonicalId,
}) => {
  'name': name,
  'path': '/p/$name',
  'has_avatar': hasAvatar,
  if (canonicalId != null)
    'canonical_session': {'id': canonicalId, 'last_active': lastActive},
  if (lastActive != 0 && canonicalId == null)
    'last_session': {'id': 'last-$name', 'last_active': lastActive},
  if (ares != null) 'ui_meta': {'ares': ares},
};

class _Fake {
  _Fake(this.handler);
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )
  handler;
  final calls = <(String, Map<String, dynamic>)>[];
  int count(String method) => calls.where((c) => c.$1 == method).length;

  BotMentionDirectory directory({
    String? exclude,
    AgentActivityBoard? board,
    DateTime Function()? clock,
  }) => BotMentionDirectory(
    call: (method, params) {
      calls.add((method, params));
      return handler(method, params);
    },
    connectionId: 'conn-1',
    exclude: exclude,
    board: board ?? AgentActivityBoard(),
    clock: clock,
  );
}

_Fake _rosterFake(
  List<Map<String, dynamic>> rows, {
  Map<String, dynamic> activity = const {'sessions': <Object?>[]},
}) => _Fake((method, params) async {
  return switch (method) {
    'profiles.list' => {'profiles': rows},
    'session.active_list' => activity,
    _ => throw JsonRpcError(method, 'method not found', code: -32601),
  };
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MentionBot getters', () {
    test('canonical handle wins; default inserts @hermes', () {
      expect(_bot(_profile('default')).handle, 'hermes');
      expect(_bot(_profile('default')).insert, '@hermes');
      expect(
        _bot(_profile('default'), canonicalHandle: 'default').insert,
        '@default',
      );
    });

    test('subtitle: description trimmed wins, else model, else empty', () {
      expect(
        _bot(_profile('a', description: '  Helper ', model: 'm1')).subtitle,
        'Helper',
      );
      expect(
        _bot(_profile('a', description: '   ', model: ' m1 ')).subtitle,
        'm1',
      );
      expect(_bot(_profile('a')).subtitle, '');
    });

    test('activity via canonical/worker, NOT via sessions list', () {
      final board = AgentActivityBoard();
      board.setLiveSessions({
        'canon': AgentActivity.working,
        'work': AgentActivity.waiting,
        'other': AgentActivity.working,
      });
      final bot = _bot(
        _profile(
          'a',
          canonical: 'canon',
          worker: 'work',
          sessions: const [BotRosterSession(id: 'other')],
        ),
      );
      // Canonical/worker are consulted; the sessions-only id is not
      // (contrast botActivityOf in bot_face_builder).
      expect(bot.activity(board), AgentActivity.waiting);
      final sessionsOnly = _bot(
        _profile('b', sessions: const [BotRosterSession(id: 'other')]),
      );
      expect(sessionsOnly.activity(board), AgentActivity.idle);
    });
  });

  group('matchMentionBots', () {
    final bots = [
      _bot(_profile('research', look: {'title': 'Deep Diver'})),
      _bot(_profile('reader')),
      _bot(_profile('writer', description: 'x')),
      _bot(_profile('preacher')),
    ];

    test('empty/blank query keeps roster order', () {
      expect(matchMentionBots(bots, ''), bots);
      expect(matchMentionBots(bots, '   '), bots);
    });

    test('kind:/session: references never match agents', () {
      final colonTitle = [
        _bot(_profile('diver', look: {'title': 'Deep: Diver'})),
        _bot(_profile('path', look: {'title': 'a/b tester'})),
      ];
      expect(matchMentionBots(colonTitle, 'deep:'), isEmpty);
      expect(matchMentionBots(colonTitle, 'a/b'), isEmpty);
      expect(matchMentionBots(bots, 'research:'), isEmpty);
      expect(matchMentionBots(bots, 'session:research'), isEmpty);
      expect(matchMentionBots(bots, 'a/b'), isEmpty);
    });

    test('starts-with bucket before contains, roster tie-break', () {
      final result = matchMentionBots(bots, 're');
      expect(result.map((b) => b.name), ['research', 'reader', 'preacher']);
    });

    test('matches handle, name and title keys; case/trim insensitive', () {
      expect(matchMentionBots(bots, ' DEEP ').single.name, 'research');
      expect(matchMentionBots(bots, 'WRITER').single.name, 'writer');
      expect(matchMentionBots(bots, 'zzz'), isEmpty);
      final hermes = [_bot(_profile('default'))];
      expect(matchMentionBots(hermes, 'herm').single.name, 'default');
    });
  });

  group('mentionShowsPicture', () {
    final bytes = Uint8List.fromList([1, 2, 3]);
    final hash = sha256.convert(bytes).toString();
    test('null picture, no sha, wrong-type sha, same, different', () {
      expect(mentionShowsPicture(_profile('a'), null), isFalse);
      expect(mentionShowsPicture(_profile('a'), bytes), isTrue);
      expect(
        mentionShowsPicture(_profile('a', aresMeta: {'asset_sha': 42}), bytes),
        isTrue,
      );
      expect(
        mentionShowsPicture(
          _profile('a', aresMeta: {'asset_sha': hash}),
          bytes,
        ),
        isFalse,
      );
      expect(
        mentionShowsPicture(
          _profile('a', aresMeta: {'asset_sha': 'other'}),
          bytes,
        ),
        isTrue,
      );
    });
  });

  group('directory bots/handle/signature', () {
    test('sort by activity desc, exclude trim/case, unmodifiable', () async {
      final fake = _rosterFake([
        _row('old', lastActive: 10),
        _row('new', lastActive: 30),
        _row('mid', lastActive: 20),
      ]);
      final dir = fake.directory(exclude: ' MID ');
      addTearDown(dir.dispose);
      await dir.refresh();
      expect(dir.bots.map((b) => b.name), ['new', 'old']);
      expect(() => dir.bots.add(dir.bots.first), throwsUnsupportedError);
      expect(dir.botForHandle('mid')?.name, 'mid', reason: 'excluded found');
    });

    test('default/hermes collision routes both correctly', () async {
      final fake = _rosterFake([_row('default'), _row('hermes')]);
      final dir = fake.directory();
      addTearDown(dir.dispose);
      await dir.refresh();
      final byName = {for (final b in dir.bots) b.name: b};
      expect(byName['default']!.insert, '@default');
      expect(byName['hermes']!.insert, '@hermes');
      expect(dir.botForHandle('default')?.name, 'default');
      expect(dir.botForHandle('hermes')?.name, 'hermes');
      expect(dir.botForHandle(' HERMES ')?.name, 'hermes');
      expect(dir.botForHandle(''), isNull);
      expect(dir.botForHandle('nope'), isNull);
      expect(dir.isRosterMention('@default'), isTrue);
      expect(dir.isRosterMention('default'), isFalse, reason: 'needs @');
      expect(dir.rosterSignature, 'default\nhermes');
    });

    test('default alone inserts @hermes; signature ignores activity', () async {
      var rows = [_row('default', lastActive: 1), _row('zeta', lastActive: 2)];
      final fake = _Fake((method, params) async {
        return switch (method) {
          'profiles.list' => {'profiles': rows},
          _ => {'sessions': <Object?>[]},
        };
      });
      var now = DateTime(2026, 12, 21, 12);
      final dir = fake.directory(clock: () => now);
      addTearDown(dir.dispose);
      await dir.refresh();
      expect(dir.botForHandle('hermes')?.insert, '@hermes');
      final signature = dir.rosterSignature;
      rows = [_row('default', lastActive: 99), _row('zeta', lastActive: 1)];
      now = now.add(const Duration(seconds: 31));
      await dir.refresh();
      expect(dir.rosterSignature, signature);
      expect(dir.bots.first.name, 'default', reason: 'activity re-sorted');
    });
  });

  group('refresh throttle/single-flight/errors', () {
    test('first refresh calls, throttle windows, boundary re-reads', () async {
      final fake = _rosterFake([_row('a', canonicalId: 's-a')]);
      var now = DateTime(2026, 12, 21, 12);
      final dir = fake.directory(clock: () => now);
      addTearDown(dir.dispose);
      var notified = 0;
      dir.addListener(() => notified++);
      expect(dir.loaded, isFalse);
      await dir.refresh();
      expect(dir.loaded, isTrue);
      expect(fake.count('profiles.list'), 1);
      expect(fake.calls.first.$2, {'include_sessions': true});
      expect(fake.count('session.active_list'), 1);
      expect(notified, greaterThan(0));
      now = now.add(const Duration(milliseconds: 2900));
      await dir.refresh();
      expect(fake.count('session.active_list'), 1, reason: 'inside 3s');
      now = now.add(const Duration(milliseconds: 100));
      await dir.refresh();
      expect(fake.count('session.active_list'), 2, reason: 'at 3s boundary');
      expect(fake.count('profiles.list'), 1, reason: 'roster still fresh');
      now = now.add(const Duration(seconds: 27));
      await dir.refresh();
      expect(fake.count('profiles.list'), 2, reason: 'at 30s boundary');
    });

    test('concurrent refresh is single-flight for roster', () async {
      final gate = Completer<void>();
      var rosterCalls = 0;
      final fake = _Fake((method, params) async {
        if (method == 'profiles.list') {
          rosterCalls++;
          await gate.future;
          return {
            'profiles': [_row('a')],
          };
        }
        return {'sessions': <Object?>[]};
      });
      final dir = fake.directory();
      addTearDown(dir.dispose);
      final first = dir.refresh();
      final second = dir.refresh();
      gate.complete();
      await Future.wait([first, second]);
      expect(rosterCalls, 1);
    });

    test('generic roster error keeps roster, retries next refresh', () async {
      var fail = false;
      final fake = _Fake((method, params) async {
        if (method == 'profiles.list') {
          if (fail) throw StateError('boom');
          return {
            'profiles': [_row('a')],
          };
        }
        return {'sessions': <Object?>[]};
      });
      var now = DateTime(2026, 12, 21, 12);
      final dir = fake.directory(clock: () => now);
      addTearDown(dir.dispose);
      await dir.refresh();
      expect(dir.bots.single.name, 'a');
      fail = true;
      now = now.add(const Duration(seconds: 31));
      await dir.refresh();
      expect(dir.bots.single.name, 'a', reason: 'old roster kept');
      expect(dir.unsupported, isFalse);
      fail = false;
      await dir.refresh();
      expect(fake.count('profiles.list'), 3, reason: 'retried');
    });

    test('missing-method marks unsupported and stops calling', () async {
      for (final error in [
        JsonRpcError('profiles.list', 'no', code: -32601),
        StateError('Method Not Found'),
        StateError('UNKNOWN METHOD profiles.list'),
      ]) {
        final fake = _Fake((method, params) async => throw error);
        final dir = fake.directory();
        await dir.refresh();
        expect(dir.unsupported, isTrue, reason: '$error');
        final calls = fake.calls.length;
        await dir.refresh();
        expect(fake.calls.length, calls, reason: 'no further calls');
        dir.dispose();
      }
      final notUnsupported = _Fake(
        (method, params) async =>
            throw JsonRpcError(method, 'bad params', code: -32602),
      );
      final dir = notUnsupported.directory();
      addTearDown(dir.dispose);
      await dir.refresh();
      expect(dir.unsupported, isFalse);
    });

    test(
      'activity success writes board; failure backs off to maxAge',
      () async {
        var failActivity = false;
        final board = AgentActivityBoard();
        final fake = _Fake((method, params) async {
          if (method == 'profiles.list') {
            return {
              'profiles': [_row('a', canonicalId: 's-a')],
            };
          }
          if (failActivity) throw StateError('old gateway');
          return {
            'sessions': [
              {'session_key': 's-a', 'status': 'working'},
            ],
          };
        });
        var now = DateTime(2026, 12, 21, 12);
        final dir = fake.directory(board: board, clock: () => now);
        addTearDown(dir.dispose);
        await dir.refresh();
        expect(dir.bots.single.activity(board), AgentActivity.working);
        failActivity = true;
        now = now.add(const Duration(seconds: 3));
        await dir.refresh();
        expect(fake.count('session.active_list'), 2);
        now = now.add(const Duration(seconds: 3));
        await dir.refresh();
        expect(fake.count('session.active_list'), 2, reason: 'backoff, not 3s');
        now = now.add(const Duration(seconds: 27));
        await dir.refresh();
        expect(fake.count('session.active_list'), 3, reason: 'retry at maxAge');
      },
    );

    test('dispose before reply: no notify, refresh after is no-op', () async {
      final gate = Completer<void>();
      final fake = _Fake((method, params) async {
        await gate.future;
        return method == 'profiles.list'
            ? {
                'profiles': [_row('a')],
              }
            : {'sessions': <Object?>[]};
      });
      final dir = fake.directory();
      var notified = 0;
      dir.addListener(() => notified++);
      final pending = dir.refresh();
      dir.dispose();
      gate.complete();
      await pending;
      expect(notified, 0);
      final calls = fake.calls.length;
      await dir.refresh();
      expect(fake.calls.length, calls);
    });
  });

  group('pictures', () {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    String dataUrl(List<int> bytes) =>
        'data:image/png;base64,${base64Encode(bytes)}';

    test('only has_avatar fetched once ever, found picture shown', () async {
      final fake = _Fake((method, params) async {
        return switch (method) {
          'profiles.list' => {
            'profiles': [_row('with', hasAvatar: true), _row('without')],
          },
          'profiles.get_asset' => {'found': true, 'data': dataUrl(png)},
          _ => {'sessions': <Object?>[]},
        };
      });
      var now = DateTime(2026, 12, 21, 12);
      final dir = fake.directory(clock: () => now);
      addTearDown(dir.dispose);
      await dir.refresh();
      await pumpEventQueue();
      expect(fake.count('profiles.get_asset'), 1);
      expect(fake.calls.firstWhere((c) => c.$1 == 'profiles.get_asset').$2, {
        'name': 'with',
        'asset': 'avatar',
      });
      expect(dir.botForHandle('with')?.picture, png);
      now = now.add(const Duration(seconds: 31));
      await dir.refresh();
      await pumpEventQueue();
      expect(fake.count('profiles.get_asset'), 1, reason: 'once ever');
    });

    test('found:false / bad data / published-copy hash show god', () async {
      final fake = _Fake((method, params) async {
        return switch (method) {
          'profiles.list' => {
            'profiles': [
              _row('none', hasAvatar: true),
              _row(
                'own',
                hasAvatar: true,
                ares: {'asset_sha': sha256.convert(png).toString()},
              ),
            ],
          },
          'profiles.get_asset' =>
            params['name'] == 'none'
                ? {'found': false}
                : {'found': true, 'data': dataUrl(png)},
          _ => {'sessions': <Object?>[]},
        };
      });
      final dir = fake.directory();
      addTearDown(dir.dispose);
      await dir.refresh();
      await pumpEventQueue();
      expect(dir.botForHandle('none')?.picture, isNull);
      expect(dir.botForHandle('own')?.picture, isNull);
    });

    test('generic picture error continues; missing-method stops', () async {
      Future<int> run(Object error) async {
        final fake = _Fake((method, params) async {
          if (method == 'profiles.list') {
            return {
              'profiles': [
                _row('a', hasAvatar: true),
                _row('b', hasAvatar: true),
              ],
            };
          }
          if (method == 'profiles.get_asset') {
            if (params['name'] == 'a') throw error;
            return {'found': false};
          }
          return {'sessions': <Object?>[]};
        });
        final dir = fake.directory();
        await dir.refresh();
        await pumpEventQueue();
        final count = fake.count('profiles.get_asset');
        dir.dispose();
        return count;
      }

      expect(await run(StateError('boom')), 2);
      expect(
        await run(JsonRpcError('profiles.get_asset', 'no', code: -32601)),
        1,
      );
    });
  });

  group('pantheon precedence', () {
    test('aresMeta > local > default; other connection ignored', () async {
      SharedPreferences.setMockInitialValues({
        'ares.pantheon.conn-1': jsonEncode({
          'a': {'avatar': 'pantheon:athena', 'tone': 'mono'},
          'b': {'avatar': 'pantheon:athena'},
          'bad': {'avatar': 'pantheon:thor'},
        }),
        'ares.pantheon.other': jsonEncode({
          'c': {'avatar': 'pantheon:athena'},
        }),
      });
      final fake = _rosterFake([
        _row('a', ares: {'avatar': 'pantheon:zeus'}),
        _row('b'),
        _row('c'),
      ]);
      final dir = fake.directory();
      addTearDown(dir.dispose);
      await dir.refresh();
      await pumpEventQueue();
      expect(dir.botForHandle('a')?.pantheon.god, 'zeus', reason: 'meta wins');
      expect(dir.botForHandle('b')?.pantheon.god, 'athena', reason: 'local');
      expect(
        dir.botForHandle('c')?.pantheon.god,
        isNot('athena'),
        reason: 'other connection key ignored, default applies',
      );
    });

    test('damaged local JSON ignored without throwing', () async {
      SharedPreferences.setMockInitialValues({
        'ares.pantheon.conn-1': '{not json',
      });
      final fake = _rosterFake([_row('a')]);
      final dir = fake.directory();
      addTearDown(dir.dispose);
      await dir.refresh();
      await pumpEventQueue();
      expect(dir.bots.single.pantheon.god, isNotEmpty);
    });
  });
}
