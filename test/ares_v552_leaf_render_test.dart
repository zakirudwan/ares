// Contract coverage for the dormant Ares v5.5.2 render leaf modules adopted
// without callers (batch C): LaTeX maths preference + parser/renderer, the
// typeset-maths settings switch split out of upstream render_settings, and
// message reactions. Adapted from upstream latex_math_toggle_test,
// latex_math_theme_test and nextgen_message_reactions_test; the parts that
// need chat/markdown/settings wiring (NgMarkdownProse, MathBlock, NgChatView,
// NextGenPreferences.load) are replaced with the dormant modules directly,
// because this batch wires nothing. Deferred siblings genui_board and
// sandbox_webview (new WebView dependency + product decision) are not
// imported here.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/presentation/message_reactions.dart';
import 'package:hermes_android/core/presentation/reading_controls.dart';
// The fork already has a MessageReaction/ReactionScope pair here. The leaf
// uses Ng-prefixed names, so both files import together with no prefix
// (proven by the coexistence assertions below).
import 'package:hermes_android/core/presentation/transcript_reading.dart';
import 'package:hermes_android/core/render/latex_math.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/ui/render_settings.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/dormant_import_scan.dart';

Widget _host(Widget child, {double width = 360}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: SingleChildScrollView(child: child),
      ),
    ),
  ),
);

/// Markdown exactly as a future caller would wire it: the dormant syntaxes
/// and builders, nothing else.
Widget _markdown(String text) => MarkdownBody(
  // MarkdownBody caches its parse, so key by the switch: a real caller
  // rebuilds on latexMathTypesetting and must not keep the stale tree.
  key: ValueKey(latexMathTypesetting.value),
  data: text,
  blockSyntaxes: latexMarkdownBlockSyntaxes(),
  inlineSyntaxes: latexMarkdownInlineSyntaxes(),
  builders: latexMarkdownBuilders(),
);

String _shown(WidgetTester tester) => [
  for (final rich in tester.widgetList<RichText>(find.byType(RichText)))
    rich.text.toPlainText(),
].join('\n');

/// Every math node the enabled syntaxes produce for [source].
List<md.Element> _mathNodes(String source) {
  final doc = md.Document(
    blockSyntaxes: latexMarkdownBlockSyntaxes(),
    inlineSyntaxes: latexMarkdownInlineSyntaxes(),
    encodeHtml: false,
  );
  final out = <md.Element>[];
  void walk(List<md.Node>? nodes) {
    for (final node in nodes ?? const <md.Node>[]) {
      if (node is md.Element) {
        if (node.tag == 'math' || node.tag == 'mathblock') out.add(node);
        walk(node.children);
      }
    }
  }

  walk(doc.parseLines(source.split('\n')));
  return out;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    latexMathTypesetting.value = true;
  });
  tearDown(() => latexMathTypesetting.value = true);

  group('latex preference (default ON, dormant)', () {
    test('defaults on for a fresh install', () async {
      latexMathTypesetting.value = false;
      final prefs = await SharedPreferences.getInstance();
      LatexMathPreference.loadFromPrefs(prefs);
      expect(latexMathTypesetting.value, isTrue);
      expect(prefs.containsKey(LatexMathPreference.storageKey), isFalse);
      expect(LatexMathPreference.storageKey, 'nextgen_typeset_maths');
    });

    test('persists off and on across a restart', () async {
      final prefs = await SharedPreferences.getInstance();
      await LatexMathPreference.set(prefs, false);
      expect(prefs.getBool(LatexMathPreference.storageKey), isFalse);
      latexMathTypesetting.value = true; // a fresh process
      LatexMathPreference.loadFromPrefs(prefs);
      expect(latexMathTypesetting.value, isFalse);
      await LatexMathPreference.set(prefs, true);
      latexMathTypesetting.value = false;
      LatexMathPreference.loadFromPrefs(prefs);
      expect(latexMathTypesetting.value, isTrue);
    });

    test('a corrupt stored value falls back to on', () async {
      SharedPreferences.setMockInitialValues({
        LatexMathPreference.storageKey: 'yes',
      });
      final prefs = await SharedPreferences.getInstance();
      latexMathTypesetting.value = false;
      LatexMathPreference.loadFromPrefs(prefs);
      expect(latexMathTypesetting.value, isTrue);
      expect(LatexMathPreference.read(prefs), isTrue);
    });

    test('off empties syntaxes and builders; on restores them', () {
      expect(latexMarkdownBlockSyntaxes(), hasLength(1));
      expect(latexMarkdownInlineSyntaxes(), hasLength(2));
      expect(latexMarkdownBuilders().keys, {'mathblock', 'math'});
      latexMathTypesetting.value = false;
      expect(latexMarkdownBlockSyntaxes(), isEmpty);
      expect(latexMarkdownInlineSyntaxes(), isEmpty);
      expect(latexMarkdownBuilders(), isEmpty);
    });
  });

  group('latex rendering through the dormant syntaxes/builders', () {
    const reply = r'Area is $x^2 + y_1$ and $$\frac{a}{b}$$ costs $5 and $10.';

    testWidgets('on typesets; off is plain Markdown exactly', (tester) async {
      await tester.pumpWidget(_host(_markdown(reply)));
      expect(find.byType(LatexMathView), findsNWidgets(2));
      expect(_shown(tester), isNot(contains(r'$x^2')));
      expect(_shown(tester), contains(r'costs $5 and $10.'));

      latexMathTypesetting.value = false;
      await tester.pumpWidget(_host(_markdown(reply)));
      expect(find.byType(LatexMathView), findsNothing);
      final off = _shown(tester);
      expect(off, contains(r'Area is $x^2 + y_1$ and $$\frac{a}{b}$$'));

      // Off is exactly what plain Markdown (before maths support) shows.
      await tester.pumpWidget(_host(const MarkdownBody(data: reply)));
      expect(off, _shown(tester));
    });

    testWidgets('wide display maths scrolls instead of overflowing', (
      tester,
    ) async {
      const wide =
          r'\sum_{k=0}^{n} a_k x^k + b_0 + b_1 + b_2 + b_3 + b_4 + b_5 + b_6 + b_7 + b_8 + b_9';
      await tester.pumpWidget(_host(_markdown('\$\$$wide\$\$'), width: 200));
      expect(tester.takeException(), isNull);
      expect(find.byType(LatexMathView), findsOneWidget);
      final scroll = find.ancestor(
        of: find.byType(LatexMathView),
        matching: find.byWidgetPredicate(
          (w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal,
        ),
      );
      expect(scroll, findsOneWidget);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: scroll, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
    });

    testWidgets('a reply that is only a display block renders cleanly', (
      tester,
    ) async {
      for (final text in [
        r'$$x^2$$',
        '\$\$\na_k + b_1\n\$\$',
        'Intro\n\n\$\$x^2\$\$\n\nOutro',
      ]) {
        await tester.pumpWidget(_host(_markdown(text)));
        expect(tester.takeException(), isNull, reason: text);
        expect(find.byType(LatexMathView), findsOneWidget, reason: text);
      }
    });
  });

  group('latex parser guarantees (upstream)', () {
    test('prices, runs of dollars and empty pairs are not maths', () {
      expect(_mathNodes(r'costs $5 and $10'), isEmpty);
      expect(_mathNodes(r'$5-$10 or $5/$10'), isEmpty);
      expect(_mathNodes(r'$$$$'), isEmpty);
      expect(_mathNodes(r'$$ $5 and $10 $$'), isEmpty);
      expect(_mathNodes(r'zero: $$ here'), isEmpty);
      expect(_mathNodes(r'price \$5 and $x$').single.textContent, 'x');
    });

    test('code spans and fences stay literal', () {
      expect(_mathNodes(r'Use `$x^2$` here'), isEmpty);
      expect(_mathNodes('```\n\$\$x\$\$\n```'), isEmpty);
    });

    test('inline and display maths parse', () {
      final nodes = _mathNodes(
        r'Inline $a+b$ then'
        '\n\n\$\$\n\\frac{1}{2}\n\$\$',
      );
      expect(nodes.map((n) => n.tag), ['math', 'mathblock']);
      expect(nodes.last.attributes['tex'], r'\frac{1}{2}');
    });

    test('an unclosed display block never swallows the rest', () {
      final doc = md.Document(
        blockSyntaxes: latexMarkdownBlockSyntaxes(),
        inlineSyntaxes: latexMarkdownInlineSyntaxes(),
      );
      final html = md.renderToHtml(
        doc.parseLines(
          '\$\$\nx + y\n\n**bold** and `code`\n\n- item'.split('\n'),
        ),
      );
      expect(html, contains('<strong>bold</strong>'));
      expect(html, contains('<code>code</code>'));
      expect(html, contains('<li>item</li>'));
      expect(html, isNot(contains('mathblock')));
      expect(_mathNodes('\$\$\nx + y'), isEmpty);
      expect(_mathNodes(r'streaming $x + y'), isEmpty);
    });

    test('hostile input parses in linear time', () {
      final shapes = <String, String>{
        'dollars': r'$' * 20000,
        'openers': r'$$a' * 7000,
        'pairs': r'$a $' * 5000,
        'lines': List.filled(5000, r'$$x').join('\n'),
        'escapes': r'\$' * 10000,
      };
      // No absolute wall-clock bound here: a fixed millisecond budget
      // measures VM load, not the parser (this assertion failed at
      // 8765/2545 ms on a loaded VM while the parse itself stayed
      // linear). The linearity ratio below is the real guard against
      // quadratic blow-ups; it is load-tolerant because both sides
      // slow down together.
      for (final entry in shapes.entries) {
        final nodes = _mathNodes(entry.value);
        if (entry.key == 'dollars') expect(nodes, isEmpty);
      }
      int timeFor(int n) {
        final watch = Stopwatch()..start();
        _mathNodes(r'$$a' * n);
        return watch.elapsedMicroseconds;
      }

      timeFor(2000); // warm up
      final small = timeFor(4000);
      final big = timeFor(16000);
      expect(big, lessThan(small * 16), reason: '4x input took $small→$big µs');
    });
  });

  group('latex bounds: 4096 chars and nesting depth', () {
    test('the cap is exactly 4096 and the syntaxes enforce it', () {
      expect(maxLatexMathChars, 4096);
      final atCap = 'x' * 4096;
      final overCap = 'x' * 4097;
      expect(_mathNodes('\$$atCap\$'), hasLength(1));
      expect(_mathNodes('\$$overCap\$'), isEmpty);
      expect(_mathNodes('\$\$$overCap\$\$'), isEmpty);
      expect(_mathNodes('\$\$\n$overCap\n\$\$'), isEmpty);
    });

    testWidgets('over-cap source falls back to raw text in the view', (
      tester,
    ) async {
      final overCap = 'x' * 4097;
      await tester.pumpWidget(
        _host(LatexMathView(source: overCap, display: true)),
      );
      expect(find.text('\$\$$overCap\$\$'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('deep nesting falls back to raw text; shallow parses', (
      tester,
    ) async {
      final shallow = '${'{' * 8}x${'}' * 8}';
      await tester.pumpWidget(_host(LatexMathView(source: shallow)));
      expect(find.text('\$$shallow\$'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == shallow,
        ),
        findsOneWidget,
      );

      final deep = '${'{' * 24}x${'}' * 24}';
      await tester.pumpWidget(_host(LatexMathView(source: deep)));
      expect(find.text('\$$deep\$'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('latex theme (upstream, verbatim)', () {
    for (final brightness in Brightness.values) {
      testWidgets('math rules inherit ambient ink in ${brightness.name}', (
        tester,
      ) async {
        final theme = ThemeData(brightness: brightness);
        final ink = theme.colorScheme.secondary;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: DefaultTextStyle(
                style: TextStyle(color: ink),
                child: const Center(
                  child: LatexMathView(
                    source: r'\frac{x}{y}',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
            ),
          ),
        );
        final math = find.byType(LatexMathView);
        final rule = tester
            .widgetList<Container>(
              find.descendant(of: math, matching: find.byType(Container)),
            )
            .singleWhere((widget) => widget.constraints?.maxHeight == 1.1);
        expect(rule.color, ink);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('typeset-maths settings switch (split, dormant)', () {
    testWidgets('switch toggles and persists, 48dp, localized', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_host(NgTypesetMathsSetting(prefs: prefs)));
      final toggle = find.byKey(const ValueKey('ng-typeset-maths-setting'));
      expect(toggle, findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(find.text('Typeset maths (LaTeX)'), findsOneWidget);
      expect(
        find.text(
          'Show \$…\$ and \$\$…\$\$ in replies as formatted equations. '
          'Off shows the source as written.',
        ),
        findsOneWidget,
      );
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(48));

      await tester.tap(toggle);
      await tester.pump();
      expect(latexMathTypesetting.value, isFalse);
      expect(prefs.getBool(LatexMathPreference.storageKey), isFalse);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tester.tap(toggle);
      await tester.pump();
      expect(latexMathTypesetting.value, isTrue);
      expect(prefs.getBool(LatexMathPreference.storageKey), isTrue);
    });

    testWidgets('no overflow at 320 px with 2x text', (tester) async {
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
                child: NgTypesetMathsSetting(prefs: prefs),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('message reactions store', () {
    test('choices are the fixed five, labels localized, unknown passes', () {
      expect(NgMessageReaction.choices, ['👍', '👎', '✅', '👀', '❓']);
      // The legacy pair coexists unprefixed with its own smaller set.
      expect(MessageReaction.choices, ['👍', '👀', '✅']);
      final l = lookupAppLocalizations(const Locale('en'));
      expect(NgMessageReaction.label(l, '👍'), 'Thumbs up');
      expect(NgMessageReaction.label(l, '👎'), 'Thumbs down');
      expect(NgMessageReaction.label(l, '✅'), 'Done');
      expect(NgMessageReaction.label(l, '👀'), 'Looking at it');
      expect(NgMessageReaction.label(l, '❓'), 'Question');
      expect(NgMessageReaction.label(l, '🔥'), '🔥');
    });

    test('write/read/replace/remove, isolated per chat, persisted', () async {
      final prefs = await SharedPreferences.getInstance();
      await NgMessageReactionStore.write('chat-a', 'm1', '👍', prefs);
      expect(NgMessageReactionStore.read('chat-a', 'm1', prefs), '👍');
      expect(NgMessageReactionStore.read('chat-b', 'm1', prefs), isNull);
      await NgMessageReactionStore.write('chat-a', 'm1', '✅', prefs);
      expect(NgMessageReactionStore.read('chat-a', 'm1', prefs), '✅');
      final stored =
          jsonDecode(prefs.getString(NgMessageReactionStore.preferenceKey)!)
              as Map;
      expect((stored['chat-a'] as Map)['m1'], '✅');
      await NgMessageReactionStore.write('chat-a', 'm1', null, prefs);
      expect(NgMessageReactionStore.read('chat-a', 'm1', prefs), isNull);
    });

    test('object-owned chats live in memory only', () async {
      final owner = Object();
      await NgMessageReactionStore.write(owner, 'm1', '👀', null);
      expect(NgMessageReactionStore.read(owner, 'm1', null), '👀');
      expect(NgMessageReactionStore.read(Object(), 'm1', null), isNull);
      await NgMessageReactionStore.write(owner, 'm1', null, null);
      expect(NgMessageReactionStore.read(owner, 'm1', null), isNull);
    });

    test('write rejects emoji outside the allowlist (hole closed)', () async {
      final prefs = await SharedPreferences.getInstance();
      await NgMessageReactionStore.write('chat-c', 'm1', '🔥', prefs);
      expect(NgMessageReactionStore.read('chat-c', 'm1', prefs), isNull);
      await NgMessageReactionStore.write('chat-c', 'm1', '👍', prefs);
      // An invalid write must not clobber or persist over a valid one.
      await NgMessageReactionStore.write('chat-c', 'm1', 'not-an-emoji', prefs);
      expect(NgMessageReactionStore.read('chat-c', 'm1', prefs), '👍');
      final stored =
          jsonDecode(prefs.getString(NgMessageReactionStore.preferenceKey)!)
              as Map;
      expect((stored['chat-c'] as Map)['m1'], '👍');
      expect(jsonEncode(stored), isNot(contains('🔥')));
      expect(jsonEncode(stored), isNot(contains('not-an-emoji')));
    });

    test('load filters stored values outside the allowlist', () async {
      SharedPreferences.setMockInitialValues({
        NgMessageReactionStore.preferenceKey: jsonEncode({
          'chat-d': {'m1': '🔥', 'm2': '❓', 'm3': 42},
          'chat-e': 'damaged',
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      expect(NgMessageReactionStore.read('chat-d', 'm1', prefs), isNull);
      expect(NgMessageReactionStore.read('chat-d', 'm2', prefs), '❓');
      expect(NgMessageReactionStore.read('chat-d', 'm3', prefs), isNull);
      expect(NgMessageReactionStore.read('chat-e', 'm1', prefs), isNull);
    });

    test('damaged stored JSON starts empty instead of throwing', () async {
      SharedPreferences.setMockInitialValues({
        NgMessageReactionStore.preferenceKey: '{not json',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(NgMessageReactionStore.read('chat-f', 'm1', prefs), isNull);
      await NgMessageReactionStore.write('chat-f', 'm1', '👎', prefs);
      expect(NgMessageReactionStore.read('chat-f', 'm1', prefs), '👎');
    });

    test('caps: 500 per chat and 64 chats, oldest ages out', () async {
      expect(NgMessageReactionStore.maxPerChat, 500);
      expect(NgMessageReactionStore.maxChats, 64);
      for (var i = 0; i < 501; i++) {
        await NgMessageReactionStore.write('chat-cap', 'm$i', '👍', null);
      }
      expect(NgMessageReactionStore.read('chat-cap', 'm0', null), isNull);
      expect(NgMessageReactionStore.read('chat-cap', 'm500', null), '👍');
      for (var i = 0; i < 65; i++) {
        await NgMessageReactionStore.write('chat-age-$i', 'm', '✅', null);
      }
      expect(NgMessageReactionStore.read('chat-age-0', 'm', null), isNull);
      expect(NgMessageReactionStore.read('chat-age-64', 'm', null), '✅');
    });
  });

  group('message reactions widgets (dormant, standalone)', () {
    Future<({SharedPreferences prefs, ReadingControls controls})> pumpBubble(
      WidgetTester tester, {
      required bool reactionsOn,
      String chat = 'chat-widget',
    }) async {
      final prefs = await SharedPreferences.getInstance();
      final controls = ReadingControls(prefs);
      addTearDown(controls.dispose);
      if (reactionsOn) await controls.setEmojiReactions(true);
      final anchor = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ReadingScope(
            controls: controls,
            child: NgReactionScope(
              chat: chat,
              preferences: prefs,
              child: Scaffold(
                body: Column(
                  children: [
                    NgReactionBubble(
                      id: 'm1',
                      anchor: anchor,
                      child: const Text('Here is the answer.'),
                    ),
                    Builder(
                      builder: (context) => TextButton(
                        key: const ValueKey('react-open'),
                        onPressed: NgMessageReaction.action(
                          context,
                          id: 'm1',
                          anchor: anchor,
                        ),
                        child: const Text('React'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (prefs: prefs, controls: controls);
    }

    testWidgets('off (the default): no action, no badge', (tester) async {
      await pumpBubble(tester, reactionsOn: false);
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('react-open')))
            .onPressed,
        isNull,
      );
      expect(
        find.byKey(const ValueKey('message-reaction-badge')),
        findsNothing,
      );
    });

    testWidgets('on: strip opens, choice badges, replace and remove', (
      tester,
    ) async {
      final (:prefs, controls: _) = await pumpBubble(tester, reactionsOn: true);
      await tester.tap(find.byKey(const ValueKey('react-open')));
      await tester.pumpAndSettle();
      for (final emoji in NgMessageReaction.choices) {
        final choice = find.byKey(ValueKey('message-reaction-choice-$emoji'));
        expect(choice, findsOneWidget);
        expect(tester.getSize(choice).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(choice).height, greaterThanOrEqualTo(48));
      }
      expect(
        find.byKey(const ValueKey('message-reaction-remove')),
        findsNothing,
        reason: 'no Remove until there is something to remove',
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('message-reaction-choice-❓')),
            )
            .tooltip,
        'Question',
      );

      await tester.tap(
        find.byKey(const ValueKey('message-reaction-choice-👎')),
      );
      await tester.pumpAndSettle();
      final badge = find.byKey(const ValueKey('message-reaction-badge'));
      expect(badge, findsOneWidget);
      expect(
        find.descendant(of: badge, matching: find.text('👎')),
        findsOneWidget,
      );
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('Thumbs down')), findsOneWidget);
      semantics.dispose();
      expect(NgMessageReactionStore.read('chat-widget', 'm1', prefs), '👎');

      // Replace, then remove through the strip.
      await tester.tap(find.byKey(const ValueKey('react-open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('message-reaction-choice-✅')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: badge, matching: find.text('✅')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('react-open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('message-reaction-remove')));
      await tester.pumpAndSettle();
      expect(badge, findsNothing);
      expect(NgMessageReactionStore.read('chat-widget', 'm1', prefs), isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('dormant: no importer outside the adopted set', () {
    // render_settings is deliberately wired into Settings (session links
    // + allowed-private hosts, integrate5); it is the one allowed importer.
    test('lib imports of adopted leaves stay inside the adopted set', () {
      const adopted = {
        'lib/core/render/latex_math.dart',
        'lib/core/render/latex_math_preference.dart',
        'lib/core/presentation/message_reactions.dart',
        'lib/nextgen/ui/render_settings.dart',
      };
      // Shared scan: whole-directive, comments stripped first, so
      // /* x */ import 'leaf'; and import /* ; */ 'leaf'; offend
      // exactly like a plain import. The one wired importer may
      // import render_settings only; every other leaf still
      // offends from it too.
      final offenders = dormantImportOffenders(
        adopted: adopted,
        leafBasenames: const {
          'latex_math.dart',
          'latex_math_preference.dart',
          'message_reactions.dart',
          'render_settings.dart',
        },
        allowedByPath: const {
          'lib/nextgen/ui/settings_page.dart': {'render_settings.dart'},
          // integrate11 dormant markdown_prose renders latex_math;
          // it has no caller itself (leaf_integrate11 pin).
          'lib/nextgen/ui/markdown_prose.dart': {'latex_math.dart'},
          // integrate23 hydration wiring: NextGenPreferences.load
          // hydrates the latex-maths preference the live markdown
          // UI already reads; only that leaf may be imported from
          // it, every other leaf still offends.
          'lib/nextgen/nextgen_preferences.dart': {
            'latex_math_preference.dart',
          },
        },
      );
      expect(offenders, isEmpty);
    });
  });
}
