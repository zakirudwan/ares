// Tests for the dormant session-housekeeping leaf (Ares v5.5.2 port).
//
// Wire shapes pinned against:
// - `hermes-agent/hermes_cli/web_routers/sessions.py`:
//   - `POST /api/sessions/bulk-delete` (lines 587-623)
//   - `POST /api/sessions/import` (lines 626-642)
//   - `GET /api/sessions/empty/count` (lines 645-650)
//   - `DELETE /api/sessions/empty` (lines 653-676)
//   - `GET /api/sessions/stats` (lines 679-700)
//   - `GET /api/sessions/{session_id}/export` (lines 1249-1281)
//   - `POST /api/sessions/prune` (lines 1284-1306; `_prune_sessions` 114-146)
// - `hermes-agent/hermes_cli/web_models.py` lines 301-309, 336-361
//
// Major logic changes over upstream, each covered below: import confirm
// preview after a dry parse (cancel = zero sink), import caps (file
// <= 10 MiB before parse, <= 500 sessions, <= 20000 messages, abort
// whole), synchronous busy lock, profile/connection fence before every
// sink, generic localized errors (never raw), 100-row list warning, and
// a11y (checkbox label, prune chip unit, live status).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/session_housekeeping.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_l10n.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/session_housekeeping_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

SavedConnection _connection({
  String id = 'conn-hk',
  String? profile = 'work',
}) => SavedConnection(
  id: id,
  label: 'Test Hermes',
  host: '127.0.0.1',
  port: 9119,
  apiKey: '',
  desktopGatewayUrl: 'http://127.0.0.1:9119',
  gatewayProfile: profile,
  singleLogin: true,
  signInMethod: 'none',
);

DashboardClient _dashboard(
  MockClientHandler handler, {
  String? profile = 'work',
}) => DashboardClient(
  host: '127.0.0.1',
  port: 9119,
  gatewayProfile: profile,
  deploymentToken: 'test-token',
  httpClient: MockClient(handler),
);

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json'},
);

Map<String, dynamic> _chat(String id, String title, int messages) => {
  'id': id,
  'title': title,
  'source': 'gui',
  'message_count': messages,
  'started_at': 1700000000.0,
  'last_active': 1700000100.0,
};

/// In-memory housekeeping gateway. [sinks] records every destructive or
/// importing call, in order, so cancel/fence/cap tests can prove zero
/// mutation.
class _HkServer {
  _HkServer({
    this.total = 5,
    List<Map<String, dynamic>>? sessions,
    this.failStats = false,
    this.failDeleteEmpty = false,
  }) : sessions =
           sessions ??
           [_chat('chat-1', 'Alpha chat', 4), _chat('chat-2', 'Beta chat', 2)];

  int total;
  int emptyCount = 3;
  List<Map<String, dynamic>> sessions;
  final bool failStats;
  final bool failDeleteEmpty;
  int statsReads = 0;
  int prunePreviews = 0;
  final List<String> sinks = [];

  DashboardClient dashboard({String? profile = 'work'}) =>
      _dashboard(_handle, profile: profile);

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    if (request.method == 'GET' && path == '/api/sessions/stats') {
      statsReads++;
      if (failStats) {
        return _json({'detail': 'SECRET_RAW_STATS'}, status: 500);
      }
      return _json({
        'total': total,
        'active_store': total,
        'archived': 0,
        'messages': 42,
        'by_source': {'gui': total},
      });
    }
    if (request.method == 'GET' && path == '/api/sessions/empty/count') {
      return _json({'count': emptyCount});
    }
    if (request.method == 'GET' && path == '/api/sessions') {
      return _json({'sessions': sessions, 'total': total});
    }
    if (request.method == 'DELETE' && path == '/api/sessions/empty') {
      sinks.add('delete-empty');
      if (failDeleteEmpty) {
        return _json({'detail': 'SECRET_RAW_DELETE'}, status: 500);
      }
      final removed = emptyCount;
      emptyCount = 0;
      total -= removed;
      return _json({'ok': true, 'deleted': removed});
    }
    if (request.method == 'POST' && path == '/api/sessions/bulk-delete') {
      sinks.add('bulk-delete');
      final ids = List<String>.from(
        (jsonDecode(request.body) as Map)['ids'] as List,
      );
      sessions = sessions.where((row) => !ids.contains(row['id'])).toList();
      total -= ids.length;
      return _json({
        'ok': true,
        'deleted': ids.length,
        'skipped_active': <String>[],
      });
    }
    if (request.method == 'POST' && path == '/api/sessions/prune') {
      final body = jsonDecode(request.body) as Map;
      if (body['dry_run'] == true) {
        prunePreviews++;
        return _json({
          'ok': true,
          'removed': 0,
          'matched': 2,
          'skipped_open': 1,
          'sessions': <Object>[],
        });
      }
      sinks.add('prune');
      total = 0;
      return _json({'ok': true, 'removed': 2, 'skipped_open': 1});
    }
    if (request.method == 'GET' && path == '/api/sessions/chat-1/export') {
      return _json({'id': 'chat-1', 'title': 'Alpha chat', 'messages': []});
    }
    if (request.method == 'GET' && path.endsWith('/mutation-snapshot')) {
      return _json({'exists': false});
    }
    if (request.method == 'POST' && path == '/api/sessions/import') {
      sinks.add('import');
      total += 1;
      return _json({
        'ok': true,
        'imported': 1,
        'skipped': 0,
        'imported_ids': ['imported-1'],
        'skipped_ids': <String>[],
        'revision': 1,
      });
    }
    return _json({'detail': 'Not Found'}, status: 404);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SessionHousekeepingClient wire shapes', () {
    test('pins all 7 REST routes, query/body shapes and responses', () async {
      final seen = <({String method, Uri uri, Object? body})>[];
      final dashboard = _dashboard((request) async {
        final raw = request.body.isEmpty ? null : jsonDecode(request.body);
        seen.add((method: request.method, uri: request.url, body: raw));
        final path = request.url.path;
        if (request.method == 'GET' && path == '/api/sessions/stats') {
          return _json({
            'total': 12,
            'active_store': 9,
            'archived': 3,
            'messages': 340,
            'by_source': {'gui': 7, 'cli': 5},
          });
        }
        if (request.method == 'GET' && path == '/api/sessions/empty/count') {
          return _json({'count': 4});
        }
        if (request.method == 'DELETE' && path == '/api/sessions/empty') {
          return _json({'ok': true, 'deleted': 4});
        }
        if (request.method == 'POST' && path == '/api/sessions/bulk-delete') {
          return _json({
            'ok': true,
            'deleted': 2,
            'skipped_active': ['s-live'],
          });
        }
        if (request.method == 'POST' && path == '/api/sessions/prune') {
          final map = raw as Map<String, dynamic>;
          if (map['dry_run'] == true) {
            return _json({
              'ok': true,
              'removed': 0,
              'matched': 5,
              'skipped_open': 1,
              'oldest_last_active': 1700000000.0,
              'newest_last_active': 1700500000.0,
              'sessions': <Object>[],
            });
          }
          return _json({'ok': true, 'removed': 5, 'skipped_open': 1});
        }
        if (request.method == 'GET' && path == '/api/sessions/s-1/export') {
          return _json({
            'id': 's-1',
            'source': 'gui',
            'title': 'Exported chat',
            'messages': [
              {'id': 1, 'role': 'user', 'content': 'hi'},
            ],
          });
        }
        if (request.method == 'GET' &&
            path == '/api/sessions/s-1/mutation-snapshot') {
          return _json({'exists': false});
        }
        if (request.method == 'POST' && path == '/api/sessions/import') {
          return _json({
            'ok': true,
            'imported': 1,
            'skipped': 0,
            'imported_ids': ['s-1'],
            'skipped_ids': <String>[],
            'revision': 1,
          });
        }
        return _json({'detail': 'Not Found'}, status: 404);
      });
      addTearDown(dashboard.close);

      final client = SessionHousekeepingClient(
        dashboard,
        profile: 'work',
        newRequestId: () => 'req-fixed-1',
      );

      final stats = await client.getStats();
      expect(stats, isNotNull);
      expect(stats!.total, 12);
      expect(stats.activeStore, 9);
      expect(stats.archived, 3);
      expect(stats.messages, 340);
      expect(stats.bySource, {'gui': 7, 'cli': 5});
      expect(seen.last.uri.queryParameters['profile'], 'work');

      expect(await client.countEmptySessions(), 4);
      expect(seen.last.uri.path, '/api/sessions/empty/count');
      expect(seen.last.uri.queryParameters['profile'], 'work');

      final emptyRes = await client.deleteEmptySessions();
      expect(emptyRes.deleted, 4);
      expect(seen.last.method, 'DELETE');
      expect(seen.last.uri.path, '/api/sessions/empty');
      expect(seen.last.uri.queryParameters['profile'], 'work');

      final bulkRes = await client.bulkDeleteSessions(['s-1', 's-2', 's-live']);
      expect(bulkRes.deleted, 2);
      expect(bulkRes.skippedActive, ['s-live']);
      expect(seen.last.method, 'POST');
      expect(seen.last.uri.path, '/api/sessions/bulk-delete');
      expect(seen.last.body, {
        'ids': ['s-1', 's-2', 's-live'],
        'profile': 'work',
      });

      final preview = await client.previewPrune(
        olderThanDays: 30,
        includeArchived: true,
      );
      expect(preview.matched, 5);
      expect(preview.skippedOpen, 1);
      expect(seen.last.body, {
        'older_than_days': 30.0,
        'include_archived': true,
        'dry_run': true,
        'profile': 'work',
      });

      final pruned = await client.pruneSessions(
        olderThanDays: 30,
        includeArchived: true,
      );
      expect(pruned.removed, 5);
      expect(pruned.skippedOpen, 1);
      expect(seen.last.body, {
        'older_than_days': 30.0,
        'include_archived': true,
        'dry_run': false,
        'profile': 'work',
      });

      final exported = await client.exportSessionJson('s-1');
      expect(seen.last.method, 'GET');
      expect(seen.last.uri.path, '/api/sessions/s-1/export');
      expect(seen.last.uri.queryParameters['profile'], 'work');

      // Round-trip: parse exported single-session JSON and import it.
      final parsedSessions = parseSessionImportJson(exported);
      expect(parsedSessions, hasLength(1));
      final imported = await client.importSessions(parsedSessions);
      expect(imported.imported, 1);
      expect(imported.skipped, 0);
      expect(imported.importedIds, ['s-1']);
      expect(seen.last.method, 'POST');
      expect(seen.last.uri.path, '/api/sessions/import');
      expect(seen.last.body, {
        'request_id': 'req-fixed-1',
        'expected_revision': 0,
        'sessions': parsedSessions,
        'profile': 'work',
      });
    });

    test(
      'older gateway (404) hides stats and empty count with no throw',
      () async {
        final dashboard = _dashboard(
          (_) async => _json({'detail': 'Not Found'}, status: 404),
          profile: null,
        );
        addTearDown(dashboard.close);

        final client = SessionHousekeepingClient(dashboard);
        expect(await client.getStats(), isNull);
        expect(await client.countEmptySessions(), isNull);
        await expectLater(
          client.deleteEmptySessions(),
          throwsA(isA<SessionHousekeepingUnsupportedException>()),
        );
      },
    );

    test(
      'parseSessionImportJson accepts envelope, array, and single session',
      () {
        expect(
          parseSessionImportJson('{"id":"a","messages":[]}'),
          hasLength(1),
        );
        expect(
          parseSessionImportJson('{"sessions":[{"id":"a"},{"id":"b"}]}'),
          hasLength(2),
        );
        expect(parseSessionImportJson('[{"id":"a"},{"id":"b"}]'), hasLength(2));
        expect(() => parseSessionImportJson('{}'), throwsFormatException);
        expect(() => parseSessionImportJson('[]'), throwsFormatException);
      },
    );

    test('import caps abort whole at 500 sessions / 20000 messages', () {
      String sessionsJson(int count, int messagesEach) => jsonEncode({
        'sessions': [
          for (var i = 0; i < count; i++)
            {
              'id': 's-$i',
              'messages': [
                for (var m = 0; m < messagesEach; m++) {'role': 'user'},
              ],
            },
        ],
      });
      // Boundaries pass.
      expect(parseSessionImportJson(sessionsJson(500, 0)), hasLength(500));
      expect(
        sessionImportMessageCount(
          parseSessionImportJson(sessionsJson(1, 20000)),
        ),
        20000,
      );
      // One past each cap aborts the whole parse.
      expect(
        () => parseSessionImportJson(sessionsJson(501, 0)),
        throwsFormatException,
      );
      expect(
        () => parseSessionImportJson(sessionsJson(1, 20001)),
        throwsFormatException,
      );
      expect(
        () => parseSessionImportJson(sessionsJson(2, 10001)),
        throwsFormatException,
      );
      // File cap is decided before parse, on byte length.
      expect(
        exceedsSessionImportFileCap('x' * sessionImportMaxFileBytes),
        isFalse,
      );
      expect(
        exceedsSessionImportFileCap('x' * (sessionImportMaxFileBytes + 1)),
        isTrue,
      );
    });
  });

  group('NgSessionHousekeepingPage widget tests', () {
    Future<void> pumpPage(
      WidgetTester tester, {
      required DashboardClient dashboard,
      VoidCallback? onSessionsMutated,
      SessionExportFileSaver? saveExportFile,
      SessionImportFilePicker? pickImportFile,
      ValueNotifier<NextGenGateway>? gatewayNotifier,
      Size size = const Size(320, 700),
      double textScale = 2.0,
    }) async {
      SharedPreferences.setMockInitialValues(const {});
      final prefs = await SharedPreferences.getInstance();
      final connManager = ConnectionManager(prefs);
      final notifier =
          gatewayNotifier ??
          ValueNotifier(NextGenGateway(_connection(), dashboard: dashboard));
      if (gatewayNotifier == null) {
        addTearDown(notifier.value.dispose);
      }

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
          home: ValueListenableBuilder<NextGenGateway>(
            valueListenable: notifier,
            builder: (context, gateway, _) => NgScope(
              connManager: connManager,
              gateway: gateway,
              connections: [gateway.connection],
              switchTo: (_) async {},
              addGateway: () async {},
              signOut: (_) async {},
              reload: () async {},
              signInAgain: () async {},
              child: NgSessionHousekeepingPage(
                onSessionsMutated: onSessionsMutated,
                saveExportFile: saveExportFile ?? defaultSaveSessionExportFile,
                pickImportFile: pickImportFile ?? defaultPickSessionImportFile,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> revealAndTap(
      WidgetTester tester,
      Finder target, {
      double delta = 200,
    }) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          target,
          delta,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await tester.ensureVisible(target);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(target);
    }

    testWidgets(
      'confirms counts and reads back after delete empty, bulk delete, prune, export and import',
      (tester) async {
        final server = _HkServer();
        var mutatedCallbacks = 0;
        final savedExports = <({String filename, String content})>[];

        await pumpPage(
          tester,
          dashboard: server.dashboard(),
          onSessionsMutated: () => mutatedCallbacks++,
          saveExportFile:
              ({required title, required filename, required content}) async {
                savedExports.add((filename: filename, content: content));
                return true;
              },
          pickImportFile: () async => jsonEncode({
            'sessions': [
              {
                'id': 'imported-1',
                'source': 'gui',
                'messages': [
                  {'role': 'user', 'content': 'hi'},
                  {'role': 'assistant', 'content': 'hello'},
                ],
              },
              {'id': 'imported-2', 'source': 'gui', 'messages': []},
            ],
          }),
          size: const Size(320, 720),
          textScale: 2.0,
        );

        expect(find.byKey(const ValueKey('ng-hk-stats-card')), findsOneWidget);
        expect(find.text('Delete empty chats (3)'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 1. Export chat-1 as JSON.
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-export-chat-1')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(savedExports, hasLength(1));
        expect(savedExports.single.filename, 'session-chat-1.json');

        // 2. Delete empty chats: must confirm naming count (3) and read back.
        final readsBeforeEmpty = server.statsReads;
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-delete-empty')),
          delta: -200,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Delete 3 empty chats?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(server.statsReads, greaterThan(readsBeforeEmpty));
        expect(find.text('No empty chats to delete'), findsOneWidget);
        expect(mutatedCallbacks, 1);

        // 3. Multi-select bulk delete: select 2 chats, confirm naming count 2.
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-check-chat-1')),
        );
        await tester.pump(const Duration(milliseconds: 20));
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-check-chat-2')),
        );
        await tester.pump(const Duration(milliseconds: 20));

        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-bulk-delete')),
          delta: -200,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Delete 2 chats?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(mutatedCallbacks, 2);

        // 4. Prune by age: preview -> confirm naming matched count 2 -> prune -> read-back.
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-prune')),
          delta: -200,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final previewBtn = find.byKey(
          const ValueKey('ng-hk-prune-preview-btn'),
        );
        await tester.ensureVisible(previewBtn);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(previewBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Prune 2 chats?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(mutatedCallbacks, 3);

        // 5. Import: dry parse -> confirm preview with counts -> import.
        await revealAndTap(tester, find.byKey(const ValueKey('ng-hk-import')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('Chats: 2'), findsOneWidget);
        expect(find.textContaining('Messages: 2'), findsOneWidget);
        expect(server.sinks, isNot(contains('import')));
        await tester.tap(find.byKey(const ValueKey('ng-hk-import-confirm')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(mutatedCallbacks, 4);
        expect(server.sinks, [
          'delete-empty',
          'bulk-delete',
          'prune',
          'import',
        ]);
      },
    );

    testWidgets('older gateway (404) shows clean unavailable state', (
      tester,
    ) async {
      final dashboard = _dashboard((request) async {
        if (request.url.path == '/api/sessions') {
          return _json({'sessions': <Object>[], 'total': 0});
        }
        return _json({'detail': 'Not Found'}, status: 404);
      });

      await pumpPage(
        tester,
        dashboard: dashboard,
        size: const Size(1280, 800),
        textScale: 1.0,
      );

      expect(find.byKey(const ValueKey('ng-hk-unavailable')), findsOneWidget);
      expect(find.text('Session housekeeping unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'cancelling every confirm sends zero sinks (delete empty, bulk, prune, import)',
      (tester) async {
        final server = _HkServer();
        var mutatedCallbacks = 0;
        await pumpPage(
          tester,
          dashboard: server.dashboard(),
          onSessionsMutated: () => mutatedCallbacks++,
          pickImportFile: () async =>
              jsonEncode({'id': 'imported-1', 'messages': []}),
          size: const Size(800, 1000),
          textScale: 1.0,
        );

        // Delete empty -> cancel.
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-delete-empty')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Delete 3 empty chats?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 400));

        // Bulk delete -> cancel.
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-check-chat-1')),
        );
        await tester.pump(const Duration(milliseconds: 20));
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-bulk-delete')),
          delta: -200,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Delete 1 chats?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 400));

        // Prune -> preview (dry run only) -> cancel.
        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-prune')),
          delta: -200,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const ValueKey('ng-hk-prune-preview-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Prune 2 chats?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(server.prunePreviews, 1);

        // Import -> confirm preview -> cancel.
        await revealAndTap(tester, find.byKey(const ValueKey('ng-hk-import')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('Chats: 1'), findsOneWidget);
        await tester.tap(
          find
              .descendant(
                of: find.byType(AlertDialog),
                matching: find.text('Cancel'),
              )
              .last,
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(server.sinks, isEmpty);
        expect(mutatedCallbacks, 0);
      },
    );

    testWidgets(
      'import caps abort whole with generic invalid message and zero sink',
      (tester) async {
        final server = _HkServer();
        final oversizedValid = jsonEncode({
          'id': 'big',
          'title': 'x' * (sessionImportMaxFileBytes + 1),
          'messages': <Object>[],
        });
        final tooManySessions = jsonEncode({
          'sessions': [
            for (var i = 0; i < 501; i++) {'id': 's-$i', 'messages': []},
          ],
        });
        final tooManyMessages = jsonEncode({
          'id': 'chatty',
          'messages': [
            for (var i = 0; i < 20001; i++) {'role': 'user'},
          ],
        });
        final queue = [oversizedValid, tooManySessions, tooManyMessages];
        await pumpPage(
          tester,
          dashboard: server.dashboard(),
          pickImportFile: () async => queue.removeAt(0),
          size: const Size(800, 1000),
          textScale: 1.0,
        );

        for (var attempt = 0; attempt < 3; attempt++) {
          await revealAndTap(
            tester,
            find.byKey(const ValueKey('ng-hk-import')),
          );
          await tester.pump(const Duration(milliseconds: 100));
          // No confirm preview is ever reached past a cap.
          expect(
            find.byKey(const ValueKey('ng-hk-import-confirm')),
            findsNothing,
          );
          expect(
            find.text('That file is not a valid session JSON export.'),
            findsOneWidget,
          );
          await tester.pump(const Duration(seconds: 5));
        }
        expect(server.sinks, isEmpty);
      },
    );

    testWidgets(
      'fence: switching profile during delete-empty confirm aborts the sink',
      (tester) async {
        final serverA = _HkServer();
        final serverB = _HkServer();
        final gatewayA = NextGenGateway(
          _connection(id: 'conn-a', profile: 'work'),
          dashboard: serverA.dashboard(profile: 'work'),
        );
        final gatewayB = NextGenGateway(
          _connection(id: 'conn-b', profile: 'personal'),
          dashboard: serverB.dashboard(profile: 'personal'),
        );
        addTearDown(gatewayA.dispose);
        addTearDown(gatewayB.dispose);
        final notifier = ValueNotifier(gatewayA);
        await pumpPage(
          tester,
          dashboard: serverA.dashboard(),
          gatewayNotifier: notifier,
          size: const Size(800, 1000),
          textScale: 1.0,
        );

        await revealAndTap(
          tester,
          find.byKey(const ValueKey('ng-hk-delete-empty')),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Delete 3 empty chats?'), findsOneWidget);

        // Switch connection/profile while the confirm is open.
        notifier.value = gatewayB;
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Delete'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(serverA.sinks, isEmpty);
        expect(serverB.sinks, isEmpty);
        expect(
          find.text('Operation failed. Refresh and try again.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'fence: switching profile during import confirm aborts the sink',
      (tester) async {
        final serverA = _HkServer();
        final serverB = _HkServer();
        final gatewayA = NextGenGateway(
          _connection(id: 'conn-a', profile: 'work'),
          dashboard: serverA.dashboard(profile: 'work'),
        );
        final gatewayB = NextGenGateway(
          _connection(id: 'conn-b', profile: 'personal'),
          dashboard: serverB.dashboard(profile: 'personal'),
        );
        addTearDown(gatewayA.dispose);
        addTearDown(gatewayB.dispose);
        final notifier = ValueNotifier(gatewayA);
        await pumpPage(
          tester,
          dashboard: serverA.dashboard(),
          gatewayNotifier: notifier,
          pickImportFile: () async =>
              jsonEncode({'id': 'imported-1', 'messages': []}),
          size: const Size(800, 1000),
          textScale: 1.0,
        );

        await revealAndTap(tester, find.byKey(const ValueKey('ng-hk-import')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('Chats: 1'), findsOneWidget);

        notifier.value = gatewayB;
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.byKey(const ValueKey('ng-hk-import-confirm')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(serverA.sinks, isEmpty);
        expect(serverB.sinks, isEmpty);
      },
    );

    testWidgets(
      'busy lock is synchronous: double-tap opens one confirm and one picker',
      (tester) async {
        final server = _HkServer();
        var pickCount = 0;
        final pickCompleter = Completer<String?>();
        await pumpPage(
          tester,
          dashboard: server.dashboard(),
          pickImportFile: () {
            pickCount++;
            return pickCompleter.future;
          },
          size: const Size(800, 1000),
          textScale: 1.0,
        );

        // Two taps with no frame between them: the lock must already be
        // held by the first, before any rebuild disables the row.
        final deleteRow = find.byKey(const ValueKey('ng-hk-delete-empty'));
        await tester.ensureVisible(deleteRow);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(deleteRow);
        await tester.tap(deleteRow, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Delete 3 empty chats?'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(server.sinks, isEmpty);

        final importRow = find.byKey(const ValueKey('ng-hk-import'));
        await tester.ensureVisible(importRow);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(importRow);
        await tester.tap(importRow, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
        expect(pickCount, 1);
        // Busy status is a live region while the picker is pending.
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.key == const ValueKey('ng-hk-busy-status') &&
                w.properties.liveRegion == true,
          ),
          findsOneWidget,
        );
        pickCompleter.complete(null);
        await tester.pump(const Duration(milliseconds: 50));
        expect(server.sinks, isEmpty);
      },
    );

    testWidgets('a11y: checkbox label names the chat, prune chips carry unit', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final server = _HkServer();
      await pumpPage(
        tester,
        dashboard: server.dashboard(),
        size: const Size(800, 1000),
        textScale: 1.0,
      );

      final check = find.byKey(const ValueKey('ng-hk-check-chat-1'));
      await tester.ensureVisible(check);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getSemantics(check).label, contains('Alpha chat'));

      await revealAndTap(
        tester,
        find.byKey(const ValueKey('ng-hk-prune')),
        delta: -200,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('7 days'), findsOneWidget);
      expect(find.text('30 days'), findsOneWidget);
      expect(find.text('90 days'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('warns when the 100-row list hides part of the store', (
      tester,
    ) async {
      final server = _HkServer(
        total: 150,
        sessions: [
          for (var i = 0; i < 100; i++) _chat('chat-$i', 'Chat $i', 1),
        ],
      );
      await pumpPage(
        tester,
        dashboard: server.dashboard(),
        size: const Size(800, 1200),
        textScale: 1.0,
      );
      final warning = find.byKey(const ValueKey('ng-hk-list-truncated'));
      await tester.scrollUntilVisible(
        warning,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Preview shows 100 of 150.'), findsOneWidget);
    });

    testWidgets('destructive error is generic, never the raw server message', (
      tester,
    ) async {
      final server = _HkServer(failDeleteEmpty: true);
      await pumpPage(
        tester,
        dashboard: server.dashboard(),
        size: const Size(800, 1000),
        textScale: 1.0,
      );
      await revealAndTap(
        tester,
        find.byKey(const ValueKey('ng-hk-delete-empty')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Delete'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Operation failed. Refresh and try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('SECRET_RAW'), findsNothing);
    });

    testWidgets('load error is generic, never the raw server message', (
      tester,
    ) async {
      final server = _HkServer(failStats: true);
      await pumpPage(
        tester,
        dashboard: server.dashboard(),
        size: const Size(800, 1000),
        textScale: 1.0,
      );
      expect(
        find.text('Could not load session housekeeping data'),
        findsOneWidget,
      );
      expect(
        find.text('Operation failed. Refresh and try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('SECRET_RAW'), findsNothing);
    });
  });

  test('source scan: wired only from More > System (integrate6)', () {
    final page = File(
      'lib/nextgen/ui/session_housekeeping_page.dart',
    ).readAsStringSync();
    final client = File(
      'lib/core/services/session_housekeeping.dart',
    ).readAsStringSync();
    expect(page, contains('WIRED (integrate6)'));
    expect(page, isNot(contains('nothing constructs')));
    expect(client, contains('WIRED (integrate6)'));
    expect(client, isNot(contains('nothing in lib/ constructs')));
    final callers = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('session_housekeeping_page.dart') ||
          entity.path.endsWith('session_housekeeping.dart')) {
        continue;
      }
      final text = entity.readAsStringSync();
      if (text.contains('NgSessionHousekeepingPage') ||
          text.contains('SessionHousekeepingClient') ||
          text.contains('session_housekeeping')) {
        callers.add(entity.path);
      }
    }
    // Exactly one production entry: More > System (upstream v5.5.2).
    // Destination enum + palette entries remain deferred; a second
    // caller must be a deliberate, reviewed wiring change.
    expect(callers, ['lib/nextgen/ui/more_page.dart']);
    final more = File('lib/nextgen/ui/more_page.dart').readAsStringSync();
    expect(more, contains("ValueKey('ng-more-session-housekeeping')"));
    expect(more, contains('onSessionsMutated: onSessionsMutated'));
    final main = File('lib/nextgen/ui/main_page.dart').readAsStringSync();
    expect(
      main,
      contains('onSessionsMutated: () => unawaited(_sessions?.refresh())'),
    );
  });
}
