// Integrate18: parse-null tier 4, kanban pending-steal fix,
// dormant leaves (3 of 5 compile; group_conversation_options and
// tailnet_onboarding withdrawn -- fork service APIs they call no
// longer exist, lib missing 86 -> 83), a11y toggle/loading/error,
// exact-pin deps tier 1, apple CI paths + dependabot CODEOWNERS.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/widgets/composer_context_status.dart';
import 'package:hermes_android/core/widgets/connection_editor_dialogs.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_kanban_source.dart';

bool _p(String method, Map<String, dynamic> params, {String id = 'r1'}) =>
    ngServerRequestParseable(method: method, id: id, params: params);

bool _lockPinsExact(String lock, String name, String version) {
  final escaped = version.replaceAll('.', r'\.');
  return RegExp(
    '^  $name:\\n(?: {4,}.*\\n)*?    version: "$escaped"'
    r'$',
    multiLine: true,
  ).hasMatch(lock);
}

class _HoldThenThrowSource extends FakeKanbanSource {
  Completer<void>? cardHold;
  bool throwCard = false;

  @override
  Future<KanbanTaskCard?> card(String board, String taskId) async {
    requests.add('card:$board/$taskId');
    if (throwCard) {
      throw const WorkspaceException(WorkspaceFailure.unavailable);
    }
    await cardHold?.future;
    for (final row in boards[board] ?? const <Map<String, dynamic>>[]) {
      if (row['id'] == taskId) return KanbanTaskCard.fromJson(row);
    }
    return null;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('parse-null tier4', () {
    test('session_id num must be finite, id bounded for all methods', () {
      expect(_p('approval', {'command': 'ls', 'session_id': 42}), isTrue);
      expect(
        _p('approval', {'command': 'ls', 'session_id': double.nan}),
        isFalse,
      );
      expect(
        _p('approval', {'command': 'ls', 'session_id': double.infinity}),
        isFalse,
      );
      expect(_p('sudo', {'session_id': double.negativeInfinity}), isFalse);
      // Id boundary: 1024 accepts, 1025 and blank decline, every
      // method (sudo included -- it never declines on params).
      expect(_p('sudo', {}, id: 'x' * 1024), isTrue);
      expect(_p('sudo', {}, id: 'x' * 1025), isFalse);
      expect(_p('sudo', {}, id: '   '), isFalse);
      expect(_p('approval', {'command': 'ls'}, id: ''), isFalse);
      expect(_p('approval', {'command': 'ls'}, id: 'x' * 1024), isTrue);
    });

    test('setup_beat options entries judgeable, no duplicate ids', () {
      Map<String, dynamic> card(Object? options) => {
        'beat': 'layout',
        'card': {'options': options},
      };
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a', 'label': 'A'},
            {'id': 'b'},
          ]),
        ),
        isTrue,
      );
      // Boundary positives: id/label exactly 1024, 64 options.
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'x' * 1024, 'label': 'y' * 1024},
          ]),
        ),
        isTrue,
      );
      expect(
        _p(
          'setup_beat',
          card([
            for (var i = 0; i < 64; i++) {'id': 'o$i', 'label': 'O$i'},
          ]),
        ),
        isTrue,
      );
      expect(_p('setup_beat', card(['a'])), isFalse);
      expect(
        _p(
          'setup_beat',
          card([
            {'label': 'A'},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': '  ', 'label': 'A'},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'x' * 1025},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a', 'label': 42},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a', 'label': ' '},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a', 'label': 'y' * 1025},
          ]),
        ),
        isFalse,
      );
      expect(
        _p(
          'setup_beat',
          card([
            {'id': 'a', 'label': 'A'},
            {'id': 'a', 'label': 'Again'},
          ]),
        ),
        isFalse,
      );
    });

    test('setup_beat plugins/suggested list entries choices-parseable', () {
      expect(
        _p('setup_beat', {
          'beat': 'plugins',
          'card': {
            'plugins': ['a', 'b' * 1024],
          },
        }),
        isTrue,
      );
      expect(
        _p('setup_beat', {
          'beat': 'plugins',
          'card': {
            'plugins': [for (var i = 0; i < 64; i++) 'p$i'],
          },
        }),
        isTrue,
      );
      expect(
        _p('setup_beat', {
          'beat': 'plugins',
          'card': {
            'plugins': ['a', 42],
          },
        }),
        isFalse,
      );
      expect(
        _p('setup_beat', {
          'beat': 'plugins',
          'card': {
            'plugins': [' '],
          },
        }),
        isFalse,
      );
      expect(
        _p('setup_beat', {
          'beat': 'connectors',
          'card': {
            'suggested': ['github', null],
          },
        }),
        isFalse,
      );
      expect(
        _p('setup_beat', {
          'beat': 'connectors',
          'card': {
            'suggested': ['x' * 1025],
          },
        }),
        isFalse,
      );
      // Blank suggested String still parses (hint, not a pick).
      expect(
        _p('setup_beat', {
          'beat': 'name',
          'card': {'suggested': '   '},
        }),
        isTrue,
      );
    });

    test('clarify questions entries must be Map with qid', () {
      expect(
        _p('clarify', {
          'questions': [
            {'qid': 'a', 'question': 'Q?'},
          ],
        }),
        isTrue,
      );
      expect(
        _p('clarify', {
          'question': 'Q?',
          'questions': [
            {'qid': 'a', 'question': 'Q?'},
            'junk',
          ],
        }),
        isFalse,
      );
      expect(
        _p('clarify', {
          'question': 'Q?',
          'questions': [
            {'question': 'No qid?'},
          ],
        }),
        isFalse,
      );
      expect(
        _p('clarify', {
          'question': 'Q?',
          'questions': [
            {'qid': null, 'question': 'Q?'},
          ],
        }),
        isFalse,
      );
      // Empty list keeps the single-question fallback.
      expect(_p('clarify', {'question': 'Q?', 'questions': []}), isTrue);
    });

    test('client.tool args top-level nums must be finite', () {
      Map<String, dynamic> tool(Map<String, dynamic> args) => {
        'toolset': 'phone',
        'tool': 'tap',
        'args': args,
      };
      expect(_p('client.tool', tool({'x': 1.5, 'y': 2})), isTrue);
      expect(_p('client.tool', tool({'x': double.nan})), isFalse);
      expect(_p('client.tool', tool({'x': double.infinity})), isFalse);
      // Nested values stay the broker's domain.
      expect(
        _p(
          'client.tool',
          tool({
            'point': {'x': double.nan},
          }),
        ),
        isTrue,
      );
    });

    test('boundary positives: choices 1024 and 64 entries', () {
      expect(
        _p('approval', {
          'command': 'ls',
          'choices': ['x' * 1024],
        }),
        isTrue,
      );
      // Tier 6 (integrate20): duplicate choices decline, so the
      // 64-exact boundary uses distinct entries.
      expect(
        _p('approval', {
          'command': 'ls',
          'choices': [for (var i = 0; i < 64; i++) 'choice$i'],
        }),
        isTrue,
      );
    });
  });

  testWidgets('kanban frame30 mid-read is not stolen by frame20 ack', (
    tester,
  ) async {
    final source = _HoldThenThrowSource()
      ..put('default', {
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
      // Long frame window: frame 30's re-read stays held, so the
      // only ack that can move the cursor is frame 20's read.
      frameWindow: const Duration(seconds: 10),
    )..setChat(primaryId: 'chat-a');
    dock.attach();
    await tester.pump();
    await tester.pump();
    expect(source.requests.last, 'watch:default@10');
    // Frame 20: card leaves the snapshot, absent-card read held.
    source.put('default', {
      'id': 't_1',
      'title': 'Ship',
      'status': 'waiting',
      'assignee': 'builder',
      'session_id': 'chat-a',
    });
    source.cardHold = Completer<void>();
    source.latestEventId = 19;
    source.emit('default', [
      {'id': 20, 'task_id': 't_1', 'kind': 'completed'},
    ]);
    await tester.pump();
    await tester.pump();
    expect(source.requests, contains('card:default/t_1'));
    // Frame 30 lands while the frame-20 read is still held: its
    // pending cursor must survive that read's ack.
    source.latestEventId = 29;
    source.emit('default', [
      {'id': 30, 'task_id': 't_1', 'kind': 'completed'},
    ]);
    await tester.pump();
    // Frame 20's read now applies and acks; frame 30's re-read
    // is still held in the window (and would throw on its card
    // read), so pending 30 must stay unacked.
    source.throwCard = true;
    source.cardHold!.complete();
    await tester.pump();
    await tester.pump();
    // Drop: re-dial from the acked 20, never the stolen 30.
    unawaited(source.drop('default'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      source.requests,
      isNot(contains('watch:default@30')),
      reason: source.requests.join(' '),
    );
    expect(
      source.requests.last,
      'watch:default@20',
      reason: source.requests.join(' '),
    );
    dock.dispose();
  });

  test('dormant leaves verbatim below header, no callers; 2 withdrawn', () {
    // Withdrawn: fork deleted the service APIs these call
    // (MobilePushService.configureGroups/groupRooms, RoomLogEvent
    // payload; TailnetNodeService.hasOwner, bootstrap key flow),
    // so verbatim copies cannot compile. Lib missing 86 -> 83.
    expect(
      File('lib/core/widgets/group_conversation_options.dart').existsSync(),
      isFalse,
    );
    expect(
      File('lib/core/services/tailnet_onboarding.dart').existsSync(),
      isFalse,
    );
    const expected = {
      'lib/core/bubbles/agent_bubbles_settings_card.dart':
          '64f49f79597e4f77ea9ef83caa44d339628cd01fd2f7e297ea427cfea95d05e9',
      'lib/core/screens/managed_server_installer_screen.dart':
          'f6f0b71cd5afa72876bb6267a332fef69a3d33cbf87b49dbd195d13d1d1943f8',
      'lib/core/bubbles/agent_bubbles_controller.dart':
          'c319f2feffa412b8fea6bf322b6372f482f4f6a887b5a40ff9b99627663005b5',
    };
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsStringSync().split('\n');
      expect(
        lines[0],
        '// Dormant leaf ported from Ares v5.5.2 (${entry.key}),',
      );
      expect(lines[1], '// no callers wired.');
      expect(lines[2], startsWith('// WIRING GATE: dormant'));
      final body = lines.skip(5).join('\n');
      expect(
        sha256.convert(utf8.encode(body)).toString(),
        entry.value,
        reason: entry.key,
      );
    }
    final basenames = expected.keys.map((p) => p.split('/').last).toSet();
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (expected.containsKey(entity.path)) continue;
      final content = entity.readAsStringSync();
      if (basenames.any(content.contains)) offenders.add(entity.path);
    }
    expect(offenders, isEmpty);
    // Leaf ARB keys verbatim in all 15 locales.
    final arbs = Directory('lib/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'))
        .toList();
    expect(arbs, hasLength(15));
    // Exact leaf key-sets, not counts: a same-prefix rename in one
    // locale must fail, not survive on an unchanged count.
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
      // Integrate19 agent-bubbles window leaf keys (18 -> 25).
      'ng_bubbles_collapse',
      'ng_bubbles_hide',
      'ng_bubbles_message_hint',
      'ng_bubbles_open_in_ares',
      'ng_bubbles_send',
      'ng_bubbles_start_chat',
      'ng_bubbles_working',
    };
    const expectedManaged = {
      'managed_server_body',
      'managed_server_consent',
      'managed_server_install',
      'managed_server_progress',
      'managed_server_progress_short',
      'managed_server_ready',
      'managed_server_receipt',
      'managed_server_refused',
      'managed_server_staged',
      'managed_server_start',
      'managed_server_start_consent',
      'managed_server_title',
      'managed_server_unknown',
    };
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
            .where((k) => k.startsWith('managed_server_'))
            .toSet(),
        expectedManaged,
        reason: arb.path,
      );
    }
  });

  testWidgets('ContextUsageBar label/percent semantics prerequisite', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ContextUsageBar(
            value: 1,
            color: Colors.blue,
            backgroundColor: Colors.grey,
            label: 'Installing',
            percent: '',
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(ContextUsageBar)),
      matchesSemantics(label: 'Installing'),
    );
    handle.dispose();
  });

  testWidgets('editor dashboard toggle is one semantics node', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: LegacyConnectionEditorDialog(
            connManager: ConnectionManager(prefs),
            onCertificateFilesReleased: () async {},
            onSave:
                (
                  label,
                  host,
                  port,
                  apiKey, {
                  gatewayPrefix,
                  dashboardPrefix,
                  dashboardProxied = false,
                  desktopGatewayUrl,
                  dashboardPort,
                  dashboardUsername,
                  dashboardPassword,
                  gatewayProfile,
                  clientCertificate,
                  clearClientCertificate = false,
                  deploymentToken,
                  customHeaders = const <String, String>{},
                }) async {},
          ),
        ),
      ),
    );
    await tester.pump();
    const label = 'Custom proxy and dashboard details';
    // Exactly one node carries the label (visible text excluded).
    expect(find.bySemanticsLabel(label), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      matchesSemantics(
        label: label,
        isButton: true,
        hasExpandedState: true,
        isExpanded: false,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pump();
    expect(find.bySemanticsLabel(label), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      matchesSemantics(
        label: label,
        isButton: true,
        hasExpandedState: true,
        isExpanded: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  test('a11y pins: editor toggle, main/home loading + error', () {
    final editor = File(
      'lib/core/widgets/connection_editor_dialogs.dart',
    ).readAsStringSync();
    final toggleAt = editor.indexOf('_showDashboard = !_showDashboard');
    expect(toggleAt, greaterThan(0));
    final around = editor.substring(
      toggleAt - 400 < 0 ? 0 : toggleAt - 400,
      toggleAt + 400,
    );
    expect(around, contains('container: true'));
    expect(around, contains('button: true'));
    expect(around, contains('expanded: _showDashboard'));
    expect(
      around,
      contains('label: context.l10n.custom_proxy_and_dashboard_details'),
    );
    expect(around, contains('enabled: !_validating'));
    expect(around, contains('minHeight: 48'));
    final main = File('lib/main.dart').readAsStringSync();
    expect(
      'semanticsLabel: context.sharedL10n.loading'.allMatches(main).length,
      1,
    );
    expect(main, contains('liveRegion: true'));
    final home = File('lib/nextgen/nextgen_home.dart').readAsStringSync();
    expect(
      'semanticsLabel: context.sharedL10n.loading'.allMatches(home).length,
      3,
    );
    expect('liveRegion: true'.allMatches(home).length, 3);
    // No unlabeled progress indicator left in main/home.
    expect(main, isNot(contains('const CircularProgressIndicator()')));
    expect(home, isNot(contains('const CircularProgressIndicator()')));
    expect(home, isNot(contains('const LinearProgressIndicator()')));
  });

  test('deps tier1 exact-pinned pubspec+lock, transitive lock pins', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final lock = File('pubspec.lock').readAsStringSync();
    const exact = {
      'http': '1.7.0',
      'html': '0.15.8',
      'flutter_local_notifications': '22.3.3',
      'pkcs12_parser': '1.1.0',
      'archive': '4.7.1',
      'xml': '7.0.1',
      'pdfx': '2.11.1',
      'url_launcher': '6.3.3',
    };
    for (final entry in exact.entries) {
      final anchor = '\n  ${entry.key}: ${entry.value} # exact-pin sensitive';
      expect(anchor.allMatches(pubspec).length, 1, reason: entry.key);
      expect(
        _lockPinsExact(lock, entry.key, entry.value),
        isTrue,
        reason: entry.key,
      );
    }
    // Transitive crypto stack under pkcs12_parser: lock-only pins.
    expect(_lockPinsExact(lock, 'pointycastle', '4.0.0'), isTrue);
    expect(_lockPinsExact(lock, 'asn1lib', '1.6.8'), isTrue);
  });

  test('CI pins: apple paths, dependabot owner, uses SHA40 only', () {
    final apple = File(
      '.github/workflows/apple-typecheck.yml',
    ).readAsStringSync();
    for (final path in const ["'apple/**'", "'rust/**'", "'rust_builder/**'"]) {
      // Once under pull_request, once under push.
      expect(path.allMatches(apple).length, 2, reason: path);
    }
    final owners = File('.github/CODEOWNERS').readAsStringSync();
    expect(owners.split('\n'), contains('/.github/dependabot.yml @zakirudwan'));
    final workflows = Directory('.github/workflows')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
        .toList();
    expect(workflows, isNotEmpty);
    final usesLine = RegExp(r'^\s*-?\s*uses:\s*(\S+)', multiLine: true);
    final sha40 = RegExp(r'^[^@\s]+@[0-9a-f]{40}$');
    for (final workflow in workflows) {
      final text = workflow.readAsStringSync();
      expect(
        text,
        isNot(contains('pull_request_target')),
        reason: workflow.path,
      );
      for (final match in usesLine.allMatches(text)) {
        expect(
          sha40.hasMatch(match.group(1)!),
          isTrue,
          reason: '${workflow.path}: ${match.group(1)}',
        );
      }
    }
  });
}
