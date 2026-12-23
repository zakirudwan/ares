// Integrate17: parse-null tier 3, kanban ack-after-apply, GenUI
// l10n, exact-pin deps, skate/tailnet dormant leaves (lib 87 -> 85).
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
    '^  $name:\\n(?: {4,}.*\\n)*?    version: "$escaped"' r'$',
    multiLine: true,
  ).hasMatch(lock);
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
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': List.filled(65, 'once'),
        }),
        isFalse,
      );
      expect(
        _parseable('approval', {
          'command': 'ls',
          'choices': List.filled(64, 'once'),
        }),
        isTrue,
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
    source.remove('default', 't_1');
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

  test('genui + skate keys present in all 15 ARB locales', () {
    final arbs = Directory('lib/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'))
        .toList();
    expect(arbs, hasLength(15));
    for (final arb in arbs) {
      final data = jsonDecode(arb.readAsStringSync()) as Map;
      final genui = data.keys.where((k) => '$k'.startsWith('genui_'));
      final skate = data.keys.where((k) => '$k'.startsWith('ng_skate'));
      expect(genui.length, greaterThanOrEqualTo(27), reason: arb.path);
      expect(skate, hasLength(9), reason: arb.path);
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
      expect(
        pubspec,
        contains('\n  ${entry.key}: ${entry.value} # exact-pin sensitive'),
        reason: entry.key,
      );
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
    final workflow =
        File('.github/workflows/apple-typecheck.yml').readAsStringSync();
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

  test('skate + tailnet leaves verbatim below header, no callers', () {
    const expected = {
      'lib/nextgen/ui/skate_game.dart':
          '9028a900872f89f22eab69a436792070984557687e8c824e681e547d1c867bcc',
      'lib/core/l10n/tailnet_l10n.dart':
          '8b29949879efffac8e05062a5f07c167689b52f23c829450c357c3b6fe76a431',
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
  });
}
