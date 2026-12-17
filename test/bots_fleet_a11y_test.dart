// Accessibility coverage for Bots + Fleet (spec:
// docs/hermes-bots-fleet-a11y.md, then
// docs/hermes-agents-discover-section-dynamic-type-a11y.md). WCAG:
// status messages (4.1.3), name/role/value (4.1.2), headings
// (1.3.1/2.4.6), resize text (1.4.4), touch targets >=48dp (2.5.5).
import 'dart:convert';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/screens/fleet_screen.dart';
import 'package:hermes_android/core/services/bot_sections.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/gateway_fleet.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bots_review_fixture.dart';

class _MemoryCredentials implements CredentialStore {
  @override
  String? readCached(String key) => null;
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<void> delete(String key) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bots loading state announces itself, then roster loads', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final owner = botsReviewOwner(BotsReviewGateway());
    addTearDown(owner.close);

    await tester.pumpWidget(botsReviewApp(owner));
    // First frame is the loading body: the spinner carries a name
    // (WCAG 4.1.3) instead of being silent.
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);

    await botsShown(tester, find.text('WorkBot'));
    // Refresh keeps its tooltip name; tabs are labelled segments.
    expect(find.byTooltip('Refresh'), findsWidgets);
    expect(find.bySemanticsLabel('Roster'), findsWidgets);
    handle.dispose();
  });

  testWidgets('fleet empty: navigation tiles are labelled buttons >=48dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final manager = ConnectionManager(
      await SharedPreferences.getInstance(),
      credentialStore: _MemoryCredentials(),
      nativePushSupported: false,
    );
    final fleet = GatewayFleet(manager);
    addTearDown(fleet.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
        home: FleetScope(
          fleet: fleet,
          child: const FleetScreen(serving: null, label: ''),
        ),
      ),
    );
    await tester.pump();

    final tiles = find.byType(ListTile);
    expect(tiles, findsWidgets);
    for (var i = 0; i < tiles.evaluate().length; i++) {
      final tile = tiles.at(i);
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
      final node = tester.getSemantics(tile);
      expect(node.label, isNotEmpty);
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    }
    handle.dispose();
  });

  testWidgets('bots section headers are heading buttons with count, '
      '>=48dp even without a menu, collapse still works', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      BotSectionStore.key('c-bots', 'work'): jsonEncode([
        {'id': 'sec-a', 'name': 'Clients'},
      ]),
    });
    final owner = botsReviewOwner(BotsReviewGateway());
    addTearDown(owner.close);

    await tester.pumpWidget(botsReviewApp(owner));
    await botsShown(tester, find.text('WorkBot'));
    await botsStep(tester, 4);

    // Empty named section: heading + button + expanded, count in label.
    final clients = find.byKey(const Key('bots-section-sec-a'));
    expect(clients, findsOneWidget);
    expect(tester.getSize(clients).height, greaterThanOrEqualTo(48));
    var node = tester.getSemantics(clients);
    expect(node.label, contains('Clients'));
    expect(node.label, contains('0'));
    expect(node.flagsCollection.isHeader, isTrue);
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isExpanded, Tristate.isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    // The options menu stays its own labelled action.
    expect(find.byTooltip('Clients section options'), findsOneWidget);

    // Unassigned has no menu to lend it height; it is still >=48dp and
    // its label carries the roster count (fixture: two bots).
    final unassigned = find.byKey(const Key('bots-section-unassigned'));
    expect(unassigned, findsOneWidget);
    expect(tester.getSize(unassigned).height, greaterThanOrEqualTo(48));
    node = tester.getSemantics(unassigned);
    expect(node.label, contains('Unassigned'));
    expect(node.label, contains('2'));
    expect(node.flagsCollection.isHeader, isTrue);
    expect(node.flagsCollection.isExpanded, Tristate.isTrue);

    // Collapse behaviour is unchanged: tap hides the bots, expanded
    // flips, tap again brings them back.
    await tester.tap(unassigned);
    await botsStep(tester, 3);
    expect(find.text('WorkBot'), findsNothing);
    node = tester.getSemantics(
      find.byKey(const Key('bots-section-unassigned')),
    );
    expect(node.flagsCollection.isExpanded, Tristate.isFalse);
    await tester.tap(find.byKey(const Key('bots-section-unassigned')));
    await botsStep(tester, 3);
    expect(find.text('WorkBot'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('bots roster at textScaler 2.0 narrow: no overflow, '
      'text really scales, headers stay >=48dp', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      BotSectionStore.key('c-bots', 'work'): jsonEncode([
        {'id': 'sec-a', 'name': 'Clients'},
      ]),
    });

    Future<double> pumpAt(double scale) async {
      final owner = botsReviewOwner(BotsReviewGateway());
      addTearDown(owner.close);
      await tester.pumpWidget(
        KeyedSubtree(
          key: UniqueKey(),
          child: botsReviewApp(owner, textScale: scale),
        ),
      );
      await botsShown(tester, find.text('WorkBot'));
      await botsStep(tester, 4);
      expect(tester.takeException(), isNull);
      return tester.getSize(find.text('Clients')).height;
    }

    final height1 = await pumpAt(1.0);
    final height2 = await pumpAt(2.0);
    // WCAG 1.4.4: the section title follows the system scaler instead
    // of being locked at its nominal size.
    expect(height2, greaterThan(height1 * 1.5));
    for (final key in ['bots-section-sec-a', 'bots-section-unassigned']) {
      expect(
        tester.getSize(find.byKey(Key(key))).height,
        greaterThanOrEqualTo(48),
        reason: key,
      );
    }
    handle.dispose();
  });

  testWidgets('fleet empty at textScaler 2.0 narrow: tiles stay '
      'labelled buttons >=48dp without overflow', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final manager = ConnectionManager(
      await SharedPreferences.getInstance(),
      credentialStore: _MemoryCredentials(),
      nativePushSupported: false,
    );
    final fleet = GatewayFleet(manager);
    addTearDown(fleet.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2.0)),
          child: child!,
        ),
        home: FleetScope(
          fleet: fleet,
          child: const FleetScreen(serving: null, label: ''),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    final tiles = find.byType(ListTile);
    expect(tiles, findsWidgets);
    for (var i = 0; i < tiles.evaluate().length; i++) {
      final tile = tiles.at(i);
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
      expect(tester.getSemantics(tile).label, isNotEmpty);
    }
    handle.dispose();
  });
}
