// Integrate11 dormant NgMarkdownProse (Ares v5.5.2 verbatim, no
// callers wired). Contract pinned here: onTapLink is the gate when
// provided (the default web-link opener must not run), latex wiring
// follows latexMathTypesetting, known @handles are tappable, images
// go through the blocked external-embed path, raw HTML stays inert.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/render/latex_math.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/markdown_prose.dart';

Widget _host(Widget child) => MaterialApp(
  theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
  home: Scaffold(body: child),
);

String _shown(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((w) => w.text.toPlainText())
    .join('\n');

void main() {
  setUp(() => latexMathTypesetting.value = true);
  tearDown(() => latexMathTypesetting.value = true);

  testWidgets('latex typesets when on, plain when off, flips live', (
    tester,
  ) async {
    const reply = r'Area is $x^2 + y_1$ costs $5 and $10.';
    await tester.pumpWidget(_host(const NgMarkdownProse(text: reply)));
    expect(find.byType(LatexMathView), findsOneWidget);
    expect(_shown(tester), contains(r'costs $5 and $10.'));

    // The ValueListenableBuilder wiring: flipping the setting
    // re-parses without a new widget from the caller.
    latexMathTypesetting.value = false;
    await tester.pump();
    expect(find.byType(LatexMathView), findsNothing);
    expect(_shown(tester), contains(r'Area is $x^2 + y_1$'));
  });

  testWidgets('known @handle is tappable, unknown stays plain', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(
      _host(
        NgMarkdownProse(
          text: 'ping @researcher and @stranger',
          isAgentMention: (handle) => handle == 'researcher',
          onAgentMention: taps.add,
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('agent-mention-researcher')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('agent-mention-stranger')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agent-mention-researcher')));
    expect(taps, ['researcher']);
  });

  testWidgets('no mention gate: @handles render as plain text', (tester) async {
    await tester.pumpWidget(
      _host(const NgMarkdownProse(text: 'ping @researcher')),
    );
    expect(
      find.byKey(const ValueKey('agent-mention-researcher')),
      findsNothing,
    );
    expect(_shown(tester), contains('@researcher'));
  });

  testWidgets('onTapLink gate receives the href, nothing else opens', (
    tester,
  ) async {
    final opened = <String?>[];
    await tester.pumpWidget(
      _host(
        NgMarkdownProse(
          text: 'see [docs](https://example.com/a) now',
          onTapLink: opened.add,
        ),
      ),
    );
    // Invoke the link span's recognizer: tapOnText cannot hit-test
    // MarkdownBody's paragraph in this harness.
    TapGestureRecognizer? recognizer;
    void walk(InlineSpan span) {
      if (span is TextSpan) {
        if (span.text == 'docs') {
          recognizer = span.recognizer as TapGestureRecognizer?;
        }
        span.children?.forEach(walk);
      }
    }

    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      walk(rich.text);
    }
    expect(recognizer, isNotNull, reason: 'link span carries a recognizer');
    recognizer!.onTap!();
    await tester.pump();
    expect(opened, ['https://example.com/a']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('image is blocked embed with alt text, no network image', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const NgMarkdownProse(text: '![a diagram](https://example.com/x.png)'),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(_shown(tester), contains('a diagram'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('raw HTML stays inert text', (tester) async {
    await tester.pumpWidget(
      _host(
        const NgMarkdownProse(
          text: 'before <script>alert(1)</script> <b>bold</b> after',
        ),
      ),
    );
    await tester.pump();
    final shown = _shown(tester);
    expect(shown, contains('before'));
    expect(shown, contains('after'));
    expect(tester.takeException(), isNull);
  });
}
