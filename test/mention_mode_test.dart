// @mention mode + roster names: dispatch is a pending user decision, so
// every mode must plan insert-only with zero dispatch targets. These tests
// are the mutant killers for that guarantee: flipping the default, parsing
// a stored dispatch value as effective, annotating the outgoing text, or
// returning dispatch targets must turn this file red.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/agent_mentions.dart';
import 'package:hermes_android/core/composer/mention_mode.dart';
import 'package:hermes_android/core/composer/user_question.dart';
import 'package:hermes_android/nextgen/data/silent_reply.dart';

Map<String, dynamic> _roster() => {
  'profiles': [
    {'name': 'default'},
    {'name': 'zaki'},
    {'name': 'zeta', 'remoteSource': true},
    {'name': 'remote-one', 'connectionId': 'c1'},
    {'name': 'bad name'},
  ],
};

void main() {
  group('MentionDispatchMode storage', () {
    test('default is insert-only', () {
      expect(MentionDispatchMode.defaultMode, MentionDispatchMode.insertOnly);
      expect(MentionDispatchMode.insertOnly.isWired, isTrue);
    });

    test('storage literals and key are pinned', () {
      expect(MentionDispatchMode.preferenceKey, 'mention_dispatch_mode');
      expect(MentionDispatchMode.insertOnly.storageValue, 'insert-only');
      expect(MentionDispatchMode.annotate.storageValue, 'annotate');
      expect(MentionDispatchMode.dispatch.storageValue, 'dispatch');
      expect(MentionDispatchMode.askFirst.storageValue, 'ask-first');
    });

    test('stored values round-trip', () {
      for (final mode in MentionDispatchMode.values) {
        expect(MentionDispatchMode.fromStorage(mode.storageValue), mode);
      }
    });

    test('unknown or missing stored values fail closed to insert-only', () {
      for (final value in [null, '', 'dispatch-now', 'INSERT-ONLY', '1']) {
        expect(
          MentionDispatchMode.fromStorage(value),
          MentionDispatchMode.insertOnly,
          reason: '$value',
        );
      }
    });

    test('non-default modes are not wired and fall back to insert-only', () {
      for (final mode in MentionDispatchMode.values) {
        if (mode == MentionDispatchMode.insertOnly) continue;
        expect(mode.isWired, isFalse, reason: mode.storageValue);
        expect(mode.effective, MentionDispatchMode.insertOnly);
      }
    });
  });

  group('planMentionSend never dispatches', () {
    test('every mode leaves text unchanged with zero dispatch targets', () {
      const text = '@zaki tolong cek build';
      for (final mode in MentionDispatchMode.values) {
        final plan = planMentionSend(mode: mode, text: text, roster: _roster());
        expect(plan.outgoingText, text, reason: mode.storageValue);
        expect(plan.dispatchTargets, isEmpty, reason: mode.storageValue);
        expect(plan.effectiveMode, MentionDispatchMode.insertOnly);
        expect(plan.mentionedTargets, ['zaki']);
        expect(
          plan.heldForUserDecision,
          mode != MentionDispatchMode.insertOnly,
        );
      }
    });

    test('no annotation marker is appended in annotate mode', () {
      final plan = planMentionSend(
        mode: MentionDispatchMode.annotate,
        text: '@zaki halo',
        roster: _roster(),
      );
      expect(plan.outgoingText, '@zaki halo');
      expect(plan.outgoingText, isNot(contains('message_agent')));
    });

    test('remote, foreign, email, and code mentions resolve to nothing', () {
      for (final text in [
        '@zeta halo',
        '@remote-one halo',
        'mail me at zaki@example.com',
        '`@zaki` in code',
        '```\n@zaki\n```',
      ]) {
        final plan = planMentionSend(
          mode: MentionDispatchMode.dispatch,
          text: text,
          roster: _roster(),
        );
        expect(plan.mentionedTargets, isEmpty, reason: text);
        expect(plan.dispatchTargets, isEmpty, reason: text);
      }
    });

    test('active profile is not a target and duplicates resolve once', () {
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: '@zaki @zaki @hermes',
        roster: _roster(),
        activeProfile: 'zaki',
      );
      expect(plan.mentionedTargets, ['default']);
    });

    test('malformed roster resolves empty and never blocks the send', () {
      for (final roster in [
        <String, dynamic>{},
        {'profiles': 'nope'},
        {
          'profiles': [42, null],
        },
      ]) {
        final plan = planMentionSend(
          mode: MentionDispatchMode.dispatch,
          text: '@zaki halo',
          roster: roster,
        );
        expect(plan.mentionedTargets, isEmpty);
        expect(plan.outgoingText, '@zaki halo');
      }
    });
  });

  group('mentionNamesFromRoster', () {
    test('local valid names only, default shown as hermes', () {
      expect(mentionNamesFromRoster(_roster()), ['hermes', 'zaki']);
    });

    test('real hermes profile keeps default as default', () {
      expect(
        mentionNamesFromRoster({
          'profiles': [
            {'name': 'default'},
            {'name': 'hermes'},
          ],
        }),
        ['default', 'hermes'],
      );
    });

    test('case-insensitive duplicates are ambiguous and dropped', () {
      expect(
        mentionNamesFromRoster({
          'profiles': [
            {'name': 'Zaki'},
            {'name': 'zaki'},
            {'name': 'zeta'},
          ],
        }),
        ['zeta'],
      );
    });

    test('malformed payload yields no names', () {
      expect(mentionNamesFromRoster({}), isEmpty);
      expect(mentionNamesFromRoster({'profiles': 7}), isEmpty);
    });
  });

  group('Indonesian classifier additions', () {
    test('reader asks in Indonesian count', () {
      for (final text in [
        'Bagaimana menurutmu?',
        'Apakah kamu setuju?',
        'Tolong kabari saya kalau sudah selesai.',
        'Perlu keputusanmu untuk lanjut.',
        'Mohon konfirmasi jadwalnya.',
        'Setuju?',
        'Bisa tolong cek log-nya?',
        'Pilih A atau B.',
        'Silakan pilih opsi A.',
        'Pilih salah satunya ya.',
        'Silakan konfirmasi jadwal ini.',
        'Bagaimana kalau kita pakai opsi A?',
        'Apa yang harus saya lakukan selanjutnya?',
        'Apakah jadwal ini cocok untukmu?',
        'Yang mana yang dipilih Budi, tolong konfirmasi?',
        'Yang mana yang dipilih Budi dan tolong konfirmasi?',
        'Pilih opsi A atau B.',
      ]) {
        expect(messageAsksTheUser(text), isTrue, reason: text);
      }
    });

    test('third-person and status Indonesian stays silent', () {
      for (final text in [
        'Apakah server sudah jalan?',
        'Apakah mau dia lanjut?',
        'Menunggu konfirmasi dari sistem.',
        'Tidak perlu tindakan dari kamu.',
        'Keputusanmu sudah final.',
        '@zaki bisa tolong cek log-nya?',
        'Apa status server?',
        'Bagaimana cara deploy-nya?',
        'Sudah dipilih yang mana oleh tim?',
        'Yang mana yang dipilih Budi?',
        'Tolong konfirmasinya sudah masuk.',
        'Konfirmasi dari Budi sudah masuk.',
        'Kemarin dia pilih opsi A.',
        'Sudah pilih opsi B.',
      ]) {
        expect(messageAsksTheUser(text), isFalse, reason: text);
      }
    });
  });

  group('resolver hardening', () {
    test('sentence punctuation does not break a mention', () {
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: 'halo @zaki.',
        roster: _roster(),
      );
      expect(plan.mentionedTargets, ['zaki']);
    });

    test('fan-out is capped at four resolved mentions', () {
      final roster = {
        'profiles': [
          for (var i = 0; i < 10; i++) {'name': 'agent$i'},
        ],
      };
      final text = [for (var i = 0; i < 10; i++) '@agent$i'].join(' ');
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: text,
        roster: roster,
      );
      expect(plan.mentionedTargets, hasLength(maxResolvedMentions));
      expect(plan.dispatchTargets, isEmpty);
    });

    test('string remoteSource is not local provenance', () {
      expect(
        mentionNamesFromRoster({
          'profiles': [
            {'name': 'zaki', 'remoteSource': 'true'},
            {'name': 'zeta', 'remoteSource': false},
          ],
        }),
        ['zeta'],
      );
    });

    test('self-mention excluded case-insensitively and via alias', () {
      for (final active in ['ZAKI', 'hermes']) {
        final plan = planMentionSend(
          mode: MentionDispatchMode.dispatch,
          text: active == 'hermes' ? '@hermes halo' : '@zaki halo',
          roster: _roster(),
          activeProfile: active,
        );
        expect(plan.mentionedTargets, isEmpty, reason: active);
      }
    });

    test('roster names are capped', () {
      final names = mentionNamesFromRoster({
        'profiles': [
          for (var i = 0; i < 400; i++) {'name': 'agent$i'},
        ],
      });
      expect(names, hasLength(maxMentionRosterNames));
    });
  });

  group('SILENT padding', () {
    test('whitespace-padded token stays silent', () {
      final padded = '[SILENT]${'\n' * 80}';
      expect(ngIsSilentText(padded), isTrue);
      expect(ngIsSilentStreamingText(padded, open: false), isTrue);
      expect(ngIsSilentText('[SILENT] done'), isFalse);
    });
  });

  group('reviewer fixes', () {
    test('underscore handle resolves whole, not a prefix profile', () {
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: '@my_agent halo',
        roster: {
          'profiles': [
            {'name': 'my'},
            {'name': 'my_agent'},
          ],
        },
      );
      expect(plan.mentionedTargets, ['my_agent']);
    });

    test('alias case variants stay consistent picker vs resolver', () {
      final roster = {
        'profiles': [
          {'name': 'default'},
          {'name': 'Default'},
        ],
      };
      expect(mentionNamesFromRoster(roster), isEmpty);
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: '@hermes halo',
        roster: roster,
      );
      expect(plan.mentionedTargets, isEmpty);
    });

    test('oversized roster fails closed', () {
      final roster = {
        'profiles': [
          for (var i = 0; i < 2000; i++) {'name': 'agent$i'},
        ],
      };
      expect(mentionNamesFromRoster(roster), isEmpty);
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: '@agent1 halo',
        roster: roster,
      );
      expect(plan.mentionedTargets, isEmpty);
    });

    test('locale_config matches shipped catalogues', () {
      final xml = File(
        'android/app/src/main/res/xml/locale_config.xml',
      ).readAsStringSync();
      final locales = RegExp(
        r'android:name="([^"]+)"',
      ).allMatches(xml).map((m) => m.group(1)).toSet();
      expect(locales, {
        'en',
        'ja',
        'zh-Hans',
        'ko',
        'es',
        'fr',
        'de',
        'pt-BR',
        'ru',
        'ar',
        'pt',
        'uk',
        'zh',
        'zh-Hant',
        'pl',
      });
    });
  });

  group('re-review fixes', () {
    test('slash is not part of a mention handle', () {
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: '@zaki/foo halo',
        roster: _roster(),
      );
      expect(plan.mentionedTargets, ['zaki']);
    });

    test('self alias exclusion is case-insensitive', () {
      final plan = planMentionSend(
        mode: MentionDispatchMode.dispatch,
        text: '@hermes halo',
        roster: {
          'profiles': [
            {'name': 'Default'},
          ],
        },
        activeProfile: 'hermes',
      );
      expect(plan.mentionedTargets, isEmpty);
    });
  });
}
