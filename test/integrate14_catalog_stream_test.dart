// integrate14: catalog cloud/stream wiring + double-fetch sharing.
// One reload must ask the gateway once for model/info and once for
// model/options even though two consumers (page controller + shared
// capabilities) read both answers.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:hermes_android/core/services/ws_client.dart' show StreamEvent;
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/model_capabilities.dart';
import 'package:hermes_android/nextgen/data/model_settings_controller.dart';
import 'package:hermes_android/nextgen/nextgen_l10n.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/cloud_providers_page.dart';
import 'package:hermes_android/nextgen/ui/models_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/models_page_fixture.dart';

StreamEvent catalogChanged() =>
    StreamEvent(type: 'model_catalog.changed', data: const {});

Widget app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
  builder: (context, child) => NgLocalizationScope(child: child!),
  home: home,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NextGenLook.instance
      ..themeMode = ThemeMode.dark
      ..accent = NgAccent.blue
      ..pureBlack = false
      ..glow = true;
  });

  test('coalesced catalog hint reloads info/options exactly once', () async {
    final fixture = ModelsFixture();
    final events = StreamController<StreamEvent>.broadcast();
    addTearDown(events.close);
    final controller = NgModelSettingsController(
      fixture.client,
      events: events.stream,
      catalogCoalesce: const Duration(milliseconds: 10),
    );
    addTearDown(controller.dispose);
    addTearDown(fixture.client.close);
    await controller.load();
    final infoBefore = fixture.at('/model/info').length;
    final optionsBefore = fixture.at('/model/options').length;
    for (var i = 0; i < 3; i++) {
      events.add(catalogChanged());
    }
    await Future<void>.delayed(const Duration(milliseconds: 90));
    // Shared futures: +1 each, never +2 for the two consumers.
    expect(fixture.at('/model/info').length, infoBefore + 1);
    expect(fixture.at('/model/options').length, optionsBefore + 1);
    expect(
      NgModelCapabilities.of(fixture.client).defaultModel,
      'claude-opus-4.5',
    );
  });

  test('reloadWithCapabilities shares one info/options pair', () async {
    final fixture = ModelsFixture();
    final controller = NgModelSettingsController(fixture.client);
    addTearDown(controller.dispose);
    addTearDown(fixture.client.close);
    await controller.load();
    final infoBefore = fixture.at('/model/info').length;
    final optionsBefore = fixture.at('/model/options').length;
    await controller.reloadWithCapabilities();
    expect(fixture.at('/model/info').length, infoBefore + 1);
    expect(fixture.at('/model/options').length, optionsBefore + 1);
    expect(controller.catalogFailed, isFalse);
    expect(controller.mainFailed, isFalse);
  });

  test('reload while saving: no fetch now, one pair after save', () async {
    final fixture = ModelsFixture();
    final controller = NgModelSettingsController(fixture.client);
    addTearDown(controller.dispose);
    addTearDown(fixture.client.close);
    await controller.load();
    // Hold a fallback save open: its read-back touches neither
    // model/info nor model/options, so any +1/+1 after it is the
    // drained pending reload and nothing else.
    final held = Completer<http.Response>();
    fixture.heldWrite = held;
    final saving = controller.saveFallbacks();
    await pumpEventQueue();
    expect(controller.saving, isTrue);
    final infoBefore = fixture.at('/model/info').length;
    final optionsBefore = fixture.at('/model/options').length;
    await controller.reloadWithCapabilities();
    expect(
      fixture.at('/model/info').length,
      infoBefore,
      reason: 'reload mid-save must not fetch',
    );
    expect(fixture.at('/model/options').length, optionsBefore);
    fixture.heldWrite = null;
    held.complete(http.Response('{"ok":true}', 200));
    await saving;
    expect(controller.saving, isFalse);
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(
      fixture.at('/model/info').length,
      infoBefore + 1,
      reason: 'the queued reload drains exactly once after the save',
    );
    expect(fixture.at('/model/options').length, optionsBefore + 1);
  });

  test('options error: one request, both consumers see the failure', () async {
    final fixture = ModelsFixture();
    final controller = NgModelSettingsController(fixture.client);
    addTearDown(controller.dispose);
    addTearDown(fixture.client.close);
    await controller.load();
    fixture.failOptions = true;
    final optionsBefore = fixture.at('/model/options').length;
    await controller.reloadWithCapabilities();
    expect(fixture.at('/model/options').length, optionsBefore + 1);
    expect(controller.catalogFailed, isTrue);
    expect(controller.catalog, isNull);
  });

  test('info error: one request, main fails, caps record it', () async {
    final fixture = ModelsFixture();
    final controller = NgModelSettingsController(fixture.client);
    addTearDown(controller.dispose);
    addTearDown(fixture.client.close);
    await controller.load();
    fixture.failInfo = true;
    final infoBefore = fixture.at('/model/info').length;
    await controller.reloadWithCapabilities();
    expect(fixture.at('/model/info').length, infoBefore + 1);
    expect(controller.mainFailed, isTrue);
    expect(NgModelCapabilities.of(fixture.client).error, isNotNull);
  });

  test('rebind A->B: no load, old stream dead, new stream live', () async {
    final fixture = ModelsFixture();
    final a = StreamController<StreamEvent>.broadcast();
    final b = StreamController<StreamEvent>.broadcast();
    addTearDown(a.close);
    addTearDown(b.close);
    final controller = NgModelSettingsController(
      fixture.client,
      events: a.stream,
      catalogCoalesce: const Duration(milliseconds: 10),
    );
    addTearDown(controller.dispose);
    addTearDown(fixture.client.close);
    await controller.load();
    var options = fixture.at('/model/options').length;
    controller.rebindStreams(events: b.stream);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(
      fixture.at('/model/options').length,
      options,
      reason: 'rebind itself must not reload',
    );
    a.add(catalogChanged());
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(fixture.at('/model/options').length, options);
    b.add(catalogChanged());
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(fixture.at('/model/options').length, options + 1);
    options = fixture.at('/model/options').length;
    controller.rebindStreams();
    b.add(catalogChanged());
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(
      fixture.at('/model/options').length,
      options,
      reason: 'null stream means no hints at all',
    );
  });

  test('manual load cancels the pending coalesce timer', () async {
    final fixture = ModelsFixture();
    final events = StreamController<StreamEvent>.broadcast();
    addTearDown(events.close);
    final controller = NgModelSettingsController(
      fixture.client,
      events: events.stream,
      catalogCoalesce: const Duration(milliseconds: 50),
    );
    addTearDown(controller.dispose);
    addTearDown(fixture.client.close);
    await controller.load();
    final options = fixture.at('/model/options').length;
    events.add(catalogChanged());
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await controller.load();
    expect(fixture.at('/model/options').length, options + 1);
    await Future<void>.delayed(const Duration(milliseconds: 140));
    expect(
      fixture.at('/model/options').length,
      options + 1,
      reason: 'the timer must not reload a second time',
    );
  });

  testWidgets('cloud page forwards events: emit reloads models page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fixture = ModelsFixture();
    addTearDown(fixture.client.close);
    final events = StreamController<StreamEvent>.broadcast();
    final reconnected = StreamController<void>.broadcast();
    addTearDown(events.close);
    addTearDown(reconnected.close);
    await tester.pumpWidget(
      app(
        NgCloudProvidersPage(
          connection: modelsConnection,
          client: fixture.client,
          events: events.stream,
          reconnected: reconnected.stream,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ng-cloud-default-model')));
    await tester.pumpAndSettle();
    expect(find.byType(NgModelsPage), findsOneWidget);
    final info = fixture.at('/model/info').length;
    final options = fixture.at('/model/options').length;
    events.add(catalogChanged());
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(fixture.at('/model/info').length, info + 1);
    expect(fixture.at('/model/options').length, options + 1);
  });

  testWidgets('cloud page with null streams: no hint reload', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fixture = ModelsFixture();
    addTearDown(fixture.client.close);
    await tester.pumpWidget(
      app(
        NgCloudProvidersPage(
          connection: modelsConnection,
          client: fixture.client,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ng-cloud-default-model')));
    await tester.pumpAndSettle();
    final info = fixture.at('/model/info').length;
    final options = fixture.at('/model/options').length;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(fixture.at('/model/info').length, info);
    expect(fixture.at('/model/options').length, options);
  });

  testWidgets('models page stream swap rebinds without a load', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fixture = ModelsFixture();
    addTearDown(fixture.client.close);
    final a = StreamController<StreamEvent>.broadcast();
    final b = StreamController<StreamEvent>.broadcast();
    addTearDown(a.close);
    addTearDown(b.close);
    Widget page(Stream<StreamEvent> events) => app(
      NgModelsPage(
        connection: modelsConnection,
        client: fixture.client,
        events: events,
      ),
    );
    await tester.pumpWidget(page(a.stream));
    await tester.pumpAndSettle();
    final options = fixture.at('/model/options').length;
    await tester.pumpWidget(page(b.stream));
    await tester.pumpAndSettle();
    expect(
      fixture.at('/model/options').length,
      options,
      reason: 'didUpdateWidget rebind must not reload',
    );
    a.add(catalogChanged());
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(fixture.at('/model/options').length, options);
    b.add(catalogChanged());
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(fixture.at('/model/options').length, options + 1);
  });
}
