// Integrate16 reviewer REVISE pins: mention/cron semantics nodes,
// deduper hash namespace + utf8, HTTP error rune cap.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/screens/cron_screen.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/live_change_refresher.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/widgets/agent_mention_syntax.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('mention is its own button node, paragraph is not', (
    tester,
  ) async {
    final taps = <String>[];
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkdownBody(
            data: 'ask @researcher now please',
            inlineSyntaxes: [AgentMentionSyntax((h) => h == 'researcher')],
            builders: {'agentmention': AgentMentionBuilder(taps.add)},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.bySemanticsLabel('@researcher'));
    expect(
      node.flagsCollection.isButton,
      isTrue,
      reason: 'label=${node.label} flags=${node.flagsCollection}',
    );
    expect(node.label, '@researcher');
    await tester.tap(find.byKey(const ValueKey('agent-mention-researcher')));
    await tester.pumpAndSettle();
    expect(taps, ['researcher']);
    handle.dispose();
  });

  testWidgets('cron job card exposes button + expanded state', (tester) async {
    tester.view.physicalSize = const Size(650, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final client = MockClient((request) async {
      final path = request.url.path;
      final Object body;
      if (path.endsWith('/runs')) {
        body = {
          'runs': [
            {
              'id': 'cron_job-1_1700000000',
              'title': 'Run output xyz',
              'source': 'cron',
              'last_active': 1700000000,
            },
          ],
        };
      } else if (path.endsWith('/cron/jobs')) {
        body = [
          {
            'id': 'job-1',
            'name': 'Daily task',
            'prompt': 'Do work',
            'schedule': '0 9 * * *',
          },
        ];
      } else {
        return http.Response('unexpected', 404);
      }
      return http.Response(
        jsonEncode(body),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: hermesTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CronScreen(
          connection: SavedConnection(
            id: 'cron-test',
            label: 'Test',
            host: 'example.invalid',
            port: 8642,
            apiKey: 'test-key',
            dashboardProxied: true,
            desktopGatewayUrl: 'https://gateway.invalid/hermes',
            gatewayProfile: 'work',
          ),
          testDashboardHttpClient: client,
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool expandedState() {
      var found = false;
      final seen = <String>[];
      void visit(dynamic node) {
        if (node.flagsCollection.isExpanded != null) {
          seen.add(
            '${node.label}|btn=${node.flagsCollection.isButton}|exp=${node.flagsCollection.isExpanded}',
          );
        }
        if (node.flagsCollection.isExpanded != null &&
            node.flagsCollection.isButton &&
            node.label == 'Daily task') {
          found = node.flagsCollection.isExpanded == Tristate.isTrue;
        }
        node.visitChildren((dynamic child) {
          visit(child);
          return true;
        });
      }

      visit(
        tester
            .binding
            .renderViews
            .single
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
      expect(seen, isNotEmpty, reason: seen.join(' ;; '));
      return found;
    }

    expect(expandedState(), isFalse);
    // Header node label is exactly the job name: prompt/menu/runs
    // text must not be swallowed into it.
    final header = tester.getSemantics(find.bySemanticsLabel('Daily task'));
    expect(header.label, 'Daily task');
    expect(header.flagsCollection.isButton, isTrue);
    expect(header.label, isNot(contains('Do work')));
    // The overflow menu is labelled for this job and is its own
    // semantics node, separate from the header button.
    expect(find.byTooltip('Actions for Daily task'), findsOneWidget);
    final menu = tester.getSemantics(find.byTooltip('Actions for Daily task'));
    expect(menu.id, isNot(header.id));
    expect(menu.flagsCollection.isButton, isTrue);
    await tester.tap(find.text('Daily task'));
    await tester.pumpAndSettle();
    expect(expandedState(), isTrue);
    expect(find.text('Run output xyz'), findsOneWidget);
    final expandedHeader = tester.getSemantics(
      find.bySemanticsLabel('Daily task'),
    );
    expect(expandedHeader.label, 'Daily task');
    expect(expandedHeader.label, isNot(contains('Run output xyz')));
    handle.dispose();
  });

  test('deduper hash is utf8 + namespaced, boundary 128/129', () {
    final d = BroadcastIdDeduper();
    // Code-unit collision pair under the old codeUnits hash.
    expect(d.accept('\u0100' * 200), isTrue);
    expect(d.accept('\u0000' * 200), isTrue);
    final big = 'x' * 129;
    expect(d.accept(big), isTrue);
    // Raw id equal to the bare hex hash must not collide.
    final hex = sha256.convert(utf8.encode(big)).toString();
    expect(d.accept(hex), isTrue);
    expect(d.accept(big), isFalse);
    // Raw id shaped like a hashed key must not collide either.
    expect(d.accept('sha256:$hex'), isTrue);
    expect(d.accept(big), isFalse);
    expect(d.accept('y' * 128), isTrue);
    expect(d.accept('y' * 128), isFalse);
  });

  test('http error cap is rune-aware and bounded', () {
    final msg = ngHttpErrorMessage(500, '${'a' * 239}${'😀' * 5}');
    expect(msg, 'HTTP 500: ${'a' * 239}😀');
    final huge = ngHttpErrorMessage(503, 'b' * 100000);
    expect(huge.runes.length, 'HTTP 503: '.length + 240);
  });

  test('ws malformed method fails pending caller, socket survives', () async {
    // testWidgets in this file installs a mock HttpClient; real socket needed.
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousOverrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var count = 0;
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((message) {
        final frame = jsonDecode(message as String) as Map<String, dynamic>;
        count++;
        if (count == 1) {
          socket.add(jsonEncode({'id': frame['id'], 'method': 42}));
        } else {
          socket.add(
            jsonEncode({
              'id': frame['id'],
              'result': {'ok': true},
            }),
          );
        }
      });
    });
    final client = WsClient('http://127.0.0.1:${server.port}');
    addTearDown(client.close);
    await client.connect();
    await expectLater(
      client.send('ping.test', const {}, includeProfile: false),
      throwsA(
        isA<JsonRpcError>().having(
          (e) => e.message,
          'message',
          'Malformed response frame',
        ),
      ),
    );
    final ok = await client.send('ping.test', const {}, includeProfile: false);
    expect((ok['result'] as Map)['ok'], isTrue);
  });
}
