// Integrate14 survivor tests (tests only, no lib change): mention
// dormant pin, pantheon picker publish/close/field, roster rune cap
// boundaries, face prefs throw + botAgentLine edges. Each case is a
// mutant killer for a branch earlier suites left alive.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/bot_face_builder.dart';
import 'package:hermes_android/core/bots/pantheon.dart';
import 'package:hermes_android/core/bots/pantheon_picker.dart';
import 'package:hermes_android/core/composer/mention_mode.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mention dormant pin', () {
    test('no lib file outside mention_mode imports it or names the key', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.endsWith('core/composer/mention_mode.dart')) {
          continue;
        }
        final text = entity.readAsStringSync();
        if (text.contains('mention_mode.dart') &&
            RegExp(
              r"^\s*(import|export)\s+'[^']*mention_mode\.dart'",
            ).hasMatch(text)) {
          offenders.add('${entity.path}: imports mention_mode');
        }
        if (text.contains('mention_dispatch_mode')) {
          offenders.add('${entity.path}: preference literal');
        }
        if (text.contains('planMentionSend') ||
            text.contains('MentionDispatchMode')) {
          offenders.add('${entity.path}: dispatch token');
        }
      }
      expect(offenders, isEmpty);
    });

    test('fromStorage case/space/underscore variants fail closed', () {
      for (final value in [
        'Dispatch',
        'DISPATCH',
        ' dispatch',
        'dispatch ',
        ' ask-first ',
        'Ask-First',
        'ask_first',
        'ask first',
        'annotate\n',
        'insert_only',
        'insert only',
      ]) {
        expect(
          MentionDispatchMode.fromStorage(value),
          MentionDispatchMode.insertOnly,
          reason: value,
        );
      }
      // Exact literals still parse (round-trip is not fail-closed).
      expect(
        MentionDispatchMode.fromStorage('dispatch'),
        MentionDispatchMode.dispatch,
      );
    });

    test('mentionedTargets and dispatchTargets are unmodifiable', () {
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: '@zaki halo',
        roster: {
          'profiles': [
            {'name': 'zaki'},
          ],
        },
      );
      expect(plan.mentionedTargets, ['zaki']);
      expect(() => plan.mentionedTargets.add('x'), throwsUnsupportedError);
      expect(() => plan.mentionedTargets[0] = 'x', throwsUnsupportedError);
      expect(() => plan.dispatchTargets.add('x'), throwsUnsupportedError);
    });
  });

  group('pantheon picker', () {
    Future<void> open(
      WidgetTester tester,
      void Function(PantheonChoice?) onResult, {
      bool publish = true,
    }) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: nextGenTheme(Brightness.light, NextGenLook.instance),
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  onResult(
                    await showPantheonPicker(
                      context,
                      name: 'zaki',
                      title: 'helper',
                      initial: PantheonLook(god: pantheonGods.first.id),
                      publish: publish,
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('publish toggle off is returned on save', (tester) async {
      PantheonChoice? result;
      await open(tester, (r) => result = r);
      final toggle = find.byKey(const ValueKey('pantheon-publish'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('pantheon-save')));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.publish, isFalse);
      expect(result!.look.god, pantheonGods.first.id);
    });

    testWidgets('publish initial false toggles back on', (tester) async {
      PantheonChoice? result;
      await open(tester, (r) => result = r, publish: false);
      final toggle = find.byKey(const ValueKey('pantheon-publish'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('pantheon-save')));
      await tester.pumpAndSettle();
      expect(result!.publish, isTrue);
    });

    testWidgets('close button returns null, nothing saved', (tester) async {
      var completed = false;
      PantheonChoice? result = (look: PantheonLook(god: 'x'), publish: true);
      await open(tester, (r) {
        result = r;
        completed = true;
      });
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
      expect(result, isNull);
    });

    testWidgets('field tone tap preserves god, god tap preserves tone', (
      tester,
    ) async {
      PantheonLook? changed;
      final first = pantheonGods.first;
      await tester.pumpWidget(
        MaterialApp(
          theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
          home: Scaffold(
            body: SingleChildScrollView(
              child: PantheonField(
                look: PantheonLook(god: first.id, tone: 'mono'),
                onChanged: (look) => changed = look,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final themeTone = find.byKey(
        const ValueKey('pantheon-tone-$pantheonToneTheme'),
      );
      await tester.ensureVisible(themeTone);
      await tester.tap(themeTone);
      await tester.pump();
      expect(changed?.god, first.id);
      expect(changed?.tone, pantheonToneTheme);
      final second = pantheonGods[1];
      final godTile = find.byKey(ValueKey('pantheon-god-${second.id}'));
      await tester.ensureVisible(godTile);
      await tester.tap(godTile);
      await tester.pump();
      expect(changed?.god, second.id);
      expect(changed?.tone, 'mono', reason: 'field look tone, not tap state');
    });
  });

  group('roster rune cap boundaries', () {
    BotRosterSession session(String title) =>
        BotRosterSession.tryFromJson({'id': 's1', 'title': title})!;

    test('astral char at the cap boundary is kept whole', () {
      // 199 ascii + 1 astral emoji = 200 runes exactly at cap.
      final atCap = session('${'a' * 199}😀${'b' * 50}');
      expect(atCap.title.runes, hasLength(200));
      expect(atCap.title.endsWith('😀'), isTrue);
      // 200 ascii then emoji: emoji is rune 201, dropped whole.
      final pastCap = session('${'a' * 200}😀');
      expect(pastCap.title, 'a' * 200);
      // All-astral over cap: exactly cap runes, no split surrogate.
      final astral = session('😀' * 250);
      expect(astral.title.runes, hasLength(200));
      expect(astral.title.length, 400);
    });

    test('cap counts codepoints, combining marks count separately', () {
      // e + combining acute = 2 runes per grapheme.
      final s = session('e\u0301' * 150);
      expect(s.title.runes, hasLength(200));
    });

    test('trim spaces do not eat the cap budget', () {
      final s = session('\u00a0\u3000 ${'a' * 200} \u3000\u00a0');
      expect(s.title, 'a' * 200);
      final onlySpaces = session('\u00a0\u3000\ufeff');
      expect(onlySpaces.title, isEmpty);
    });

    test('preview cap 500 astral boundary', () {
      final s = BotRosterSession.tryFromJson({
        'id': 's1',
        'preview': '${'a' * 499}😀extra',
      })!;
      expect(s.preview.runes, hasLength(500));
      expect(s.preview.endsWith('😀'), isTrue);
    });
  });

  group('face prefs + botAgentLine', () {
    test('wrong-typed stored pref throws instead of reading empty', () async {
      SharedPreferences.setMockInitialValues({'ares.pantheon.conn-1': 42});
      final prefs = await SharedPreferences.getInstance();
      expect(
        () => readLocalPantheonLooks(prefs, 'conn-1'),
        throwsA(isA<TypeError>()),
      );
    });

    BotRosterProfile profile(String description, String model) =>
        BotRosterProfile(
          name: 'a',
          path: '/p/a',
          isDefault: false,
          description: description,
          model: model,
        );

    test('botAgentLine role cap counts code units (emoji boundary)', () {
      // 14 astral emoji = 28 code units: kept. 15 = 30: dropped.
      expect(
        botAgentLine(profile('😀' * 14, 'm1'), noModelLabel: 'none'),
        '${'😀' * 14} · m1',
      );
      expect(
        botAgentLine(profile('😀' * 15, 'm1'), noModelLabel: 'none'),
        'm1',
      );
    });

    test('botAgentLine whitespace model is kept verbatim, not fallback', () {
      expect(
        botAgentLine(profile('helper', ' '), noModelLabel: 'none'),
        'helper ·  ',
      );
      expect(botAgentLine(profile('', ' '), noModelLabel: 'none'), ' ');
    });
  });
}
