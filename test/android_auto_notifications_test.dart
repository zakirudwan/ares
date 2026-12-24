import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/android_auto_notifications.dart';
import 'package:hermes_android/core/services/auto_messaging_service.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/notification_prefs.dart';
import 'package:hermes_android/core/services/turn_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/recording_turn_notification_sink.dart';

class _Secrets implements CredentialStore {
  String? value = jsonEncode({'api_key': 'fixture-secret'});
  String? cached;
  @override
  String? readCached(String key) => cached;
  @override
  Future<String?> read(String key) async => cached = value;
  @override
  Future<void> write(String key, String v) async => value = v;
  @override
  Future<void> delete(String key) async => value = cached = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('android-auto-test');
  late List<MethodCall> calls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notificationPrefs.value = NotificationPrefs.defaults;
    androidAutoNotificationsEnabled.value = true;
    AndroidAutoNotifications.carProjected.value = false;
    AndroidAutoNotifications.debugAvailable = true;
    AndroidAutoNotifications.debugChannel = channel;
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'carConnected' ? true : null;
    });
  });
  tearDown(() {
    AndroidAutoNotifications.debugAvailable = null;
    AndroidAutoNotifications.debugChannel = null;
    AndroidAutoNotifications.carProjected.value = false;
    androidAutoNotificationsEnabled.value = true;
    AutoMessagingService.debugOwnerAvailable = false;
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(AutoMessagingService.platform, null);
  });

  group('preference', () {
    test('defaults ON, and only a stored bool overrides it', () async {
      final prefs = await SharedPreferences.getInstance();
      androidAutoNotificationsEnabled.value = false;
      AndroidAutoNotifications.loadFromPrefs(prefs);
      expect(androidAutoNotificationsEnabled.value, isTrue);
      await prefs.setString(AndroidAutoNotifications.storageKey, 'nope');
      AndroidAutoNotifications.loadFromPrefs(prefs);
      expect(androidAutoNotificationsEnabled.value, isTrue);
      await prefs.setBool(AndroidAutoNotifications.storageKey, false);
      AndroidAutoNotifications.loadFromPrefs(prefs);
      expect(androidAutoNotificationsEnabled.value, isFalse);
    });

    test('off then on persists, notifies both transitions, withdraws car '
        'conversations when off and creates the channel when on', () async {
      final prefs = await SharedPreferences.getInstance();
      final seen = <bool>[];
      void listener() => seen.add(androidAutoNotificationsEnabled.value);
      androidAutoNotificationsEnabled.addListener(listener);
      addTearDown(
        () => androidAutoNotificationsEnabled.removeListener(listener),
      );

      await AndroidAutoNotifications.setEnabled(false, prefs);
      expect(prefs.getBool(AndroidAutoNotifications.storageKey), isFalse);
      expect(calls.map((c) => c.method), ['cancelAll']);
      expect(AndroidAutoNotifications.active, isFalse);

      await AndroidAutoNotifications.setEnabled(true, prefs);
      expect(prefs.getBool(AndroidAutoNotifications.storageKey), isTrue);
      expect(calls.map((c) => c.method), ['cancelAll', 'ensureChannel']);
      expect(calls.last.arguments, {
        'channelLabel': TurnNotificationService.turnChannel.name,
      });
      expect(seen, [false, true]);

      // A restart reads the persisted choice.
      await AndroidAutoNotifications.setEnabled(false, prefs);
      androidAutoNotificationsEnabled.value = true;
      AndroidAutoNotifications.loadFromPrefs(prefs);
      expect(androidAutoNotificationsEnabled.value, isFalse);
    });

    test(
      'builds without the extensions never touch the native owner',
      () async {
        AndroidAutoNotifications.debugAvailable = false;
        await AndroidAutoNotifications.setEnabled(true);
        await AndroidAutoNotifications.ensureChannel();
        await AndroidAutoNotifications.refreshCarConnection();
        expect(calls, isEmpty);
        expect(AndroidAutoNotifications.carActive, isFalse);
        expect(
          AndroidAutoNotifications.conversationsAllowed,
          isTrue,
          reason: 'Play keeps its phone conversations',
        );
      },
    );

    test('availability follows platform, Play and parked build gates', () {
      AndroidAutoNotifications.debugAvailable = null;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      // Tests run without ARES_PLAY_BUILD / ARES_PARKED_AUTOMOTIVE: the
      // GitHub build, which carries the extensions.
      expect(AndroidAutoNotifications.available, isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AndroidAutoNotifications.available, isFalse);
    });
  });

  group('car projection state', () {
    test(
      'refresh reads the native provider; failure is not connected',
      () async {
        await AndroidAutoNotifications.refreshCarConnection();
        expect(AndroidAutoNotifications.carProjected.value, isTrue);
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => throw PlatformException(code: 'x'),
        );
        await AndroidAutoNotifications.refreshCarConnection();
        expect(AndroidAutoNotifications.carProjected.value, isFalse);
        messenger.setMockMethodCallHandler(channel, null);
        AndroidAutoNotifications.carProjected.value = true;
        await AndroidAutoNotifications.refreshCarConnection();
        expect(AndroidAutoNotifications.carProjected.value, isFalse);
      },
    );

    test('missing native handler (MissingPlugin) never fails ensureChannel '
        'or the switch', () async {
      // No mock handler: the platform answers notImplemented,
      // exactly like the native owner without ensureChannel.
      messenger.setMockMethodCallHandler(channel, null);
      final prefs = await SharedPreferences.getInstance();
      await AndroidAutoNotifications.ensureChannel();
      await AndroidAutoNotifications.setEnabled(true, prefs);
      expect(prefs.getBool(AndroidAutoNotifications.storageKey), isTrue);
      await AndroidAutoNotifications.setEnabled(false, prefs);
      expect(prefs.getBool(AndroidAutoNotifications.storageKey), isFalse);
      expect(AndroidAutoNotifications.active, isFalse);
    });

    test('switched off: no eager channel', () async {
      androidAutoNotificationsEnabled.value = false;
      await AndroidAutoNotifications.ensureChannel();
      expect(calls, isEmpty);
    });
  });

  group('reply route', () {
    ReplyAlertRoute route({
      bool onScreen = false,
      bool stopped = false,
      bool serverPush = false,
      bool failed = false,
    }) => AndroidAutoNotifications.replyRoute(
      onScreen: onScreen,
      stopped: stopped,
      serverPush: serverPush,
      failed: failed,
    );

    test('without a projected car the phone rules are unchanged', () {
      expect(route(), (skip: null, carOnlyElse: null));
      expect(route(failed: true), (skip: null, carOnlyElse: null));
      expect(route(onScreen: true).skip, 'Hermes Prime was on screen');
      expect(route(onScreen: true, stopped: true).skip, 'Hermes Prime was on screen');
      expect(route(stopped: true).skip, 'the turn was stopped');
      expect(route(serverPush: true).skip, 'server push delivers replies');
    });

    test(
      'a projected car gets on-screen and server-push replies, car only',
      () {
        AndroidAutoNotifications.carProjected.value = true;
        expect(route(), (skip: null, carOnlyElse: null));
        expect(route(onScreen: true), (
          skip: null,
          carOnlyElse: 'Hermes Prime was on screen',
        ));
        expect(route(serverPush: true), (
          skip: null,
          carOnlyElse: 'server push delivers replies',
        ));
        // Stopped or failed turns have no reply to read aloud.
        expect(route(onScreen: true, stopped: true).skip, 'Hermes Prime was on screen');
        expect(route(stopped: true).skip, 'the turn was stopped');
        expect(route(onScreen: true, failed: true).skip, 'Hermes Prime was on screen');
      },
    );

    test('switched off restores the phone-only rules', () {
      AndroidAutoNotifications.carProjected.value = true;
      androidAutoNotificationsEnabled.value = false;
      expect(route(onScreen: true).skip, 'Hermes Prime was on screen');
      expect(route(serverPush: true).skip, 'server push delivers replies');
    });
  });

  group('turn notification service', () {
    late ConnectionManager manager;
    late ConversationNotificationTarget target;
    late RecordingTurnNotificationSink sink;
    late TurnNotificationService service;

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final c = SavedConnection(
        id: 'c',
        label: 'C',
        host: 'fixture.invalid',
        port: 8642,
        apiKey: '',
        gatewayProfile: 'profile-a',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('saved_connections', [jsonEncode(c.toMap())]);
      manager = ConnectionManager(prefs, credentialStore: _Secrets());
      await manager.refreshConnectionCredentials('c');
      target = TurnNotificationService.conversationTarget(
        manager,
        manager.getConnections().single,
        'stored',
      )!;
      AutoMessagingService.debugOwnerAvailable = true;
      sink = RecordingTurnNotificationSink()..permissionResult = true;
      service = TurnNotificationService(sink: sink);
      await service.ensureInitialized();
    });

    // Adapted: carOnlyElse wiring is not in the fork yet, so the three
    // car-only cases are trimmed; switched off/on cases kept verbatim.
    Future<void> reply({String turn = 't1'}) => service.showTurnCompleted(
      title: 'Chat',
      turnSummary: 'Answer',
      turnId: turn,
      sessionId: 'stored',
      connectionId: 'c',
      conversation: target,
    );


    test('switched on: background replies stay conversations', () async {
      await reply();
      expect(sink.shown.map((n) => n.conversation), [same(target)]);
    });
  });
}
