// Integrate27: ModelBooster mount in Models (upstream order
// default -> booster -> fallback, lifecycle dispose/recreate,
// Listenable.merge, _reload; freeModelsMonitor refresh omitted
// and declared, free_models seam still missing), Skate entry
// in More (ng-more-skate, pop pinned), parse tier13 F1-F4,
// a11y A1-A3/C1-C2/B, CI toolchain + sdk + l10n-empty pins.
// Leaf: none added, 58 lib files still missing vs Ares v5.5.2.
// Zero ARB change.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/pantheon.dart';
import 'package:hermes_android/core/bots/pantheon_picker.dart';
import 'package:hermes_android/core/bubbles/agent_bubbles_protocol.dart';
import 'package:hermes_android/core/bubbles/agent_bubbles_window.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/capabilities/discover_operation_models.dart';
import 'package:hermes_android/core/composer/failure_recovery.dart';
import 'package:hermes_android/core/models/background_report.dart';
import 'package:hermes_android/core/models/session.dart';
import 'package:hermes_android/core/models/turn_changed_files.dart';
import 'package:hermes_android/core/render/artifact_library.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/render/catalog_install.dart';
import 'package:hermes_android/core/services/cloud_machines_service.dart';
import 'package:hermes_android/core/services/delegated_task_history.dart';
import 'package:hermes_android/core/services/remote_files_client.dart';
import 'package:hermes_android/core/utils/chat_conversation_projection.dart';
import 'package:hermes_android/core/utils/chat_display_items.dart';
import 'package:hermes_android/core/utils/generated_media.dart';
import 'package:hermes_android/core/models/connection.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

void main() {
  test('wiring: booster section between default and fallback', () {
    final page = _src('lib/nextgen/ui/models_page.dart');
    expect(_count(page, "import '../data/model_booster.dart';"), 1);
    expect(_count(page, "import 'model_booster_section.dart';"), 1);
    expect(
      _count(
        page,
        '_booster = NgModelBoosterController(widget.client)..load();',
      ),
      2,
      reason: 'initState + didUpdateWidget recreate',
    );
    expect(_count(page, '_booster.dispose();'), 2);
    expect(_count(page, 'Listenable.merge([_c, _booster])'), 1);
    expect(_count(page, 'onPressed: _c.saving ? null : _reload,'), 1);
    expect(_count(page, 'void _reload() {'), 1);
    expect(_count(page, '_booster.load();'), 1);
    expect(_count(page, 'onModelChanged: _boosterChangedModel,'), 1);
    // Upstream order: default, booster, fallback, aux, provider.
    final order = [
      '..._defaultSection(context),',
      '...ngModelBoosterSection(',
      '..._fallbackSection(context),',
      '..._auxSection(context),',
      '..._providerSection(context),',
    ].map(page.indexOf).toList();
    expect(order, orderedEquals([...order]..sort()));
    expect(order.first, greaterThanOrEqualTo(0));
    // Divergence declared, not faked: no freeModelsMonitor use.
    expect(_count(page, 'freeModelsMonitor'), 1);
    expect(page, contains('that refresh is omitted, not faked'));
    expect(Directory('lib/core/free_models').existsSync(), isFalse);
    // Allowance exact in the dormant scans.
    expect(
      _count(
        _src('test/integrate15_leaf_test.dart'),
        "'lib/nextgen/ui/models_page.dart': {'model_booster.dart'},",
      ),
      1,
    );
    expect(
      _count(
        _src('test/integrate19_test.dart'),
        "'lib/nextgen/ui/models_page.dart': {'model_booster_section.dart'},",
      ),
      1,
    );
  });

  test('wiring: skate entry in More, pop pinned', () {
    final more = _src('lib/nextgen/ui/more_page.dart');
    expect(_count(more, "import 'skate_game.dart';"), 1);
    expect(_count(more, "key: const ValueKey('ng-more-skate'),"), 1);
    expect(_count(more, 'icon: Icons.skateboarding,'), 1);
    expect(_count(more, 'title: ngL.ng_skate,'), 1);
    expect(_count(more, 'subtitle: ngL.ng_skate_subtitle,'), 1);
    expect(
      _count(more, 'onTap: () => unawaited(openSkateFromMenu(context)),'),
      1,
    );
    // After the System card, as upstream's final section.
    expect(
      more.indexOf("ng-more-skate"),
      greaterThan(more.indexOf("ng-more-open-dashboard")),
    );
    // Pop behaviour pinned exact in the leaf.
    final skate = _src('lib/nextgen/ui/skate_game.dart');
    expect(_count(skate, 'if (navigator.canPop()) navigator.pop();'), 1);
    expect(_count(skate, 'return showSkateWindow(navigator.context);'), 1);
    expect(
      _count(
        _src('test/integrate17_test.dart'),
        "'lib/nextgen/ui/more_page.dart': {'skate_game.dart'},",
      ),
      1,
    );
  });

  test('parse tier13 F1: capability flags + identity', () async {
    CapabilityAdmin admin({
      String skills = '{"skills":[]}',
      Map<String, dynamic> rpcResult = const {},
    }) => CapabilityAdmin(
      profile: 'work',
      rest: (method, path, {query, body, timeout}) async =>
          CapabilityResponse(200, skills),
      rpc: (method, params) async => rpcResult,
    );
    // Controls: absent defaults + exact values parse.
    final ok = admin(
      skills:
          '{"skills":[{"name":"a"},{"name":"b","locked":true,'
          '"provenance":"hub"}]}',
    );
    final skills = await ok.skills();
    expect(skills.map((s) => s.locked), [false, true]);
    expect(skills[1].provenance, 'hub');
    // Present non-bool locked / non-string identity declines.
    for (final body in [
      '{"skills":[{"name":"a","locked":"true"}]}',
      '{"skills":[{"name":"a","locked":null}]}',
      '{"skills":[{"name":7}]}',
      '{"skills":[{"name":"a","provenance":7}]}',
    ]) {
      await expectLater(
        admin(skills: body).skills(),
        throwsA(isA<CapabilityException>()),
        reason: body,
      );
    }
    // Plugin mutation ok/consent/scan present non-bool declines.
    for (final bad in [
      {'ok': 'true'},
      {'ok': true, 'consent_required': 'yes'},
      {'ok': true, 'scan_blocked': 1},
      {'ok': true, 'consent_required': null},
    ]) {
      await expectLater(
        admin(rpcResult: bad).installPlugin('x'),
        throwsA(isA<CapabilityException>()),
        reason: '$bad',
      );
    }
    final mutation = await admin(
      rpcResult: {'ok': true, 'consent_required': true},
    ).installPlugin('x');
    expect(mutation.consentRequired, isTrue);
    expect(mutation.ok, isFalse);
    // Metrics flags.
    for (final field in ['enabled', 'send', 'decided', 'reask']) {
      await expectLater(
        admin(rpcResult: {field: 'true'}).sharedMetrics(),
        throwsA(isA<CapabilityException>()),
        reason: field,
      );
    }
    final metrics = await admin(
      rpcResult: {'enabled': true, 'send': true, 'decided': true},
    ).sharedMetrics();
    expect(metrics.enabled, isTrue);
    expect(metrics.reask, isFalse);
    // Vault source flags + item identity.
    CapabilityAdmin vault(
      Map<String, dynamic> items,
      Map<String, dynamic> src,
    ) => CapabilityAdmin(
      profile: 'work',
      rest: (method, path, {query, body, timeout}) async =>
          const CapabilityResponse(200, '{}'),
      rpc: (method, params) async => method == 'vault.list' ? items : src,
    );
    await expectLater(
      vault(
        {'items': []},
        {
          'sources': [
            {'name': 's', 'unlocked': 'yes'},
          ],
        },
      ).vaultInventory(),
      throwsA(isA<CapabilityException>()),
    );
    await expectLater(
      vault(
        {
          'items': [
            {'id': 7, 'kind': 'k', 'backend': 'local'},
          ],
        },
        {'sources': []},
      ).vaultInventory(),
      throwsA(isA<CapabilityException>()),
    );
    final inventory = await vault(
      {
        'items': [
          {'id': 'i1', 'kind': 'k', 'backend': 'local'},
        ],
      },
      {
        'sources': [
          {'name': 's', 'unlocked': true},
        ],
      },
    ).vaultInventory();
    expect(inventory.items.single.id, 'i1');
    expect(inventory.sources.single.unlocked, isTrue);
    // Scan verdict/policy non-string declines; exact parses.
    await expectLater(
      admin(skills: '{"verdict":7,"policy":"allow"}').scanHubSkill('x'),
      throwsA(isA<CapabilityException>()),
    );
    final scan = await admin(
      skills: '{"verdict":"safe","policy":"allow"}',
    ).scanHubSkill('x');
    expect(scan.blocked, isFalse);
  });

  test('parse tier13 F2: catalog_install decline row/frame', () {
    Map<String, dynamic> row(Map<String, dynamic> extra) => {
      'kind': 'plugin',
      'name': 'p',
      ...extra,
    };
    expect(CatalogRow.parse(row({})), isNotNull);
    expect(CatalogRow.parse(row({'resolved': true}))?.resolved, isTrue);
    for (final bad in [
      row({'resolved': 'true'}),
      row({'resolved': null}),
      row({
        'approved': {'force': 'true'},
      }),
      row({
        'approved': {'enable': 0},
      }),
      row({
        'required_env': [
          {'name': 'K', 'required': 'true'},
        ],
      }),
      row({
        'required_env': [
          {'name': 'K', 'secret': 'false'},
        ],
      }),
    ]) {
      expect(CatalogRow.parse(bad), isNull, reason: '$bad');
    }
    final env = CatalogRow.parse(
      row({
        'required_env': [
          {'name': 'K', 'required': true, 'secret': false},
        ],
        'approved': {'force': true, 'enable': false},
      }),
    );
    expect(env?.requiredEnv.single.required, isTrue);
    expect(env?.requiredEnv.single.secret, isFalse);
    expect(env?.approvedForce, isTrue);
    expect(env?.approvedEnable, isFalse);
    Map<String, dynamic> op(Map<String, dynamic> extra) => {
      'op_id': 'o1',
      'seq': 1,
      'targets': [row({})],
      ...extra,
    };
    expect(CatalogOperation.parse(op({}))?.settled, isFalse);
    expect(CatalogOperation.parse(op({'settled': true}))?.settled, isTrue);
    expect(CatalogOperation.parse(op({'settled_at': 'now'}))?.settled, isTrue);
    expect(CatalogOperation.parse(op({'settled': 'true'})), isNull);
    expect(CatalogOperation.parse(op({'settled': null})), isNull);
  });

  test('parse tier13 F3: session + remote_files fallback', () {
    final s = Session.fromJson({
      'id': 7,
      'title': true,
      'model': null,
      'source': ['x'],
      'preview': 42,
      'started_at': double.infinity,
      'last_active': 'NaN',
      'ended_at': double.nan,
      'last_read_at': double.infinity,
      'input_tokens': 1e308,
      'output_tokens': 1e308,
    });
    expect(s.id, '');
    expect(s.title, 'Untitled');
    expect(s.model, 'Default');
    expect(s.source, '');
    expect(s.preview, '');
    expect(s.hasContentPreview, isFalse);
    expect(s.startedAt, 0);
    expect(s.lastActive, 0);
    expect(s.endedAt, 0);
    expect(s.lastReadAt, isNull);
    expect(s.totalTokens, isNull);
    final ok = Session.fromJson({
      'id': 's1',
      'title': 'T',
      'started_at': 100,
      'last_active': 200,
      'last_read_at': 150,
      'total_tokens': 12,
    });
    expect(ok.id, 's1');
    expect(ok.startedAt, 100);
    expect(ok.lastReadAt, 150);
    expect(ok.totalTokens, 12);

    final entry = RemoteFileEntry.fromJson({
      'name': 7,
      'path': null,
      'isDirectory': true,
    });
    expect(entry.name, '');
    expect(entry.path, '');
    expect(entry.isDirectory, isTrue);
    for (final badSize in [double.infinity, double.nan, '12', null]) {
      final preview = RemoteTextPreview.fromJson({
        'path': 1,
        'text': true,
        'language': 2,
        'mimeType': null,
        'byteSize': badSize,
      });
      expect(preview.path, '');
      expect(preview.language, 'text');
      expect(preview.mimeType, 'text/plain');
      expect(preview.byteSize, 0, reason: '$badSize');
    }
    expect(RemoteTextPreview.fromJson({'byteSize': 12.9}).byteSize, 12);
  });

  test('parse tier13 F4: discover/cloud/background/failure', () {
    for (final bad in [double.infinity, double.nan, 'x', null]) {
      expect(
        DiscoverOperation.fromJson({'updatedAtMs': bad}).updatedAtMs,
        0,
        reason: '$bad',
      );
    }
    expect(DiscoverOperation.fromJson({'updatedAtMs': 123}).updatedAtMs, 123);
    // enabled discover stays pinned old behaviour.
    expect(DiscoverOperation.fromJson({'enabled': 'x'}).enabled, isFalse);

    CloudAccountMachinesSnapshot snap(Object? listedAt) =>
        CloudAccountMachinesSnapshot.fromJson({
          'account': {'id': 'a1'},
          'machines': [],
          'state': 'ready',
          'listedAt': listedAt,
        });
    expect(snap(double.infinity).listedAt, isNull);
    expect(snap(double.nan).listedAt, isNull);
    expect(snap('x').listedAt, isNull);
    expect(snap(123).listedAt, 123);
    expect(snap(123.9).listedAt, 123);

    Map<String, dynamic> message(Object? modelOnly) => {
      'role': 'assistant',
      'display_kind': 'async_delegation_complete',
      'content': 'done',
      'display_metadata': {'model_only': modelOnly},
    };
    expect(BackgroundReport.fromMessage(message('true')), isNull);
    expect(BackgroundReport.fromMessage(message(1)), isNull);
    expect(BackgroundReport.fromMessage(message(true)), isNull);
    expect(BackgroundReport.fromMessage(message(null)), isNotNull);
    expect(BackgroundReport.fromMessage(message(false)), isNotNull);

    expect(FailureSurface.parse({'layer': 'provider'}), isNotNull);
    expect(
      FailureSurface.parse({
        'layer': 'provider',
        'retryable': false,
      })?.retryable,
      isFalse,
    );
    expect(
      FailureSurface.parse({'layer': 'provider', 'retryable': 'yes'}),
      isNull,
    );
    expect(
      FailureSurface.parse({'layer': 'provider', 'retryable': null}),
      isNull,
    );
  });

  test('model_only malformed fail-closed on every surface', () {
    Map<String, dynamic> row(Object? modelOnly, {bool withKey = true}) => {
      'id': 1,
      'role': 'assistant',
      'content': 'secret carrier',
      'completed': true,
      'display_metadata': {if (withKey) 'model_only': modelOnly},
    };
    // Helper truth table.
    expect(BackgroundReport.isModelOnlyHidden(row(true)), isTrue);
    expect(BackgroundReport.isModelOnlyHidden(row('true')), isTrue);
    expect(BackgroundReport.isModelOnlyHidden(row(1)), isTrue);
    expect(BackgroundReport.isModelOnlyHidden(row(false)), isFalse);
    expect(BackgroundReport.isModelOnlyHidden(row(null)), isFalse);
    expect(
      BackgroundReport.isModelOnlyHidden(row(null, withKey: false)),
      isFalse,
    );
    // Surfaces: malformed row never displays or projects; the
    // false control still does (chat_controller hidden flag is
    // source-pinned below, same helper).
    for (final bad in ['true', 1, true]) {
      expect(
        buildConversationDisplayItems(messages: [row(bad)]),
        isEmpty,
        reason: 'projection $bad',
      );
      expect(
        buildChatDisplayItems(messages: [row(bad)]),
        isEmpty,
        reason: 'display items $bad',
      );
      expect(parseTaskTranscript([row(bad)]), isEmpty, reason: 'task $bad');
      expect(isPublicDeliveryMessage(row(bad)), isFalse, reason: 'pub $bad');
    }
    expect(buildConversationDisplayItems(messages: [row(false)]), hasLength(1));
    expect(buildChatDisplayItems(messages: [row(false)]), hasLength(1));
    expect(parseTaskTranscript([row(false)]), hasLength(1));
    // Explicit caller decisions, source-pinned.
    expect(
      _count(
        _src('lib/nextgen/data/chat_controller.dart'),
        'if (BackgroundReport.isModelOnlyHidden(m)) f |= 4;',
      ),
      1,
    );
    expect(
      _count(
        _src('lib/core/widgets/received_recovery_inspector.dart'),
        'BackgroundReport.isHiddenDisplayRow(item)', // integrate28 tier14,
      ),
      1,
    );
    // Headers: mounted leaf, toggle direct without confirmation.
    final booster = _src('lib/nextgen/data/model_booster.dart');
    expect(booster, startsWith('// Mounted leaf ported from Ares v5.5.2'));
    expect(booster, contains('toggles directly on tap, no confirmation'));
    expect(_count(booster, 'needs its in-section confirmation'), 0);
    expect(
      _src('lib/nextgen/ui/model_booster_section.dart'),
      startsWith('// Mounted leaf ported from Ares v5.5.2'),
    );
    expect(
      _src('lib/nextgen/ui/skate_game.dart'),
      startsWith('// Mounted leaf ported from Ares v5.5.2'),
    );
  });

  test('model_only fail-closed artifact/kanban/changed surfaces (fix2)', () {
    Map<String, dynamic> meta(Object? modelOnly) => {
      'display_metadata': {'model_only': modelOnly},
    };
    // Artifact index: assistant prose and tool output alike.
    List<IndexedArtifact> index(Map<String, dynamic> row) =>
        indexArtifactsFromMessages(
          sessionId: 's',
          sessionTitle: 't',
          messages: [row],
        );
    for (final bad in ['true', 1, true]) {
      expect(
        index({
          'role': 'assistant',
          'content': 'See https://secret.example/x.pdf',
          'timestamp': 1,
          ...meta(bad),
        }),
        isEmpty,
        reason: 'artifact assistant $bad',
      );
      expect(
        index({
          'role': 'tool',
          'tool_name': 'terminal',
          'content': 'See https://secret.example/x.pdf',
          'timestamp': 1,
          ...meta(bad),
        }),
        isEmpty,
        reason: 'artifact tool $bad',
      );
    }
    expect(
      index({
        'role': 'assistant',
        'content': 'See https://public.example/x.pdf',
        'timestamp': 1,
        ...meta(false),
      }).map((item) => item.value),
      contains('https://public.example/x.pdf'),
    );
    // A public projection replaces the private carrier wholesale.
    expect(
      index({
        'role': 'assistant',
        'content': 'See https://secret.example/x.pdf',
        'display_content': 'See https://public.example/y.pdf',
        'timestamp': 1,
      }).map((item) => item.value),
      ['https://public.example/y.pdf'],
    );
    expect(
      index({
        'role': 'assistant',
        'content': 'See https://secret.example/x.pdf',
        'display_content': null,
        'timestamp': 1,
      }),
      isEmpty,
    );
    // Kanban dock seeds: either row hidden kills the card, and a
    // visible result cannot resurrect a hidden call by name.
    List<Map<String, dynamic>> kanbanRows(Object? call, Object? result) => [
      {
        'id': 1,
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {
            'id': 'c1',
            'type': 'function',
            'function': {
              'name': 'kanban_create',
              'arguments': '{"title":"Secret card","assignee":"builder"}',
            },
          },
        ],
        ...meta(call),
      },
      {
        'id': 2,
        'role': 'tool',
        'tool_call_id': 'c1',
        'name': 'kanban_create',
        'content': '{"ok": true, "task_id": "t_secret", "status": "ready"}',
        ...meta(result),
      },
    ];
    for (final bad in ['true', 1, true]) {
      expect(
        chatKanbanSeedsFromHistoryRows(kanbanRows(bad, false)),
        isEmpty,
        reason: 'kanban call $bad',
      );
      expect(
        chatKanbanSeedsFromHistoryRows(kanbanRows(false, bad)),
        isEmpty,
        reason: 'kanban result $bad',
      );
    }
    expect(
      chatKanbanSeedsFromHistoryRows(
        kanbanRows(false, false),
      ).map((seed) => seed.taskId),
      ['t_secret'],
    );
    // Changed-files card: either row hidden kills the file; a
    // hidden user row is not the latest-turn boundary.
    List<Map<String, dynamic>> changedRows(
      Object? call,
      Object? result, {
      bool hiddenUserAfter = false,
    }) => [
      {'role': 'user', 'content': 'edit the notes'},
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
        ...meta(call),
      },
      {
        'role': 'tool',
        'tool_call_id': 'ok',
        'content': jsonEncode({'diff': '+one\n'}),
        ...meta(result),
      },
      if (hiddenUserAfter)
        {'role': 'user', 'content': 'carrier', ...meta('true')},
    ];
    for (final bad in ['true', 1, true]) {
      expect(
        changedFilesInLatestTurn(changedRows(bad, false)),
        isEmpty,
        reason: 'changed call $bad',
      );
      expect(
        changedFilesInLatestTurn(changedRows(false, bad)),
        isEmpty,
        reason: 'changed result $bad',
      );
    }
    expect(
      changedFilesInLatestTurn(
        changedRows(false, false),
      ).map((file) => file.path),
      ['notes.txt'],
    );
    expect(
      changedFilesInLatestTurn(
        changedRows(false, false, hiddenUserAfter: true),
      ).map((file) => file.path),
      ['notes.txt'],
    );
    // Session-history preview/transcript gates, source-pinned
    // (RPC surfaces; absent metadata keeps the old contract).
    expect(
      _count(
        _src('lib/core/services/session_history.dart'),
        'if (BackgroundReport.isHiddenDisplayRow(row)) continue;',
      ),
      2,
    );
    expect(
      _count(
        _src('lib/core/render/artifact_library.dart'),
        'if (BackgroundReport.isHiddenDisplayRow(message)) continue;',
      ),
      1,
    );
    expect(
      _count(
        _src('lib/core/services/chat_kanban_dock.dart'),
        'if (BackgroundReport.isHiddenDisplayRow(row)) {',
      ),
      1,
    );
  });

  test('model_only fix3: recover/kanban order, metadata shape, projection', () {
    Map<String, dynamic> meta(Object? modelOnly) => {
      'display_metadata': {'model_only': modelOnly},
    };
    // Metadata shape truth table: absent/null/Map-false visible;
    // present non-null non-Map hidden (no legitimate row shape).
    expect(BackgroundReport.isModelOnlyHidden({'role': 'user'}), isFalse);
    expect(
      BackgroundReport.isModelOnlyHidden({'display_metadata': null}),
      isFalse,
    );
    expect(
      BackgroundReport.isModelOnlyHidden({
        'display_metadata': {'model_only': false},
      }),
      isFalse,
    );
    for (final bad in ['x', [], 42, true]) {
      expect(
        BackgroundReport.isModelOnlyHidden({'display_metadata': bad}),
        isTrue,
        reason: 'metadata $bad',
      );
      expect(
        buildChatDisplayItems(
          messages: [
            {
              'id': 1,
              'role': 'assistant',
              'content': 'secret carrier',
              'completed': true,
              'display_metadata': bad,
            },
          ],
        ),
        isEmpty,
        reason: 'surface metadata $bad',
      );
    }
    expect(
      buildChatDisplayItems(
        messages: [
          {
            'id': 1,
            'role': 'assistant',
            'content': 'public',
            'completed': true,
            'display_metadata': null,
          },
        ],
      ),
      hasLength(1),
    );

    // recoverDelegatedTasks: hidden call, hidden result, reversed
    // rows, and non-Map metadata all recover nothing; the false
    // and null-metadata controls still recover.
    List<Map<String, dynamic>> delegateRows(
      Map<String, dynamic> callMeta,
      Map<String, dynamic> resultMeta,
    ) => [
      {
        'id': 1,
        'role': 'assistant',
        'tool_calls': [
          {
            'id': 'd1',
            'function': {
              'name': 'delegate_task',
              'arguments': '{"goal":"Secret goal"}',
            },
          },
        ],
        ...callMeta,
      },
      {
        'id': 2,
        'role': 'tool',
        'tool_call_id': 'd1',
        'name': 'delegate_task',
        'content': jsonEncode({
          'results': [
            {'goal': 'Secret goal', 'status': 'completed'},
          ],
        }),
        ...resultMeta,
      },
    ];
    for (final bad in ['true', 1, true]) {
      expect(
        recoverDelegatedTasks(delegateRows(meta(bad), meta(false))),
        isEmpty,
        reason: 'recover call $bad',
      );
      expect(
        recoverDelegatedTasks(delegateRows(meta(false), meta(bad))),
        isEmpty,
        reason: 'recover result $bad',
      );
      expect(
        recoverDelegatedTasks(
          delegateRows(meta(bad), meta(false)).reversed.toList(),
        ),
        isEmpty,
        reason: 'recover reversed $bad',
      );
    }
    expect(
      recoverDelegatedTasks(
        delegateRows({'display_metadata': 'x'}, meta(false)),
      ),
      isEmpty,
      reason: 'recover non-Map metadata',
    );
    expect(
      recoverDelegatedTasks(delegateRows(meta(false), meta(false))),
      hasLength(1),
    );
    expect(
      recoverDelegatedTasks(
        delegateRows({'display_metadata': null}, {'display_metadata': null}),
      ),
      hasLength(1),
    );
    expect(
      recoverDelegatedTasks(
        delegateRows(meta(false), meta(false)).reversed.toList(),
      ),
      hasLength(1),
    );
    // A duplicate visible result cannot resurrect a hidden one.
    final dupRecover = delegateRows(meta(false), meta(true));
    expect(
      recoverDelegatedTasks([
        ...dupRecover,
        {...dupRecover[1], 'id': 3, ...meta(false)},
      ]),
      isEmpty,
      reason: 'recover duplicate after hidden result',
    );

    // parseTaskTranscript names: a hidden call lends no name to a
    // visible tool row; the false control still names it.
    List<Map<String, dynamic>> nameRows(Object? modelOnly) => [
      {
        'id': 1,
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {
            'id': 'c1',
            'function': {'name': 'secret_tool', 'arguments': '{}'},
          },
        ],
        ...meta(modelOnly),
      },
      {'id': 2, 'role': 'tool', 'tool_call_id': 'c1', 'content': '{}'},
    ];
    expect(parseTaskTranscript(nameRows('true')).single.toolName, 'tool');
    expect(parseTaskTranscript(nameRows(true)).single.toolName, 'tool');
    expect(parseTaskTranscript(nameRows(false)).last.toolName, 'secret_tool');

    // Kanban two passes: reversed rows still join (title from the
    // call args), and a hidden row in either position, reversed
    // or not, kills the card.
    List<Map<String, dynamic>> kanbanRows(Object? call, Object? result) => [
      {
        'id': 1,
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {
            'id': 'c1',
            'type': 'function',
            'function': {
              'name': 'kanban_create',
              'arguments': '{"title":"Secret card","assignee":"builder"}',
            },
          },
        ],
        ...meta(call),
      },
      {
        'id': 2,
        'role': 'tool',
        'tool_call_id': 'c1',
        'name': 'kanban_create',
        'content': '{"ok": true, "task_id": "t_secret", "status": "ready"}',
        ...meta(result),
      },
    ];
    final reversed = chatKanbanSeedsFromHistoryRows(
      kanbanRows(false, false).reversed,
    );
    expect(reversed.map((seed) => seed.taskId), ['t_secret']);
    expect(reversed.single.title, 'Secret card');
    for (final bad in ['true', 1, true]) {
      expect(
        chatKanbanSeedsFromHistoryRows(kanbanRows(bad, false).reversed),
        isEmpty,
        reason: 'kanban reversed call $bad',
      );
      expect(
        chatKanbanSeedsFromHistoryRows(kanbanRows(false, bad).reversed),
        isEmpty,
        reason: 'kanban reversed result $bad',
      );
    }

    final dupKanban = kanbanRows(false, true);
    expect(
      chatKanbanSeedsFromHistoryRows([
        ...dupKanban,
        {...dupKanban[1], 'id': 3, ...meta(false)},
      ]),
      isEmpty,
      reason: 'kanban duplicate after hidden result',
    );

    // Artifact index: a non-String projection is empty, never
    // stringified and never falls back to the carrier; the String
    // projection control still indexes.
    List<IndexedArtifact> index(Map<String, dynamic> row) =>
        indexArtifactsFromMessages(
          sessionId: 's',
          sessionTitle: 't',
          messages: [row],
        );
    for (final bad in [
      ['https://secret.example/x.pdf'],
      {'url': 'https://secret.example/x.pdf'},
      42,
    ]) {
      expect(
        index({
          'role': 'assistant',
          'content': 'See https://secret.example/x.pdf',
          'display_content': bad,
          'timestamp': 1,
        }),
        isEmpty,
        reason: 'artifact projection $bad',
      );
    }
    expect(
      index({
        'role': 'assistant',
        'content': 'See https://secret.example/x.pdf',
        'display_content': 'See https://public.example/y.pdf',
        'timestamp': 1,
      }).map((item) => item.value),
      ['https://public.example/y.pdf'],
    );

    // Session history: display_content is the only text on both
    // RPC surfaces, non-String empty (source-pinned; the surfaces
    // themselves need a live RPC owner).
    final history = _src('lib/core/services/session_history.dart');
    expect(_count(history, "row['display_content'] is String"), 1);
    expect(
      _count(
        history,
        'if (BackgroundReport.isHiddenDisplayRow(row)) continue;',
      ),
      2,
    );
    final kanban = _src('lib/core/services/chat_kanban_dock.dart');
    expect(_count(kanban, 'for (final row in materialized)'), 2);
    expect(_count(kanban, 'hiddenCalls.add(toolCallId)'), 1);
    final delegated = _src('lib/core/services/delegated_task_history.dart');
    expect(_count(delegated, 'hiddenCallIds.contains(callId)'), 1);
  });

  test('fix4 projection null/non-String never falls back to carrier', () {
    final gateway = NextGenGateway(
      SavedConnection(
        id: 'c1',
        label: 'Home',
        host: '10.0.0.5',
        port: 9119,
        apiKey: '',
        desktopGatewayUrl: 'http://10.0.0.5:9119',
        singleLogin: true,
        signInMethod: 'none',
      ),
    );
    final chat = NgChatController(gateway, sessionId: 'stored');
    addTearDown(() {
      chat.dispose();
      gateway.dispose();
    });
    String shown() => [
      for (final item in chat.items)
        switch (item) {
          NgUserItem() => item.text,
          NgAssistantItem() => '${item.text}\n${item.reasoning}',
          NgNoticeItem() => item.text,
          NgSystemItem() => item.body,
          _ => '',
        },
    ].join('\n');
    // A present projection (null or non-String) is the only
    // text; the private carrier in `content` never shows.
    for (final projection in [null, 42, true]) {
      chat.debugApplyHistory([
        {
          'role': 'user',
          'content': 'secret carrier',
          'display_content': projection,
        },
      ]);
      expect(shown(), isNot(contains('secret carrier')), reason: '$projection');
      expect(shown(), isNot(contains('42')), reason: '$projection');
      chat.debugApplyHistory([
        {
          'role': 'assistant',
          'content': 'secret carrier',
          'display_content': projection,
          'reasoning': 'secret reasoning',
          'display_reasoning': null,
        },
      ]);
      expect(shown(), isNot(contains('secret')), reason: '$projection');
    }
    // Non-String display_reasoning is empty, never the raw
    // reasoning and never stringified.
    chat.debugApplyHistory([
      {
        'role': 'assistant',
        'content': 'public answer',
        'reasoning': 'secret reasoning',
        'display_reasoning': 42,
      },
    ]);
    expect(shown(), contains('public answer'));
    expect(shown(), isNot(contains('secret reasoning')));
    expect(shown(), isNot(contains('42')));
    // String and structured-list projections still replace the
    // carrier; absent projections keep the old contract.
    chat.debugApplyHistory([
      {
        'role': 'assistant',
        'content': 'secret carrier',
        'display_content': 'public answer',
        'reasoning': 'secret reasoning',
        'display_reasoning': 'public reasoning',
      },
    ]);
    expect(shown(), contains('public answer'));
    expect(shown(), contains('public reasoning'));
    expect(shown(), isNot(contains('secret')));
    chat.debugApplyHistory([
      {
        'role': 'assistant',
        'content': 'secret carrier',
        'display_content': [
          {'text': 'Welcome'},
        ],
      },
    ]);
    expect(shown(), contains('Welcome'));
    expect(shown(), isNot(contains('secret carrier')));
    chat.debugApplyHistory([
      {'role': 'user', 'content': 'hello'},
      {'role': 'assistant', 'content': 'answer', 'reasoning': 'thinking'},
    ]);
    expect(shown(), contains('hello'));
    expect(shown(), contains('answer'));
    expect(shown(), contains('thinking'));
  });

  test('fix4 tool surfaces read projection only, never carrier', () {
    // Delegated transcript tool row: present projection is the
    // only text, non-String is empty.
    Map<String, dynamic> toolRow(Map<String, dynamic> extra) => {
      'id': 2,
      'role': 'tool',
      'tool_call_id': 'c1',
      'content': 'secret carrier',
      ...extra,
    };
    for (final projection in [
      null,
      42,
      ['secret carrier'],
      {'task_id': 't_secret'},
    ]) {
      expect(
        parseTaskTranscript([
          toolRow({'display_content': projection}),
        ]).single.text,
        '',
        reason: 'transcript $projection',
      );
    }
    expect(parseTaskTranscript([toolRow({})]).single.text, 'secret carrier');
    expect(
      parseTaskTranscript([
        toolRow({'display_content': 'public result'}),
      ]).single.text,
      'public result',
    );

    // recoverDelegatedTasks: carrier results stay buried under
    // a present null/non-String projection.
    List<Map<String, dynamic>> delegateRows(Map<String, dynamic> extra) => [
      {
        'id': 1,
        'role': 'assistant',
        'tool_calls': [
          {
            'id': 'd1',
            'function': {
              'name': 'delegate_task',
              'arguments': '{"goal":"Secret goal"}',
            },
          },
        ],
      },
      {
        'id': 2,
        'role': 'tool',
        'tool_call_id': 'd1',
        'name': 'delegate_task',
        'content': jsonEncode({
          'results': [
            {'goal': 'Secret goal', 'status': 'completed'},
          ],
        }),
        ...extra,
      },
    ];
    for (final projection in [
      null,
      42,
      {
        'results': [
          {'goal': 'Secret goal', 'status': 'completed'},
        ],
      },
    ]) {
      expect(
        recoverDelegatedTasks(delegateRows({'display_content': projection})),
        isEmpty,
        reason: 'recover $projection',
      );
    }
    expect(recoverDelegatedTasks(delegateRows({})), hasLength(1));
    expect(
      recoverDelegatedTasks(
        delegateRows({
          'display_content': jsonEncode({
            'results': [
              {'goal': 'Public goal', 'status': 'completed'},
            ],
          }),
        }),
      ),
      hasLength(1),
    );

    // Kanban seeds: carrier task_id stays buried likewise.
    List<Map<String, dynamic>> kanbanRows(Map<String, dynamic> extra) => [
      {
        'id': 1,
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {
            'id': 'c1',
            'type': 'function',
            'function': {
              'name': 'kanban_create',
              'arguments': '{"title":"Card","assignee":"builder"}',
            },
          },
        ],
      },
      {
        'id': 2,
        'role': 'tool',
        'tool_call_id': 'c1',
        'name': 'kanban_create',
        'content': '{"ok": true, "task_id": "t_secret", "status": "ready"}',
        ...extra,
      },
    ];
    for (final projection in [
      null,
      42,
      {'task_id': 't_secret'},
    ]) {
      expect(
        chatKanbanSeedsFromHistoryRows(
          kanbanRows({'display_content': projection}),
        ),
        isEmpty,
        reason: 'kanban $projection',
      );
    }
    expect(
      chatKanbanSeedsFromHistoryRows(kanbanRows({})).map((s) => s.taskId),
      ['t_secret'],
    );
    expect(
      chatKanbanSeedsFromHistoryRows(
        kanbanRows({'display_content': '{"ok": true, "task_id": "t_public"}'}),
      ).map((s) => s.taskId),
      ['t_public'],
    );

    // Changed-files: carrier diff/path stays buried likewise.
    List<Map<String, dynamic>> changedRows(Map<String, dynamic> extra) => [
      {'role': 'user', 'content': 'edit the notes'},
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
      {
        'role': 'tool',
        'tool_call_id': 'ok',
        'content': jsonEncode({'diff': '+one\n'}),
        ...extra,
      },
    ];
    for (final projection in [
      null,
      42,
      {'diff': '+one\n'},
    ]) {
      expect(
        changedFilesInLatestTurn(changedRows({'display_content': projection})),
        isEmpty,
        reason: 'changed $projection',
      );
    }
    expect(changedFilesInLatestTurn(changedRows({})).map((f) => f.path), [
      'notes.txt',
    ]);
    expect(
      changedFilesInLatestTurn(
        changedRows({
          'display_content': jsonEncode({'diff': '+one\n'}),
        }),
      ).map((f) => f.path),
      ['notes.txt'],
    );
  });

  test('fix4 capability identity never stringifies for actions', () async {
    CapabilityAdmin admin({
      String responseBody = '{}',
      Map<String, dynamic> rpcResult = const {},
    }) => CapabilityAdmin(
      profile: 'work',
      rest: (method, path, {query, body, timeout}) async =>
          CapabilityResponse(200, responseBody),
      rpc: (method, params) async => rpcResult,
    );
    // Toolsets: the name feeds toolsetSetup/select actions.
    await expectLater(
      admin(responseBody: '{"toolsets":[{"name":7}]}').toolsets(),
      throwsA(isA<CapabilityException>()),
    );
    expect(
      (await admin(
        responseBody: '{"toolsets":[{"name":"web"}]}',
      ).toolsets()).single.name,
      'web',
    );
    expect(
      (await admin(responseBody: '{"toolsets":[{}]}').toolsets()).single.name,
      '',
    );
    // Toolset setup: provider name and decoded name alike;
    // absent decoded name keeps the requested-toolset fallback.
    await expectLater(
      admin(responseBody: '{"providers":[{"name":7}]}').toolsetSetup('web'),
      throwsA(isA<CapabilityException>()),
    );
    await expectLater(
      admin(responseBody: '{"name":7,"providers":[]}').toolsetSetup('web'),
      throwsA(isA<CapabilityException>()),
    );
    final setup = await admin(
      responseBody: '{"providers":[{"name":"exa"}]}',
    ).toolsetSetup('web');
    expect(setup.name, 'web');
    expect(setup.providers.single.name, 'exa');
    expect(
      (await admin(
        responseBody: '{"name":"search","providers":[]}',
      ).toolsetSetup('web')).name,
      'search',
    );
    // Terminal backends: the name feeds selectTerminalBackend.
    await expectLater(
      admin(responseBody: '{"backends":[{"name":7}]}').terminalBackends(),
      throwsA(isA<CapabilityException>()),
    );
    expect(
      (await admin(
        responseBody: '{"backends":[{"name":"local"}]}',
      ).terminalBackends()).single.name,
      'local',
    );
    expect(
      (await admin(
        responseBody: '{"backends":[{}]}',
      ).terminalBackends()).single.name,
      '',
    );
    // Connector accounts: connection_id feeds
    // removeConnectorAccount; a non-string primary declines
    // instead of falling back, and a non-string fallback id
    // declines too. Connector/alias fallbacks likewise.
    for (final row in [
      {'connection_id': 7, 'id': 'a1'},
      {'id': 7},
      {'connection_id': 'c1', 'connector': 7},
      {'connection_id': 'c1', 'slug': 7},
      {'connection_id': 'c1', 'alias': 7},
      {'connection_id': 'c1', 'name': 7},
    ]) {
      await expectLater(
        admin(
          rpcResult: {
            'accounts': [row],
          },
        ).connectorAccounts(),
        throwsA(isA<CapabilityException>()),
        reason: '$row',
      );
    }
    final account = (await admin(
      rpcResult: {
        'accounts': [
          {
            'connection_id': null,
            'id': 'a1',
            'connector': null,
            'slug': 'gh',
            'alias': null,
            'name': 'me',
          },
        ],
      },
    ).connectorAccounts()).single;
    expect(account.connectionId, 'a1');
    expect(account.connector, 'gh');
    expect(account.alias, 'me');
    final direct = (await admin(
      rpcResult: {
        'accounts': [
          {'connection_id': 'c1', 'connector': 'gh', 'alias': 'me'},
        ],
      },
    ).connectorAccounts()).single;
    expect(direct.connectionId, 'c1');
    expect(direct.connector, 'gh');
    expect(direct.alias, 'me');
  });

  test('a11y A1-A3/B exact pins', () {
    final files = _src('lib/core/screens/files_screen.dart');
    expect(_count(files, 'liveRegion: true'), 0);
    expect(_count(files, 'attachment_downloading_percent'), 2);
    final inbox = _src('lib/nextgen/ui/inbox_page.dart');
    expect(_count(inbox, 'liveRegion: true'), 2);
    expect(
      _count(inbox, 'if (_query.trim().isNotEmpty && visible.isEmpty)'),
      1,
    );
    expect(_count(inbox, 'label: ngL.palette_no_matches,'), 1);
    expect(_count(inbox, 'jobName).join'), 0);
    final assets = _src('lib/core/screens/assets_screen.dart');
    expect(_count(assets, 'liveRegion: _assets.isNotEmpty,'), 1);
    final picker = _src('lib/core/screens/model_picker_settings_screen.dart');
    expect(_count(picker, 'liveRegion: _query.trim().isNotEmpty,'), 1);
    final palette = _src('lib/core/widgets/command_palette.dart');
    expect(
      _count(palette, 'liveRegion: _controller.text.trim().isNotEmpty,'),
      1,
    );
    // B: 4 decorative bars excluded, labels gone.
    final booster = _src('lib/nextgen/ui/model_booster_section.dart');
    expect(_count(booster, 'ExcludeSemantics('), 1);
    expect(_count(booster, 'LinearProgressIndicator('), 1);
    final catalog = _src('lib/core/render/catalog_install.dart');
    expect(_count(catalog, 'ExcludeSemantics('), 1);
    expect(_count(catalog, 'semanticsLabel: l.catalog_installing'), 0);
    final preview = _src('lib/core/preview/chat_preview.dart');
    expect(
      _count(
        preview,
        'const ExcludeSemantics(child: LinearProgressIndicator())',
      ),
      1,
    );
    final fleet = _src('lib/core/screens/fleet_ssh_screen.dart');
    expect(
      _count(fleet, 'const ExcludeSemantics(child: LinearProgressIndicator())'),
      1,
    );
    expect(_count(fleet, 'liveRegion: true'), 1);
  });

  test('pin CI toolchain counts, sdk strings, l10n empty=0', () {
    const workflows = {
      'apple-typecheck.yml': (1, 1),
      'build-apk-rust.yml': (1, 1),
      'native-server.yml': (2, 1),
      'pr-quality.yml': (2, 1),
      'release-apk-rust.yml': (1, 1),
      'release.yml': (3, 3),
    };
    var flutterTotal = 0;
    var rustTotal = 0;
    for (final entry in workflows.entries) {
      final yml = _src('.github/workflows/${entry.key}');
      expect(
        _count(yml, "flutter-version: '3.44.0'"),
        entry.value.$1,
        reason: entry.key,
      );
      expect(
        _count(
          yml,
          'dtolnay/rust-toolchain@be52e43a62bf64eb2a436df752ae83cd2f34e88b'
          ' # 1.100.1',
        ),
        entry.value.$2,
        reason: entry.key,
      );
      flutterTotal += entry.value.$1;
      rustTotal += entry.value.$2;
    }
    expect(flutterTotal, 10);
    expect(rustTotal, 8);
    final pubspec = _src('pubspec.yaml');
    expect(_count(pubspec, 'sdk: ^3.12.0'), 1);
    expect(_count(pubspec, 'sdk: flutter'), 4);
    // No invented gradle sha: wrapper pins the distribution
    // URL only, no distributionSha256Sum line exists.
    final wrapper = _src('android/gradle/wrapper/gradle-wrapper.properties');
    expect(wrapper, contains('gradle-9.9.2-all.zip'));
    expect(_count(wrapper, 'distributionSha256Sum'), 0);
    // l10n: zero empty values in every locale ARB.
    for (final locale in const [
      'en',
      'ar',
      'de',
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
    ]) {
      final arb =
          jsonDecode(_src('lib/l10n/app_$locale.arb')) as Map<String, dynamic>;
      final empty = arb.entries
          .where((e) => !e.key.startsWith('@') && e.value == '')
          .length;
      expect(empty, 0, reason: locale);
    }
    // Stale integrate23 comment corrected.
    final i23 = _src('test/integrate23_test.dart');
    expect(_count(i23, 'Integrate26 adds the 2 chat-toolbar keys'), 0);
    expect(_count(i23, 'its 2 keys) was deferred'), 1);
  });

  testWidgets('C1 bubbles dismiss 48dp + semantics rect', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: AgentBubblesSurface(
          agents: const [
            BubbleAgent(name: 'a', title: 'A', god: 'g', tone: 't'),
          ],
          selectedAgent: 'a',
          onToggleAgent: (_) {},
          onCollapse: () {},
          onSend: (_, _) {},
          onOpenInMain: (_) {},
          onDismiss: () {},
        ),
      ),
    );
    await tester.pump();
    final size = tester.getSize(find.byKey(const Key('agent-bubble-dismiss')));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    final node = tester.getSemantics(
      find.byKey(const Key('agent-bubble-dismiss')),
    );
    expect(node.rect.width, greaterThanOrEqualTo(48));
    expect(node.rect.height, greaterThanOrEqualTo(48));
    // One merged node (no container:true split, like NgRow):
    // label + button + tap action on the same >=48 node.
    expect(
      node,
      matchesSemantics(
        label: 'Hide bubbles',
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    expect(
      _count(
        _src('lib/core/bubbles/agent_bubbles_window.dart'),
        'container: true',
      ),
      0,
    );
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('C2 pantheon tone chip 48dp rect', (tester) async {
    final handle = tester.ensureSemantics();
    // Tall viewport so every chip node is on-screen (off-screen
    // nodes clip to <48 and read HIDDEN).
    tester.view.physicalSize = const Size(2400, 4200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PantheonField(
              look: PantheonLook(god: pantheonGods.first.id),
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (final tone in pantheonTones) {
      final finder = find.byKey(ValueKey('pantheon-tone-$tone'));
      expect(finder, findsOneWidget, reason: tone);
      final size = tester.getSize(finder);
      expect(size.width, greaterThanOrEqualTo(48), reason: tone);
      expect(size.height, greaterThanOrEqualTo(48), reason: tone);
      // Label + selected + tap on the same >=48 semantics node.
      final node = tester.getSemantics(finder);
      expect(node.rect.width, greaterThanOrEqualTo(48), reason: tone);
      expect(node.rect.height, greaterThanOrEqualTo(48), reason: tone);
      expect(
        node,
        matchesSemantics(
          label: switch (tone) {
            pantheonToneTheme => 'Your theme',
            pantheonToneMono => 'Mono',
            _ => tone,
          },
          isButton: true,
          isSelected: tone == pantheonTones.first,
          hasSelectedState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
        reason: tone,
      );
    }
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
