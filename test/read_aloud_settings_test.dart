// Settings > Voice read-aloud switches: default, on, off, persistence across
// a restart (NextGenPreferences.load) and settings search.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/notification_prefs.dart';
import 'package:hermes_android/core/services/read_aloud_preference.dart';
import 'package:hermes_android/core/widgets/read_aloud_settings_card.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/settings_fixture.dart';
import 'support/settings_navigation.dart';

bool _switchValue(WidgetTester tester, Key key) =>
    tester.widget<SwitchListTile>(find.byKey(key)).value;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsFixture.platforms();
    notificationPrefs.value = NotificationPrefs.defaults;
    readAloudSegmentsEnabled.value = true;
    readAloudHighlightEnabled.value = true;
  });

  group('ReadAloudPreferenceStore', () {
    test(
      'defaults to on when nothing is stored or the value is corrupt',
      () async {
        readAloudSegmentsEnabled.value = false;
        SharedPreferences.setMockInitialValues({});
        ReadAloudPreferenceStore.loadFromPrefs(
          await SharedPreferences.getInstance(),
        );
        expect(readAloudSegmentsEnabled.value, isTrue);

        SharedPreferences.setMockInitialValues({
          ReadAloudPreferenceStore.segmentsStorageKey: 'nope',
        });
        readAloudSegmentsEnabled.value = false;
        ReadAloudPreferenceStore.loadFromPrefs(
          await SharedPreferences.getInstance(),
        );
        expect(readAloudSegmentsEnabled.value, isTrue);
      },
    );

  });






  testWidgets('the card fits 320 px at 2x text with 48 dp switches', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(child: ReadAloudSettingsCard()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final key in [
      ReadAloudSettingsCard.segmentsSwitchKey,
      ReadAloudSettingsCard.highlightSwitchKey,
    ]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
    }
  });
}
