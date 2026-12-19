// Live gateway change-event watchers and session lifecycle events.
//
// Wire shapes pinned to Hermes Agent v1.0.0:
// - `hermes-agent/tui_gateway/contracts/events.py:576-622`
//   (`session.resume_progress`, `session.reclaimed`, `approval.cancelled`)
// - `hermes-agent/tui_gateway/contracts/events.py:930-965`
//   (`cron.changed`, `platforms.changed`, `projects.changed`,
//    `pairing.changed`, `skills.changed`, `groups.changed`)
// - `hermes-agent/tui_gateway/contracts/display.py:174-187`
//   (`display.status`, `display.lease`)
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/hermes_sign_in.dart';
import 'package:hermes_android/core/services/live_change_refresher.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/slash_catalog.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:hermes_android/nextgen/ui/scheduled_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/strict_authority_server.dart';

Widget _scope({
  required NextGenGateway gateway,
  required ConnectionManager connManager,
  required Widget child,
}) => NgScope(
  connManager: connManager,
  gateway: gateway,
  connections: [gateway.connection],
  switchTo: (_) async {},
  addGateway: () async {},
  signOut: (_) async {},
  reload: () async {},
  signInAgain: () async {},
  child: child,
);

SavedConnection _conn({String id = 'live-ev', String? profile}) =>
    SavedConnection(
      id: id,
      label: 'Live events test',
      host: '127.0.0.1',
      port: 8765,
      dashboardPortOverride: 8765,
      apiKey: 'test-key',
      desktopGatewayUrl: 'http://127.0.0.1:8765',
      singleLogin: true,
      signInMethod: 'token',
      deploymentToken: 'tok',
      gatewayProfile: profile,
    );

class _FakeEventGateway extends NextGenGateway {
  _FakeEventGateway(
    super.connection, {
    super.dashboard,
    required this.onCall,
    Map<String, dynamic>? ready,
  }) {
    readyFrame =
        ready ??
        const {
          'params': {
            'type': 'gateway.ready',
            'payload': {'session_authority': true, 'change_events': true},
          },
        };
  }

  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )
  onCall;
  final List<(String, Map<String, dynamic>)> calls = [];

  @override
  NgConnectionState get state =>
      const NgConnectionState(NgConnectionPhase.connected);

  @override
  Future<WsClient> connected({
    Duration timeout = const Duration(seconds: 20),
  }) async => WsClient('http://127.0.0.1:8765');

  @override
  Future<Map<String, dynamic>> call(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    calls.add((method, Map<String, dynamic>.from(params)));
    return onCall(method, params);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      NextGenPreferences.wheelModelPickerKey: false,
    });
    NextGenLook.instance
      ..themeMode = ThemeMode.dark
      ..accent = NgAccent.blue
      ..pureBlack = false
      ..glow = true;
  });

  group('LiveChangeRefresher & payload matchers', () {
    test(
      'debounces bursts, keeps one read in flight, and runs one trailing read',
      () async {
        var started = 0;
        var active = 0;
        var maxActive = 0;
        final gate1 = Completer<void>();
        final gate2 = Completer<void>();

        final refresher = LiveChangeRefresher(
          debounce: const Duration(milliseconds: 20),
          refresh: () async {
            final n = ++started;
            active++;
            if (active > maxActive) maxActive = active;
            try {
              if (n == 1) {
                await gate1.future;
              } else {
                await gate2.future;
              }
            } finally {
              active--;
            }
          },
        );
        addTearDown(refresher.dispose);

        // Burst of 5 notifications collapses into 1 read.
        for (var i = 0; i < 5; i++) {
          refresher.notify();
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(started, 1);
        expect(maxActive, 1);

        // Notifications arriving mid-flight schedule one trailing read.
        refresher.notify();
        refresher.notify();
        expect(started, 1);

        gate1.complete();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(started, 2);
        expect(maxActive, 1);

        gate2.complete();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(started, 2);
      },
    );

    test('skips refresh while hidden and deduplicates broadcast_id', () async {
      var visible = false;
      var reads = 0;
      final refresher = LiveChangeRefresher(
        debounce: const Duration(milliseconds: 10),
        isVisible: () => visible,
        refresh: () async {
          reads++;
        },
      );
      addTearDown(refresher.dispose);

      refresher.notify();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(reads, 0);

      visible = true;
      refresher.notify();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(reads, 1);

      final deduper = BroadcastIdDeduper(maxEntries: 2);
      expect(deduper.accept(null), isTrue);
      expect(deduper.accept(''), isTrue);
      expect(deduper.accept('ep:1'), isTrue);
      expect(deduper.accept('ep:1'), isFalse);
      expect(deduper.accept('ep:2'), isTrue);
      expect(deduper.accept('ep:3'), isTrue);
      // Oldest id evicted at maxEntries=2.
      expect(deduper.accept('ep:1'), isTrue);
    });

    test(
      'matches ProjectsChangedPayload, GroupsChangedPayload and display profile',
      () {
        // Legacy empty payload always refreshes.
        expect(matchesProjectsChanged(const {}, profile: 'work'), isTrue);
        expect(
          matchesProjectsChanged(const {
            'profiles': ['work'],
            'profile_seqs': {'work': 3},
            'full_refresh': true,
            'broadcast_id': 'e1:1',
          }, profile: 'work'),
          isTrue,
        );
        expect(
          matchesProjectsChanged(const {
            'profiles': ['coder'],
          }, profile: 'work'),
          isFalse,
        );
        expect(
          matchesProjectsChanged(const {
            'profiles': ['default'],
          }, profile: null),
          isTrue,
        );

        // GroupsChangedPayload: process-wide vs room-scoped.
        expect(matchesGroupsChanged(const {}, roomId: 'room-a'), isTrue);
        expect(
          matchesGroupsChanged(const {
            'room_ids': ['room-a', 'room-b'],
            'broadcast_id': 'e1:2',
          }, roomId: 'room-a'),
          isTrue,
        );
        expect(
          matchesGroupsChanged(const {
            'room_ids': ['room-b'],
          }, roomId: 'room-a'),
          isFalse,
        );
        // Rooms list view (null roomId) refreshes for any room change.
        expect(
          matchesGroupsChanged(const {
            'room_ids': ['room-b'],
          }, roomId: null),
          isTrue,
        );

        // DisplayStatusPayload / DisplayLeasePayload profile_key matching.
        expect(
          matchesDisplayProfile(const {
            'profile_key': 'bot-a',
          }, profileKey: 'bot-a'),
          isTrue,
        );
        expect(
          matchesDisplayProfile(const {
            'profile_key': 'bot-b',
          }, profileKey: 'bot-a'),
          isFalse,
        );
      },
    );
  });




}
