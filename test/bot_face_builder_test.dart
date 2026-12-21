// Integrate13 behaviour tests for the dormant bot_face_builder
// leaf (spec: helper lane mention-face-tes, 21 Des 2026). The
// duplicated look/picture logic is pinned here separately from
// mention_directory: a mutant in one file is not killed by the
// other file's tests.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/agent_activity.dart';
import 'package:hermes_android/core/bots/bot_face_builder.dart';
import 'package:hermes_android/core/bots/pantheon.dart';
import 'package:hermes_android/core/screens/bot_profile_forms.dart'
    show BotFace;
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:shared_preferences/shared_preferences.dart';

BotRosterProfile _profile(
  String name, {
  String description = '',
  String model = '',
  String? canonical,
  String? worker,
  List<BotRosterSession> sessions = const [],
  Map<String, dynamic> aresMeta = const {},
}) => BotRosterProfile(
  name: name,
  path: '/p/$name',
  isDefault: false,
  description: description,
  model: model,
  canonicalSessionId: canonical,
  workerSessionId: worker,
  sessions: sessions,
  aresMeta: aresMeta,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('prefs', () {
    test('key format', () {
      expect(botPantheonPrefsKey('x'), 'ares.pantheon.x');
    });

    Future<Map<String, PantheonLook>> read(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      final prefs = await SharedPreferences.getInstance();
      return readLocalPantheonLooks(prefs, 'conn-1');
    }

    test('absent, valid multi, damaged, non-map, unknown god/tone', () async {
      expect(await read({}), isEmpty);
      final valid = await read({
        'ares.pantheon.conn-1': jsonEncode({
          'a': {'avatar': 'pantheon:athena', 'tone': 'mono'},
          'b': {'avatar': 'pantheon:thor'},
          'c': {'avatar': 'pantheon:zeus', 'tone': 'neon'},
        }),
      });
      expect(valid.keys, containsAll(['a', 'c']));
      expect(valid.containsKey('b'), isFalse, reason: 'unknown god dropped');
      expect(valid['a']!.tone, 'mono');
      expect(valid['c']!.tone, pantheonToneTheme, reason: 'tone fallback');
      expect(() => valid['x'] = valid['a']!, throwsUnsupportedError);
      expect(await read({'ares.pantheon.conn-1': '{bad'}), isEmpty);
      expect(await read({'ares.pantheon.conn-1': '["a"]'}), isEmpty);
      expect(await read({'ares.pantheon.conn-1': '"a"'}), isEmpty);
    });
  });

  group('botPantheonLook precedence', () {
    test('meta > local > default; unknown meta falls to local', () {
      final local = {'a': const PantheonLook(god: 'athena')};
      expect(
        botPantheonLook(
          _profile('a', aresMeta: {'avatar': 'pantheon:zeus'}),
          local,
        ).god,
        'zeus',
      );
      expect(botPantheonLook(_profile('a'), local).god, 'athena');
      expect(
        botPantheonLook(
          _profile('a', aresMeta: {'avatar': 'pantheon:thor'}),
          local,
        ).god,
        'athena',
      );
      expect(
        botPantheonLook(_profile('other'), local).god,
        isNot('athena'),
        reason: 'local for another name ignored',
      );
    });
  });

  group('botShowsPicture', () {
    final bytes = Uint8List.fromList([4, 5, 6]);
    test('null/no-sha/wrong-type/same/different', () {
      expect(botShowsPicture(_profile('a'), null), isFalse);
      expect(botShowsPicture(_profile('a'), bytes), isTrue);
      expect(
        botShowsPicture(_profile('a', aresMeta: {'asset_sha': 7}), bytes),
        isTrue,
      );
      expect(
        botShowsPicture(
          _profile(
            'a',
            aresMeta: {'asset_sha': sha256.convert(bytes).toString()},
          ),
          bytes,
        ),
        isFalse,
      );
      expect(
        botShowsPicture(_profile('a', aresMeta: {'asset_sha': 'x'}), bytes),
        isTrue,
      );
    });
  });

  group('botActivityOf', () {
    test('canonical, worker AND sessions ids all consulted', () {
      final board = AgentActivityBoard();
      board.setLiveSessions({'sess-1': AgentActivity.working});
      final bot = _profile(
        'a',
        canonical: 'canon',
        worker: 'work',
        sessions: const [BotRosterSession(id: 'sess-1')],
      );
      expect(botActivityOf(bot, board: board), AgentActivity.working);
      board.setLiveSessions({'work': AgentActivity.waiting});
      expect(botActivityOf(bot, board: board), AgentActivity.waiting);
      board.setLiveSessions({'canon': AgentActivity.working});
      expect(botActivityOf(bot, board: board), AgentActivity.working);
    });
  });

  group('botAgentLine', () {
    String line(String description, String model) => botAgentLine(
      _profile('a', description: description, model: model),
      noModelLabel: 'no model',
    );
    test('role boundary 28/29, trim first, joins, fallbacks', () {
      expect(line('r' * 28, 'm1'), '${'r' * 28} · m1');
      expect(line('r' * 29, 'm1'), 'm1');
      expect(line('  ${'r' * 28}  ', 'm1'), '${'r' * 28} · m1');
      expect(line('helper', ''), 'helper · no model');
      expect(line('r' * 29, ''), 'no model');
      expect(line('', 'm1'), 'm1');
      expect(line('   ', ''), 'no model');
    });
  });

  group('buildBotFace', () {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );

    Future<void> pump(WidgetTester tester, Widget face) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Center(child: face)),
        ),
      );
      await tester.pump();
    }

    testWidgets('picture wins: halo + BotFace circle with faceKey', (
      tester,
    ) async {
      final board = AgentActivityBoard();
      await pump(
        tester,
        buildBotFace(
          _profile('a'),
          48,
          picture: png,
          faceKey: const ValueKey('face-a'),
          activityBoard: board,
          activityOverride: AgentActivity.working,
        ),
      );
      expect(find.byType(AgentActivityHalo), findsOneWidget);
      final face = tester.widget<BotFace>(find.byType(BotFace));
      expect(face.key, const ValueKey('face-a'));
      expect(face.shape, 'circle');
      expect(face.name, 'a');
      expect(face.size, 48);
      expect(face.image, png);
      expect(find.byType(PantheonMedallion), findsNothing);
      final halo = tester.widget<AgentActivityHalo>(
        find.byType(AgentActivityHalo),
      );
      expect(halo.activity, AgentActivity.working);
    });

    testWidgets('no picture / own-copy hash: medallion with faceKey', (
      tester,
    ) async {
      final board = AgentActivityBoard();
      await pump(
        tester,
        buildBotFace(
          _profile(
            'a',
            aresMeta: {'asset_sha': sha256.convert(png).toString()},
          ),
          40,
          picture: png,
          faceKey: const ValueKey('face-a'),
          activityBoard: board,
        ),
      );
      expect(find.byType(BotFace), findsNothing);
      final medallion = tester.widget<PantheonMedallion>(
        find.byType(PantheonMedallion),
      );
      expect(medallion.key, const ValueKey('face-a'));
      expect(medallion.size, 40);
    });

    testWidgets('local look and unknown god fallback to first god', (
      tester,
    ) async {
      final board = AgentActivityBoard();
      await pump(
        tester,
        buildBotFace(
          _profile('a'),
          40,
          localPantheon: {'a': const PantheonLook(god: 'athena', tone: 'mono')},
          activityBoard: board,
        ),
      );
      var medallion = tester.widget<PantheonMedallion>(
        find.byType(PantheonMedallion),
      );
      expect(medallion.god.id, 'athena');
      expect(medallion.tone, 'mono');
      await pump(
        tester,
        buildBotFace(
          _profile('a'),
          40,
          localPantheon: {'a': const PantheonLook(god: 'thor')},
          activityBoard: board,
        ),
      );
      medallion = tester.widget<PantheonMedallion>(
        find.byType(PantheonMedallion),
      );
      expect(medallion.god.id, pantheonGods.first.id);
    });

    testWidgets('board change rebuilds activity (ListenableBuilder)', (
      tester,
    ) async {
      final board = AgentActivityBoard();
      await pump(
        tester,
        buildBotFace(_profile('a', canonical: 's-a'), 40, activityBoard: board),
      );
      expect(
        tester
            .widget<PantheonMedallion>(find.byType(PantheonMedallion))
            .activity,
        AgentActivity.idle,
      );
      board.setLiveSessions({'s-a': AgentActivity.working});
      await tester.pump();
      expect(
        tester
            .widget<PantheonMedallion>(find.byType(PantheonMedallion))
            .activity,
        AgentActivity.working,
      );
    });
  });
}
