// Integrate10 dormant leaves (Ares v5.5.2): read-aloud segment
// caption and push-previews settings, plus the notification-prefs
// fields they need. Space loading bar carries its upstream test
// verbatim in space_loading_bar_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connector_push.dart';
import 'package:hermes_android/core/services/mobile_push_service.dart';
import 'package:hermes_android/core/services/notification_prefs.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/read_aloud.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/push_previews_settings.dart';
import 'package:hermes_android/nextgen/ui/read_aloud_segment_caption.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Connector extends ConnectorPush {
  _Connector({bool paired = false}) : super.forTest() {
    state.value = ConnectorPushState(
      paired: paired,
      connectionId: paired ? 'conn-1' : null,
    );
  }
  int cancels = 0;
  @override
  Future<void> cancelVisible() async => cancels++;
}

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notificationPrefs.value = NotificationPrefs.defaults;
  });
  tearDown(() => notificationPrefs.value = NotificationPrefs.defaults);

  group('plainSegmentText', () {
    test('drops heading, bullet, emphasis and code markers', () {
      expect(
        plainSegmentText('## Title\n- **bold** and `code`\n1. next'),
        'Title\nbold and code\nnext',
      );
      expect(plainSegmentText('plain'), 'plain');
      expect(plainSegmentText('  \n '), '');
    });
  });

  testWidgets('caption stays hidden for a single-segment read', (tester) async {
    final readAloud = NgReadAloud();
    addTearDown(readAloud.dispose);
    await tester.pumpWidget(
      _app(NgReadAloudSegmentCaption(readAloud: readAloud, itemKey: 'a')),
    );
    expect(
      find.byKey(NgReadAloudSegmentCaption.captionKey),
      findsNothing,
      reason: 'no segment is playing in this fork yet (dormant)',
    );
  });

  group('push previews prefs', () {
    test('upstream defaults and json round trip', () {
      const defaults = NotificationPrefs.defaults;
      expect(defaults.pushPreviews, isTrue);
      expect(defaults.pushPreviewsLockScreen, isFalse);
      expect(defaults.pushLockScreen, isFalse);
      expect(defaults.toJson().containsKey('pushPreviews'), isFalse);
      final off = defaults.copyWith(
        pushPreviews: false,
        pushPreviewsLockScreen: true,
      );
      expect(off.pushLockScreen, isFalse, reason: 'previews gate lock');
      final restored = NotificationPrefs.fromJson(off.toJson());
      expect(restored.pushPreviews, isFalse);
      expect(restored.pushPreviewsLockScreen, isTrue);
      final on = defaults.copyWith(pushPreviewsLockScreen: true);
      expect(on.pushLockScreen, isTrue);
      expect(NotificationPrefs.fromJson(on.toJson()).pushLockScreen, isTrue);
      // Absent keys keep upstream defaults; non-bool is ignored.
      expect(NotificationPrefs.fromJson({}).pushPreviews, isTrue);
      expect(
        NotificationPrefs.fromJson({'pushPreviews': 'no'}).pushPreviews,
        isTrue,
      );
    });
  });

  group('NgPushPreviewSettings', () {
    testWidgets('unsupported: unavailable note, turning off cancels', (
      tester,
    ) async {
      final connector = _Connector();
      await tester.pumpWidget(
        _app(
          NgPushPreviewSettings(
            connectionId: 'conn-1',
            connector: connector,
            companion: MobilePushService(supported: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Show message previews in notifications'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ng-push-previews-unavailable')),
        findsOneWidget,
      );
      final previews = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('ng-push-previews')),
      );
      expect(previews.value, isTrue, reason: 'upstream default on');
      expect(previews.onChanged, isNotNull, reason: 'off always works');
      final lock = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('ng-push-previews-lock')),
      );
      expect(lock.value, isFalse);
      expect(lock.onChanged, isNull, reason: 'needs previews+support');
      await tester.tap(find.byKey(const ValueKey('ng-push-previews')));
      await tester.pumpAndSettle();
      expect(notificationPrefs.value.pushPreviews, isFalse);
      expect(connector.cancels, 1, reason: 'visible text taken down');
      expect(
        find.textContaining('only say there is new activity'),
        findsOneWidget,
      );
    });

    testWidgets('supported: on-hint, lock switch enables', (tester) async {
      final connector = _Connector(paired: true);
      await tester.pumpWidget(
        _app(
          NgPushPreviewSettings(
            connectionId: 'conn-1',
            connector: connector,
            companion: MobilePushService(supported: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ng-push-previews-unavailable')),
        findsNothing,
      );
      expect(find.textContaining('up to 240 characters'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-push-previews-lock')));
      await tester.pumpAndSettle();
      expect(notificationPrefs.value.pushPreviewsLockScreen, isTrue);
      expect(notificationPrefs.value.pushLockScreen, isTrue);
      expect(connector.cancels, 0, reason: 'turning on cancels nothing');
      expect(
        ngPushPreviewTerms(
          AppLocalizations.of(
            tester.element(find.byType(NgPushPreviewSettings)),
          )!,
        ),
        contains('lock screen'),
      );
    });
  });
}
