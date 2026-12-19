// #498: `@session:<id>` chips and `conduit://session/<id>` links in replies
// open the session on the chat's own connection and profile only; another
// profile shows a message and never switches; a session the gateway does not
// serve yet says "not available yet"; malformed links do nothing. The
// "Open session links in chat" switch (default on, persisted) turns it all
// off, back to plain text, live in both directions.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/screens/bots_screen.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/session_links.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:shared_preferences/shared_preferences.dart';


final _en = lookupAppLocalizations(const Locale('en'));

TapGestureRecognizer? _link(WidgetTester tester, String label) {
  TapGestureRecognizer? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan &&
          span.recognizer is TapGestureRecognizer &&
          span.text == label) {
        found = span.recognizer as TapGestureRecognizer;
      }
      return true;
    });
  }
  return found;
}

String _shown(WidgetTester tester) => [
  for (final rich in tester.widgetList<RichText>(find.byType(RichText)))
    rich.text.toPlainText(),
].join('\n');

class _Harness {
  _Harness({
    String? profile = 'default',
    this.status = 200,
    this.body =
        '{"messages":[{"id":"w1","role":"assistant","content":"Live"}]}',
  }) {
    connection = SavedConnection(
      id: 'c1',
      label: 'Home',
      host: '127.0.0.1',
      port: 9,
      apiKey: '',
      desktopGatewayUrl: 'http://127.0.0.1:9',
      singleLogin: true,
      signInMethod: 'none',
      gatewayProfile: profile,
    );
    final dashboard = DashboardClient(
      host: '127.0.0.1',
      port: 9,
      proxied: true,
      httpClient: MockClient((request) async {
        requests.add(request.url);
        return http.Response(body, status);
      }),
    );
    gateway = NextGenGateway(connection, dashboard: dashboard);
    chat = NgChatController(gateway, sessionId: 'bot');
  }

  late final SavedConnection connection;
  late final NextGenGateway gateway;
  late final NgChatController chat;
  final requests = <Uri>[];
  final opened = <String>[];
  int status;
  String body;

  Iterable<Uri> probes(String id) =>
      requests.where((u) => u.path.endsWith('/sessions/$id/messages'));

  Future<void> show(
    WidgetTester tester,
    String content, {
    bool withOpener = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    chat.debugApplyHistory([
      {'role': 'assistant', 'id': 'a1', 'content': content},
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: NgScope(
            connManager: ConnectionManager(prefs),
            gateway: gateway,
            connections: [connection],
            switchTo: (_) async => fail('must never switch connection'),
            addGateway: () async {},
            signOut: (_) async {},
            reload: () async {},
            signInAgain: () async {},
            switchServerProfile: (_) async => fail('must never switch profile'),
            child: NgChatView(
              chat: chat,
              onOpenSessionId: withOpener
                  ? (id, {title}) => opened.add(id)
                  : null,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final recognizer = _link(tester, label);
    expect(recognizer, isNotNull, reason: label);
    recognizer!.onTap!();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    chat.dispose();
    gateway.stop();
    gateway.dispose();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    nextGenSessionLinksInChat.value = true;
  });
  tearDown(() => nextGenSessionLinksInChat.value = true);

  group('parser', () {
    test('accepts conduit session links with an optional profile', () {
      expect(ngParseSessionLink('conduit://session/local-1'), (
        id: 'local-1',
        profile: null,
      ));
      expect(ngParseSessionLink('conduit://session/a.b_c-1?profile=work'), (
        id: 'a.b_c-1',
        profile: 'work',
      ));
    });

    test('rejects other schemes and malformed ids or queries', () {
      for (final href in [
        null,
        'https://example.com/session/x',
        'conduit://session/',
        'conduit://session/../other',
        'conduit://session/./x',
        'conduit://session/a..b',
        'conduit://session/local-1/extra',
        'conduit://session/local-1#frag',
        'conduit://session/local-1?x=1',
        'conduit://session/local-1?profile=a&profile=b',
        'conduit://session/local-1?profile=../x',
        'conduit://session/local%2F1',
        'conduit://user@session/local-1',
        'conduit://session:99/local-1',
        'conduit://evil.example/local-1',
        'conduit://session/${'a' * 129}',
      ]) {
        expect(ngParseSessionLink(href), isNull, reason: href);
      }
    });

    test('profile matching treats no profile and default as here', () {
      expect(ngSessionLinkProfileMatches(null, 'work'), isTrue);
      expect(ngSessionLinkProfileMatches('default', null), isTrue);
      expect(ngSessionLinkProfileMatches('default', 'default'), isTrue);
      expect(ngSessionLinkProfileMatches('work', 'work'), isTrue);
      expect(ngSessionLinkProfileMatches('work', null), isFalse);
      expect(ngSessionLinkProfileMatches('default', 'work'), isFalse);
    });

    test('chips only outside words and code', () {
      String html(String src) =>
          md.markdownToHtml(src, inlineSyntaxes: [NgSessionChipSyntax()]);
      expect(html('see @session:w5'), contains('href="conduit://session/w5"'));
      expect(html('mail@session:w5'), isNot(contains('href')));
      expect(html('`@session:w5`'), isNot(contains('href')));
    });
  });

  group('preference', () {
    test('defaults on and persists across a restart', () async {
      final prefs = await SharedPreferences.getInstance();
      nextGenSessionLinksInChat.value = false;
      NextGenPreferences.load(prefs);
      expect(nextGenSessionLinksInChat.value, isTrue);
      await NgSessionLinksPreference.set(prefs, false);
      expect(prefs.getBool(NgSessionLinksPreference.storageKey), isFalse);
      nextGenSessionLinksInChat.value = true;
      NextGenPreferences.load(prefs);
      expect(nextGenSessionLinksInChat.value, isFalse);
    });
  });


}
