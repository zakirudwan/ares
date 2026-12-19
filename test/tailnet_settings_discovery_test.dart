import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/tailnet_native.dart';
import 'package:hermes_android/core/services/tailnet_node.dart';
import 'package:hermes_android/core/services/tailnet_runtime.dart';
import 'package:hermes_android/core/services/tailnet_settings.dart';
import 'package:hermes_android/core/widgets/tailnet_connection_card.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/ui/settings_page.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/nextgen_l10n.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/settings_fixture.dart';

// Upstream more_search_tailnet_test scopedHarness, inlined verbatim.
Widget scopedHarness({
  required SharedPreferences prefs,
  required NextGenGateway gateway,
  required Widget page,
  Locale locale = const Locale('en'),
  double scale = 1,
  GlobalKey? capture,
  ConnectionManager? manager,
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
  builder: (context, child) => NgLocalizationScope(
    child: MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: NgScope(
        connManager: manager ?? ConnectionManager(prefs),
        gateway: gateway,
        connections: [gateway.connection],
        switchTo: (_) async {},
        addGateway: () async {},
        signOut: (_) async {},
        reload: () async {},
        signInAgain: () async {},
        child: RepaintBoundary(key: capture, child: child!),
      ),
    ),
  ),
  home: page,
);

class _Store implements CredentialStore {
  final values = <String, String>{};
  int reads = 0;
  @override
  String? readCached(String key) => values[key];
  @override
  Future<String?> read(String key) async {
    reads++;
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class _Backend implements TailnetNodeBackend {
  int starts = 0;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<TailnetNativeStartResult> start({
    required String stateDirectory,
    required String authKey,
    required TailnetConnectionSettings settings,
  }) async {
    starts++;
    throw StateError('UI search must never start a node');
  }

  @override
  Future<TailnetNodeStatus> status() async =>
      const TailnetNodeStatus(state: 'stopped');
  @override
  Future<void> close() async {}
  @override
  Future<void> logout() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsFixture.platforms();
    TailnetRuntime.instance.resetForTesting();
  });
  tearDown(TailnetRuntime.instance.resetForTesting);
  for (final native in [false, true]) {
  }
}
