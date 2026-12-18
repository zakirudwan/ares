// Accessibility coverage for the tone-success pill, shared
// segmented/empty widgets and the Models page rows (spec:
// docs/hermes-tone-success-models-insights-cloud-cert-a11y.md).
// WCAG: grouping (1.3.1), colour not the only signal (1.4.1),
// touch targets >=48dp (2.5.5), name/role/value incl.
// selected/expanded (4.1.2), status messages (4.1.3).
// Behaviour itself is covered by nextgen_models_page_test and
// the connect tests; this file only proves how the surfaces
// are read with assistive tech. Surfaces a light fixture
// cannot reach (connect pill already configured, insights,
// cloud key dialog, certificate card) follow the same
// patterns proven here and in earlier a11y batches.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_l10n.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/models_page.dart';
import 'package:hermes_android/nextgen/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/models_page_fixture.dart';

/// The semantics node whose label contains [text], read from
/// the real semantics tree.
SemanticsNode _nodeWithLabel(WidgetTester tester, String text) {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  SemanticsNode? found;
  void walk(SemanticsNode node) {
    if (found != null) return;
    if (node.label.contains(text)) {
      found = node;
      return;
    }
    node.visitChildren((child) {
      walk(child);
      return found == null;
    });
  }

  walk(root);
  expect(found, isNotNull, reason: 'no semantics node labelled $text');
  return found!;
}

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
  builder: (context, child) => NgLocalizationScope(child: child!),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NextGenLook.instance
      ..themeMode = ThemeMode.dark
      ..accent = NgAccent.blue
      ..pureBlack = false
      ..glow = true;
  });

  testWidgets('success pill announces Ready, plain pill label unchanged; '
      'segmented selected + 48dp; empty liveRegion keeps action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var segmented = 30;
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            NgPill(
              'Custom headers',
              icon: Icons.check_circle_outline,
              tone: NgTone.success,
              semanticLabelSuffix: 'Ready',
              expanded: false,
              onTap: () {},
            ),
            NgPill(
              'Need a client certificate?',
              icon: Icons.badge_outlined,
              expanded: true,
              onTap: () {},
            ),
            StatefulBuilder(
              builder: (context, setState) => NgSegmented<int>(
                values: const [7, 30, 90],
                selected: segmented,
                labelOf: (d) => '$d days',
                onChanged: (d) => setState(() => segmented = d),
              ),
            ),
            Expanded(
              child: NgEmpty(
                icon: Icons.insights_outlined,
                title: "Couldn't load insights",
                body: 'boom',
                liveRegion: true,
                action: FilledButton.tonal(
                  onPressed: () {},
                  child: const Text('Try again'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ready = _nodeWithLabel(tester, 'Custom headers · Ready');
    expect(ready.flagsCollection.isButton, isTrue);
    expect(ready.flagsCollection.isExpanded, Tristate.isFalse);
    expect(ready.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(ready.rect.height, greaterThanOrEqualTo(48));

    final plain = _nodeWithLabel(tester, 'Need a client certificate?');
    expect(plain.label, 'Need a client certificate?');
    expect(plain.flagsCollection.isExpanded, Tristate.isTrue);

    final selected = _nodeWithLabel(tester, '30 days');
    expect(selected.flagsCollection.isButton, isTrue);
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(selected.rect.height, greaterThanOrEqualTo(48));
    final unselected = _nodeWithLabel(tester, '7 days');
    expect(unselected.flagsCollection.isSelected, Tristate.isFalse);
    expect(unselected.rect.height, greaterThanOrEqualTo(48));

    final live = _nodeWithLabel(tester, "Couldn't load insights · boom");
    expect(live.flagsCollection.isLiveRegion, isTrue);
    final action = _nodeWithLabel(tester, 'Try again');
    expect(action.flagsCollection.isButton, isTrue);

    handle.dispose();
  });

  testWidgets('models page: aux/provider/fallback rows are named buttons, '
      'fallback actions name the model and are >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fixture = ModelsFixture();
    addTearDown(fixture.client.close);
    await tester.pumpWidget(
      _host(NgModelsPage(connection: modelsConnection, client: fixture.client)),
    );
    await tester.pumpAndSettle();

    final aux = _nodeWithLabel(tester, 'Vision · Reads images');
    expect(aux.label, contains('Reads images and screenshots'));
    expect(aux.label, contains('Uses the default model'));
    expect(aux.flagsCollection.isButton, isTrue);
    expect(aux.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(aux.rect.height, greaterThanOrEqualTo(48));

    final provider = _nodeWithLabel(tester, 'Anthropic ·');
    expect(provider.label, contains('2'));
    expect(provider.flagsCollection.isButton, isTrue);
    expect(provider.rect.height, greaterThanOrEqualTo(48));

    final usage = _nodeWithLabel(tester, '5-hour session');
    expect(usage.label, contains('42'));

    final change = _nodeWithLabel(tester, 'Change · google/gemini-flash');
    expect(change.flagsCollection.isButton, isTrue);
    expect(change.rect.height, greaterThanOrEqualTo(48));

    for (final tip in [
      'Move up · google/gemini-flash',
      'Move down · google/gemini-flash',
      'Remove · google/gemini-flash',
    ]) {
      final node = tester.getSemantics(find.byTooltip(tip));
      expect(node.rect.width, greaterThanOrEqualTo(48), reason: tip);
      expect(node.rect.height, greaterThanOrEqualTo(48), reason: tip);
    }

    handle.dispose();
  });
}
