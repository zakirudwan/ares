// Integrate31: strict payload identity and malformed sibling declines.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/history/canonical_rewind.dart';
import 'package:hermes_android/core/models/gateway_approval.dart';
import 'package:hermes_android/core/services/canonical_wire.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/desktop_gateway_client.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_kanban_source.dart';

class _Spoof {
  const _Spoof(this.value);
  final String value;
  @override
  String toString() => value;
}

void main() {
  test('G1: session.updated accepts envelope-only or matching payload '
      'session_id and declines malformed/mismatched payloads including '
      'token and rewind', () {
    final wire = CanonicalWire(generationFor: (_) => 1);
    wire.noteEvent('session.info', 's1', {'revision': 5});
    expect(wire.revisionFor('s1'), 5);

    final badPayloads = <Map<String, dynamic>>[
      {'revision': 9, 'session_id': null},
      {'revision': 9, 'session_id': ''},
      {'revision': 9, 'session_id': 7},
      {'revision': 9, 'session_id': 'other'},
      {
        'revision': 9,
        'session_id': 'other',
        'operation': 'model',
        'status': 'confirmation_required',
        'confirm': 'token',
        'payload': {'model': 'm'},
      },
    ];
    for (final payload in badPayloads) {
      wire.noteEvent('session.updated', 's1', payload);
      expect(wire.revisionFor('s1'), 5, reason: '$payload');
    }
    // A mismatched token payload must not have stored a model confirmation.
    final unconfirmed = wire.prepare('config.set', {
      'session_id': 's1',
      'key': 'model',
      'value': 'm',
      'confirm_expensive_model': true,
    });
    expect(
      (unconfirmed.params['payload'] as Map).containsKey('confirm'),
      isFalse,
    );

    // A matching payload session_id is accepted.
    wire.noteEvent('session.updated', 's1', {
      'revision': 9,
      'session_id': 's1',
    });
    expect(wire.revisionFor('s1'), 9);

    // Envelope-only (no payload session_id) is still valid and stores the
    // model-confirmation token.
    wire.noteEvent('session.updated', 's1', {
      'revision': 10,
      'operation': 'model',
      'status': 'confirmation_required',
      'confirm': 'token',
      'payload': {'model': 'm'},
    });
    expect(wire.revisionFor('s1'), 10);
    final confirmed = wire.prepare('config.set', {
      'session_id': 's1',
      'key': 'model',
      'value': 'm',
      'confirm_expensive_model': true,
    });
    expect((confirmed.params['payload'] as Map)['confirm'], 'token');

    final revisions = CanonicalSessionRevisions();
    revisions.noteEvent('session.info', 's1', {'revision': 5});
    expect(revisions.of('s1'), 5);
    for (final payload in <Map<String, dynamic>>[
      {'revision': 9, 'session_id': null},
      {'revision': 9, 'session_id': ''},
      {'revision': 9, 'session_id': 7},
      {'revision': 9, 'session_id': 'other'},
    ]) {
      revisions.noteEvent('session.updated', 's1', payload);
      expect(revisions.of('s1'), 5, reason: '$payload');
    }
    revisions.noteEvent('session.updated', 's1', {
      'revision': 9,
      'session_id': 's1',
    });
    expect(revisions.of('s1'), 9);
    revisions.noteEvent('session.updated', 's1', {'revision': 10});
    expect(revisions.of('s1'), 10);
  });

  test('G1: parseGatewayEvent declines session.updated payload session_id '
      'mismatch without overwriting; envelope-only stays valid', () {
    final mismatch = WsClient.parseGatewayEvent({
      'type': 'session.updated',
      'session_id': 's1',
      'payload': {'revision': 9, 'session_id': 'other'},
    });
    expect(mismatch, isNull, reason: 'mismatched payload session_id');

    for (final bad in <Object?>[null, '', 7]) {
      final event = WsClient.parseGatewayEvent({
        'type': 'session.updated',
        'session_id': 's1',
        'payload': {'revision': 9, 'session_id': bad},
      });
      expect(event, isNull, reason: 'payload session_id=$bad');
    }

    final envelopeOnly = WsClient.parseGatewayEvent({
      'type': 'session.updated',
      'session_id': 's1',
      'payload': {'revision': 9},
    });
    expect(envelopeOnly, isNotNull);
    expect(envelopeOnly!.sessionId, 's1');
    expect(envelopeOnly.data['session_id'], 's1');

    final matching = WsClient.parseGatewayEvent({
      'type': 'session.updated',
      'session_id': 's1',
      'payload': {'revision': 9, 'session_id': 's1'},
    });
    expect(matching, isNotNull);
    expect(matching!.data['session_id'], 's1');
  });

  test('G2: approval identities never stringify and must be non-empty '
      'Strings when present and non-null', () {
    for (final field in const ['run_id', 'request_id', 'server_request_id']) {
      for (final bad in <Object?>[
        const _Spoof('x1'),
        7,
        true,
        ['x1'],
        '',
      ]) {
        expect(
          () => GatewayApprovalRequest.fromEventData({
            'command': 'ls',
            'choices': ['once', 'deny'],
            field: bad,
          }),
          throwsA(isA<GatewayApprovalPlanError>()),
          reason: '$field $bad',
        );
      }
    }
    expect(
      () => GatewayApprovalRequest.fromEventData({
        'command': 'ls',
        'choices': ['once', 'deny'],
        '_run_event': {'run_id': ''},
      }),
      throwsA(isA<GatewayApprovalPlanError>()),
    );
    final ok = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'choices': ['once', 'deny'],
      '_run_event': {'run_id': 'r1'},
      'request_id': 'q1',
      'server_request_id': 'srv1',
    });
    expect(ok.runId, 'r1');
    expect(ok.requestId, 'q1');
    final canonical = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'choices': ['once', 'deny'],
      'prompt_id': '',
      'request_id': 'legacy-id',
    });
    expect(canonical.requestId, isNull);
    expect(canonical.canonicalControl, isTrue);
  });

  test('G2 B1: null run_id/request_id are absent legacy identities; '
      'non-string/empty still decline', () {
    final absent = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'choices': ['once', 'deny'],
      'run_id': null,
      'request_id': null,
      'server_request_id': null,
      '_run_event': {'run_id': null},
    });
    expect(absent.runId, isNull);
    expect(absent.requestId, isNull);
    expect(absent.canonicalControl, isFalse);

    final legacyFallback = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'choices': ['once', 'deny'],
      'run_id': null,
      'request_id': null,
      'server_request_id': 'srv1',
      '_run_event': {'run_id': 'r1'},
    });
    expect(legacyFallback.runId, 'r1');
    expect(legacyFallback.requestId, 'srv1');
    expect(legacyFallback.canonicalControl, isFalse);

    for (final field in const ['run_id', 'request_id', 'server_request_id']) {
      for (final bad in <Object?>[7, true, '', const _Spoof('x1')]) {
        expect(
          () => GatewayApprovalRequest.fromEventData({
            'command': 'ls',
            'choices': ['once', 'deny'],
            field: bad,
          }),
          throwsA(isA<GatewayApprovalPlanError>()),
          reason: '$field $bad',
        );
      }
    }
    for (final bad in <Object?>[7, true, '']) {
      expect(
        () => GatewayApprovalRequest.fromEventData({
          'command': 'ls',
          'choices': ['once', 'deny'],
          '_run_event': {'run_id': bad},
        }),
        throwsA(isA<GatewayApprovalPlanError>()),
        reason: '_run_event.run_id $bad',
      );
    }
  });

  test('Kanban F1: strict non-negative integral frame ids decline the whole '
      'frame without advancing the cursor', () async {
    for (final bad in <Object?>[
      -1,
      1.5,
      double.infinity,
      double.nan,
      '20',
    ]) {
      expect(
        KanbanBoardSnapshot.fromJson({
          'columns': const [],
          'latest_event_id': bad,
        }).latestEventId,
        0,
        reason: '$bad',
      );
    }
    // Pinned decision: an integral JSON double is its exact integer.
    expect(
      KanbanBoardSnapshot.fromJson({
        'columns': const [],
        'latest_event_id': 20.0,
      }).latestEventId,
      20,
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      if (req.uri.path == '/auth/password-login') {
        req.response.headers.set('set-cookie', 'hermes_session_at=cookie-1');
        req.response.write(jsonEncode({'ok': true}));
        await req.response.close();
        return;
      }
      if (req.uri.path == '/api/auth/ws-ticket') {
        req.response.write(
          jsonEncode({'ticket': 'one-use-kanban-ticket', 'ttl_seconds': 30}),
        );
        await req.response.close();
        return;
      }
      if (req.uri.path == '/api/ws') {
        final ws = await WebSocketTransformer.upgrade(
          req,
          protocolSelector: (_) => 'hermes-gateway-v1',
        );
        ws.add(
          jsonEncode({
            'jsonrpc': '2.0',
            'method': 'event',
            'params': {
              'type': 'gateway.ready',
              'payload': {
                'replay_epoch': 'fixture',
                'session_authority': true,
              },
            },
          }),
        );
        ws.listen((raw) {
          final frame = jsonDecode(raw as String) as Map<String, dynamic>;
          ws.add(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': frame['id'],
              'result': <String, dynamic>{},
            }),
          );
        });
        return;
      }
      if (req.uri.path == '/api/plugins/kanban/events') {
        final ws = await WebSocketTransformer.upgrade(req);
        Map<String, Object?> event(Object id) => {
          'id': id,
          'task_id': 't_live_1',
          'kind': 'completed',
          'created_at': 1700000000,
        };
        for (final bad in <Map<String, Object?>>[
          {'cursor': -1, 'events': const []},
          {'cursor': 1.5, 'events': const []},
          {
            'cursor': 10,
            'events': [event(999)],
          },
          {
            'cursor': 10,
            'events': [event(-1)],
          },
          {
            'cursor': 10,
            'events': [event(1.5)],
          },
          {
            'cursor': 10,
            'events': [event(1), 'not-a-map'],
          },
          {
            'cursor': 10,
            'events': [event(1), event(11)],
          },
          {
            'cursor': 10,
            'events': [event(2), event(2)],
          },
        ]) {
          ws.add(jsonEncode(bad));
        }
        ws.add(
          jsonEncode({
            'cursor': 20.0,
            'events': [event(20.0)],
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await ws.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });

    final conn = SavedConnection(
      id: 'c-kanban-f1',
      label: 'Loopback Kanban F1',
      host: '127.0.0.1',
      port: server.port,
      apiKey: 'secret-api-key-never-in-url',
      dashboardUsername: 'admin',
      dashboardPassword: 'secret-password',
      dashboardPortOverride: server.port,
      desktopGatewayUrl: 'http://127.0.0.1:${server.port}',
      gatewayProfile: 'work',
    );
    final gateway = DesktopGatewayClient.fromConnection(conn);
    gateway.setReconnectAllowed(false);
    addTearDown(gateway.close);
    final pane = gateway.workspace.pane();
    addTearDown(pane.close);
    final target = await pane.bind(gateway.workspace.route());

    final frames = <KanbanEventsFrame>[];
    final first = Completer<KanbanEventsFrame>();
    final sub = await target.watchKanbanEvents(
      board: 'ops-board',
      since: 10,
      onFrame: (frame) {
        frames.add(frame);
        if (!first.isCompleted) first.complete(frame);
      },
    );
    expect(sub, isNotNull);
    addTearDown(() => sub!.cancel());

    final frame = await first.future.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(frames, hasLength(1));
    expect(frame.cursor, 20);
    expect(frame.events.single.id, 20);
  });

  test('Kanban F3: duplicate snapshot column names decline; malformed '
      'snapshot siblings still drop per Tier 6', () {
    for (final name in ['ready', 'ops-board']) {
      expect(
        () => KanbanBoardSnapshot.fromJson({
          'columns': [
            {'name': name, 'tasks': const []},
            {'name': name, 'tasks': const []},
          ],
        }),
        throwsA(isA<KbPlanError>()),
        reason: name,
      );
    }

    final snap = KanbanBoardSnapshot.fromJson({
      'columns': [
        'not-a-map',
        {'name': 7, 'tasks': const []},
        {
          'name': 'ready',
          'tasks': [
            {'id': 't_keep', 'title': 'Keep', 'status': 'ready'},
          ],
        },
      ],
      'latest_event_id': 7,
    });
    expect(snap.columns.map((c) => c.name), contains('ready'));
    expect(
      snap.columns.firstWhere((c) => c.name == 'ready').tasks.single.id,
      't_keep',
    );
    expect(snap.latestEventId, 7);
  });

  test(
    'Kanban F2: pending cursor accepts lag <=10000, rejects absurd frame '
    'cursors, and snapshot latest still acks',
    () async {
      SharedPreferences.setMockInitialValues({});

      Future<(FakeKanbanSource, ChatKanbanDockController)> open({
        int latest = 10,
      }) async {
        final source = FakeKanbanSource()..latestEventId = latest;
        source.put('default', {
          'id': 't_1',
          'title': 'Ship',
          'status': 'running',
          'assignee': 'builder',
          'session_id': 'chat-a',
        });
        final dock = ChatKanbanDockController(
          connectionId: 'conn-a',
          profile: 'work',
          openSource: () => source,
          pollInterval: const Duration(hours: 1),
        )..setChat(primaryId: 'chat-a');
        dock.attach();
        await pumpEventQueue();
        await pumpEventQueue();
        return (source, dock);
      }

      // Pin 19 -> 20 is a valid pending cursor.
      var (source, dock) = await open();
      expect(source.requests, contains('watch:default@10'));
      source.latestEventId = 19;
      source.emit('default', [
        {'id': 20, 'task_id': 't_other', 'kind': 'completed'},
      ]);
      await pumpEventQueue();
      await pumpEventQueue();
      unawaited(source.drop('default'));
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();
      expect(source.requests.last, 'watch:default@20');
      dock.dispose();

      // Boundary: lag exactly 10000 from seen is accepted.
      (source, dock) = await open();
      final readsAtBoundary = source.count('board:default');
      source.latestEventId = 10 + 10000;
      source.emit('default', const []);
      await pumpEventQueue();
      await pumpEventQueue();
      expect(source.count('board:default'), readsAtBoundary + 1);
      unawaited(source.drop('default'));
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();
      expect(source.requests.last, 'watch:default@10010');
      dock.dispose();

      // Absurd lag (10001) is declined whole: no read, no pending cursor,
      // and the stream re-dials from the last acked cursor.
      (source, dock) = await open();
      final readsBeforeAbsurd = source.count('board:default');
      source.latestEventId = 10 + 10001;
      source.emit('default', const []);
      await pumpEventQueue();
      await pumpEventQueue();
      expect(source.count('board:default'), readsBeforeAbsurd);
      unawaited(source.drop('default'));
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();
      expect(source.requests.last, 'watch:default@10');
      dock.dispose();

      // Snapshot latestEventId is authoritative and may ack far beyond the
      // frame lag bound.
      (source, dock) = await open(latest: 50000);
      expect(source.requests, contains('watch:default@50000'));
      unawaited(source.drop('default'));
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();
      expect(source.requests.last, 'watch:default@50000');
      dock.dispose();
    },
  );

  test('Kanban F4 pin: snapshot refresh writes the cursor to the captured '
      'slug, never to a later _effectiveSlug', () {
    final board = File(
      'lib/core/screens/kanban_board_screen.dart',
    ).readAsStringSync();
    expect(
      board,
      contains(
        'Future<void> _refreshSnapshot(String slug, String? queryBoard) async {',
      ),
    );
    expect(board, contains('_refreshSnapshot(slug, queryBoard)'));
    expect(
      board,
      contains('_cursorByBoard[slug] = snap.latestEventId;'),
    );
    expect(board, isNot(contains('_cursorByBoard[_effectiveSlug]')));
  });
}
