// Tests for the dormant tailnet setup form adopted from Ares v5.5.2
// (124 upstream lines, presentational only). No caller wires it yet, so
// these tests pin the form in isolation plus a source scan proving the
// dormant boundary: no tailnet runtime/probe/http/clipboard/log sink and
// no production caller.
//
// Honest a11y debt pinned here, NOT claimed complete: while busy the
// fields sit under Semantics(enabled: false) + AbsorbPointer, but keyboard
// focus can still enter an NgField until P1 adds NgField.enabled to
// widgets.dart and wiring passes `enabled: !busy`.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart'
    show NextGenLook;
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/tailnet_setup_form.dart';
import 'package:hermes_android/nextgen/ui/widgets.dart' show NgPrimaryButton;

class _Harness {
  final authKey = TextEditingController();
  final controlUrl = TextEditingController();
  final hostname = TextEditingController();
  final ephemeralValues = <bool>[];
  var connects = 0;
  var cancels = 0;

  void dispose() {
    authKey.dispose();
    controlUrl.dispose();
    hostname.dispose();
  }
}

Future<_Harness> _pump(
  WidgetTester tester, {
  bool available = true,
  bool busy = false,
  bool ephemeral = false,
  String? error,
  Locale locale = const Locale('en'),
  Size size = const Size(420, 1000),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final h = _Harness();
  addTearDown(h.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: nextGenTheme(Brightness.dark, NextGenLook()),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: NgTailnetSetupForm(
            available: available,
            authKey: h.authKey,
            controlUrl: h.controlUrl,
            hostname: h.hostname,
            ephemeral: ephemeral,
            onEphemeral: h.ephemeralValues.add,
            busy: busy,
            onConnect: () => h.connects++,
            onCancel: () => h.cancels++,
            error: error,
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  return h;
}

Finder _liveRegionAncestorOf(Finder inner) => find.ancestor(
  of: inner,
  matching: find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.liveRegion == true,
  ),
);

void main() {
  testWidgets('unavailable: guidance only, no fields/connect, cancel works', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final h = await _pump(tester, available: false);
    expect(find.text('Embedded Tailscale'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.text('Embedded Tailscale'))
          .flagsCollection
          .isHeader,
      isTrue,
    );
    expect(
      find.textContaining('Native Tailscale support is not present'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('tailnet-setup-auth-key')), findsNothing);
    expect(find.byKey(const Key('tailnet-setup-control-url')), findsNothing);
    expect(find.byKey(const Key('tailnet-setup-hostname')), findsNothing);
    expect(find.byKey(const Key('tailnet-setup-connect')), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    await tester.tap(find.byKey(const Key('tailnet-setup-cancel')));
    expect(h.cancels, 1);
    expect(h.connects, 0);
    semantics.dispose();
  });

  testWidgets('available: obscure auth key, typing fires zero callbacks', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(find.textContaining('tagged, reusable auth key'), findsOneWidget);
    final authField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('tailnet-setup-auth-key')),
        matching: find.byType(TextField),
      ),
    );
    expect(authField.obscureText, isTrue);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('tailnet-setup-auth-key')),
        matching: find.byType(TextField),
      ),
      'tskey-fake-not-a-secret',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('tailnet-setup-control-url')),
        matching: find.byType(TextField),
      ),
      'https://control.example.invalid',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('tailnet-setup-hostname')),
        matching: find.byType(TextField),
      ),
      'hermes-test',
    );
    await tester.pump();
    expect(h.authKey.text, 'tskey-fake-not-a-secret');
    expect(h.connects, 0);
    expect(h.cancels, 0);
    expect(h.ephemeralValues, isEmpty);
    // Explicit actions still fire exactly once each.
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    expect(h.ephemeralValues, [true]);
    await tester.tap(find.byKey(const Key('tailnet-setup-connect')));
    expect(h.connects, 1);
  });

  testWidgets('busy: connect+switch disabled, cancel enabled, live region, '
      'fields announced disabled (keyboard-focus debt documented)', (
    tester,
  ) async {
    final h = await _pump(tester, busy: true);
    final connect = tester.widget<NgPrimaryButton>(
      find.byKey(const Key('tailnet-setup-connect')),
    );
    expect(connect.onPressed, isNull);
    expect(connect.busy, isTrue);
    final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(tile.onChanged, isNull);
    // Semantics(enabled: false) wraps the field column while busy.
    expect(
      find.ancestor(
        of: find.byKey(const Key('tailnet-setup-auth-key')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.enabled == false,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('tailnet-setup-auth-key')),
        matching: find.byWidgetPredicate(
          (w) => w is AbsorbPointer && w.absorbing,
        ),
      ),
      findsOneWidget,
    );
    // Busy status is a live region.
    expect(_liveRegionAncestorOf(find.text('Connecting…')), findsWidgets);
    // Tapping disabled controls fires nothing; cancel stays enabled.
    await tester.tap(
      find.byKey(const Key('tailnet-setup-connect')),
      warnIfMissed: false,
    );
    await tester.tap(find.byType(SwitchListTile), warnIfMissed: false);
    await tester.pump();
    expect(h.connects, 0);
    expect(h.ephemeralValues, isEmpty);
    final cancel = tester.widget<TextButton>(
      find.byKey(const Key('tailnet-setup-cancel')),
    );
    expect(cancel.onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('tailnet-setup-cancel')));
    expect(h.cancels, 1);
  });

  testWidgets('error is a live region under a header title', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, error: 'Localized failure marker');
    expect(find.byKey(const Key('tailnet-setup-error')), findsOneWidget);
    expect(
      _liveRegionAncestorOf(find.byKey(const Key('tailnet-setup-error'))),
      findsOneWidget,
    );
    expect(
      tester
          .getSemantics(find.text('Embedded Tailscale'))
          .flagsCollection
          .isHeader,
      isTrue,
    );
    semantics.dispose();
  });

  testWidgets('cancel target is at least 48dp tall, also while busy', (
    tester,
  ) async {
    await _pump(tester, busy: true);
    final size = tester.getSize(find.byKey(const Key('tailnet-setup-cancel')));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(size.width, greaterThanOrEqualTo(48));
    // Pin the explicit minimumSize too: Material's padded tap target
    // would otherwise mask a shrunken minimumSize in the size check.
    final cancel = tester.widget<TextButton>(
      find.byKey(const Key('tailnet-setup-cancel')),
    );
    final minimum = cancel.style?.minimumSize?.resolve(<WidgetState>{});
    expect(minimum, isNotNull);
    expect(minimum!.height, greaterThanOrEqualTo(48));
    expect(minimum.width, greaterThanOrEqualTo(48));
  });

  testWidgets('RTL locale, textScale 2, 320dp wide: no overflow exception', (
    tester,
  ) async {
    await _pump(
      tester,
      locale: const Locale('ar'),
      size: const Size(320, 1000),
      textScale: 2.0,
      error: 'x',
    );
    expect(
      Directionality.of(
        tester.element(find.byKey(const Key('tailnet-setup-cancel'))),
      ),
      TextDirection.rtl,
    );
    expect(find.byKey(const Key('tailnet-setup-auth-key')), findsOneWidget);
    expect(find.byKey(const Key('tailnet-setup-connect')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('source scan: dormant header + honest NgField.enabled debt', () {
    final src = File(
      'lib/nextgen/ui/tailnet_setup_form.dart',
    ).readAsStringSync();
    expect(src, contains('DORMANT'));
    expect(src, contains('NO caller constructs NgTailnetSetupForm'));
    expect(src, contains('NgField.enabled'));
    expect(src, contains('keyboard'));
    expect(src, contains('do not claim busy field disabling is finished'));
  });

  test('source scan: no sink imports/calls and no production caller', () {
    final src = File(
      'lib/nextgen/ui/tailnet_setup_form.dart',
    ).readAsStringSync();
    for (final banned in [
      'tailnet_runtime',
      'tailnet_node',
      'tailnet_native',
      'tailnet_transport',
      'tailnet_settings',
      'package:http',
      'Clipboard',
      'print(',
      'debugPrint',
      'probe',
    ]) {
      expect(src, isNot(contains(banned)), reason: 'banned sink: $banned');
    }
    final callers = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('tailnet_setup_form.dart')) continue;
      final text = entity.readAsStringSync();
      if (text.contains('NgTailnetSetupForm') ||
          text.contains('tailnet_setup_form')) {
        callers.add(entity.path);
      }
    }
    expect(callers, isEmpty, reason: 'dormant form must have zero callers');
  });
}
