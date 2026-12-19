// #498: `@session:<id>` chips and `conduit://session/<id>` links in replies
// open the session on the chat's own connection and profile only; another
// profile shows a message and never switches; a session the gateway does not
// serve yet says "not available yet"; malformed links do nothing. The
// "Open session links in chat" switch (default on, persisted) turns it all
// off, back to plain text, live in both directions.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/nextgen/data/session_links.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:shared_preferences/shared_preferences.dart';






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
