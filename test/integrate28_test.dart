// Integrate28: session-source filter wiring (Settings item
// between typesetMaths and sessionLinks, 14 sources, sidebar
// consumer gate + crons), read-aloud segment caption mount in
// _AssistantBlock before MessageReaction (liveRegion removed,
// segment text in the semantics label, declared a11y
// divergence), parse tier14 F1 hidden display
// rows on every display surface, F2 regenerate/rewind target
// gates, F3 capability_admin nullable identity/grant/flags,
// F4 join identity only String, F5 finite guards, a11y
// A1/A2/A3/A5/B1/B2/B3, l10n ratchet exact.
// Leaf: none added, 58 lib files still missing vs Ares v5.5.2
// (TierA pure zero confirmed; clusters deferred). Zero ARB.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/composer/regenerate.dart';
import 'package:hermes_android/core/history/rewind_submit.dart';
import 'package:hermes_android/core/models/background_report.dart';
import 'package:hermes_android/core/models/project_sessions_tree.dart';
import 'package:hermes_android/core/models/projects_tree_overview.dart';
import 'package:hermes_android/core/models/turn_changed_files.dart';
import 'package:hermes_android/core/render/artifact_library.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/dashboard_api_client.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/services/delegated_task_history.dart';
import 'package:hermes_android/core/services/local_runtime_platform.dart';
import 'package:hermes_android/core/services/server_profile_switcher.dart';
import 'package:hermes_android/core/services/session_source_filter_preference.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/utils/generated_media.dart';
import 'package:hermes_android/core/widgets/hermes_components.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/read_aloud.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/read_aloud_segment_caption.dart';
import 'package:hermes_android/nextgen/ui/sessions_sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/l10n_test_utils.dart';
import 'support/settings_fixture.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

class _FakeReadAloud extends NgReadAloud {
  @override
  bool isReading(String key) => key == 'a';
  @override
  String? get segmentText => 'Second sentence here.';
  @override
  int get segmentIndex => 1;
  @override
  int get segmentCount => 3;
}

Session _sourceRow(String id, String source) => Session(
  id: id,
  title: 'Chat $id',
  model: 'm',
  source: source,
  messageCount: 2,
  isActive: false,
  preview: '',
  startedAt: 1000,
  lastActive: 2000,
);

class _FillApi extends DashboardApiClient {
  _FillApi(super.dashboard, this.rows) : super.withDashboard();

  final List<Session> rows;
  final offsets = <int>[];

  @override
  Future<bool?> showSubagentSessions({String? profile}) async => false;

  @override
  Future<SessionListPage> getSessionsPage({
    int limit = 50,
    int offset = 0,
    String? title,
    String? excludeSources,
    bool Function()? maySendSearch,
    Duration timeout = ApiClient.requestTimeout,
  }) async {
    offsets.add(offset);
    final page = rows.skip(offset).take(limit).toList();
    return SessionListPage(
      sessions: page,
      hasMore: offset + page.length < rows.length,
    );
  }
}

NgScope _scopeFor(
  SharedPreferences prefs,
  NextGenGateway gateway,
  SavedConnection connection,
) => NgScope(
  connManager: ConnectionManager(prefs),
  gateway: gateway,
  connections: [connection],
  switchTo: (_) async {},
  addGateway: () async {},
  signOut: (_) async {},
  reload: () async {},
  signInAgain: () async {},
  child: const SizedBox(),
);

void main() {
  test('wiring A: session sources item order, 14 keys, sidebar gate', () {
    final page = _src('lib/nextgen/ui/settings_page.dart');
    final order = [
      "id: 'ng.chat.typesetMaths'",
      "id: 'ng.chat.sessionSources'",
      "id: 'ng.chat.sessionLinks'",
    ].map(page.indexOf).toList();
    expect(order.first, greaterThanOrEqualTo(0));
    expect(order, orderedEquals([...order]..sort()));
    expect(
      _count(
        page,
        "import '../../core/services/session_source_filter_preference.dart';",
      ),
      1,
    );
    for (final key in const [
      'acp',
      'api_server',
      'cli',
      'cron',
      'desktop',
      'discord',
      'gateway',
      'mobile',
      'signal',
      'slack',
      'telegram',
      'tool',
      'tui',
      'whatsapp',
    ]) {
      expect(_count(page, "'$key': ngL."), 1, reason: key);
    }
    expect(_count(page, "key: ValueKey('ng-session-source-\${entry.key}')"), 1);
    // A11y divergence declared: dense dropped for >=48dp rows.
    expect(_count(page, 'dense: true,'), 0);
    expect(page, contains('dense: true` is dropped'));
    final sidebar = _src('lib/nextgen/ui/sessions_sidebar.dart');
    expect(
      _count(
        sidebar,
        "(query.isNotEmpty || !_excludedSources.contains(session.source)) &&",
      ),
      1,
    );
    expect(_count(sidebar, 'rust_ss.ssIncludesChat('), 1);
    expect(_count(sidebar, '!widget.model.isSourceExcluded(s.source)'), 1);
    expect(
      _count(
        sidebar,
        'sessionSourceFilterChanges.addListener(_onSourceFilterChanged);',
      ),
      1,
    );
    expect(
      _count(
        sidebar,
        'sessionSourceFilterChanges.removeListener(_onSourceFilterChanged);',
      ),
      1,
    );
    expect(_count(sidebar, '_loadExcludedSources();'), 3);
    // Allowance exact in leaf_misc + mounted headers.
    final leafMisc = _src('test/ares_v552_leaf_misc_test.dart');
    expect(_count(leafMisc, "'session_source_filter_preference.dart',"), 2);
    expect(_count(leafMisc, "{'read_aloud_segment_caption.dart'}"), 1);
    expect(
      _src('lib/core/services/session_source_filter_preference.dart'),
      startsWith('// Mounted leaf ported from Ares v5.5.2'),
    );
  });

  testWidgets(
    'wiring A: real settings tap persists excluded set, sidebar gate',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      SettingsFixture.platforms();
      final prefs = await SharedPreferences.getInstance();
      final fixture = SettingsFixture(prefs);
      addTearDown(fixture.dispose);
      await tester.pumpWidget(fixture.app(target: 'ng.chat.sessionSources'));
      await tester.pumpAndSettle();
      final telegram = find.byKey(const ValueKey('ng-session-source-telegram'));
      await tester.ensureVisible(telegram);
      await tester.pumpAndSettle();
      // Real row, default ON, >=48dp (dense dropped).
      expect(tester.widget<CheckboxListTile>(telegram).value, isTrue);
      expect(tester.getRect(telegram).height, greaterThanOrEqualTo(48));
      await tester.tap(telegram);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(telegram).value, isFalse);
      final scopeKey = connectionProfileScopeKey(
        fixture.connection.id,
        fixture.connection.gatewayProfile,
      );
      expect(readExcludedSessionSources(prefs, scopeKey), {'telegram'});
      // Sidebar consumer gate reads the same persisted set.
      final model = NgSessionsModel(
        _scopeFor(prefs, fixture.gateway, fixture.connection),
      );
      addTearDown(model.dispose);
      expect(model.isSourceExcluded('telegram'), isTrue);
      expect(model.includesChat(_sourceRow('t1', 'telegram')), isFalse);
      expect(model.includesChat(_sourceRow('d1', 'desktop')), isTrue);
    },
  );

  test(
    'wiring A: filter change refreshes so the list stays filled; '
    'same-gateway scope reload notifies only on prefs/scope change',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final connection = SavedConnection(
        id: 'c1',
        label: 'Home',
        host: '10.0.0.5',
        port: 9119,
        apiKey: 'fixture',
        desktopGatewayUrl: 'http://10.0.0.5:9119',
        singleLogin: true,
        signInMethod: 'none',
      );
      final gateway = NextGenGateway(connection);
      final api = _FillApi(gateway.dashboard, [
        for (var i = 0; i < 50; i++) _sourceRow('t$i', 'telegram'),
        for (var i = 0; i < 10; i++) _sourceRow('d$i', 'desktop'),
        for (var i = 0; i < 30; i++) _sourceRow('e$i', 'desktop'),
      ]);
      gateway.api = api;
      final model = NgSessionsModel(_scopeFor(prefs, gateway, connection));
      addTearDown(() {
        model.dispose();
        gateway.dispose();
      });
      int visible() => model.sessions.where(model.includesChat).length;
      await model.refresh();
      expect(api.offsets, [0]);
      expect(visible(), 60);
      // Excluding telegram leaves only 10 visible in page 1; the
      // listener must refresh (upstream) so refresh pages on to
      // offset 60 and the list stays filled, not just re-render.
      await saveExcludedSessionSources(prefs, 'c1', {'telegram'});
      await pumpEventQueue();
      await pumpEventQueue();
      expect(model.isSourceExcluded('telegram'), isTrue);
      expect(api.offsets, [0, 0, 60]);
      expect(visible(), 40);
      expect(
        model.sessions
            .where((s) => s.source == 'telegram')
            .where(model.includesChat),
        isEmpty,
      );
      // Same-gateway scope swap: new prefs reload + notify once;
      // re-assigning the same scope (same prefs, same source
      // scope key) must not notify again (upstream 125-140).
      var notified = 0;
      model.addListener(() => notified++);
      SharedPreferences.setMockInitialValues({
        'excluded_session_sources_c1': ['desktop'],
      });
      final prefs2 = await SharedPreferences.getInstance();
      final scope2 = _scopeFor(prefs2, gateway, connection);
      model.scope = scope2;
      expect(notified, 1);
      expect(model.isSourceExcluded('desktop'), isTrue);
      expect(model.isSourceExcluded('telegram'), isFalse);
      model.scope = scope2;
      expect(notified, 1);
    },
  );

  testWidgets(
    'wiring B: caption mounted before MessageReaction, no liveRegion',
    (tester) async {
      final chat = _src('lib/nextgen/ui/chat_view.dart');
      expect(_count(chat, "import 'read_aloud_segment_caption.dart';"), 1);
      final captionAt = chat.indexOf('NgReadAloudSegmentCaption(');
      final reactionAt = chat.indexOf(
        'if (!silent) MessageReaction(messageId: item.key),',
        captionAt,
      );
      expect(captionAt, greaterThanOrEqualTo(0));
      expect(reactionAt, greaterThan(captionAt));
      final leaf = _src('lib/nextgen/ui/read_aloud_segment_caption.dart');
      expect(leaf, startsWith('// Mounted leaf ported from Ares v5.5.2'));
      expect(_count(leaf, 'liveRegion'), 1, reason: 'divergence comment only');
      expect(_count(leaf, 'liveRegion: true'), 0);
      expect(_count(leaf, 'ExcludeSemantics('), 1);
      expect(leaf, contains('A11y divergence from upstream'));
      final readAloud = _FakeReadAloud();
      addTearDown(readAloud.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
          home: Scaffold(
            body: NgReadAloudSegmentCaption(readAloud: readAloud, itemKey: 'a'),
          ),
        ),
      );
      expect(find.byKey(NgReadAloudSegmentCaption.captionKey), findsOneWidget);
      final node = tester.getSemantics(
        find.byKey(NgReadAloudSegmentCaption.captionKey),
      );
      // Segment text itself is in the semantics label (child
      // excluded, so it is read once, on focus), not live.
      expect(node.label, 'Part 2 of 3. Second sentence here.');
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isFalse);
    },
  );

  test(
    'F1 helper: hidden kind / malformed kind / model_only, not compaction',
    () {
      expect(
        BackgroundReport.isHiddenDisplayRow({'display_kind': 'hidden'}),
        isTrue,
      );
      for (final bad in [
        7,
        true,
        ['hidden'],
        {'k': 1},
      ]) {
        expect(
          BackgroundReport.isHiddenDisplayRow({'display_kind': bad}),
          isTrue,
          reason: '$bad',
        );
      }
      expect(
        BackgroundReport.isHiddenDisplayRow({
          'display_metadata': {'model_only': true},
        }),
        isTrue,
      );
      for (final ok in [
        null,
        '',
        'steer',
        'compaction',
        'compaction_summary',
      ]) {
        expect(
          BackgroundReport.isHiddenDisplayRow({'display_kind': ok}),
          isFalse,
          reason: '$ok',
        );
      }
      expect(BackgroundReport.isHiddenDisplayRow({}), isFalse);
      // isModelOnlyHidden itself is not widened.
      expect(
        BackgroundReport.isModelOnlyHidden({'display_kind': 'hidden'}),
        isFalse,
      );
    },
  );

  test(
    'F1 surfaces: hidden + non-String kind die everywhere, control lives',
    () {
      for (final kind in ['hidden', 7]) {
        Map<String, dynamic> row(Map<String, dynamic> base) => {
          ...base,
          'display_kind': kind,
        };
        // Delegated transcript + recover.
        expect(
          parseTaskTranscript([
            row({'id': 1, 'role': 'assistant', 'content': 'carrier'}),
          ]),
          isEmpty,
          reason: 'transcript $kind',
        );
        expect(
          recoverDelegatedTasks([
            row({
              'role': 'assistant',
              'tool_calls': [
                {
                  'id': 'd1',
                  'function': {'name': 'delegate_task', 'arguments': '{}'},
                },
              ],
            }),
            {
              'role': 'tool',
              'tool_call_id': 'd1',
              'name': 'delegate_task',
              'content': '{"result":{"status":"completed","summary":"x"}}',
            },
          ]),
          isEmpty,
          reason: 'recover call $kind',
        );
        expect(
          recoverDelegatedTasks([
            {
              'role': 'assistant',
              'tool_calls': [
                {
                  'id': 'd1',
                  'function': {'name': 'delegate_task', 'arguments': '{}'},
                },
              ],
            },
            row({
              'role': 'tool',
              'tool_call_id': 'd1',
              'name': 'delegate_task',
              'content': '{"result":{"status":"completed","summary":"x"}}',
            }),
            // Duplicate visible result must not resurrect.
            {
              'role': 'tool',
              'tool_call_id': 'd1',
              'name': 'delegate_task',
              'content': '{"result":{"status":"completed","summary":"x"}}',
            },
          ]),
          isEmpty,
          reason: 'recover result+duplicate $kind',
        );
        // Artifact index.
        expect(
          indexArtifactsFromMessages(
            sessionId: 's',
            sessionTitle: 't',
            messages: [
              row({
                'role': 'assistant',
                'content': 'See https://secret.example/x.pdf',
                'timestamp': 1,
              }),
            ],
          ),
          isEmpty,
          reason: 'artifact $kind',
        );
        // Public delivery.
        expect(
          isPublicDeliveryMessage(
            row({'role': 'assistant', 'content': 'hello'}),
          ),
          isFalse,
          reason: 'public $kind',
        );
        // Changed files: hidden call/result/boundary.
        List<Map<String, dynamic>> changed(String where) => [
          if (where == 'boundary')
            row({'role': 'user', 'content': 'carrier'})
          else
            {'role': 'user', 'content': 'edit'},
          if (where == 'call')
            row({
              'role': 'assistant',
              'tool_calls': [
                {
                  'id': 'ok',
                  'function': {
                    'name': 'patch',
                    'arguments': jsonEncode({'path': 'notes.txt'}),
                  },
                },
              ],
            })
          else
            {
              'role': 'assistant',
              'tool_calls': [
                {
                  'id': 'ok',
                  'function': {
                    'name': 'patch',
                    'arguments': jsonEncode({'path': 'notes.txt'}),
                  },
                },
              ],
            },
          if (where == 'result')
            row({
              'role': 'tool',
              'tool_call_id': 'ok',
              'content': jsonEncode({'diff': '+one\n'}),
            })
          else
            {
              'role': 'tool',
              'tool_call_id': 'ok',
              'content': jsonEncode({'diff': '+one\n'}),
            },
        ];
        // Boundary hidden alone: earlier visible user turn is the
        // boundary, so prepend one; the file still shows (control
        // below), but a hidden boundary after the edit must not
        // become the latest turn and hide the file.
        expect(
          changedFilesInLatestTurn(changed('call')),
          isEmpty,
          reason: 'changed call $kind',
        );
        expect(
          changedFilesInLatestTurn(changed('result')),
          isEmpty,
          reason: 'changed result $kind',
        );
        expect(
          changedFilesInLatestTurn([
            {'role': 'user', 'content': 'edit'},
            ...changed('none').skip(1),
            row({'role': 'user', 'content': 'carrier'}),
          ]).map((f) => f.path),
          ['notes.txt'],
          reason: 'changed boundary $kind',
        );
      }
      // Controls: compaction is not a hidden display row (the
      // helper does not claim it), but the public-delivery gate
      // keeps its own compaction exclusion; plain rows surface.
      expect(
        isPublicDeliveryMessage({
          'role': 'assistant',
          'content': 'hello',
          'display_kind': 'compaction',
        }),
        isFalse,
      );
      expect(
        isPublicDeliveryMessage({'role': 'assistant', 'content': 'hello'}),
        isTrue,
      );
      expect(
        parseTaskTranscript([
          {'id': 1, 'role': 'assistant', 'content': 'hello'},
        ]),
        hasLength(1),
      );
      // Session history + inspector + chat_controller source pins.
      expect(
        _count(
          _src('lib/core/services/session_history.dart'),
          'if (BackgroundReport.isHiddenDisplayRow(row)) continue;',
        ),
        2,
      );
      expect(
        _count(
          _src('lib/core/widgets/received_recovery_inspector.dart'),
          'BackgroundReport.isHiddenDisplayRow(item)',
        ),
        1,
      );
      final controller = _src('lib/nextgen/data/chat_controller.dart');
      expect(
        _count(controller, "m['display_kind'] is! String") +
            _count(controller, "m['display_kind'] is String"),
        2,
        reason: 'displayKind String-only + f|=1 malformed',
      );
    },
  );

  test('F1 kanban: hidden call/result recorded, duplicate stays dead', () {
    List<Map<String, dynamic>> rows(Object? callKind, Object? resultKind) => [
      {
        'role': 'assistant',
        'tool_calls': [
          {
            'id': 'c1',
            'function': {
              'name': 'kanban_create',
              'arguments': '{"title":"Card"}',
            },
          },
        ],
        'display_kind': ?callKind,
      },
      {
        'role': 'tool',
        'tool_call_id': 'c1',
        'name': 'kanban_create',
        'content': '{"ok":true,"task_id":"t1","status":"ready"}',
        'display_kind': ?resultKind,
      },
    ];
    for (final kind in ['hidden', 7]) {
      expect(chatKanbanSeedsFromHistoryRows(rows(kind, null)), isEmpty);
      expect(
        chatKanbanSeedsFromHistoryRows([
          ...rows(null, kind),
          // Duplicate visible result for the same call.
          {
            'role': 'tool',
            'tool_call_id': 'c1',
            'name': 'kanban_create',
            'content': '{"ok":true,"task_id":"t1","status":"ready"}',
          },
        ]),
        isEmpty,
        reason: 'duplicate after hidden result $kind',
      );
    }
    expect(
      chatKanbanSeedsFromHistoryRows(rows(null, null)).map((s) => s.taskId),
      ['t1'],
    );
  });

  test(
    'F2 regenerate: hidden/model_only never target, projection only',
    () async {
      Future<RegenerateTarget?> resolve(List<Map<String, dynamic>> rows) =>
          resolveRegenerateTarget(
            rpc: (method, params) async => {'messages': rows},
            sessionId: 's',
            text: 'hello',
          );
      Map<String, dynamic> user(Map<String, dynamic> extra) => {
        'role': 'user',
        'row_id': 5,
        'content': 'hello',
        ...extra,
      };
      expect((await resolve([user({})]))?.rowId, 5);
      expect(
        (await resolve([
          user({'display_content': 'hello', 'content': 'carrier'}),
        ]))?.rowId,
        5,
      );
      for (final bad in [
        user({'display_kind': 'hidden'}),
        user({'display_kind': 7}),
        user({
          'display_metadata': {'model_only': true},
        }),
        user({
          'display_metadata': {'model_only': 'true'},
        }),
        // Projection present but not the prompt / not a String:
        // carrier must not match.
        user({'display_content': 'other'}),
        user({'display_content': null}),
        user({'display_content': 7}),
        user({'text': 7, 'content': 'hello'}),
      ]) {
        expect(await resolve([bad]), isNull, reason: '$bad');
      }
      // Hidden newest row does not shadow the visible target
      // ordinal either: visible row stays the target.
      final target = await resolve([
        user({}),
        {
          'role': 'user',
          'row_id': 9,
          'content': 'hello',
          'display_metadata': {'model_only': true},
        },
      ]);
      expect(target?.rowId, 5);
      expect(target?.ordinal, 0);
    },
  );

  test('F2 rewind: hidden/model_only not target nor later turn', () async {
    Future<RewindHistory?> read(List<Map<String, dynamic>> rows) =>
        RewindHistory.read((method, params) async => {'messages': rows}, 's');
    final history = await read([
      {'role': 'user', 'row_id': 1, 'content': 'first'},
      {
        'role': 'user',
        'row_id': 2,
        'content': 'carrier',
        'display_metadata': {'model_only': true},
      },
      {'role': 'user', 'row_id': 3, 'content': 'second'},
    ]);
    expect(history, isNotNull);
    expect(history!.rowFor(sourceText: 'carrier', expectedOrdinal: 1), isNull);
    expect(history.rowFor(sourceText: 'first', expectedOrdinal: 0), 1);
    expect(history.laterUserTurns(1), isTrue);
    expect(history.laterUserTurns(3), isFalse);
    // Projection is the only text; carrier never matches.
    final projected = await read([
      {
        'role': 'user',
        'row_id': 1,
        'content': 'carrier',
        'display_content': 'shown',
      },
      {'role': 'user', 'row_id': 2, 'content': 'hello', 'display_kind': 7},
    ]);
    expect(
      projected!.rowFor(sourceText: 'carrier', expectedOrdinal: 0),
      isNull,
    );
    expect(projected.rowFor(sourceText: 'shown', expectedOrdinal: 0), 1);
    expect(projected.rowFor(sourceText: 'hello', expectedOrdinal: 1), isNull);
    expect(projected.laterUserTurns(1), isFalse);
  });

  test(
    'F3 capability: nullable identity, grant names, flags decline',
    () async {
      CapabilityAdmin admin({
        String restBody = '{}',
        Map<String, dynamic> Function(String method)? rpc,
      }) => CapabilityAdmin(
        profile: 'work',
        rest: (method, path, {query, body, timeout}) async =>
            CapabilityResponse(200, restBody),
        rpc: (method, params) async => rpc?.call(method) ?? const {},
      );
      // active_provider: String kept, absent/null null, else decline.
      final toolsets = await admin(
        restBody:
            '{"toolsets":[{"name":"a","active_provider":"p"},'
            '{"name":"b"},{"name":"c","active_provider":null}]}',
      ).toolsets();
      expect(toolsets.map((t) => t.activeProvider), ['p', null, null]);
      await expectLater(
        admin(
          restBody: '{"toolsets":[{"name":"a","active_provider":7}]}',
        ).toolsets(),
        throwsA(isA<CapabilityException>()),
      );
      await expectLater(
        admin(
          restBody: '{"name":"a","active_provider":7,"providers":[]}',
        ).toolsetSetup('a'),
        throwsA(isA<CapabilityException>()),
      );
      // is_active / active present non-bool declines; absent false.
      await expectLater(
        admin(
          restBody: '{"name":"a","providers":[{"name":"p","is_active":"yes"}]}',
        ).toolsetSetup('a'),
        throwsA(isA<CapabilityException>()),
      );
      final setup = await admin(
        restBody: '{"name":"a","providers":[{"name":"p","is_active":true}]}',
      ).toolsetSetup('a');
      expect(setup.providers.single.active, isTrue);
      await expectLater(
        admin(
          restBody: '{"backends":[{"name":"b","active":null}]}',
        ).terminalBackends(),
        throwsA(isA<CapabilityException>()),
      );
      // Grant: revision String kept; malformed revision declines
      // (policy.set can never be sent with a spoofed revision).
      CapabilityAdmin grant({
        Object? revision = 'r1',
        List<Object?> tools = const [
          {'name': 'search'},
          {'slug': 'fetch'},
          'plain',
        ],
        List<Object?> disabled = const ['fetch'],
      }) => admin(
        rpc: (method) => method == 'connectors.policy.get'
            ? {
                'layers': [
                  {
                    'kind': 'member',
                    'revision': revision,
                    'body': {
                      'tools': {'conn': disabled},
                    },
                  },
                ],
              }
            : {'tools': tools},
      );
      final ok = await grant().connectorTools('conn');
      expect(ok.revision, 'r1');
      expect(ok.tools, ['search', 'fetch', 'plain']);
      expect(ok.disabled, ['fetch']);
      expect(
        (await grant(revision: null).connectorTools('conn')).revision,
        isNull,
      );
      for (final bad in [
        grant(revision: 7),
        grant(
          tools: [
            {'name': 7, 'slug': 'fetch'},
          ],
        ),
        grant(
          tools: [
            {'name': ''},
          ],
        ),
        grant(tools: [7]),
        grant(disabled: [7]),
        grant(disabled: ['']),
      ]) {
        await expectLater(
          bad.connectorTools('conn'),
          throwsA(isA<CapabilityException>()),
        );
      }
      // Hub install action identity fallback name->action.
      CapabilityAdmin hub(String installBody) => CapabilityAdmin(
        profile: 'work',
        rest: (method, path, {query, body, timeout}) async =>
            CapabilityResponse(
              200,
              path.contains('scan')
                  ? '{"verdict":"safe","policy":"allow"}'
                  : installBody,
            ),
      );
      final installed = await hub(
        '{"ok":true,"installed":true,"action":"spawned"}',
      ).installHubSkill('x');
      expect(installed.action, 'spawned');
      await expectLater(
        hub(
          '{"ok":true,"installed":true,"name":7,"action":"spawned"}',
        ).installHubSkill('x'),
        throwsA(isA<CapabilityException>()),
      );
    },
  );

  test('F4 join identity only String; delegated name fallback tool', () {
    // Kanban: malformed call id/name never joins by stringify.
    expect(
      chatKanbanSeedsFromHistoryRows([
        {
          'role': 'assistant',
          'tool_calls': [
            {
              'id': 7,
              'function': {
                'name': 'kanban_create',
                'arguments': '{"title":"Card"}',
              },
            },
          ],
        },
        {
          'role': 'tool',
          'tool_call_id': '7',
          'content': '{"ok":true,"task_id":"t1"}',
        },
      ]),
      isEmpty,
    );
    expect(
      chatKanbanSeedsFromHistoryRows([
        {
          'role': 'assistant',
          'tool_calls': [
            {
              'id': 'c1',
              'function': {'name': 7, 'arguments': '{}'},
            },
          ],
        },
        {
          'role': 'tool',
          'tool_call_id': 'c1',
          'name': 7,
          'content': '{"ok":true,"task_id":"t1"}',
        },
      ]),
      isEmpty,
    );
    // Changed files: malformed name/id do not join.
    expect(
      changedFilesInLatestTurn([
        {'role': 'user', 'content': 'edit'},
        {
          'role': 'assistant',
          'tool_calls': [
            {
              'id': 7,
              'function': {
                'name': 'patch',
                'arguments': jsonEncode({'path': 'notes.txt'}),
              },
            },
          ],
        },
        {
          'role': 'tool',
          'tool_call_id': '7',
          'content': jsonEncode({'diff': '+one\n'}),
        },
      ]),
      isEmpty,
    );
    // Artifact producer name malformed: not a producer.
    expect(
      indexArtifactsFromMessages(
        sessionId: 's',
        sessionTitle: 't',
        messages: [
          {
            'role': 'tool',
            'tool_name': 7,
            'name': 'terminal',
            'content': 'See https://secret.example/x.pdf',
            'timestamp': 1,
          },
        ],
      ),
      isEmpty,
    );
    // Delegated _calls name non-String -> 'tool', no crash.
    final transcript = parseTaskTranscript([
      {
        'id': 1,
        'role': 'assistant',
        'content': 'hi',
        'tool_calls': [
          {
            'id': 'c1',
            'function': {'name': 7, 'arguments': '{}'},
          },
        ],
      },
    ]);
    expect(transcript.single.calls.single.name, 'tool');
    // chat_controller toolsById source pin.
    final controller = _src('lib/nextgen/data/chat_controller.dart');
    expect(_count(controller, "call['id'] is String"), 1);
    expect(_count(controller, "m['tool_call_id'] is String"), 2);
  });

  test('F5 finite guards: time, tree counts, bot counts, local runtime', () {
    final controller = _src('lib/nextgen/data/chat_controller.dart');
    expect(_count(controller, 'ts is num && ts.isFinite && ts > 0'), 1);
    final overview = ProjectOverviewNode.fromJson({
      'id': 'p',
      'sessionCount': double.infinity,
      'totalTokens': double.nan,
    });
    expect(overview.sessionCount, 0);
    expect(overview.totalTokens, 0);
    expect(
      ProjectOverviewNode.fromJson({'id': 'p', 'sessionCount': 3}).sessionCount,
      3,
    );
    final tree = ProjectSessionsTree.fromJson({
      'id': 'p',
      'sessionCount': double.negativeInfinity,
    });
    expect(tree.sessionCount, 0);
    expect(
      ProjectRepo.fromJson({
        'id': 'r',
        'sessionCount': double.nan,
      }).sessionCount,
      0,
    );
    final status = RoomDriverStatus.fromJson({
      'counts': {'a': double.infinity, 'b': 2, 'c': 'x'},
    });
    expect(status.counts, {'b': 2});
    final spec = LocalRuntimeModelSpec.fromMap({
      'expectedBytes': 'huge',
      'maxContextLength': double.infinity,
      'recommendedThreads': 4,
    });
    expect(spec.expectedBytes, 639446688);
    expect(spec.maxContextLength, 4096);
    expect(spec.recommendedThreads, 4);
  });

  test('a11y A1/A2/A3/A5/B2/B3 pins exact', () {
    final maintenance = _src('lib/core/screens/server_maintenance_screen.dart');
    // A1: static live node, bar excluded, percent null.
    expect(_count(maintenance, "label: '\$opTitle. \$phaseText'"), 1);
    expect(_count(maintenance, 'percent: null,'), 1);
    expect(_count(maintenance, '_elapsedLabel'), 0);
    expect(_count(maintenance, '_elapsedSeconds'), 0);
    expect(_count(maintenance, '_elapsedTimer'), 0);
    // A2: failure narrative label; action narrative live only.
    expect(_count(maintenance, "label: '\$title. \$body'"), 1);
    expect(_count(maintenance, 'liveRegion: true'), 3);
    expect(_count(maintenance, 'ExcludeSemantics('), 3);
    // A3 sidebar empty conditional.
    final sidebar = _src('lib/nextgen/ui/sessions_sidebar.dart');
    expect(_count(sidebar, '_filter != NgSidebarFilter.all'), 1);
    expect(_count(sidebar, 'liveRegion: true'), 1, reason: 'error only');
    // A5 retryAt own node, button label plain Cancel.
    final failure = _src('lib/core/widgets/failure_recovery_card.dart');
    expect(_count(failure, 'label: l10n.cancel,'), 1);
    expect(_count(failure, "label: '\${l10n.cancel}"), 0);
    expect(_count(failure, 'label: retryAt,'), 1);
    // B2/B3 bars excluded.
    expect(
      _count(
        _src('lib/core/screens/provider_usage_screen.dart'),
        'ExcludeSemantics(',
      ),
      1,
    );
    expect(
      _count(
        _src('lib/nextgen/ui/insights_page.dart'),
        '// B3: count text above is the twin.',
      ),
      1,
    );
  });

  testWidgets('a11y B1 LoadingSkeleton liveRegion loading label', (
    tester,
  ) async {
    await tester.pumpWidget(
      testAppWithL10n(const Scaffold(body: LoadingSkeleton(rows: 2))),
    );
    final node = tester.getSemantics(find.byType(LoadingSkeleton));
    expect(node.label, 'Loading');
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
  });

  test(
    'l10n ratchet: 5156 keys x15, missing/extra/empty 0, same-as-en exact',
    () {
      const locales = [
        'ar',
        'de',
        'en',
        'es',
        'fr',
        'ja',
        'ko',
        'pl',
        'pt',
        'pt_BR',
        'ru',
        'uk',
        'zh',
        'zh_Hans',
        'zh_Hant',
      ];
      const sameAsEn = {
        'ar': 71,
        'de': 234,
        'es': 173,
        'fr': 204,
        'ja': 129,
        'ko': 132,
        'pl': 100,
        'pt': 179,
        'pt_BR': 187,
        'ru': 136,
        'uk': 86,
        'zh': 126,
        'zh_Hans': 126,
        'zh_Hant': 64,
      };
      Map<String, Object?> arb(String locale) {
        final decoded =
            jsonDecode(_src('lib/l10n/app_$locale.arb'))
                as Map<String, dynamic>;
        return {
          for (final entry in decoded.entries)
            if (!entry.key.startsWith('@')) entry.key: entry.value,
        };
      }

      final en = arb('en');
      expect(en, hasLength(5156));
      expect(en.values.where((v) => v == ''), isEmpty);
      for (final locale in locales) {
        final data = arb(locale);
        expect(data, hasLength(5156), reason: locale);
        expect(
          data.keys.toSet().difference(en.keys.toSet()),
          isEmpty,
          reason: '$locale extra',
        );
        expect(
          en.keys.toSet().difference(data.keys.toSet()),
          isEmpty,
          reason: '$locale missing',
        );
        expect(
          data.values.where((v) => v == ''),
          isEmpty,
          reason: '$locale empty',
        );
        if (locale != 'en') {
          expect(
            data.entries.where((e) => e.value == en[e.key]).length,
            sameAsEn[locale],
            reason: '$locale same-as-en',
          );
        }
      }
    },
  );
}
