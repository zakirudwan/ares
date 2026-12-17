// Accessibility coverage for Bots + Fleet (spec:
// docs/hermes-bots-fleet-a11y.md). WCAG: status messages (4.1.3),
// name/role/value (4.1.2), touch targets >=48dp (2.5.5).
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/screens/fleet_screen.dart';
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
}
