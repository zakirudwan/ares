// Integrate19: dormant leaves TierA+B (lib missing 83 -> 79),
// icon-scale + kanban block-notice wiring, parse-null tier5,
// room/board survivor fixes, a11y tier1, exact deps tier2,
// CI privileged-trigger/permissions pins, l10n parity pins.
// Signing isolation deferred to the next batch (recorded).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/widgets/kanban_dock.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/kanban_block_notice_setting.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/icon_scale.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/kanban_review_fixture.dart';

bool _p(String method, Map<String, dynamic> params, {String id = 'r1'}) =>
    ngServerRequestParseable(method: method, id: id, params: params);

bool _lockPinsExact(String lock, String name, String version) {
  return RegExp(
    '^  ${RegExp.escape(name)}:\\n(?: {4,}.*\\n)*?    version: '
    '"${RegExp.escape(version)}"\$',
    multiLine: true,
  ).hasMatch(lock);
}

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('dormant leaves verbatim below header, no callers, ARB key-sets', () {
    // full_feature_smoke_main is an entrypoint probe, not a leaf.
    expect(File('lib/full_feature_smoke_main.dart').existsSync(), isFalse);
    const expected = {
      'lib/core/services/server_maintenance.dart':
          '89db46f530de552a9e7128766650e8ec3e25ce6755b721fc2f85f410b975e965',
      'lib/core/services/server_maintenance_diagnostics.dart':
          '4c3f10f2d79cc1eb7a6a122f52a1faacd3709f1d70746eb878df05d19e4dbf28',
      'lib/core/bubbles/agent_bubbles_window.dart':
          'a4a117cd12026f49d03aea079b083b4ccfd31713ea6ef3a9511d7fc0e684918d',
      'lib/nextgen/ui/model_booster_section.dart':
          'd1bb75774fa35c878037f1f0b4b5548072d7ad228caff486323d033fdb709ac4',
    };
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsStringSync().split('\n');
      expect(
        lines[0],
        entry.key == 'lib/nextgen/ui/model_booster_section.dart'
            ? '// Mounted leaf ported from Ares v5.5.2 (${entry.key}),'
            : '// Dormant leaf ported from Ares v5.5.2 (${entry.key}),',
      );
      // Integrate27 mounts the booster section in Models; the
      // other leaves keep the dormant header. (Bubbles window
      // header is its own; body hash below is the pin.)
      if (entry.key == 'lib/nextgen/ui/model_booster_section.dart') {
        expect(lines[1], contains('mounted in NextGen Models'));
      } else {
        expect(lines[1], '// no callers wired.');
        expect(lines[2], startsWith('// WIRING GATE: dormant'));
      }
      expect(
        sha256.convert(utf8.encode(lines.skip(5).join('\n'))).toString(),
        entry.value,
        reason: entry.key,
      );
    }
    // No caller outside the leaves themselves (diagnostics imports
    // server_maintenance dormant-on-dormant, verbatim). The
    // integrate23 dormant maintenance screen imports the
    // maintenance + diagnostics leaves verbatim while staying
    // dormant: exact path -> exact basenames only.
    const allowedByPath = {
      'lib/core/screens/server_maintenance_screen.dart': {
        'server_maintenance.dart',
        'server_maintenance_diagnostics.dart',
      },
      // Integrate27 mount: only the booster section leaf may
      // be imported from models_page.
      'lib/nextgen/ui/models_page.dart': {'model_booster_section.dart'},
    };
    final basenames = expected.keys.map((p) => p.split('/').last).toSet();
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (expected.containsKey(entity.path)) continue;
      final allowed = allowedByPath[entity.path] ?? const <String>{};
      final content = entity.readAsStringSync();
      for (final leaf in basenames) {
        if (!allowed.contains(leaf) && content.contains(leaf)) {
          offenders.add('${entity.path}: $leaf');
        }
      }
    }
    expect(offenders, isEmpty);
    // Exact ARB key-sets in all 15 locales: bubbles 25, booster 32.
    const expectedBubbles = {
      'ng_bubbles_reaction_thumbs_up',
      'ng_bubbles_reaction_thumbs_down',
      'ng_bubbles_reaction_done',
      'ng_bubbles_reaction_looking',
      'ng_bubbles_reaction_question',
      'ng_bubbles_copy_all',
      'ng_bubbles_more_actions',
      'ng_bubbles_setting_subtitle',
      'ng_bubbles_setting_title',
      'ng_bubbles_android_allow',
      'ng_bubbles_android_allowed',
      'ng_bubbles_android_settings',
      'ng_bubbles_none_pinned',
      'ng_bubbles_not_connected',
      'ng_bubbles_pinned_count',
      'ng_bubbles_subtitle',
      'ng_bubbles_title',
      'ng_bubbles_turn_failed',
      'ng_bubbles_collapse',
      'ng_bubbles_hide',
      'ng_bubbles_message_hint',
      'ng_bubbles_open_in_ares',
      'ng_bubbles_send',
      'ng_bubbles_start_chat',
      'ng_bubbles_working',
    };
    const expectedBooster = {
      'ng_booster_action_failed',
      'ng_booster_active',
      'ng_booster_active_reason',
      'ng_booster_eligible',
      'ng_booster_error',
      'ng_booster_event_abandon',
      'ng_booster_event_error',
      'ng_booster_event_heal',
      'ng_booster_event_revert',
      'ng_booster_event_start',
      'ng_booster_event_switch',
      'ng_booster_event_would',
      'ng_booster_intro',
      'ng_booster_left',
      'ng_booster_not_run',
      'ng_booster_observe_note',
      'ng_booster_pause',
      'ng_booster_paused_toast',
      'ng_booster_recent',
      'ng_booster_resets',
      'ng_booster_resume',
      'ng_booster_resumed_toast',
      'ng_booster_returns_to',
      'ng_booster_state_boosting',
      'ng_booster_state_observe',
      'ng_booster_state_paused',
      'ng_booster_state_watching',
      'ng_booster_title',
      'ng_booster_unavailable',
      'ng_booster_unknown',
      'ng_booster_usage_stale',
      'ng_booster_watched',
    };
    expect(expectedBubbles, hasLength(25));
    expect(expectedBooster, hasLength(32));
    final arbs = Directory('lib/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'))
        .toList();
    expect(arbs, hasLength(15));
    for (final arb in arbs) {
      final data = jsonDecode(arb.readAsStringSync()) as Map;
      expect(
        data.keys
            .map((k) => '$k')
            .where((k) => k.startsWith('ng_bubbles_'))
            .toSet(),
        expectedBubbles,
        reason: arb.path,
      );
      expect(
        data.keys
            .map((k) => '$k')
            .where((k) => k.startsWith('ng_booster_'))
            .toSet(),
        expectedBooster,
        reason: arb.path,
      );
    }
  });

  test(
    'wiring defaults: icon scale OFF, kanban notice ON, load reads prefs',
    () async {
      final prefs = await SharedPreferences.getInstance();
      NextGenPreferences.load(prefs);
      expect(nextGenScaleIconsWithText.value, isFalse);
      expect(nextGenKanbanBlockNotice.value, isTrue);
      // OFF is factor 1.0 at any text scale: identical rendering.
      expect(
        NgIconScale.factorFor(const TextScaler.linear(2), enabled: false),
        1.0,
      );
      SharedPreferences.setMockInitialValues({
        NgIconScale.prefKey: true,
        ngKanbanBlockNoticeKey: false,
      });
      final prefs2 = await SharedPreferences.getInstance();
      NextGenPreferences.load(prefs2);
      expect(nextGenScaleIconsWithText.value, isTrue);
      expect(nextGenKanbanBlockNotice.value, isFalse);
      // Restore defaults for other tests.
      SharedPreferences.setMockInitialValues({});
      NextGenPreferences.load(await SharedPreferences.getInstance());
      // Source pins: scope inside the MediaQuery override, settings
      // items wired, session dock passes the notifier, Classic rows
      // keep the default (no showBlockNotice at the classic site).
      final main = _src('lib/main.dart');
      final mediaAt = main.indexOf('textScaler: preference.applyTo');
      final scopeAt = main.indexOf('NgIconScaleScope(child: child!)');
      expect(mediaAt, greaterThan(0));
      expect(scopeAt, greaterThan(mediaAt));
      final settings = _src('lib/nextgen/ui/settings_page.dart');
      expect(_count(settings, "id: 'ng.scaleIcons'"), 1);
      expect(
        _count(settings, 'ngKanbanBlockNoticeSettingsItem(scope.prefs)'),
        1,
      );
      final sessionDock = _src('lib/nextgen/ui/session_dock.dart');
      expect(
        sessionDock,
        contains('Listenable.merge([kanban, nextGenKanbanBlockNotice])'),
      );
      expect(
        sessionDock,
        contains('showBlockNotice: nextGenKanbanBlockNotice.value'),
      );
      final dock = _src('lib/core/widgets/kanban_dock.dart');
      expect(_count(dock, 'this.showBlockNotice = true'), 1);
      expect(_count(dock, 'showBlockNotice:'), 0);
      // explain() tap path is not gated by the notice switch.
      expect(dock, contains('explain(kanbanBlockReason(l, block!))'));
    },
  );

  testWidgets('KanbanDockRows gate hides only the reason line', (tester) async {
    final dock = ChatKanbanDockController(
      connectionId: 'conn-i19',
      profile: null,
      openSource: () => null,
    );
    addTearDown(dock.dispose);
    dock.setChat(primaryId: 'chat-i19');
    dock.observeSeeds(const [
      ChatKanbanSeed(taskId: 't_i19', title: 'Ship it', status: 'ready'),
    ]);
    dock.attach();
    await dock.refresh();
    expect(dock.block, isNotNull);
    Future<void> pump(bool show) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: hermesTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => KanbanDockRows(
              dock: dock,
              style: KanbanDockStyle.classic(context),
              onOpen: (_) {},
              onShowAll: () {},
              showBlockNotice: show,
            ),
          ),
        ),
      ),
    );
    await pump(true);
    expect(find.byKey(const ValueKey('kanban-dock-reason')), findsOneWidget);
    await pump(false);
    expect(find.byKey(const ValueKey('kanban-dock-reason')), findsNothing);
    // The card row itself stays either way.
    expect(
      find.byKey(const ValueKey('kanban-dock-card-t_i19')),
      findsOneWidget,
    );
  });

  group('parse-null tier5', () {
    test('setup_beat tool_call_id + duplicate effective labels', () {
      Map<String, dynamic> beat(Map<String, dynamic> extra) => {
        'beat': 'layout',
        ...extra,
      };
      expect(_p('setup_beat', beat({})), isTrue);
      expect(_p('setup_beat', beat({'tool_call_id': null})), isTrue);
      expect(_p('setup_beat', beat({'tool_call_id': 'call-1'})), isTrue);
      expect(_p('setup_beat', beat({'tool_call_id': 'x' * 1024})), isTrue);
      expect(_p('setup_beat', beat({'tool_call_id': 'x' * 1025})), isFalse);
      expect(_p('setup_beat', beat({'tool_call_id': '   '})), isFalse);
      expect(_p('setup_beat', beat({'tool_call_id': 42})), isFalse);
      expect(_p('setup_beat', beat({'tool_call_id': true})), isFalse);
      expect(
        _p(
          'setup_beat',
          beat({
            'tool_call_id': ['a'],
          }),
        ),
        isFalse,
      );
      Map<String, dynamic> card(List<Object?> options) => {
        'beat': 'layout',
        'card': {'options': options},
      };
      // Duplicate effective label via label, and via label == other id.
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a', 'label': 'Same'},
            {'id': 'b', 'label': 'Same'},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a'},
            {'id': 'b', 'label': 'a'},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a', 'label': 'A'},
            {'id': 'b', 'label': 'B'},
          ]),
        ),
        isTrue,
      );
    });
  });

  test(
    'ws tier5 declines: params non-Map, method non-String, num id',
    () async {
      // This file also has widget tests, so the binding mocks
      // HttpClient; the raw gateway needs the real one.
      HttpOverrides.global = null;
      final gateway = await _RawGateway.start();
      final client = WsClient(
        'http://127.0.0.1:${gateway.port}',
        ticket: 'fixture',
        profile: 'qa',
      );
      final delivered = <String>[];
      client.onServerRequest = (request) {
        delivered.add(request.method);
        return true;
      };
      addTearDown(() async {
        client.close();
        await gateway.stop();
      });
      await client.connect();
      await gateway.waitSocket();
      // params present non-null non-Map -> -32601 echo string id.
      gateway.send({
        'jsonrpc': '2.0',
        'id': 'p1',
        'method': 'sudo',
        'params': 42,
      });
      // method non-String + string id, no pending -> -32600.
      gateway.send({'jsonrpc': '2.0', 'id': 'm1', 'method': 42, 'params': {}});
      // method non-String + num id -> -32600 echo num.
      gateway.send({'jsonrpc': '2.0', 'id': 7, 'method': true, 'params': {}});
      // num id + method, no pending -> -32601 echo num.
      gateway.send({'jsonrpc': '2.0', 'id': 9, 'method': 'sudo', 'params': {}});
      // bool/Map/List ids drop silently (no response frames for them).
      gateway.send({
        'jsonrpc': '2.0',
        'id': true,
        'method': 'sudo',
        'params': {},
      });
      gateway.send({
        'jsonrpc': '2.0',
        'id': ['x'],
        'method': 'sudo',
        'params': {},
      });
      // Bare sudo (absent params) and null params stay whole: delivered.
      gateway.send({'jsonrpc': '2.0', 'id': 'bare', 'method': 'sudo'});
      gateway.send({
        'jsonrpc': '2.0',
        'id': 'nullp',
        'method': 'sudo',
        'params': null,
      });
      await gateway.waitFor(
        () => gateway.responses.length >= 4 && delivered.length >= 2,
      );
      // Give dropped frames a chance to (not) answer.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final byId = {for (final r in gateway.responses) '${r['id']}': r};
      expect(byId.keys.toSet(), {'p1', 'm1', '7', '9'});
      expect((byId['p1']!['error'] as Map)['code'], -32601);
      expect((byId['m1']!['error'] as Map)['code'], -32600);
      expect((byId['7']!['error'] as Map)['code'], -32600);
      expect(byId['7']!['id'], 7);
      expect((byId['9']!['error'] as Map)['code'], -32601);
      expect(byId['9']!['id'], 9);
      expect(delivered, ['sudo', 'sudo']);
      // Replay: params non-Map declines -32601; bare replay delivers.
      gateway.responses.clear();
      delivered.clear();
      client.deliverOpenRequests([
        {'id': 'rp1', 'method': 'sudo', 'params': 'nope'},
        {'id': 'rp2', 'method': 'sudo'},
        {'id': 'rp3', 'method': 'sudo', 'params': null},
      ]);
      await gateway.waitFor(
        () => gateway.responses.isNotEmpty && delivered.length >= 2,
      );
      expect(gateway.responses, hasLength(1));
      expect(gateway.responses.single['id'], 'rp1');
      expect((gateway.responses.single['error'] as Map)['code'], -32601);
      expect(delivered, ['sudo', 'sudo']);
      // Canonical clarify selected answer: Map/List/bool never surface
      // (source pin; the answer path needs a canonical prompt owner).
      final ws = _src('lib/core/services/ws_client.dart');
      expect(ws, contains('String s => s'));
      expect(ws, contains('num n when n.isFinite => n.toString()'));
      expect(ws, isNot(contains("answer?.toString() ?? ''")));
    },
  );

  test('ws revise: params non-Map answering a pending id fails the '
      'pending caller, never -32601, never hangs', () async {
    HttpOverrides.global = null;
    final gateway = await _RawGateway.start();
    final client = WsClient(
      'http://127.0.0.1:${gateway.port}',
      ticket: 'fixture',
      profile: 'qa',
    );
    addTearDown(() async {
      client.close();
      await gateway.stop();
    });
    await client.connect();
    await gateway.waitSocket();
    // A real pending call: capture the numeric id we sent.
    Object? failure;
    var settled = false;
    unawaited(
      client
          .send('session.list', const {})
          .then<void>(
            (_) => settled = true,
            onError: (Object e) {
              failure = e;
              settled = true;
            },
          ),
    );
    await gateway.waitFor(
      () => gateway.requests.any((r) => r['method'] == 'session.list'),
    );
    final pendingId = gateway.requests.firstWhere(
      (r) => r['method'] == 'session.list',
    )['id'];
    expect(pendingId, isA<num>());
    gateway.responses.clear();
    // Same id + method + params non-Map: this answers our
    // pending call, it is not a server request to decline.
    gateway.send({
      'jsonrpc': '2.0',
      'id': pendingId,
      'method': 'session.list',
      'params': 42,
    });
    await gateway.waitFor(() => settled);
    expect(failure, isA<JsonRpcError>());
    expect(
      (failure! as JsonRpcError).message,
      contains('Malformed response frame'),
    );
    // No -32601 (or any response) was sent back for that id.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(
      gateway.responses.where((r) => r['id'] == pendingId),
      isEmpty,
      reason: '${gateway.responses}',
    );
  });

  testWidgets('kanban revise: partial-gap replay before snapshot succeeds '
      'delivers and toasts once; cursor advances after success', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final events = await KanbanEventsServer.start(tester);
    final delivered = <String>[];
    final api = KanbanReviewApi();
    final snapshotHold = Completer<void>();
    api.boardHoldAfterFirst = snapshotHold;
    // Cursor seeds at 12. Frame cursor 14 naming only id 14 is
    // a partial gap (13 unnamed): delivered, ack held.
    final frame = kanbanEventsFrame([
      {'id': 14, 'task_id': 't_run_1', 'kind': 'completed'},
    ], 14);
    events.onSocket = (socket, uri, index) async {
      // First dial and the post-success redial both replay the
      // same frame; neither replay may deliver again.
      socket.add(frame);
      if (index == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        socket.add(frame);
      }
    };
    final owner = kanbanReviewOwner(api.client, port: events.port);
    addTearDown(owner.close);
    await tester.pumpWidget(
      kanbanReviewApp(
        owner,
        live: true,
        onLiveEvents: (board, batch) => delivered.add(
          '$board:${batch.map((e) => '${e.id}:${e.kind}').join(',')}',
        ),
      ),
    );
    await kanbanLive(tester, const Duration(seconds: 2));
    expect(delivered, ['default:14:completed']);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Kanban t_run_1: completed'), findsOneWidget);
    // Toast expires with no queued duplicate behind it, while
    // the snapshot is still held and the cursor still held.
    await kanbanLive(tester, const Duration(seconds: 4));
    expect(find.byType(SnackBar), findsNothing);
    expect(delivered, ['default:14:completed']);
    // Snapshot now succeeds reporting latest 14: cursor
    // advances, held ids prune. Drop the socket; the redial
    // resumes from 14 and its replay delivers nothing.
    api.latestEventId = 14;
    snapshotHold.complete();
    await kanbanLive(tester, const Duration(seconds: 2));
    await tester.runAsync(() async {
      for (final socket in events.open.keys.toList()) {
        await socket.close(WebSocketStatus.goingAway);
      }
    });
    await kanbanLive(tester, const Duration(seconds: 6));
    expect(events.dials.last, {'profile': 'work', 'since': '14'});
    expect(delivered, ['default:14:completed']);
    await tester.pumpWidget(const SizedBox());
    await kanbanLive(tester, const Duration(seconds: 6));
    await events.close(tester);
  });

  test('survivor pins: room dedupe, board partial-gap, dock bounds, epoch', () {
    final bots = _src('lib/core/screens/bots_screen.dart');
    final teardownAt = bots.indexOf('void _teardownCanary');
    final clearAt = bots.indexOf('_deduper.clear()', teardownAt);
    expect(teardownAt, greaterThan(0));
    expect(clearAt, greaterThan(teardownAt));
    expect(clearAt - teardownAt, lessThan(600));
    final visibleAt = bots.indexOf(
      'if (!isWidgetRouteVisible(context, mounted: mounted)) return;',
    );
    final acceptAt = bots.indexOf('_deduper.accept');
    expect(visibleAt, greaterThan(0));
    expect(visibleAt, lessThan(acceptAt));
    final board = _src('lib/core/screens/kanban_board_screen.dart');
    expect(board, contains('final partialGap ='));
    expect(board, contains('frame.cursor - seen > namedFresh.length'));
    expect(board, contains('if (freshPlan == 2 || partialGap)'));
    // Named-fresh bounds both sides.
    expect(board, contains('event.id! > seen && event.id! <= frame.cursor'));
    // Epoch increments pinned per site, not a bare >= 2 count:
    // account change, owner/route change, board select, archive.
    expect(_count(board, '_boardEpoch++;'), 4);
    expect(
      _count(
        board,
        '_cancelRealtime();\n    // Cursor is per connection/profile scope: '
        'never carry it across.\n    _cursorByBoard.clear();\n    _boardEpoch++;',
      ),
      1,
    );
    expect(
      _count(
        board,
        '_cancelRealtime();\n      _cursorByBoard.clear();\n      _boardEpoch++;',
      ),
      1,
    );
    expect(
      _count(board, '_pendingInitialBoard = null;\n    _boardEpoch++;'),
      1,
    );
    expect(
      _count(
        board,
        'if (_effectiveSlug == slug) {\n            _boardEpoch++;',
      ),
      1,
    );
    // Dock namedIds bounds both sides.
    final dock = _src('lib/core/services/chat_kanban_dock.dart');
    expect(
      dock,
      contains('eventId != null && eventId > seen && eventId <= frame.cursor'),
    );
  });

  test('a11y tier1 pins: toggles, notice, slash, loading, liveRegion', () {
    const loading = 'semanticsLabel: context.sharedL10n.loading';
    final cron = _src('lib/core/screens/cron_screen.dart');
    final toggleAt = cron.indexOf('onTap: () => _toggleRuns(jobId)');
    expect(cron.substring(toggleAt, toggleAt + 900), contains('minHeight: 48'));
    expect(_count(cron, loading), 2);
    final kd = _src('lib/core/widgets/kanban_dock.dart');
    final kdToggleAt = kd.indexOf("ValueKey('classic-kanban-dock-toggle')");
    final kdAround = kd.substring(kdToggleAt - 500, kdToggleAt + 700);
    expect(kdAround, contains('container: true'));
    expect(kdAround, contains('onTap: () => setState(() => _open = !_open)'));
    expect(kdAround, contains('ExcludeSemantics'));
    expect(kdAround, contains('minHeight: 48'));
    final image = _src(
      'lib/core/widgets/image_recovery_capability_notice.dart',
    );
    expect(image, contains('container: true'));
    expect(image, contains('label: text'));
    expect(image, contains('minHeight: 48'));
    expect(image, contains('ExcludeSemantics'));
    final slash = _src('lib/core/widgets/slash_command_dropdown.dart');
    expect(slash, contains('container: true'));
    expect(slash, contains('button: true'));
    expect(slash, contains('label: command.description.isEmpty'));
    expect(slash, contains('minHeight: 48'));
    expect(slash, contains('ExcludeSemantics'));
    // Loading labels per file (exact counts; no unlabeled indicator
    // left in these files).
    const loadingCounts = {
      'lib/core/screens/memory_screen.dart': 2,
      'lib/core/screens/skills_screen.dart': 1,
      'lib/core/screens/workspace_profiles_screen.dart': 2,
      'lib/core/screens/workspace_workers_screen.dart': 1,
      'lib/core/screens/provider_usage_screen.dart': 2,
      'lib/core/screens/settings_screen.dart': 1,
      'lib/core/widgets/session_history_page.dart': 2,
      'lib/nextgen/ui/session_housekeeping_page.dart': 2,
    };
    for (final entry in loadingCounts.entries) {
      final text = _src(entry.key);
      expect(_count(text, loading), entry.value, reason: entry.key);
      expect(
        text,
        isNot(contains('const CircularProgressIndicator()')),
        reason: entry.key,
      );
      expect(
        text,
        isNot(contains('const LinearProgressIndicator()')),
        reason: entry.key,
      );
    }
    // Error liveRegions.
    for (final path in const [
      'lib/core/screens/host_operations_screen.dart',
      'lib/core/screens/model_admin_screen.dart',
      'lib/core/widgets/session_history_page.dart',
    ]) {
      expect(_src(path), contains('liveRegion: true'), reason: path);
    }
    expect(
      _src('lib/core/screens/host_operations_screen.dart'),
      contains("key: const Key('host-error')"),
    );
  });

  test('deps tier2 exact-pinned pubspec+lock, transitive lock pins', () {
    final pubspec = _src('pubspec.yaml');
    final lock = _src('pubspec.lock');
    const exact = {
      'markdown': '7.4.0',
      'highlight': '0.7.0',
      'flutter_markdown': '0.7.7+1',
      'shared_preferences': '2.5.6',
      'shared_preferences_platform_interface': '2.4.2',
      'path_provider': '2.1.6',
      'image_picker': '1.2.4',
      'share_plus': '12.0.2',
      'uuid': '4.7.0',
      'package_info_plus': '9.0.1',
      'speech_to_text': '7.5.0',
      'flutter_tts': '4.2.5',
      'video_player_win': '3.3.2',
      'msix': '3.18.0',
      'flutter_lints': '6.0.0',
      'video_player_platform_interface': '6.9.0',
      'build_runner': '2.15.1',
      'json_serializable': '6.15.2',
      // Revise: older exact deps labelled + pinned the same way
      // (versions already exact and locked; label only).
      'video_player': '2.14.1',
      'qr': '3.0.3',
      'path_provider_platform_interface': '2.1.3',
      'image': '4.13.1',
      'file_picker': '11.0.3',
      'desktop_drop': '0.8.4',
      'pasteboard': '0.6.2',
      'ffi': '2.2.0',
      'record': '7.2.0',
      'flutter_webrtc': '1.6.3',
      'audioplayers': '6.8.1',
      'xterm': '4.0.0',
      'flutter_rust_bridge': '2.13.0',
    };
    for (final entry in exact.entries) {
      final anchor =
          '\n  ${entry.key}: ${entry.value} # exact-pin review 2027-01-18';
      expect(_count(pubspec, anchor), 1, reason: entry.key);
      expect(
        _lockPinsExact(lock, entry.key, entry.value),
        isTrue,
        reason: entry.key,
      );
    }
    // SDK pairs stay caret/any with the reason on the line.
    expect(pubspec, contains('intl: ^0.20.2 # SDK pair'));
    expect(pubspec, contains('fake_async: any # SDK pair'));
    // Transitive lock-only pins.
    const transitive = {
      'pinenacl': '0.6.0',
      'csslib': '1.0.2',
      'petitparser': '7.0.2',
      'timezone': '0.11.2',
      'photo_view': '0.15.0',
      'mime': '2.0.0',
      'cross_file': '0.3.5+4',
    };
    for (final entry in transitive.entries) {
      expect(
        _lockPinsExact(lock, entry.key, entry.value),
        isTrue,
        reason: entry.key,
      );
    }
    // RegExp.escape fix: a dot in the version is not a wildcard.
    expect(_lockPinsExact(lock, 'markdown', '7x4x0'), isFalse);
  });

  test('CI pins: no privileged triggers, read-only top, checkout creds', () {
    final workflows = Directory('.github/workflows')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
        .toList();
    expect(workflows, hasLength(6));
    // Privileged triggers banned as YAML keys (multiline), so a
    // comment mentioning them cannot false-positive either way.
    // Revise: quoted keys ('workflow_run': / "workflow_run":)
    // are the same trigger to YAML and banned the same way.
    final privileged = RegExp(
      r'''^\s*['"]?(workflow_run|issue_comment|repository_dispatch|'''
      r'''pull_request_target)['"]?\s*:''',
      multiLine: true,
    );
    expect(privileged.hasMatch("  'workflow_run':"), isTrue);
    expect(privileged.hasMatch('  "pull_request_target":'), isTrue);
    expect(privileged.hasMatch('  workflow_dispatch:'), isFalse);
    final checkout = RegExp(r'uses:\s*actions/checkout@');
    for (final workflow in workflows) {
      final text = workflow.readAsStringSync();
      expect(privileged.hasMatch(text), isFalse, reason: workflow.path);
      expect(text, isNot(contains('head.sha')), reason: workflow.path);
      expect(text, isNot(contains('head.ref')), reason: workflow.path);
      expect(text, isNot(contains('head_ref')), reason: workflow.path);
      // Top-level permissions block: contents read, no write.
      final top = RegExp(
        r'^permissions:\n((?:  .*\n)+)',
        multiLine: true,
      ).firstMatch(text);
      expect(top, isNotNull, reason: workflow.path);
      expect(top!.group(1), contains('contents: read'), reason: workflow.path);
      expect(top.group(1), isNot(contains('write')), reason: workflow.path);
      // Every checkout drops persisted credentials.
      expect(
        _count(text, 'persist-credentials: false'),
        checkout.allMatches(text).length,
        reason: workflow.path,
      );
    }
    // Revise: job-level write allowlist is exact -- every
    // `<scope>: write` permission line in every workflow, no
    // more, no fewer. release publish+linux and release-apk-rust
    // publish-apk are the only jobs that may write contents
    // (integrate21: write only in publish).
    const writeAllowlist = {
      'apple-typecheck.yml': <String>[],
      'build-apk-rust.yml': <String>[],
      'native-server.yml': <String>[],
      'pr-quality.yml': <String>[],
      'release-apk-rust.yml': ['contents: write'],
      'release.yml': ['contents: write', 'contents: write'],
    };
    final writeLine = RegExp(r'^\s+([a-z][a-z-]*: write)\s*$', multiLine: true);
    for (final workflow in workflows) {
      final name = workflow.path.split('/').last;
      expect(
        writeLine
            .allMatches(workflow.readAsStringSync())
            .map((m) => m.group(1))
            .toList(),
        writeAllowlist[name],
        reason: workflow.path,
      );
    }
    expect(writeAllowlist.keys.toSet(), {
      for (final w in workflows) w.path.split('/').last,
    });
    // And each allowed write sits under its named job.
    final releaseApk = _src('.github/workflows/release-apk-rust.yml');
    expect(
      releaseApk,
      contains(
        '  publish-apk:\n    name: Verify and publish APK with Rust\n'
        '    needs: sign-apk\n    permissions:\n      contents: write',
      ),
    );
    final release = _src('.github/workflows/release.yml');
    expect(
      _count(
        release,
        '    name: Verify and publish signed release\n'
        '    needs: sign\n    permissions:\n      contents: write',
      ),
      1,
    );
    // Integrate23 split: linux build is read-only; the write
    // token moved to publish-linux (no checkout, no repo code).
    expect(
      _count(
        release,
        '  publish-linux:\n'
        '    name: Attach Linux builds to the GitHub release\n'
        '    permissions:\n      contents: write\n'
        '    needs: [linux]',
      ),
      1,
    );
    expect(
      _count(release, '    name: Build Linux x86_64 tarball and AppImage\n'),
      1,
    );
    // Signing job isolation landed in integrate21.
  });

  test(
    'l10n pins: parity, order, locale tag, locales, filler, placeholders',
    () {
      final en =
          jsonDecode(_src('lib/l10n/app_en.arb')) as Map<String, dynamic>;
      final enKeys = [
        for (final k in en.keys)
          if (!k.startsWith('@')) k,
      ];
      expect(en['@@locale'], 'en');
      // Filler ceilings measured at integrate19 editor time:
      // values identical to en with >= 3 words, per locale. The
      // ratchet only ever tightens; new filler fails here.
      const fillerCeiling = {
        'ar': 33,
        'de': 74,
        'es': 72,
        'fr': 72,
        'ja': 65,
        'ko': 66,
        'pl': 19,
        'pt': 75,
        'pt_BR': 75,
        'ru': 69,
        'uk': 40,
        'zh': 64,
        'zh_Hans': 64,
        'zh_Hant': 29,
      };
      // ICU-aware placeholder names: {name} or {name, plural|select|
      // number|date|time ...}; branch literal text like {Chats, 1 ..}
      // is not a placeholder.
      final placeholder = RegExp(
        r'\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*'
        r'(?:\}|\s*,\s*(?:plural|select|number|date|time)\b)',
      );
      Set<String> placeholders(Object? value) => value is String
          ? placeholder.allMatches(value).map((m) => m.group(1)!).toSet()
          : const {};
      for (final entry in fillerCeiling.entries) {
        final data =
            jsonDecode(_src('lib/l10n/app_${entry.key}.arb'))
                as Map<String, dynamic>;
        expect(data['@@locale'], entry.key, reason: entry.key);
        final keys = [
          for (final k in data.keys)
            if (!k.startsWith('@')) k,
        ];
        expect(keys.toSet(), enKeys.toSet(), reason: '${entry.key} key-set');
        expect(keys, enKeys, reason: '${entry.key} key order');
        var filler = 0;
        for (final key in enKeys) {
          final enValue = en[key];
          if (enValue is String &&
              data[key] == enValue &&
              enValue.trim().split(RegExp(r'\s+')).length >= 3) {
            filler++;
          }
          expect(
            placeholders(data[key]),
            placeholders(enValue),
            reason: '${entry.key} $key placeholders',
          );
        }
        expect(filler, lessThanOrEqualTo(entry.value), reason: entry.key);
      }
      expect(AppLocalizations.supportedLocales, const [
        Locale('ar'),
        Locale('de'),
        Locale('en'),
        Locale('es'),
        Locale('fr'),
        Locale('ja'),
        Locale('ko'),
        Locale('pl'),
        Locale('pt'),
        Locale('pt', 'BR'),
        Locale('ru'),
        Locale('uk'),
        Locale('zh'),
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      ]);
    },
  );
}

/// Minimal raw-frame gateway: upgrades /api/ws, says gateway.ready,
/// records every response frame the client sends back.
class _RawGateway {
  _RawGateway(this._server);

  final HttpServer _server;
  WebSocket? _socket;
  final List<Map<String, dynamic>> responses = [];
  final List<Map<String, dynamic>> requests = [];

  int get port => _server.port;

  static Future<_RawGateway> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final gateway = _RawGateway(server);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      gateway._socket = socket;
      socket.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'method': 'event',
          'params': {'type': 'gateway.ready', 'payload': <String, dynamic>{}},
        }),
      );
      socket.listen((message) {
        if (message is String) {
          final decoded = jsonDecode(message);
          if (decoded is Map<String, dynamic> &&
              (decoded.containsKey('error') || decoded.containsKey('result'))) {
            gateway.responses.add(decoded);
          } else if (decoded is Map<String, dynamic> &&
              decoded.containsKey('method')) {
            gateway.requests.add(decoded);
          }
        }
      });
    });
    return gateway;
  }

  void send(Map<String, dynamic> frame) => _socket!.add(jsonEncode(frame));

  Future<void> waitSocket() => waitFor(() => _socket != null);

  Future<void> waitFor(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue, reason: 'responses=$responses');
  }

  Future<void> stop() async {
    await _socket?.close();
    await _server.close(force: true);
  }
}
