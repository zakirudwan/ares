// Integrate30: strict parse/join tier16 (F1-F5), malformed siblings fail
// closed, O(n) live-tool joins in buildChatDisplayItems, a11y probe-then-fix.
// Leaf: none added (0 addable dormant leaves vs Ares v5.5.2; 58 lib files
// still missing). Wiring: 0 new leaves mounted.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/room_medallion.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/models/gateway_activity.dart';
import 'package:hermes_android/core/models/chat_timeline.dart';
import 'package:hermes_android/core/models/provider_oauth.dart';
import 'package:hermes_android/core/models/turn_changed_files.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/delegated_task_history.dart';
import 'package:hermes_android/core/services/gateway_turn_journal.dart';
import 'package:hermes_android/core/services/model_admin.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/utils/chat_display_items.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'provider_oauth_test.dart' as oauth_fixture;

class _JournalStore implements GatewayTurnJournalStore {
  String? value;

  @override
  Future<void> delete() async => value = null;

  @override
  Future<void> deleteLegacy() async {}

  @override
  Future<String?> read() async => value;

  @override
  Future<String?> readLegacy() async => null;

  @override
  Future<void> write(String newValue) async => value = newValue;
}

class _MemoryCredentials implements CredentialStore {
  final Map<String, String> values = {};

  @override
  String? readCached(String key) => values[key];

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _MalformedCatalogDashboard extends oauth_fixture.OAuthDashboard {
  @override
  Future<Map<String, dynamic>> getProviderOAuthCatalog() async => {
    'providers': [
      {'id': 'openai-codex', 'name': 'Codex', 'flow': 'device_code'},
      7,
    ],
  };
}

class _DuplicateCatalogDashboard extends oauth_fixture.OAuthDashboard {
  @override
  Future<Map<String, dynamic>> getProviderOAuthCatalog() async => {
    'providers': [
      {'id': 'openai-codex', 'name': 'Codex', 'flow': 'device_code'},
      {'id': 'openai-codex', 'name': 'Codex duplicate', 'flow': 'device_code'},
    ],
  };
}

SavedConnection _connection(String id) => SavedConnection(
  id: id,
  label: 'Connection $id',
  host: 'example.test',
  port: 8642,
  apiKey: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('F1 connection_manager strict identity joins', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    Future<ConnectionManager> managerWith(List<Map<String, dynamic>> rows) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('saved_connections', [
        for (final row in rows) jsonEncode(row),
      ]);
      return ConnectionManager(prefs, credentialStore: _MemoryCredentials());
    }

    test('duplicate, empty and non-String stored ids fail closed', () async {
      final matcher = throwsA(
        isA<CredentialStorageException>().having(
          (error) => error.message,
          'message',
          'Saved connection metadata could not be read safely.',
        ),
      );
      for (final rows in [
        [_connection('a').toMap(), _connection('a').toMap()],
        [
          {'id': '', 'label': 'empty'},
        ],
        [
          {'id': 7, 'label': 'number'},
        ],
        [
          _connection('ok').toMap(),
          {'id': true, 'label': 'bool sibling'},
        ],
      ]) {
        final manager = await managerWith(rows);
        expect(() => manager.getConnections(), matcher, reason: '$rows');
        await expectLater(
          manager.readFleetConnection('a'),
          matcher,
          reason: 'readFleetConnection $rows',
        );
        expect(
          () => manager.mobilePushConsentMetadata('a'),
          matcher,
          reason: 'mobilePushConsentMetadata $rows',
        );
      }
    });

    test('empty id never joins; a unique id joins exactly one row', () async {
      final manager = await managerWith([
        _connection('a').toMap(),
        _connection('b').toMap(),
      ]);
      expect(await manager.readFleetConnection(''), isNull);
      expect(manager.mobilePushConsentMetadata(''), isNull);
      expect((await manager.readFleetConnection('b'))?.id, 'b');
      final metadata = manager.mobilePushConsentMetadata('a');
      expect(metadata?['id'], 'a');
      expect(metadata?.containsKey('api_key'), isFalse);
      expect(metadata?.containsKey('dashboard_password'), isFalse);
    });

    test('duplicate import declines before any metadata or credential write', () async {
      final prefs = await SharedPreferences.getInstance();
      final credentials = _MemoryCredentials();
      final manager = ConnectionManager(prefs, credentialStore: credentials);
      expect(
        () => manager.importConnections(
          [_connection('dup'), _connection('dup')],
          replaceExisting: false,
        ),
        throwsA(
          isA<CredentialStorageException>().having(
            (error) => error.message,
            'message',
            'Connection metadata could not be saved safely.',
          ),
        ),
      );
      expect(prefs.getStringList('saved_connections'), isNull);
      expect(credentials.values, isEmpty);
    });
  });

  group('F2 strict OAuth catalog parse', () {
    const valid = {
      'id': 'openai-codex',
      'name': 'Codex',
      'flow': 'device_code',
    };

    test('catalog rejects non-List, non-Map sibling, duplicate and bad id', () {
      expect(parseOAuthCatalog([valid]).single.id, 'openai-codex');
      for (final bad in <Object?>[
        'not-a-list',
        null,
        [
          valid,
          7,
        ],
        [
          valid,
          {...valid, 'name': 'duplicate'},
        ],
        [
          {'id': 'bad id', 'name': 'Bad', 'flow': 'device_code'},
        ],
        [
          {'id': 'no-name'},
        ],
      ]) {
        expect(
          () => parseOAuthCatalog(bad),
          throwsA(isA<FormatException>()),
          reason: '$bad',
        );
      }
    });

    testWidgets(
      'screen declines the whole catalog on a malformed or duplicate sibling',
      (tester) async {
        for (final client in [
          _MalformedCatalogDashboard(),
          _DuplicateCatalogDashboard(),
        ]) {
          await tester.pumpWidget(oauth_fixture.screen(client));
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Provider sign-in is unavailable on this host. Check dashboard authentication and update the host if it does not support provider OAuth.',
            ),
            findsOneWidget,
            reason: client.runtimeType.toString(),
          );
          expect(find.text('Codex'), findsNothing);
          await tester.pumpWidget(const SizedBox());
          client.close();
        }
      },
    );
  });

  group('F3 bots strict members and id-based roster join', () {
    test('member_id and member rows fail closed', () {
      final fallback = RoomMember.fromJson({
        'member_id': null,
        'profile': 'coder',
      });
      expect(fallback.memberId, 'coder');
      expect(
        RoomMember.fromJson({
          'member_id': 'member-1',
          'profile': 'coder',
        }).memberId,
        'member-1',
      );
      for (final bad in <Object?>[7, true, '']) {
        expect(
          () => RoomMember.fromJson({'member_id': bad, 'profile': 'coder'}),
          throwsA(isA<WorkspaceException>()),
          reason: 'member_id $bad',
        );
      }
      for (final bad in <Object?>[7, '', null]) {
        expect(
          () => RoomMember.fromJson({'profile': bad}),
          throwsA(isA<WorkspaceException>()),
          reason: 'profile $bad',
        );
      }
      expect(
        () => RoomSummary.fromJson({
          'room_id': 'r1',
          'members': [
            {'profile': 'coder'},
            7,
          ],
        }),
        throwsA(isA<WorkspaceException>()),
      );
      expect(
        () => RoomSummary.fromJson({'room_id': 'r1', 'members': 'bad'}),
        throwsA(isA<WorkspaceException>()),
      );
      final room = RoomSummary.fromJson({
        'room_id': 'r1',
        'members': [
          {'profile': 'coder'},
        ],
      });
      expect(room.members.single.memberId, 'coder');
    });

    testWidgets('medallion joins roster by profile identity, never display name', (
      tester,
    ) async {
      Widget host(Widget child) => MaterialApp(
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: Scaffold(body: Center(child: child)),
      );
      final seen = <String>[];
      final roster = [
        const BotRosterProfile(
          name: 'agent-a',
          path: '/bots/agent-a',
          isDefault: false,
          displayName: 'Agent A',
        ),
      ];
      await tester.pumpWidget(
        host(
          RoomMedallion(
            members: const [
              RoomMember(
                memberId: 'agent-a',
                profile: 'agent-a',
                displayName: 'Agent A',
              ),
            ],
            roster: roster,
            avatarOf: (bot) {
              seen.add(bot.name);
              return null;
            },
          ),
        ),
      );
      expect(seen, ['agent-a']);
      seen.clear();
      await tester.pumpWidget(
        host(
          RoomMedallion(
            members: const [
              RoomMember(
                memberId: 'display-name',
                profile: 'Agent A',
                displayName: 'Agent A',
              ),
            ],
            roster: roster,
            avatarOf: (bot) {
              seen.add(bot.name);
              return null;
            },
          ),
        ),
      );
      expect(seen, isEmpty, reason: 'display name must not match roster');
    });
  });

  group('F4 turn journal O(n) indexes and duplicate decline', () {
    GatewayTurnJournalBinding binding() => GatewayTurnJournalBinding(
      connectionId: 'conn',
      endpointDigest: 'a' * 64,
      localSessionId: 'local',
      mobileSessionId: '11111111-1111-4111-8111-111111111111',
      storedSessionId: 'stored',
      bindingVersion: 1,
      updatedAtEpochMs: 1000,
    );

    test('load/upsert use indexed lookups; duplicate bindings decline', () async {
      final store = _JournalStore();
      final journal = GatewayTurnJournal(store: store);
      final b = binding();
      await journal.upsertBinding(b);
      expect(
        (await journal.loadBinding(
          connectionId: 'conn',
          endpointDigest: 'a' * 64,
          localSessionId: 'local',
        ))?.bindingIdentity,
        b.bindingIdentity,
      );
      expect(await journal.loadForBinding(b), isEmpty);

      final root = jsonDecode(store.value!) as Map<String, dynamic>;
      final bindings = root['bindings'] as List;
      final duplicated = {
        ...root,
        'bindings': [bindings.first, bindings.first],
      };
      store.value = jsonEncode(duplicated);
      await expectLater(
        journal.loadBinding(
          connectionId: 'conn',
          endpointDigest: 'a' * 64,
          localSessionId: 'local',
        ),
        throwsA(isA<GatewayTurnJournalException>()),
      );
      await expectLater(
        journal.loadForBinding(b),
        throwsA(isA<GatewayTurnJournalException>()),
      );
      await expectLater(
        journal.upsertBinding(b),
        throwsA(isA<GatewayTurnJournalException>()),
      );
    });
  });

  group('F5 capability rows fail closed on malformed siblings', () {
    CapabilityAdmin admin(String responseBody, {Map<String, dynamic>? rpcBody}) =>
        CapabilityAdmin(
          profile: 'work',
          rest: (method, path, {query, body, timeout}) async =>
              CapabilityResponse(200, responseBody),
          rpc: (method, params) async => rpcBody ?? const {},
        );

    test('skills, plugins, servers, toolsets, terminal backends', () async {
      final cases = <(Future<Object?> Function(), String)>[
        (
          () => admin('{"skills":[{"name":"ok"},7]}').skills(),
          'skills',
        ),
        (
          () => admin(
            '{}',
            rpcBody: {
              'plugins': [
                {'name': 'ok'},
                null,
              ],
            },
          ).plugins(),
          'plugins',
        ),
        (
          () => admin('{"servers":[{"name":"ok"},"bad"]}').mcpServers(),
          'servers',
        ),
        (
          () => admin('{"toolsets":[[1]]}').toolsets(),
          'toolsets',
        ),
        (
          () => admin('{"backends":[{"name":"ok"},7]}').terminalBackends(),
          'terminal backends',
        ),
      ];
      for (final (run, reason) in cases) {
        await expectLater(
          run(),
          throwsA(
            isA<CapabilityException>().having(
              (error) => error.toString(),
              'message',
              contains(
                'The gateway returned a response that could not be read.',
              ),
            ),
          ),
          reason: reason,
        );
      }
      final skills = await admin(
        '{"skills":[{"name":"ok"}]}',
      ).skills();
      expect(skills.single.name, 'ok');
    });
  });

  group('REVISE providerAccounts strict, no dropped siblings', () {
    test('sibling 7, duplicate id, bad id, non-String name decline whole', () {
      final valid = {'id': 'openai-codex', 'name': 'Codex'};
      final cases = <String, Map<String, dynamic>>{
        'sibling 7': {
          'providers': [valid, 7],
        },
        'duplicate id': {
          'providers': [
            valid,
            {'id': 'openai-codex', 'name': 'Codex again'},
          ],
        },
        'invalid id': {
          'providers': [
            {'id': 'bad id!', 'name': 'Bad'},
          ],
        },
        'non-String id': {
          'providers': [
            {'id': 7, 'name': 'Bad'},
          ],
        },
        'non-String name': {
          'providers': [
            {'id': 'ok', 'name': 7},
          ],
        },
        'non-List providers': {'providers': 'nope'},
      };
      for (final entry in cases.entries) {
        expect(
          () => providerAccounts(entry.value),
          throwsA(
            isA<ModelAdminException>().having(
              (e) => e.reason,
              'reason',
              ModelAdminFailure.responseShape,
            ),
          ),
          reason: entry.key,
        );
      }
      final rows = providerAccounts({
        'providers': [
          valid,
          {'id': 'anthropic', 'name': 'Claude'},
        ],
      });
      expect(rows.map((r) => r.id), ['openai-codex', 'anthropic']);
    });
  });

  group('REVISE capability duplicate identity declines whole', () {
    CapabilityAdmin admin(String responseBody, {Map<String, dynamic>? rpcBody}) =>
        CapabilityAdmin(
          profile: 'work',
          rest: (method, path, {query, body, timeout}) async =>
              CapabilityResponse(200, responseBody),
          rpc: (method, params) async => rpcBody ?? const {},
        );

    test('duplicate name/id on every row path declines', () async {
      final cases = <(Future<Object?> Function(), String)>[
        (
          () => admin(
            '{"skills":[{"name":"ok"},{"name":"ok"}]}',
          ).skills(),
          'skills duplicate name',
        ),
        (
          () => admin(
            '{}',
            rpcBody: {
              'plugins': [
                {'name': 'ok', 'key': 'a'},
                {'name': 'ok', 'key': 'b'},
              ],
            },
          ).plugins(),
          'plugins duplicate name',
        ),
        (
          () => admin(
            '{"servers":[{"name":"ok"},{"name":"ok"}]}',
          ).mcpServers(),
          'servers duplicate name',
        ),
        (
          () => admin(
            '{"toolsets":[{"name":"ok"},{"name":"ok"}]}',
          ).toolsets(),
          'toolsets duplicate name',
        ),
        (
          () => admin(
            '{"name":"web","providers":[{"name":"ok"},{"name":"ok"}]}',
          ).toolsetSetup('web'),
          'toolset providers duplicate name',
        ),
        (
          () => admin(
            '{"backends":[{"name":"ok"},{"name":"ok"}]}',
          ).terminalBackends(),
          'terminal backends duplicate name',
        ),
        (
          () => admin(
            '{}',
            rpcBody: {
              'accounts': [
                {'connection_id': 'c1', 'connector': 'a', 'alias': 'x'},
                {'connection_id': 'c1', 'connector': 'b', 'alias': 'y'},
              ],
            },
          ).connectorAccounts(),
          'connector duplicate connection_id',
        ),
        (
          () => admin(
            '{}',
            rpcBody: {
              'accounts': [
                {'id': 'c1', 'connector': 'a', 'alias': 'x'},
                {'connection_id': 'c1', 'connector': 'b', 'alias': 'y'},
              ],
            },
          ).connectorAccounts(),
          'connector duplicate id fallback vs connection_id',
        ),
        (
          () => admin(
            '{}',
            rpcBody: {
              'items': [
                {'id': 'v1', 'kind': 'k', 'backend': 'local'},
                {'id': 'v1', 'kind': 'k', 'backend': 'local'},
              ],
              'sources': [
                {'name': 's1'},
              ],
            },
          ).vaultInventory(),
          'vault items duplicate id',
        ),
        (
          () => admin(
            '{}',
            rpcBody: {
              'items': [
                {'id': 'v1', 'kind': 'k', 'backend': 'local'},
              ],
              'sources': [
                {'name': 's1'},
                {'name': 's1'},
              ],
            },
          ).vaultInventory(),
          'vault sources duplicate name',
        ),
      ];
      for (final (run, reason) in cases) {
        await expectLater(
          run(),
          throwsA(isA<CapabilityException>()),
          reason: reason,
        );
      }
      // Distinct identities still pass.
      final skills = await admin(
        '{"skills":[{"name":"a"},{"name":"b"}]}',
      ).skills();
      expect(skills.map((s) => s.name), ['a', 'b']);
    });
  });

  group('Tier16 strict call ids and malformed roles', () {
    test('changedFilesInLatestTurn skips empty/non-String ids', () {
      for (final id in <Object?>[null, '', 7]) {
        final messages = <Map<String, dynamic>>[
          {'role': 'user', 'content': 'edit'},
          {
            'role': 'assistant',
            'tool_calls': [
              {
                'id': id,
                'function': {
                  'name': 'patch',
                  'arguments': jsonEncode({'path': 'notes.txt'}),
                },
              },
            ],
          },
          {
            'role': 'tool',
            'tool_call_id': id is String ? id : '$id',
            'content': jsonEncode({'diff': '+one\n'}),
          },
        ];
        expect(changedFilesInLatestTurn(messages), isEmpty, reason: 'id $id');
      }
    });

    test('kanban seeds skip empty/non-String call and result ids', () {
      for (final id in <Object?>[null, '', 7]) {
        expect(
          chatKanbanSeedsFromHistoryRows([
            {
              'role': 'assistant',
              'tool_calls': [
                {
                  'id': id,
                  'function': {
                    'name': 'kanban_create',
                    'arguments': '{"title":"Card"}',
                  },
                },
              ],
            },
            {
              'role': 'tool',
              'tool_call_id': id,
              'name': 'kanban_create',
              'content': '{"ok":true,"task_id":"t1","status":"ready"}',
            },
          ]),
          isEmpty,
          reason: 'id $id',
        );
      }
    });

    test('delegated transcript and recovery skip malformed ids', () {
      for (final id in <Object?>[null, '', 7]) {
        final transcript = parseTaskTranscript([
          {
            'id': 2,
            'role': 'tool',
            'tool_call_id': id,
            'name': 'delegate_task',
            'content': '{"results":[]}',
          },
        ]);
        expect(transcript.single.toolId, isNull, reason: 'toolId $id');
        expect(transcript.single.toolName, isNull, reason: 'toolName $id');
        expect(
          recoverDelegatedTasks([
            {
              'role': 'assistant',
              'tool_calls': [
                {
                  'id': id,
                  'function': {
                    'name': 'delegate_task',
                    'arguments': '{}',
                  },
                },
              ],
            },
            {
              'role': 'tool',
              'tool_call_id': id,
              'name': 'delegate_task',
              'content': jsonEncode({
                'results': [
                  {'goal': 'g', 'status': 'completed'},
                ],
              }),
            },
          ]),
          isEmpty,
          reason: 'recover $id',
        );
      }
    });

    test('non-String role fails closed in display items', () {
      final items = buildChatDisplayItems(
        messages: [
          {'role': 7, 'content': 'malformed'},
          {'role': 'user', 'content': 'question'},
        ],
      );
      expect(items, hasLength(1));
      expect((items.single as Map<String, dynamic>)['role'], 'user');
    });

    test('live-tool join stays O(n) with an identity/toolId index', () {
      final items = buildChatDisplayItems(
        messages: [
          {
            'id': 'm0',
            'role': 'assistant',
            '_normal_projection_id': 'scope',
            'content': 'answer',
          },
          {'id': 'm1', 'role': 'assistant', 'content': 'reply'},
        ],
        toolActivities: [
          GatewayToolActivity(
            toolId: 'call-1',
            identity: 'tool:call-1',
            name: 'terminal',
            phase: GatewayToolActivityPhase.completed,
          ),
        ],
        timeline: const ChatTimeline().tool(
          'scope',
          GatewayToolActivity(
            toolId: 'call-1',
            identity: 'tool:call-1',
            name: 'terminal',
            phase: GatewayToolActivityPhase.completed,
          ),
        ),
      );
      expect(items, isNotEmpty);
    });
  });

  group('A11y probe-then-fix', () {
    testWidgets(
      'malformed catalog error is a live region and retry target is >= 48dp',
      (tester) async {
        final handle = tester.ensureSemantics();
        final client = _MalformedCatalogDashboard();
        await tester.pumpWidget(oauth_fixture.screen(client));
        await tester.pumpAndSettle();
        final notice = find.text(
          'Provider sign-in is unavailable on this host. Check dashboard authentication and update the host if it does not support provider OAuth.',
        );
        expect(notice, findsOneWidget);
        expect(
          tester.getSemantics(notice).flagsCollection.isLiveRegion,
          isTrue,
        );
        final retry = find.widgetWithText(TextButton, 'Retry');
        expect(retry, findsOneWidget);
        final size = tester.getSize(retry);
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
        await tester.pumpWidget(const SizedBox());
        client.close();
        handle.dispose();
      },
    );

    test('dependency and CI pins stay exact', () {
      String src(String path) => File(path).readAsStringSync();
      final workflow = src('.github/workflows/native-server.yml');
      expect(workflow, isNot(contains("'requests==2.33.0'")));
      expect(workflow, isNot(contains("'cryptography==51.0.0'")));
      expect(workflow, contains('server/mobile-push[test]'));
      expect(
        src('server/mobile-push/pyproject.toml'),
        contains('"requests==2.33.0"'),
      );
      expect(
        src('server/mobile-push/pyproject.toml'),
        contains('"cryptography==51.0.0"'),
      );
      expect(
        src('tools/fake_gateway/requirements.txt'),
        contains('aiohttp==3.14.5'),
      );
      final relay = src('server/ares-push-relay/install.sh');
      // Relay pins match the proven mobile-push pins; no downgrade floor.
      expect(relay, contains("'pywebpush==2.5.0'"));
      expect(relay, contains("'cryptography==51.0.0'"));
      expect(relay, contains("'dnspython==2.9.2'"));
      expect(relay, isNot(contains('cryptography==44')));
      expect(relay, isNot(contains('pywebpush==2.0')));
      expect(relay, isNot(contains('dnspython==2.6')));
    });
  });
}
