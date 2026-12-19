// Wiring Batch1 (Fase A): `/catalog` alias + session links in replies.
//
// The switch widget and the `/catalog` screen command are exercised for
// real; the chat transcript wiring (chip syntax, onTap, prose-cache
// invalidation) lives in the private _AssistantBlock, so it is pinned at
// its call site in chat_view.dart — removing any piece fails here.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/session_links.dart';
import 'package:hermes_android/nextgen/data/slash_exec.dart';
import 'package:hermes_android/nextgen/ui/render_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

String _src(String path) => File(path).readAsStringSync();

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    nextGenSessionLinksInChat.value = true;
  });
  tearDown(() => nextGenSessionLinksInChat.value = true);

  group('session-links settings switch', () {
    testWidgets('toggles live and persists, 48dp, localized', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_host(NgSessionLinksSetting(prefs: prefs)));
      final toggle = find.byKey(const ValueKey('ng-session-links-setting'));
      expect(toggle, findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(find.text('Open session links in chat'), findsOneWidget);
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(48));

      await tester.tap(toggle);
      await tester.pump();
      expect(nextGenSessionLinksInChat.value, isFalse);
      expect(prefs.getBool(NgSessionLinksPreference.storageKey), isFalse);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tester.tap(toggle);
      await tester.pump();
      expect(nextGenSessionLinksInChat.value, isTrue);
      expect(prefs.getBool(NgSessionLinksPreference.storageKey), isTrue);
    });

    testWidgets('no overflow at 320px with 2x text', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 900),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: NgSessionLinksSetting(prefs: prefs),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('/catalog alias', () {
    test('screen command listed with a description', () {
      expect(kNgScreenSlashCommands['catalog'], 'Open the Discover catalog');
      expect(kNgScreenSlashCommands.keys, containsAll(['kanban', 'bots']));
    });

    test('bare /catalog opens Discover, deeplink /catalog aliases it', () {
      final chat = _src('lib/nextgen/ui/chat_view.dart');
      expect(chat, contains("case 'catalog' when command.arg.isEmpty:"));
      expect(chat, contains('const NgDiscoverPage()'));
      final main = _src('lib/nextgen/ui/main_page.dart');
      expect(main, contains("path == '/discover' || path == '/catalog'"));
    });
  });

  group('chat transcript wiring (call-site pins)', () {
    final chat = _src('lib/nextgen/ui/chat_view.dart');

    test('chip syntax only while the switch is on', () {
      expect(
        chat,
        contains('inlineSyntaxes: sessionLinks ? [NgSessionChipSyntax()]'),
      );
    });

    test('onTap parses conduit links and opens via the chat opener', () {
      expect(chat, contains('final sessionLink = ngParseSessionLink(href);'));
      expect(chat, contains('ngOpenSessionLink('));
      expect(chat, contains('open: widget.onOpenSession'));
      expect(chat, contains('onOpenSession: widget.onOpenSessionId'));
      // Malformed conduit links never reach the web-link handler.
      expect(chat, contains("href.startsWith('conduit:')"));
    });

    test('switch rebuilds replies and invalidates the prose cache', () {
      expect(chat, contains('valueListenable: nextGenSessionLinksInChat'));
      // sessionLinks is part of the prose-cache look hash.
      final look = chat.substring(chat.indexOf('final look = Object.hash('));
      expect(look.substring(0, look.indexOf(');')), contains('sessionLinks'));
    });

    test('settings page mounts the switch in the chat category', () {
      final settings = _src('lib/nextgen/ui/settings_page.dart');
      expect(settings, contains("id: 'ng.chat.sessionLinks'"));
      expect(settings, contains('NgSessionLinksSetting(prefs: scope.prefs)'));
    });
  });
}
