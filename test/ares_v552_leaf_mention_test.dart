// Contract coverage for the dormant Ares v5.5.2 mention leaf modules
// adopted without callers (batch D): the markdown @handle syntax/builder
// and the @session: mention candidates. The wire group is ported from
// upstream composer_session_mentions_test, adapted to the fork-local
// AgentSessionMentionSource record; the composer menu/chip integration
// group is not ported because this batch wires no picker, markdown prose,
// or send path. Deferred siblings agent_mention_text, agent_mention_popup,
// mention_directory and room_agent_mentions are not imported here.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/inline_refs.dart';
import 'package:hermes_android/core/composer/session_mentions.dart';
import 'package:hermes_android/core/models/session.dart';
import 'package:hermes_android/core/widgets/agent_mention_syntax.dart';

import 'support/dormant_import_scan.dart';

Session _session(
  String id,
  String title, {
  String preview = '',
  bool isLocalDraft = false,
  String source = 'gui',
  int messageCount = 2,
}) => Session(
  id: id,
  title: title,
  model: 'claude-sonnet',
  source: source,
  messageCount: messageCount,
  isActive: false,
  preview: preview,
  startedAt: 1700000000,
  isLocalDraft: isLocalDraft,
);

Widget _markdown(String data, List<String> taps) => MaterialApp(
  home: Scaffold(
    body: MarkdownBody(
      data: data,
      inlineSyntaxes: [AgentMentionSyntax((handle) => handle == 'researcher')],
      builders: {'agentmention': AgentMentionBuilder(taps.add)},
    ),
  ),
);

void main() {
  group('wire-shape parity for @session: mentions (ported upstream)', () {
    test(
      'serialises current and cross-agent sessions as Desktop @session:`<profile>/<id>`',
      () {
        const current = SessionMentionCandidate(
          id: '20260101_abc123',
          profile: '',
          title: 'Release plan',
        );
        expect(current.wireValue, 'default/20260101_abc123');
        expect(current.serializedRef, '@session:`default/20260101_abc123`');

        const crossAgent = SessionMentionCandidate(
          id: '20260102_def456',
          profile: 'research',
          title: 'Benchmarks',
          agentLabel: 'Researcher',
        );
        expect(crossAgent.wireValue, 'research/20260102_def456');
        expect(crossAgent.serializedRef, '@session:`research/20260102_def456`');

        final parsed = parseSessionRefValue(crossAgent.wireValue);
        expect(parsed.profile, 'research');
        expect(parsed.sessionId, '20260102_def456');
      },
    );

    test(
      'collects current + already-loaded cross-agent sessions, skips drafts and duplicates',
      () {
        final candidates = collectSessionMentionCandidates(
          currentSessions: [
            _session('s1', 'Deploy checklist'),
            _session('draft-1', 'Unsaved', isLocalDraft: true),
            _session('cron-empty', '', source: 'cron', messageCount: 0),
          ],
          currentProfile: null,
          agentSessions: const [
            // Duplicate of s1 under default profile -> deduplicated.
            (
              profileName: 'default',
              displayName: 'Hermes',
              sessionId: 's1',
              title: 'Deploy checklist',
              preview: '',
            ),
            // Cross-agent session the caller already holds.
            (
              profileName: 'research',
              displayName: 'Researcher',
              sessionId: 'r1',
              title: 'Architecture notes',
              preview: '',
            ),
          ],
        );

        expect(candidates.map((c) => c.wireValue).toList(), [
          'default/s1',
          'research/r1',
        ]);
        expect(candidates[0].agentLabel, isNull);
        expect(candidates[1].agentLabel, 'Researcher');
      },
    );

    test(
      'filters by title (prefix ahead of substring), excludes active chat, resolves label',
      () {
        const all = [
          SessionMentionCandidate(
            id: 'cur',
            profile: 'default',
            title: 'Current chat',
          ),
          SessionMentionCandidate(
            id: 's1',
            profile: 'default',
            title: 'Weekly deploy retrospective',
          ),
          SessionMentionCandidate(
            id: 's2',
            profile: 'default',
            title: 'Deploy checklist',
          ),
          SessionMentionCandidate(
            id: 'r1',
            profile: 'ops',
            title: 'Incident timeline',
            agentLabel: 'Ops',
          ),
        ];

        final hits = filterSessionMentions(
          all,
          'deploy',
          excludeSessionId: 'cur',
          excludeProfile: 'default',
        );
        expect(hits.map((c) => c.id).toList(), ['s2', 's1']);

        final byAgent = filterSessionMentions(
          all,
          'ops',
          excludeSessionId: 'cur',
          excludeProfile: 'default',
        );
        expect(byAgent.map((c) => c.id).toList(), ['r1']);

        expect(
          resolveSessionMentionLabel('default/s2', all),
          'Deploy checklist',
        );
        expect(resolveSessionMentionLabel('ops/r1', all), 'Incident timeline');
        expect(resolveSessionMentionLabel('default/unknown', all), isNull);
      },
    );
  });

  group('agent mention markdown syntax (dormant)', () {
    testWidgets('known handle renders tappable and taps exactly once', (
      tester,
    ) async {
      final taps = <String>[];
      await tester.pumpWidget(_markdown('ping @researcher please', taps));
      final chip = find.byKey(const ValueKey('agent-mention-researcher'));
      expect(chip, findsOneWidget);
      await tester.tap(chip);
      await tester.pump();
      expect(taps, ['researcher']);
    });

    testWidgets('unknown, email, @host and glued handles stay plain', (
      tester,
    ) async {
      final taps = <String>[];
      await tester.pumpWidget(
        _markdown(
          'mail a@researcher.com, ask @stranger, host @researcher@box, '
          'glued x@researcher end',
          taps,
        ),
      );
      expect(
        find.byKey(const ValueKey('agent-mention-researcher')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('agent-mention-stranger')),
        findsNothing,
      );
      expect(taps, isEmpty);
    });

    testWidgets('bracket boundaries still match a known handle', (
      tester,
    ) async {
      final taps = <String>[];
      await tester.pumpWidget(_markdown('(@researcher) [@researcher]', taps));
      expect(
        find.byKey(const ValueKey('agent-mention-researcher')),
        findsNWidgets(2),
      );
    });
  });

  group('resolveSessionMentionLabel fork fix (no cross-profile leak)', () {
    const candidates = [
      SessionMentionCandidate(
        id: 's1',
        profile: 'default',
        title: 'Default title',
      ),
      SessionMentionCandidate(
        id: 's1',
        profile: 'research',
        title: 'Research title',
      ),
      SessionMentionCandidate(id: 's2', profile: '', title: 'Unnamed profile'),
      SessionMentionCandidate(id: 's3', profile: 'ops', title: 'Untitled'),
      SessionMentionCandidate(id: 's4', profile: 'ops', title: '  '),
    ];

    test('bare and exact-profile refs resolve their own title', () {
      // 1: bare id resolves the first same-id candidate.
      expect(resolveSessionMentionLabel('s1', candidates), 'Default title');
      // 2: exact profile picks that profile's same-id title.
      expect(
        resolveSessionMentionLabel('research/s1', candidates),
        'Research title',
      );
      // 3: empty profile segment parses as bare.
      expect(resolveSessionMentionLabel('/s1', candidates), 'Default title');
      // 4: candidate profile '' normalises to 'default'.
      expect(
        resolveSessionMentionLabel('default/s2', candidates),
        'Unnamed profile',
      );
    });

    test('cross-profile, untitled, blank and unknown refs resolve null', () {
      // 5: same id under another profile must not leak its title.
      expect(resolveSessionMentionLabel('ops/s1', candidates), isNull);
      // 6: Untitled / blank titles never resolve, even on exact profile.
      expect(resolveSessionMentionLabel('ops/s3', candidates), isNull);
      expect(resolveSessionMentionLabel('ops/s4', candidates), isNull);
      expect(resolveSessionMentionLabel('default/nope', candidates), isNull);
      expect(resolveSessionMentionLabel('', candidates), isNull);
    });
  });

  group('filterSessionMentions limit fork fix', () {
    const all = [
      SessionMentionCandidate(id: 'a', profile: 'default', title: 'Alpha'),
      SessionMentionCandidate(id: 'b', profile: 'default', title: 'Beta'),
      SessionMentionCandidate(id: 'c', profile: 'default', title: 'Gamma'),
    ];

    test('negative and zero limits clamp to empty instead of throwing', () {
      expect(filterSessionMentions(all, '', limit: -1), isEmpty);
      expect(filterSessionMentions(all, '', limit: -100), isEmpty);
      expect(filterSessionMentions(all, '', limit: 0), isEmpty);
      expect(filterSessionMentions(all, '', limit: 2).length, 2);
    });
  });

  group('query helpers and collect/displayTitle edges', () {
    test('session query, starter and profile normalisation', () {
      expect(isSessionMentionQuery('session:dep'), isTrue);
      expect(isSessionMentionQuery('SESSION:dep'), isTrue);
      expect(isSessionMentionQuery('ses'), isFalse);
      expect(sessionMentionSearchText('session:dep'), 'dep');
      expect(sessionMentionSearchText('dep'), '');
      expect(matchesSessionStarter(''), isTrue);
      expect(matchesSessionStarter('ses'), isTrue);
      expect(matchesSessionStarter('session'), isTrue);
      expect(matchesSessionStarter('session:'), isFalse);
      expect(matchesSessionStarter('other'), isFalse);
      expect(normalizeSessionMentionProfile(null), 'default');
      expect(normalizeSessionMentionProfile('  '), 'default');
      expect(normalizeSessionMentionProfile(' ops '), 'ops');
    });

    test('collect skips blank ids and labels cross-agent rows', () {
      final candidates = collectSessionMentionCandidates(
        currentSessions: [_session('  ', 'Blank id')],
        currentProfile: 'ops',
        agentSessions: const [
          (
            profileName: 'research',
            displayName: '  ',
            sessionId: 'r1',
            title: 'Notes',
            preview: 'p',
          ),
          (
            profileName: 'ops',
            displayName: 'Ops Bot',
            sessionId: 'o1',
            title: 'Same profile',
            preview: '',
          ),
        ],
      );
      expect(candidates.map((c) => c.wireValue).toList(), [
        'research/r1',
        'ops/o1',
      ]);
      // Blank display name falls back to the profile name; same-profile
      // rows carry no agent label.
      expect(candidates[0].agentLabel, 'research');
      expect(candidates[1].agentLabel, isNull);
    });

    test(
      'displayTitle falls back title -> preview -> fallback -> short id',
      () {
        const titled = SessionMentionCandidate(
          id: 'x1',
          profile: 'default',
          title: ' Real ',
        );
        expect(titled.displayTitle(untitledFallback: 'FB'), 'Real');
        const untitled = SessionMentionCandidate(
          id: 'x2',
          profile: 'default',
          title: 'Untitled',
          preview: ' preview text ',
        );
        expect(untitled.displayTitle(untitledFallback: 'FB'), 'preview text');
        const bare = SessionMentionCandidate(
          id: '20260101_abcdef',
          profile: 'default',
          title: '',
        );
        expect(bare.displayTitle(untitledFallback: 'FB'), 'FB');
        expect(bare.displayTitle(untitledFallback: ''), '20260101…');
      },
    );
  });

  group('dormant source scan', () {
    List<File> libFiles() => [
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart')) entity,
    ];

    test('no lib file imports the adopted mention modules', () {
      const adopted = {
        'lib/core/composer/session_mentions.dart',
        'lib/core/widgets/agent_mention_syntax.dart',
      };
      // Shared scan: whole-directive, comments stripped first, so
      // /* x */ import 'leaf'; and import /* ; */ 'leaf'; offend
      // exactly like a plain import.
      final offenders = dormantImportOffenders(
        adopted: adopted,
        leafBasenames: const {
          'session_mentions.dart',
          'agent_mention_syntax.dart',
        },
        allowedByPath: const {
          // integrate11 dormant markdown_prose accents known
          // @handles; it has no caller itself (leaf_integrate11 pin).
          'lib/nextgen/ui/markdown_prose.dart': {'agent_mention_syntax.dart'},
        },
      );
      expect(offenders, isEmpty);
    });

    test('adopted files carry no roster service or include_sessions:true', () {
      for (final path in const [
        'lib/core/composer/session_mentions.dart',
        'lib/core/widgets/agent_mention_syntax.dart',
      ]) {
        final text = File(path).readAsStringSync();
        expect(text, isNot(contains('remote_workspace')), reason: path);
        expect(text, isNot(contains('BotRoster')), reason: path);
        expect(text, isNot(contains('include_sessions: true')), reason: path);
        expect(text, isNot(contains("'include_sessions': true")), reason: path);
      }
    });

    test('agent_mentions doc is honest-dormant and resolver has no caller', () {
      final doc = File(
        'lib/core/composer/agent_mentions.dart',
      ).readAsStringSync();
      expect(
        doc,
        isNot(contains('New sends use explicit client-owned bot turns')),
      );
      expect(doc, contains('insert-only'));
      expect(doc, contains('dispatch-mode decision'));

      final callers = <String>[];
      for (final file in libFiles()) {
        if (file.path == 'lib/core/composer/agent_mentions.dart') continue;
        final text = file.readAsStringSync();
        if (text.contains('resolveAgentMentionProfiles(') ||
            text.contains('identifyAgentMentions(')) {
          callers.add(file.path);
        }
      }
      expect(callers, ['lib/core/composer/mention_mode.dart']);
      // planMentionSend stays dormant: no lib caller outside its file.
      final dispatchCallers = <String>[];
      for (final file in libFiles()) {
        if (file.path == 'lib/core/composer/mention_mode.dart') continue;
        if (file.readAsStringSync().contains('planMentionSend(')) {
          dispatchCallers.add(file.path);
        }
      }
      expect(dispatchCallers, isEmpty);
    });
  });
}
