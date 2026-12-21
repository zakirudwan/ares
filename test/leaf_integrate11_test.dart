// Integrate11 dormant leaves (Ares v5.5.2 verbatim + header, no
// callers wired): the adopted set below must stay unimported from
// lib outside itself. Cluster tests live in their own files
// (pantheon_test, room_medallion_geometry_test, ...); this file
// pins dormancy and the additive prerequisites.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';

import 'support/dormant_import_scan.dart';

void main() {
  group('dormant: no importer outside the adopted set', () {
    test('lib imports of adopted leaves stay inside the adopted set', () {
      const adopted = {
        'lib/core/bots/pantheon.dart',
        'lib/core/bots/bot_face_builder.dart',
        'lib/core/bots/pantheon_picker.dart',
        'lib/core/bots/mention_directory.dart',
        'lib/core/bots/room_medallion.dart',
        'lib/nextgen/ui/markdown_prose.dart',
        'lib/nextgen/ui/sidebar_shortcuts_ui.dart',
        'lib/nextgen/data/shared_chat_bridge.dart',
        'lib/nextgen/data/shared_chat_bridge_strings.dart',
        'lib/core/services/server_maintenance_payload.dart',
        'lib/core/services/server_maintenance_release.dart',
      };
      final offenders = dormantImportOffenders(
        adopted: adopted,
        leafBasenames: adopted.map((p) => p.split('/').last).toSet(),
      );
      expect(offenders, <String>[]);
      for (final path in adopted) {
        expect(File(path).existsSync(), isTrue, reason: path);
        expect(
          File(path).readAsLinesSync().first,
          startsWith('// Dormant leaf ported from Ares v5.5.2'),
          reason: path,
        );
      }
    });
  });

  group('BotRosterProfile additive fields (Pantheon prerequisite)', () {
    test('fromJson parses sessions deduped, aresMeta and revisions', () {
      final profile = BotRosterProfile.fromJson({
        'name': 'agent-1',
        'path': '/home/bots/agent-1',
        'canonical_session': {'id': 's1', 'preview': '[SILENT]'},
        'last_session': {
          'id': 's2',
          'preview': 'hello',
          'title': '',
          'last_active': 10,
        },
        'worker_session': {'id': 's3'},
        'sessions': [
          {'id': 's2', 'title': 'From list', 'last_active': 5},
          {'id': 's2', 'preview': 'dup'},
          {'id': '  '},
          'junk',
        ],
        'ui_meta': {
          'hermes-bots': {'title': 'One'},
          'ares': {'avatar': 'pantheon:zeus', 'tone': 'theme'},
        },
        'ui_meta_revisions': {'hermes-bots': 3, 'ares': 7},
      });
      expect(profile.sessions.map((s) => s.id), ['s2', 's3', 's1']);
      final s2 = profile.sessions.first;
      expect(s2.title, 'From list');
      expect(s2.preview, 'dup', reason: 'dedup: first nonempty preview wins');
      expect(s2.lastActive, 10, reason: 'dedup keeps newest lastActive');
      expect(profile.sessions.last.isCanonical, isTrue);
      expect(profile.sessions[1].isWorker, isTrue);
      expect(profile.aresMeta['avatar'], 'pantheon:zeus');
      expect(profile.aresRevision, 7);
      expect(profile.lookRevision, 3);
      // Fork SILENT gate untouched: canonical [SILENT] preview is
      // machinery, never the activity preview.
      expect(profile.activityPreview, 'hello');
    });

    test('absent ui_meta/sessions keep dormant defaults', () {
      final profile = BotRosterProfile.fromJson({
        'name': 'agent-2',
        'ui_meta_revisions': {'ares': -1},
      });
      expect(profile.sessions, isEmpty);
      expect(profile.aresMeta, isEmpty);
      expect(profile.aresRevision, 0, reason: 'upstream switch default');
      final noRevisions = BotRosterProfile.fromJson({'name': 'agent-3'});
      expect(noRevisions.aresRevision, isNull);
    });

    test('withLook carries new fields, withAresMeta swaps only ares', () {
      final base = BotRosterProfile.fromJson({
        'name': 'agent-1',
        'sessions': [
          {'id': 's1'},
        ],
        'ui_meta': {
          'ares': {'tone': 'mono'},
        },
        'ui_meta_revisions': {'ares': 2},
      });
      final looked = base.withLook({'title': 'New'});
      expect(looked.sessions, base.sessions);
      expect(looked.aresMeta, base.aresMeta);
      expect(looked.aresRevision, 2);
      final aresed = base.withAresMeta({'tone': 'theme'});
      expect(aresed.aresMeta['tone'], 'theme');
      expect(aresed.sessions, base.sessions);
      expect(aresed.look, base.look);
      expect(aresed.aresRevision, 2);
      expect(() => aresed.aresMeta['x'] = 1, throwsUnsupportedError);
    });

    test('BotRosterSession displayTitle fallbacks', () {
      expect(const BotRosterSession(id: 's', title: ' T ').displayTitle, 'T');
      expect(const BotRosterSession(id: 's', preview: ' P ').displayTitle, 'P');
      expect(const BotRosterSession(id: 's').displayTitle, 's');
      expect(BotRosterSession.tryFromJson({'session_id': ' x '})?.id, 'x');
      expect(BotRosterSession.tryFromJson({'id': ''}), isNull);
      expect(BotRosterSession.tryFromJson('junk'), isNull);
    });

    test('malformed session fields degrade, never throw the roster', () {
      // Wrong-typed title/preview/last_active (security deviation from
      // the verbatim casts): each becomes empty/0, session survives.
      final session = BotRosterSession.tryFromJson({
        'id': 's1',
        'title': 42,
        'preview': ['x'],
        'last_active': 'yesterday',
      });
      expect(session, isNotNull);
      expect(session!.title, '');
      expect(session.preview, '');
      expect(session.lastActive, 0);
      expect(
        BotRosterSession.tryFromJson({
          'id': 's2',
          'title': true,
          'preview': {'a': 1},
          'last_active': double.nan,
        })!.lastActive,
        0,
      );

      // Whole roster: malformed canonical/last/worker/sessions entries
      // must not throw away the profile or its good sessions.
      final profile = BotRosterProfile.fromJson({
        'name': 'agent-1',
        'canonical_session': {
          'id': 7,
          'resolved_id': 'canon',
          'title': 1,
          'preview': 2,
          'last_active': 'soon',
        },
        'last_session': {'id': 'last', 'title': [], 'last_active': {}},
        'worker_session': {'id': 'work', 'preview': false},
        'sessions': [
          {'id': 'good', 'title': 'Good', 'last_active': 5},
          {'id': 'bad', 'title': 9, 'preview': 9, 'last_active': 'x'},
          'junk',
          42,
          null,
        ],
      });
      expect(profile.name, 'agent-1');
      expect(profile.canonicalSessionId, 'canon');
      expect(profile.workerSessionId, 'work');
      expect(
        profile.sessions.map((s) => s.id),
        containsAll(['good', 'bad', 'last', 'work', 'canon']),
      );
      final bad = profile.sessions.firstWhere((s) => s.id == 'bad');
      expect(bad.title, '');
      expect(bad.preview, '');
      expect(bad.lastActive, 0);
      expect(profile.lastActive, 0);
    });

    test('title/preview and sessions list are capped', () {
      final session = BotRosterSession.tryFromJson({
        'id': 's1',
        'title': 't' * 1000,
        'preview': 'p' * 5000,
      })!;
      expect(session.title.length, BotRosterSession.maxTitleLength);
      expect(session.preview.length, BotRosterSession.maxPreviewLength);
      expect(BotRosterSession.maxTitleLength, 200);
      expect(BotRosterSession.maxPreviewLength, 500);

      final profile = BotRosterProfile.fromJson({
        'name': 'agent-1',
        'sessions': [
          for (var i = 0; i < 1000; i++) {'id': 's$i'},
        ],
        'canonical_session': {'id': 'canon'},
      });
      // List scan capped at 200; canonical (read separately) still lands.
      expect(
        profile.sessions.length,
        BotRosterSession.maxSessionsPerProfile + 1,
      );
      expect(profile.sessions.last.id, 'canon');
      expect(profile.sessions.map((s) => s.id), isNot(contains('s999')));
    });

    test('malformed profile/roster fields degrade, roster survives', () {
      // Wrong-typed model/provider/description/display_name/
      // skill_count/install_id must degrade, never throw the roster.
      final roster = BotRoster.fromJson({
        'install_id': 42,
        'profiles': [
          {
            'name': 'agent-1',
            'model': 1,
            'provider': ['x'],
            'description': {'a': 1},
            'display_name': 9,
            'displayName': 'Fallback Name',
            'skill_count': double.nan,
            'canonical_session': {'id': '   ', 'resolved_id': ' canon '},
            'worker_session': {'id': '   '},
            'last_session': {
              'id': 'last',
              'preview': 'p' * 5000,
              'last_active': 10,
            },
          },
          {
            'name': 'agent-2',
            'model': 'm',
            'provider': 'p',
            'description': 'd',
            'display_name': 'Two',
            'skill_count': double.infinity,
            'canonical_session': {'id': ' canon2 '},
            'worker_session': {'id': ' work2 '},
          },
          {'name': 'agent-3', 'skill_count': 'many'},
        ],
      });
      expect(roster.installId, isNull);
      expect(roster.profiles.map((p) => p.name), [
        'agent-1',
        'agent-2',
        'agent-3',
      ]);
      final bad = roster.profiles[0];
      expect(bad.model, '');
      expect(bad.provider, '');
      expect(bad.description, '');
      expect(bad.displayName, 'Fallback Name');
      expect(bad.skillCount, 0, reason: 'NaN skill_count degrades to 0');
      // Canonical/worker ids: trimmed, blank is absent, alias falls
      // through a blank id.
      expect(bad.canonicalSessionId, 'canon');
      expect(bad.workerSessionId, isNull);
      // Roster-level previews capped at 500 like session previews.
      expect(bad.lastSessionPreview!.length, 500);
      expect(bad.activityPreview!.length, 500);
      final good = roster.profiles[1];
      expect(good.model, 'm');
      expect(good.displayName, 'Two');
      expect(good.skillCount, 0, reason: 'infinite skill_count degrades');
      expect(good.canonicalSessionId, 'canon2');
      expect(good.workerSessionId, 'work2');
      expect(roster.profiles[2].skillCount, 0);
      // A string install_id still lands verbatim.
      expect(
        BotRoster.fromJson({'install_id': 'inst-1', 'profiles': []}).installId,
        'inst-1',
      );
    });
  });
}
