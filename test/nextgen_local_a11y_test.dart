// Accessibility coverage for the Local Hermes screen and the shared
// NextGen widgets it uses (spec: docs/hermes-local-runtime-a11y.md).
// WCAG: status/error live regions (4.1.3), header structure (1.3.1),
// button name/role (4.1.2), >=48dp tappable pill (2.5.5).
import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/l10n/l10n.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/local_runtime_platform.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/local_runtime_screen.dart';
import 'package:hermes_android/nextgen/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class _Platform implements LocalRuntimePlatform {
  _Platform(this.status);
  final LocalRuntimeStatus status;
  final events = StreamController<LocalRuntimeStatus>.broadcast();

  @override
  Future<LocalRuntimeCapabilities> getCapabilities() async =>
      const LocalRuntimeCapabilities(
        supported: true,
        buildEnabled: true,
        storageSufficient: true,
        memorySufficient: true,
        runtimeForkShort: 'abc12345',
        runtimeForkBranch: 'feat/ares-mobile-full',
      );
  @override
  Future<LocalRuntimeStatus> getStatus() async => status;
  @override
  Stream<LocalRuntimeStatus> statusStream() => events.stream;
  @override
  Future<Map<String, Object?>> selectModel({String? modelId}) async => const {
    'ok': false,
  };
  @override
  Future<Map<String, Object?>> startDownload({String? modelId}) async => const {
    'ok': false,
  };
  @override
  Future<LocalRuntimeStatus> pauseDownload() async => status;
  @override
  Future<LocalRuntimeStatus> cancelDownload() async => status;
  @override
  Future<bool> deleteModel({String? modelId}) async => false;
  @override
  Future<LocalRuntimeStartResult> startRuntime({String? modelId}) async =>
      const LocalRuntimeStartResult(ok: false, errorMessage: 'nope');
  @override
  Future<void> stopRuntime() async {}
}

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('section label is a header with original-case label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const NgSectionLabel('Runtime & provenance')));
    final node = tester.getSemantics(
      find.bySemanticsLabel('Runtime & provenance'),
    );
    expect(node.flagsCollection.isHeader, isTrue);
    handle.dispose();
  });

  testWidgets('tappable pill is a labelled button, >=48dp, tap works', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: NgPill(
            'On device',
            icon: Icons.phone_android_rounded,
            onTap: () => taps++,
          ),
        ),
      ),
    );
    final pill = find.bySemanticsLabel('On device');
    expect(pill, findsOneWidget);
    final node = tester.getSemantics(pill);
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      tester.getSize(find.byType(NgPill)).height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(find.byType(NgPill));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('display pill is not a button and stays compact', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const Center(child: NgPill('Stopped', icon: Icons.stop_rounded))),
    );
    final node = tester.getSemantics(find.bySemanticsLabel('Stopped'));
    expect(node.flagsCollection.isButton, isFalse);
    expect(tester.getSize(find.byType(NgPill)).height, lessThan(48));
    handle.dispose();
  });

  testWidgets('busy primary button keeps its name', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        const NgPrimaryButton(
          label: 'Use this device',
          busy: true,
          onPressed: null,
        ),
      ),
    );
    expect(find.bySemanticsLabel('Use this device'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('local screen: status and error are live regions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final manager = ConnectionManager(
      await SharedPreferences.getInstance(),
      credentialStore: _MemoryCredentials(),
      nativePushSupported: false,
    );
    final ctrl = LocalRuntimeController(
      platform: _Platform(
        const LocalRuntimeStatus(
          supported: true,
          runtimeState: 'stopped',
          modelInstalled: true,
          downloadState: 'ready',
          runtimeErrorMessage: 'Runtime exploded politely',
        ),
      ),
    );
    await tester.pumpWidget(
      _app(
        NgLocalRuntimeScreen(
          connManager: manager,
          controller: ctrl,
          onConnected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final status = tester.getSemantics(
      find.byKey(const ValueKey('ng-local-status-semantics')),
    );
    expect(status.label, contains('Stopped'));
    expect(status.flagsCollection.isLiveRegion, isTrue);

    // Section headers exist with original-case labels.
    final header = tester.getSemantics(
      find.bySemanticsLabel('Runtime & provenance'),
    );
    expect(header.flagsCollection.isHeader, isTrue);

    // _kv label+value merged into one node.
    expect(
      find.bySemanticsLabel(RegExp(r'Hermes fork[\s\S]*abc12345')),
      findsOneWidget,
    );

    final errorFinder = find.bySemanticsLabel('Runtime exploded politely');
    await tester.scrollUntilVisible(
      errorFinder,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    final error = tester.getSemantics(errorFinder);
    expect(error.flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });
}
