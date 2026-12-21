// Integrate15 canary room recovery: flag OFF = old behaviour (zero
// subscriptions/timers), flag ON = reconnect/groups.changed/poll
// hint + coalesce + snapshot re-read with singleflight trailing,
// silent-error preservation and one live-region announcement per
// reconnect recovery.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/screens/bots_screen.dart';
import 'package:hermes_android/core/services/room_recovery_canary.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bots_review_fixture.dart';

void main() {
  late BotsReviewGateway gateway;
  late StreamController<StreamEvent> events;
  late StreamController<void> reconnected;

  int stateCalls() => gateway.named('groups.state').length;

  setUp(() {
    gateway = BotsReviewGateway();
    events = StreamController<StreamEvent>.broadcast();
    reconnected = StreamController<void>.broadcast();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    roomRecoveryCanaryEnabled.value = false;
    await events.close();
    await reconnected.close();
  });

  Future<void> openRoom(WidgetTester tester, {required bool canary}) async {
    roomRecoveryCanaryEnabled.value = canary;
    final owner = botsReviewOwner(gateway);
    addTearDown(owner.close);
    await tester.pumpWidget(
      botsRoomApp(
        owner,
        events: events.stream,
        reconnected: reconnected.stream,
      ),
    );
    await botsShown(tester, find.textContaining('revision 3'));
    await botsStep(tester);
  }

  void groupsChanged(String broadcastId, List<String> roomIds) {
    events.add(
      StreamEvent(
        type: 'groups.changed',
        data: {'broadcast_id': broadcastId, 'room_ids': roomIds},
      ),
    );
  }

  group('flag store', () {
    test('literal key, default OFF, load matrix is fail-soft OFF', () async {
      expect(
        RoomRecoveryCanaryStore.storageKey,
        'hermes_room_recovery_canary_enabled',
      );
      expect(roomRecoveryCanaryEnabled.value, isFalse);
      expect(roomLiveRefreshPollInterval, const Duration(seconds: 15));

      SharedPreferences.setMockInitialValues({
        'hermes_room_recovery_canary_enabled': true,
      });
      await RoomRecoveryCanaryStore.load();
      expect(roomRecoveryCanaryEnabled.value, isTrue);

      SharedPreferences.setMockInitialValues({});
      await RoomRecoveryCanaryStore.load();
      expect(roomRecoveryCanaryEnabled.value, isFalse);

      // Non-bool stored value reads as OFF, never throws.
      SharedPreferences.setMockInitialValues({
        'hermes_room_recovery_canary_enabled': 'yes',
      });
      await RoomRecoveryCanaryStore.load();
      expect(roomRecoveryCanaryEnabled.value, isFalse);

      await RoomRecoveryCanaryStore.setEnabled(true);
      expect(roomRecoveryCanaryEnabled.value, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('hermes_room_recovery_canary_enabled'), isTrue);
    });
  });

  testWidgets('canary OFF: reconnect/groups/poll cause zero refreshes', (
    tester,
  ) async {
    await openRoom(tester, canary: false);
    expect(stateCalls(), 1);
    reconnected.add(null);
    groupsChanged('b-off', ['room-ops']);
    await tester.pump(const Duration(seconds: 20));
    await botsStep(tester);
    expect(stateCalls(), 1);
  });

  testWidgets('reconnect refreshes once and shows the new revision', (
    tester,
  ) async {
    await openRoom(tester, canary: true);
    gateway.roomRevision = 7;
    reconnected.add(null);
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(find.textContaining('revision 7'), findsWidgets);
  });

  testWidgets('groups.changed: match refreshes, other room and duplicate '
      'do not, burst coalesces', (tester) async {
    await openRoom(tester, canary: true);
    groupsChanged('b1', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);

    groupsChanged('b2', ['other-room']);
    await botsStep(tester);
    expect(stateCalls(), 2);

    // Same broadcast_id again: deduped.
    groupsChanged('b1', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);

    for (var i = 0; i < 5; i++) {
      groupsChanged('burst-$i', ['room-ops']);
    }
    await botsStep(tester);
    expect(stateCalls(), 3);
  });

  testWidgets('poll refreshes at 15 s, not before', (tester) async {
    await openRoom(tester, canary: true);
    expect(stateCalls(), 1);
    await tester.pump(const Duration(seconds: 10));
    await botsStep(tester);
    expect(stateCalls(), 1);
    await tester.pump(const Duration(seconds: 6));
    await botsStep(tester);
    expect(stateCalls(), 2);
  });

  testWidgets('singleflight: reconnect during a held load trails once', (
    tester,
  ) async {
    final hold = Completer<void>();
    gateway.holds['groups.state:null:'] = hold;
    roomRecoveryCanaryEnabled.value = true;
    final owner = botsReviewOwner(gateway);
    addTearDown(owner.close);
    await tester.pumpWidget(
      botsRoomApp(
        owner,
        events: events.stream,
        reconnected: reconnected.stream,
      ),
    );
    await botsStep(tester);
    expect(stateCalls(), 1);
    reconnected.add(null);
    // Debounce fires while the first load is still held: trailing.
    await tester.pump(const Duration(milliseconds: 400));
    await botsStep(tester);
    expect(stateCalls(), 1);
    gateway.holds.remove('groups.state:null:');
    hold.complete();
    await botsShown(tester, find.textContaining('revision 3'));
    await botsStep(tester);
    expect(stateCalls(), 2);
  });

  testWidgets('silent refresh error preserves the room on screen', (
    tester,
  ) async {
    await openRoom(tester, canary: true);
    gateway.roomStateFails = true;
    groupsChanged('b-fail', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(find.textContaining('revision 3'), findsWidgets);
    expect(find.textContaining('Could not load'), findsNothing);
  });

  testWidgets('live region announces once per reconnect recovery only', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openRoom(tester, canary: true);
    const label = 'Reconnected. This room is up to date.';
    expect(find.bySemanticsLabel(label), findsNothing);

    // Poll/groups refreshes never announce.
    groupsChanged('b-quiet', ['room-ops']);
    await botsStep(tester);
    expect(find.bySemanticsLabel(label), findsNothing);

    reconnected.add(null);
    await botsStep(tester);
    final finder = find.bySemanticsLabel(label);
    expect(finder, findsOneWidget);
    final node = tester.getSemantics(finder);
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);

    // A second recovery clear-then-sets: still exactly one label.
    reconnected.add(null);
    await botsStep(tester);
    expect(find.bySemanticsLabel(label), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('toggle OFF tears down live wiring immediately', (tester) async {
    await openRoom(tester, canary: true);
    await RoomRecoveryCanaryStore.setEnabled(false);
    await tester.pump();
    reconnected.add(null);
    groupsChanged('b-after-off', ['room-ops']);
    await tester.pump(const Duration(seconds: 20));
    await botsStep(tester);
    expect(stateCalls(), 1);
  });

  testWidgets('dispose cancels subscriptions and poll', (tester) async {
    await openRoom(tester, canary: true);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    reconnected.add(null);
    groupsChanged('b-after-dispose', ['room-ops']);
    await tester.pump(const Duration(seconds: 20));
    expect(stateCalls(), 1);
  });
}
