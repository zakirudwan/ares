// Tests for the dormant Routines Inbox (`inbox.list`, `inbox.read`),
// adopted standalone from Ares v5.5.2: upstream tests 1-5 ported
// (model wire/-32601/rollback, page open+mark-read, empty->Scheduled),
// upstream test 6 (sidebar tile) deliberately NOT ported -- no sink
// is wired in this batch. A11y tests added for the folded fixes.
//
// Wire shapes pinned against:
// - `hermes-agent/tui_gateway/contracts/canonical.py` lines 517-554
//   (`InboxListParams`, `InboxItem`, `InboxListResult`, `InboxReadParams`,
//   `InboxReadResult`)
// - `hermes-agent/gateway/session_inbox.py` (`LIST_MAX = 200`, `list_items`,
//   `mark_read`)
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/connection.dart';
import 'package:hermes_android/core/models/session.dart';
import 'package:hermes_android/core/services/connection_manager.dart'
    show DashboardClient;
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/routines_inbox.dart';
import 'package:hermes_android/nextgen/nextgen_l10n.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart'
    show NextGenLook;
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/inbox_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

SavedConnection _connection() => SavedConnection(
  id: 'conn-inbox',
  label: 'Test Hermes',
  host: '127.0.0.1',
  port: 9119,
  apiKey: '',
  desktopGatewayUrl: 'http://127.0.0.1:9119',
  singleLogin: true,
  signInMethod: 'none',
);

typedef _RpcHandler =
    FutureOr<Map<String, dynamic>> Function(
      String method,
      Map<String, dynamic> params,
    );

class _FakeGateway extends NextGenGateway {
  _FakeGateway(_RpcHandler handler) : this._(_connection(), handler);

  _FakeGateway._(super.connection, this._handler)
    : super(
        dashboard: DashboardClient.fromConnection(
          connection,
          httpClient: MockClient((_) async => http.Response('{}', 200)),
        ),
      );

  final _RpcHandler _handler;
  final List<({String method, Map<String, dynamic> params})> calls = [];

  @override
  NgConnectionState get state =>
      const NgConnectionState(NgConnectionPhase.connected);

  @override
  Future<Map<String, dynamic>> call(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls.add((method: method, params: Map<String, dynamic>.of(params)));
    return await _handler(method, params);
  }
}

Map<String, dynamic> _inboxListPayload({
  List<Map<String, dynamic>>? items,
  int? unreadCount,
}) {
  // Exact `InboxListResult` / `InboxItem` wire shape from
  // `hermes-agent/tui_gateway/contracts/canonical.py:521-536`.
  final list =
      items ??
      [
        {
          'session_id': 'cron-run-1',
          'job_id': 'job-daily',
          'job_name': 'Daily Brief',
          'delivered_at': 1700000100.5,
          'preview': 'All 4 checks passed.',
          'unread': true,
          'running': false,
        },
        {
          'session_id': 'cron-run-2',
          'job_id': 'job-sync',
          'job_name': 'Repo Sync',
          'delivered_at': 1700000200.0,
          'preview': '',
          'unread': false,
          'running': true,
        },
      ];
  return {
    'items': list,
    'unread_count':
        unreadCount ?? list.where((item) => item['unread'] == true).length,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RoutinesInbox wire shapes and model', () {
    test(
      'pins inbox.list and inbox.read wire contracts and parses items',
      () async {
        final gateway = _FakeGateway((method, params) {
          if (method == 'inbox.list') {
            return _inboxListPayload();
          }
          if (method == 'inbox.read') {
            // Exact `InboxReadResult` from
            // `hermes-agent/tui_gateway/contracts/canonical.py:547-550`.
            return {
              'session_id': params['session_id'],
              'unread': !(params['read'] as bool),
            };
          }
          throw StateError('Unexpected method $method');
        });
        addTearDown(gateway.dispose);

        final model = NgRoutinesInboxModel(gateway);
        addTearDown(model.dispose);
        await model.refresh();

        expect(gateway.calls, isNotEmpty);
        expect(gateway.calls.first.method, 'inbox.list');
        expect(gateway.calls.first.params, {'limit': 200});

        expect(model.available, isTrue);
        expect(model.loaded, isTrue);
        expect(model.loadError, isNull);
        expect(model.unreadCount, 1);
        expect(model.items, hasLength(2));

        final first = model.items[0];
        expect(first.sessionId, 'cron-run-1');
        expect(first.jobId, 'job-daily');
        expect(first.jobName, 'Daily Brief');
        expect(first.deliveredAt, 1700000100.5);
        expect(first.preview, 'All 4 checks passed.');
        expect(first.unread, isTrue);
        expect(first.running, isFalse);

        final second = model.items[1];
        expect(second.sessionId, 'cron-run-2');
        expect(second.running, isTrue);
        expect(second.toSession().endedAt, isNull);
        expect(first.toSession().endedAt, 1700000100.5);

        await model.markRead('cron-run-1', read: true);
        final readCall = gateway.calls.last;
        expect(readCall.method, 'inbox.read');
        expect(readCall.params, {'session_id': 'cron-run-1', 'read': true});
        expect(model.items[0].unread, isFalse);
        expect(model.unreadCount, 0);
      },
    );

    test(
      'older gateway (-32601) hides inbox with no throw and no error noise',
      () async {
        var listCalls = 0;
        final gateway = _FakeGateway((method, params) {
          if (method == 'inbox.list') {
            listCalls++;
            throw JsonRpcError(method, 'Method not found', code: -32601);
          }
          throw StateError('Unexpected method $method');
        });
        addTearDown(gateway.dispose);

        final model = NgRoutinesInboxModel(
          gateway,
          tickCoalesce: const Duration(milliseconds: 10),
        );
        addTearDown(model.dispose);
        await model.refresh();

        expect(model.available, isFalse);
        expect(model.loaded, isFalse);
        expect(model.loadError, isNull);
        expect(model.items, isEmpty);
        expect(model.unreadCount, 0);

        final countAfterProbe = listCalls;
        // Subsequent sessions.changed events must not hammer an older gateway.
        gateway.debugEmit(
          StreamEvent(type: 'sessions.changed', data: const {}),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(listCalls, countAfterProbe);
      },
    );

    test(
      'rolls back optimistic markRead on failure and survives stale refresh',
      () async {
        final readGate = Completer<Map<String, dynamic>>();
        final gateway = _FakeGateway((method, params) {
          if (method == 'inbox.list') {
            return _inboxListPayload();
          }
          if (method == 'inbox.read') {
            return readGate.future;
          }
          throw StateError('Unexpected method $method');
        });
        addTearDown(gateway.dispose);

        final model = NgRoutinesInboxModel(gateway);
        addTearDown(model.dispose);
        await model.refresh();
        expect(model.unreadCount, 1);

        // Start markRead, then let a stale list response land before markRead settles.
        final writeFuture = model.markRead('cron-run-1', read: true);
        expect(model.items.first.unread, isFalse);
        expect(model.unreadCount, 0);

        await model.refresh();
        // Optimistic write stays intact despite the stale list saying unread=true.
        expect(model.items.first.unread, isFalse);
        expect(model.unreadCount, 0);

        // Now fail the write: state rolls back cleanly.
        readGate.completeError(
          JsonRpcError('inbox.read', 'permission_denied', code: 4001),
        );
        await expectLater(writeFuture, throwsA(isA<JsonRpcError>()));
        expect(model.items.first.unread, isTrue);
        expect(model.unreadCount, 1);
      },
    );
  });

  group('NgInboxPage widget tests', () {
    Future<void> pumpInboxPage(
      WidgetTester tester, {
      required NgRoutinesInboxModel model,
      required ValueChanged<Session> onOpen,
      VoidCallback? onOpenScheduled,
      Size size = const Size(420, 800),
      double textScale = 1.0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: nextGenTheme(Brightness.dark, NextGenLook()),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => NgLocalizationScope(
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
          home: NgInboxPage(
            model: model,
            onOpenSession: onOpen,
            onOpenScheduled: onOpenScheduled,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets(
      'shows items, live running badge, unread count, opens run and marks read',
      (tester) async {
        final opened = <Session>[];
        final gateway = _FakeGateway((method, params) {
          if (method == 'inbox.list') return _inboxListPayload();
          if (method == 'inbox.read') {
            return {
              'session_id': params['session_id'],
              'unread': !(params['read'] as bool),
            };
          }
          return const {};
        });
        addTearDown(gateway.dispose);

        final model = NgRoutinesInboxModel(gateway);
        addTearDown(model.dispose);
        await model.refresh();

        await pumpInboxPage(
          tester,
          model: model,
          onOpen: opened.add,
          size: const Size(320, 640),
          textScale: 2.0,
        );

        expect(find.text('Daily Brief'), findsOneWidget);
        expect(find.text('Repo Sync'), findsOneWidget);
        expect(find.text('Running'), findsOneWidget);
        expect(find.text('1 unread'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(
          find.byKey(const ValueKey('ng-inbox-item-cron-run-1')),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(opened, hasLength(1));
        expect(opened.single.id, 'cron-run-1');
        expect(
          gateway.calls.any(
            (c) =>
                c.method == 'inbox.read' &&
                c.params['session_id'] == 'cron-run-1' &&
                c.params['read'] == true,
          ),
          isTrue,
        );
      },
    );

    testWidgets('empty inbox offers button to Scheduled jobs', (tester) async {
      var scheduledOpened = false;
      final gateway = _FakeGateway((method, params) {
        if (method == 'inbox.list') {
          return _inboxListPayload(items: const [], unreadCount: 0);
        }
        return const {};
      });
      addTearDown(gateway.dispose);

      final model = NgRoutinesInboxModel(gateway);
      addTearDown(model.dispose);
      await model.refresh();

      await pumpInboxPage(
        tester,
        model: model,
        onOpen: (_) {},
        onOpenScheduled: () => scheduledOpened = true,
        size: const Size(1280, 800),
      );

      expect(find.text('Inbox is empty'), findsOneWidget);
      final scheduledSize = tester.getSize(
        find.byKey(const ValueKey('ng-inbox-open-scheduled')),
      );
      expect(scheduledSize.width, greaterThanOrEqualTo(48));
      expect(scheduledSize.height, greaterThanOrEqualTo(48));
      await tester.tap(find.byKey(const ValueKey('ng-inbox-open-scheduled')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(scheduledOpened, isTrue);
    });

    testWidgets(
      'a11y: one button node per row, toggle is a separate >=48dp node',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final opened = <Session>[];
        final gateway = _FakeGateway((method, params) {
          if (method == 'inbox.list') return _inboxListPayload();
          if (method == 'inbox.read') {
            return {
              'session_id': params['session_id'],
              'unread': !(params['read'] as bool),
            };
          }
          return const {};
        });
        addTearDown(gateway.dispose);
        final model = NgRoutinesInboxModel(gateway);
        addTearDown(model.dispose);
        await model.refresh();
        await pumpInboxPage(tester, model: model, onOpen: opened.add);

        // Combined label: job + Unread + preview on ONE button node.
        final row1 = find.bySemanticsLabel(
          RegExp(r'^Daily Brief · Unread · .*All 4 checks passed\.$'),
        );
        expect(row1, findsOneWidget);
        expect(tester.getSemantics(row1).flagsCollection.isButton, isTrue);
        // Running state is in the second row label, not colour-only.
        expect(
          find.bySemanticsLabel(RegExp(r'^Repo Sync · Running · ')),
          findsOneWidget,
        );
        // Toggle: own node/name, >=48dp, tapping it does not open the row.
        final toggle = find.byKey(
          const ValueKey('ng-inbox-toggle-read-cron-run-1'),
        );
        final toggleNode = tester.getSemantics(toggle);
        expect(
          toggleNode.label.contains('Mark as read') ||
              toggleNode.tooltip.contains('Mark as read'),
          isTrue,
          reason: 'label="${toggleNode.label}" tooltip="${toggleNode.tooltip}"',
        );
        expect(toggleNode.flagsCollection.isButton, isTrue);
        final toggleSize = tester.getSize(toggle);
        expect(toggleSize.width, greaterThanOrEqualTo(48));
        expect(toggleSize.height, greaterThanOrEqualTo(48));
        await tester.tap(toggle);
        await tester.pump(const Duration(milliseconds: 50));
        expect(opened, isEmpty);
        expect(model.items.first.unread, isFalse);
        semantics.dispose();
      },
    );

    testWidgets(
      'a11y: persistent search label, live-region results and clear target',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final gateway = _FakeGateway((method, params) {
          if (method == 'inbox.list') return _inboxListPayload();
          return const {};
        });
        addTearDown(gateway.dispose);
        final model = NgRoutinesInboxModel(gateway);
        addTearDown(model.dispose);
        await model.refresh();
        await pumpInboxPage(tester, model: model, onOpen: (_) {});

        // Label persists (visible labelText, not hint-only).
        expect(find.text('Filter inbox runs'), findsWidgets);
        await tester.enterText(
          find.byKey(const ValueKey('ng-inbox-search')),
          'daily',
        );
        await tester.pump(const Duration(milliseconds: 50));
        final status = find.byKey(const ValueKey('ng-inbox-search-status'));
        expect(status, findsOneWidget);
        expect(tester.getSemantics(status).label, contains('Daily Brief'));
        expect(
          tester.getSemantics(status).flagsCollection.isLiveRegion,
          isTrue,
        );
        final clear = find.byKey(const ValueKey('ng-inbox-clear-search'));
        final clearSize = tester.getSize(clear);
        expect(clearSize.width, greaterThanOrEqualTo(48));
        expect(clearSize.height, greaterThanOrEqualTo(48));

        await tester.enterText(
          find.byKey(const ValueKey('ng-inbox-search')),
          'zzz-no-match',
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.getSemantics(status).label, 'No matching actions');
        expect(
          tester.getSemantics(status).flagsCollection.isLiveRegion,
          isTrue,
        );
        semantics.dispose();
      },
    );

    testWidgets(
      'a11y: load error is localized live region, raw error never shown',
      (tester) async {
        final semantics = tester.ensureSemantics();
        const marker = 'RAW-LOAD-ERROR-MARKER-9f3';
        final gateway = _FakeGateway((method, params) {
          throw JsonRpcError(method, marker, code: 5001);
        });
        addTearDown(gateway.dispose);
        final model = NgRoutinesInboxModel(gateway);
        addTearDown(model.dispose);
        await model.refresh();
        expect(model.loadError, contains(marker));
        await pumpInboxPage(tester, model: model, onOpen: (_) {});

        expect(find.textContaining(marker), findsNothing);
        expect(find.bySemanticsLabel(RegExp(marker)), findsNothing);
        final error = find.bySemanticsLabel('Could not load Inbox');
        expect(error, findsOneWidget);
        expect(tester.getSemantics(error).flagsCollection.isLiveRegion, isTrue);
        final retry = find.byKey(const ValueKey('ng-inbox-retry'));
        final retrySize = tester.getSize(retry);
        expect(retrySize.width, greaterThanOrEqualTo(48));
        expect(retrySize.height, greaterThanOrEqualTo(48));
        semantics.dispose();
      },
    );

    testWidgets('a11y: loading spinner carries a semantics label', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final gate = Completer<Map<String, dynamic>>();
      final gateway = _FakeGateway((method, params) => gate.future);
      addTearDown(gateway.dispose);
      final model = NgRoutinesInboxModel(gateway);
      addTearDown(model.dispose);
      await pumpInboxPage(tester, model: model, onOpen: (_) {});
      expect(find.bySemanticsLabel('Loading'), findsWidgets);
      gate.complete(_inboxListPayload());
      await tester.pump(const Duration(milliseconds: 50));
      semantics.dispose();
    });
  });
}
