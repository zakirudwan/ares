// CI retrigger pin (23 Dec 2026): the empty commit b08f8fb2 did
// not trigger Build APK (Rust) because that workflow is
// path-filtered (lib/rust/rust_builder/android/test/pubspec) and
// an empty diff matches no path. This comment touches test/** so
// the push to rust-integrate17-ci retriggers the APK build; the
// Apple typecheck run was cancelled on macOS runner capacity.
// No code or assertion change.
// Integrate17: parse-null tier 3, kanban ack-after-apply, GenUI
// l10n, exact-pin deps, skate dormant leaf (lib 87 -> 86;
// tailnet_l10n withdrawn: generated localizations already carry
// tailnet_* and integrate15 recorded it as a legitimate fork
// deletion, so restoring it duplicated the generated strings).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/render/genui_board.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_kanban_source.dart';

bool _parseable(String method, Map<String, dynamic> params) =>
    ngServerRequestParseable(method: method, id: 'r1', params: params);

/// True only when [name]'s own pubspec.lock package block pins
/// [version]. Lines after the `  name:` header must stay indented
/// at least 4 spaces, so the match cannot cross into the next
/// 2-space package block and borrow its version line; dots in
/// [version] are escaped and the line is end-anchored, so fake
/// versions like `4x1y0` or `4.1.0.1` never match `4.1.0`.
bool _lockPinsExact(String lock, String name, String version) {
  final escaped = version.replaceAll('.', r'\.');
  return RegExp(
    '^  $name:\\n(?: {4,}.*\\n)*?    version: "$escaped"'
    r'$',
    multiLine: true,
  ).hasMatch(lock);
}

class _CardThrowSource extends FakeKanbanSource {
  bool throwCard = false;

  @override
  Future<KanbanTaskCard?> card(String board, String taskId) async {
    if (throwCard) {
      requests.add('card:$board/$taskId');
      throw const WorkspaceException(WorkspaceFailure.unavailable);
    }
    return super.card(board, taskId);
  }
}

class _CardHoldSource extends FakeKanbanSource {
  Completer<void>? cardHold;

  @override
  Future<KanbanTaskCard?> card(String board, String taskId) async {
    requests.add('card:$board/$taskId');
    await cardHold?.future;
    for (final row in boards[board] ?? const <Map<String, dynamic>>[]) {
      if (row['id'] == taskId) return KanbanTaskCard.fromJson(row);
    }
    return null;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('parse-null tier3', () {
    test('approval choices entries must be bounded strings', () {
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': ['once'],
        }),
        isTrue,
      );
      // Unknown string choices keep parsing (forward compatibility).
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': ['future'],
        }),
        isTrue,
      );
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': [42],
        }),
        isFalse,
      );
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': ['once', null],
        }),
        isFalse,
      );
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': ['x' * 1025],
        }),
        isFalse,
      );
      // Tier 6 (integrate20): duplicate choices decline, so the
      // count boundary uses distinct entries.
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': [for (var i = 0; i < 65; i++) 'choice$i'],
        }),
        isFalse,
      );
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': [for (var i = 0; i < 64; i++) 'choice$i'],
        }),
        isTrue,
      );
      // Blank choices decline: an empty/whitespace pick is a button
      // the user cannot judge.
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': [''],
        }),
        isFalse,
      );
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': ['once', '  '],
        }),
        isFalse,
      );
      expect(
        _parseable('clarify', {
          'question': 'Q?',
          'choices': ['\t'],
        }),
        isFalse,
      );
    });

    test('clarify choices/multi_select/questions shape', () {
      expect(
        _parseable('clarify', {
          'question': 'Q?',
          'choices': ['a'],
        }),
        isTrue,
      );
      expect(
        _parseable('clarify', {
          'question': 'Q?',
          'choices': [42],
        }),
        isFalse,
      );
      expect(
        _parseable('clarify', {'question': 'Q?', 'multi_select': 'yes'}),
        isFalse,
      );
      expect(
        _parseable('clarify', {'question': 'Q?', 'multi_select': true}),
        isTrue,
      );
      expect(
        _parseable('clarify', {'question': 'Q?', 'questions': 'x'}),
        isFalse,
      );
      expect(
        _parseable('clarify', {
          'questions': [
            {
              'qid': 'a',
              'question': 'Q?',
              'choices': [42],
            },
          ],
        }),
        isFalse,
      );
      expect(
        _parseable('clarify', {
          'questions': [
            {'qid': 'a', 'question': 'Q?', 'multi_select': 1},
          ],
        }),
        isFalse,
      );
      expect(
        _parseable('clarify', {
          'questions': [
            {
              'qid': 'a',
              'question': 'Q?',
              'choices': ['x'],
              'multi_select': false,
            },
          ],
        }),
        isTrue,
      );
    });

    test('setup_beat card shape and client.tool timeout finite', () {
      expect(_parseable('setup_beat', {'beat': 'name', 'card': 'x'}), isFalse);
      expect(
        _parseable('setup_beat', {
          'beat': 'name',
          'card': {'options': 'x'},
        }),
        isFalse,
      );
      expect(
        _parseable('setup_beat', {
          'beat': 'name',
          'card': {'options': []},
        }),
        isTrue,
      );
      // suggested is polymorphic: a String name (name beat) or a
      // List of slugs (connectors beat); both bounded.
      expect(
        _parseable('setup_beat', {
          'beat': 'name',
          'card': {'suggested': 'Hermes'},
        }),
        isTrue,
      );
      expect(
        _parseable('setup_beat', {
          'beat': 'name',
          'card': {'suggested': 'x' * 1024},
        }),
        isTrue,
      );
      expect(
        _parseable('setup_beat', {
          'beat': 'name',
          'card': {'suggested': 'x' * 1025},
        }),
        isFalse,
      );
      expect(
        _parseable('setup_beat', {
          'beat': 'connectors',
          'card': {
            'suggested': ['github'],
          },
        }),
        isTrue,
      );
      expect(
        _parseable('setup_beat', {
          'beat': 'connectors',
          'card': {'suggested': List.filled(65, 'github')},
        }),
        isFalse,
      );
      expect(
        _parseable('setup_beat', {
          'beat': 'name',
          'card': {'suggested': 42},
        }),
        isFalse,
      );
      // options/plugins stay List-only.
      expect(
        _parseable('setup_beat', {
          'beat': 'layout',
          'card': {'options': 'x'},
        }),
        isFalse,
      );
      expect(
        _parseable('setup_beat', {
          'beat': 'plugins',
          'card': {'plugins': 'x'},
        }),
        isFalse,
      );
      expect(
        _parseable('client.tool', {
          'toolset': 'phone',
          'tool': 'tap',
          'args': {'_timeout_ms': double.nan},
        }),
        isFalse,
      );
      expect(
        _parseable('client.tool', {
          'toolset': 'phone',
          'tool': 'tap',
          'args': {'_timeout_ms': double.infinity},
        }),
        isFalse,
      );
      expect(
        _parseable('client.tool', {
          'toolset': 'phone',
          'tool': 'tap',
          'args': {'_timeout_ms': 5000},
        }),
        isTrue,
      );
    });
  });

  testWidgets('kanban ack only after absent-card reads apply', (tester) async {
    final source = _CardHoldSource()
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
    )..setChat(primaryId: 'chat-a');
    dock.attach();
    await tester.pump();
    await tester.pump();
    expect(source.requests.last, 'watch:default@10');
    // Card leaves the snapshot; its absent-card read is held.
    // The frame cursor (20) must not ack before that read applies:
    // a dropped stream re-dials from the acked 10, not 20.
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
    unawaited(source.drop('default'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(source.requests.last, 'watch:default@10');
    source.cardHold!.complete();
    await tester.pump();
    await tester.pump();
    // The held read applied, so the ack advanced: the next drop
    // re-dials from 20, not 10.
    unawaited(source.drop('default'));
    await tester.pump();
    // Second drop: redial backoff is 2 s (attempt 1).
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(source.requests.last, 'watch:default@20');
    dock.dispose();
  });

  testWidgets('kanban card throw holds pending, success acks forward', (
    tester,
  ) async {
    final source = _CardThrowSource()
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
    )..setChat(primaryId: 'chat-a');
    dock.attach();
    await tester.pump();
    await tester.pump();
    expect(source.requests.last, 'watch:default@10');
    // Card leaves the snapshot and its absent-card read throws:
    // the frame cursor (20) must stay pending, never acked.
    source.put('default', {
      'id': 't_1',
      'title': 'Ship',
      'status': 'waiting',
      'assignee': 'builder',
      'session_id': 'chat-a',
    });
    source.throwCard = true;
    source.latestEventId = 19;
    source.emit('default', [
      {'id': 20, 'task_id': 't_1', 'kind': 'completed'},
    ]);
    await tester.pump();
    await tester.pump();
    expect(source.requests, contains('card:default/t_1'));
    expect(source.requests, isNot(contains('watch:default@20')));
    // A later successful re-read applies and acks forward to 20
    // even though the snapshot itself reports an older cursor:
    // only the held pending cursor can carry the ack there.
    source.throwCard = false;
    source.latestEventId = 10;
    await dock.refresh();
    await tester.pump();
    // The blocked read unfollowed the stream, so re-dial waits for
    // the 1 s redial timer; it must dial from the acked 20.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      source.requests.last,
      'watch:default@20',
      reason: source.requests.join(' '),
    );
    dock.dispose();
  });

  testWidgets('kanban stale detach/attach ack does not leak', (tester) async {
    final first = _CardHoldSource()
      ..put('default', {
        'id': 't_1',
        'title': 'Ship',
        'status': 'running',
        'assignee': 'builder',
        'session_id': 'chat-a',
      });
    final second = _CardHoldSource()
      ..put('default', {
        'id': 't_1',
        'title': 'Ship',
        'status': 'running',
        'assignee': 'builder',
        'session_id': 'chat-a',
      });
    var opens = 0;
    final dock = ChatKanbanDockController(
      connectionId: 'conn-a',
      profile: 'work',
      openSource: () => opens++ == 0 ? first : second,
      pollInterval: const Duration(hours: 1),
    )..setChat(primaryId: 'chat-a');
    dock.attach();
    await tester.pump();
    await tester.pump();
    expect(first.requests.last, 'watch:default@10');
    // Frame 20 arrives; its absent-card read is held in flight.
    first.put('default', {
      'id': 't_1',
      'title': 'Ship',
      'status': 'waiting',
      'assignee': 'builder',
      'session_id': 'chat-a',
    });
    first.cardHold = Completer<void>();
    first.latestEventId = 19;
    first.emit('default', [
      {'id': 20, 'task_id': 't_1', 'kind': 'completed'},
    ]);
    await tester.pump();
    await tester.pump();
    expect(first.requests, contains('card:default/t_1'));
    // Detach + re-attach: a fresh epoch reads from the board as it
    // is now (cursor 10), and the stale held read completing late
    // must not ack 20 into the new epoch.
    dock.detach();
    dock.attach();
    // The re-attach refresh queues behind the stale held read;
    // completing it must not ack 20 into the new epoch (attach
    // cleared the cursors, so a leaked ack would dial @20).
    first.cardHold!.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(second.requests, isNot(contains('watch:default@20')));
    expect(
      second.requests.last,
      'watch:default@10',
      reason: second.requests.join(' '),
    );
    dock.dispose();
  });

  testWidgets('genui board strings resolve in the ambient locale', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: GenuiBoard(
            id: 'b',
            loadBoard: (_) async => {
              'blocks': [
                {'type': 'mystery', 'title': 'Ding'},
                {'type': 'stat', 'label': 'Tage'},
              ],
            },
            markdown: (text) => Text(text),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Nicht unterstützter Block: mystery — Ding'),
      findsOneWidget,
    );
    expect(find.text('Tage: keine Daten'), findsOneWidget);
    expect(find.text('Klartext-Ersatz laden'), findsOneWidget);
  });

  testWidgets('genui loading and error are live-region semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final hold = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: GenuiBoard(
            id: 'b',
            loadBoard: (_) => hold.future,
            markdown: (text) => Text(text),
          ),
        ),
      ),
    );
    await tester.pump();
    // Spinner carries the spoken loading label in a live region.
    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(
      tester.widget<CircularProgressIndicator>(spinner).semanticsLabel,
      'Loading board…',
    );
    expect(find.bySemanticsLabel('Loading board…'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Loading board…')),
      matchesSemantics(label: 'Loading board…', isLiveRegion: true),
    );
    // Error replaces it, also announced as a live region.
    hold.completeError(StateError('boom'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Could not load board.'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Could not load board.')),
      matchesSemantics(label: 'Could not load board.', isLiveRegion: true),
    );
    handle.dispose();
  });

  test('genui + skate keys exact set in all 15 ARB locales', () {
    // Exact key sets (integrate18 mutant-kill): a renamed, dropped
    // or extra genui_/ng_skate key in any locale fails, where the
    // old >=28 / length-9 pins let a swap through.
    const genuiKeys = {
      'genui_additional_actions_omitted',
      'genui_additional_content_omitted',
      'genui_additional_items_omitted',
      'genui_additional_table_omitted',
      'genui_additional_tabs_omitted',
      'genui_board_load_failed',
      'genui_details',
      'genui_fallback_load_failed',
      'genui_fallback_unavailable',
      'genui_invalid_block_list',
      'genui_invalid_stat',
      'genui_invalid_tab',
      'genui_load_fallback',
      'genui_loading_board',
      'genui_loading_fallback',
      'genui_message_refused_send_failed',
      'genui_message_refused_wait',
      'genui_nested_omitted',
      'genui_no_data',
      'genui_send_message_title',
      'genui_unsupported_action',
      'genui_unsupported_action_label',
      'genui_unsupported_actions',
      'genui_unsupported_block',
      'genui_unsupported_block_desc',
      'genui_unsupported_block_kind',
      'genui_unsupported_block_kind_desc',
      'genui_unsupported_item',
    };
    const skateKeys = {
      'ng_skate',
      'ng_skate_again',
      'ng_skate_again_desktop',
      'ng_skate_play',
      'ng_skate_play_desktop',
      'ng_skate_semantics',
      'ng_skate_start',
      'ng_skate_start_desktop',
      'ng_skate_subtitle',
    };
    final arbs = Directory('lib/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'))
        .toList();
    expect(arbs, hasLength(15));
    for (final arb in arbs) {
      final data = jsonDecode(arb.readAsStringSync()) as Map;
      final genui = data.keys
          .map((k) => '$k')
          .where((k) => k.startsWith('genui_'))
          .toSet();
      final skate = data.keys
          .map((k) => '$k')
          .where((k) => k.startsWith('ng_skate'))
          .toSet();
      expect(genui, genuiKeys, reason: arb.path);
      expect(skate, skateKeys, reason: arb.path);
    }
  });

  test('sensitive deps exact-pinned in pubspec and lock', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final lock = File('pubspec.lock').readAsStringSync();
    const exact = {
      'dartssh2': '4.1.0',
      'web_socket_channel': '3.0.3',
      'flutter_secure_storage': '10.3.4',
      'crypto': '3.0.8',
      'cryptography': '2.9.0',
    };
    for (final entry in exact.entries) {
      // Anchor exactly once (integrate18 mutant-kill): a second
      // same-name line (dependency override shadowing) must fail,
      // where contains() let it through.
      final anchor = '\n  ${entry.key}: ${entry.value} # exact-pin sensitive';
      expect(anchor.allMatches(pubspec).length, 1, reason: entry.key);
      expect(
        _lockPinsExact(lock, entry.key, entry.value),
        isTrue,
        reason: entry.key,
      );
    }
    // Negative pins: a fake version in the package's own block must
    // not pass by borrowing the wanted version from a later block,
    // and dot-lookalike / extended versions are not the exact pin.
    String fakeLock(String version) =>
        'packages:\n'
        '  dartssh2:\n'
        '    dependency: "direct main"\n'
        '    source: hosted\n'
        '    version: "$version"\n'
        '  dbus:\n'
        '    dependency: transitive\n'
        '    source: hosted\n'
        '    version: "4.1.0"\n';
    expect(_lockPinsExact(fakeLock('4.1.0'), 'dartssh2', '4.1.0'), isTrue);
    expect(_lockPinsExact(fakeLock('9.9.9'), 'dartssh2', '4.1.0'), isFalse);
    expect(_lockPinsExact(fakeLock('4x1y0'), 'dartssh2', '4.1.0'), isFalse);
    expect(_lockPinsExact(fakeLock('4.1.0.1'), 'dartssh2', '4.1.0'), isFalse);
    expect(_lockPinsExact(fakeLock('4.1'), 'dartssh2', '4.1.0'), isFalse);
  });

  test('apple CI pins Rust like the other Rust workflows', () {
    final workflow = File(
      '.github/workflows/apple-typecheck.yml',
    ).readAsStringSync();
    // Same dtolnay/rust-toolchain SHA pin as build-apk-rust.yml and
    // release-apk-rust.yml, with the Apple targets cargokit needs.
    expect(
      workflow,
      contains(
        'dtolnay/rust-toolchain@be52e43a62bf64eb2a436df752ae83cd2f34e88b'
        ' # 1.100.1',
      ),
    );
    expect(
      workflow,
      contains(
        'targets: aarch64-apple-ios,aarch64-apple-ios-sim,x86_64-apple-ios',
      ),
    );
    expect(workflow, contains("grep -F 'rustc 1.100.1 '"));
    expect(workflow, isNot(contains('rustup toolchain install stable')));
    // Repo culture is *-latest runners (ubuntu-latest everywhere
    // except the AppImage job), so macos-latest stays unpinned.
    expect(workflow, contains('runs-on: macos-latest'));
  });

  test('skate leaf verbatim below header, More mount; tailnet dormant', () {
    // Integrate23 restored tailnet_l10n as a hash-pinned dormant
    // leaf (lib missing 64 -> 58; pinned in integrate23_test).
    // The integrate15 fork deletion is superseded: the extension
    // stays dormant with no caller, so the generated tailnet_*
    // strings remain the only live copy.
    expect(File('lib/core/l10n/tailnet_l10n.dart').existsSync(), isTrue);
    const expected = {
      'lib/nextgen/ui/skate_game.dart':
          '9028a900872f89f22eab69a436792070984557687e8c824e681e547d1c867bcc',
    };
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsStringSync().split('\n');
      expect(
        lines[0],
        '// Mounted leaf ported from Ares v5.5.2 (${entry.key}),',
      );
      // Integrate27 mounts skate in More (ng-more-skate).
      expect(lines[1], contains('mounted in NextGen More'));
      final body = lines.skip(5).join('\n');
      expect(
        sha256.convert(utf8.encode(body)).toString(),
        entry.value,
        reason: entry.key,
      );
    }
    // The integrate23 dormant desktop-runtime view imports the
    // skate leaf verbatim while staying dormant: exact path ->
    // exact basename only.
    const allowedByPath = {
      'lib/nextgen/ui/desktop_local_runtime_view.dart': {'skate_game.dart'},
      // Integrate27 mount: only skate may be imported here.
      'lib/nextgen/ui/more_page.dart': {'skate_game.dart'},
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
  });
}
