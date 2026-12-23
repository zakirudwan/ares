// Integrate15 canary room recovery: flag OFF = old behaviour (zero
// subscriptions/timers), flag ON = reconnect/groups.changed/poll
// hint + coalesce + snapshot re-read with singleflight trailing,
// silent-error preservation and one live-region announcement per
// reconnect recovery.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/screens/bots_screen.dart';
import 'package:hermes_android/core/services/connection_mutation_barrier.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/room_recovery_canary.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/method_channel_shared_preferences.dart';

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

  Future<RemoteWorkspaceOwner> openRoom(
    WidgetTester tester, {
    required bool canary,
  }) async {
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
    return owner;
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

    test('throwing store channel: load stays OFF, setEnabled never '
        'throws', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('plugins.flutter.io/shared_preferences');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesStorePlatform.instance =
          MethodChannelSharedPreferencesStore();
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'store-down');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        SharedPreferences.setMockInitialValues({});
      });

      // Even a stale ON is forced OFF when the store throws.
      roomRecoveryCanaryEnabled.value = true;
      await RoomRecoveryCanaryStore.load();
      expect(roomRecoveryCanaryEnabled.value, isFalse);

      // The live value still changes; persistence failure is swallowed.
      await RoomRecoveryCanaryStore.setEnabled(true);
      expect(roomRecoveryCanaryEnabled.value, isTrue);
      await RoomRecoveryCanaryStore.setEnabled(false);
      expect(roomRecoveryCanaryEnabled.value, isFalse);
    });

    test(
      'load does not overwrite a toggle made while it is in flight',
      () async {
        // Warm the store cache with OFF, then start a load whose
        // continuation is queued ahead of the toggle's persistence:
        // the load would read the stale OFF after the user toggled ON.
        SharedPreferences.setMockInitialValues({
          'hermes_room_recovery_canary_enabled': false,
        });
        await SharedPreferences.getInstance();
        final loading = RoomRecoveryCanaryStore.load();
        final toggling = RoomRecoveryCanaryStore.setEnabled(true);
        expect(roomRecoveryCanaryEnabled.value, isTrue);
        await loading;
        await toggling;
        expect(roomRecoveryCanaryEnabled.value, isTrue);
      },
    );

    test('throwing store: load catch does not overwrite a toggle made '
        'while the load is in flight', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('plugins.flutter.io/shared_preferences');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesStorePlatform.instance =
          MethodChannelSharedPreferencesStore();
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'store-down');
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        SharedPreferences.setMockInitialValues({});
      });

      // The toggle lands synchronously while the load is suspended on
      // the throwing store; the load's catch must not force OFF over
      // the user's toggle.
      roomRecoveryCanaryEnabled.value = false;
      final loading = RoomRecoveryCanaryStore.load();
      final toggling = RoomRecoveryCanaryStore.setEnabled(true);
      expect(roomRecoveryCanaryEnabled.value, isTrue);
      await loading;
      await toggling;
      expect(roomRecoveryCanaryEnabled.value, isTrue);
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

  testWidgets('integrate16: other-room broadcast does not consume id, '
      'malformed room_ids fails closed', (tester) async {
    await openRoom(tester, canary: true);
    groupsChanged('shared-id', ['other-room']);
    await botsStep(tester);
    expect(stateCalls(), 1);
    // Same id for this room still refreshes (match before dedupe).
    groupsChanged('shared-id', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);
    events.add(
      StreamEvent(
        type: 'groups.changed',
        data: {'broadcast_id': 'bad-1', 'room_ids': 'room-ops'},
      ),
    );
    await botsStep(tester);
    expect(stateCalls(), 2);
  });

  testWidgets('integrate16: canary toggle off/on resubscribes cleanly', (
    tester,
  ) async {
    await openRoom(tester, canary: true);
    roomRecoveryCanaryEnabled.value = false;
    await botsStep(tester);
    groupsChanged('b-off-again', ['room-ops']);
    reconnected.add(null);
    await botsStep(tester);
    expect(stateCalls(), 1);
    roomRecoveryCanaryEnabled.value = true;
    await botsStep(tester);
    groupsChanged('b-on-again', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);
  });

  test('integrate16: generation token + cursor-clear source pins', () {
    // A queued callback from a cancelled subscription is not
    // observable through the public stream (cancel wins the race),
    // so the generation guard is pinned at the source, following
    // the dormant-leaf source-scan precedent.
    final bots = File('lib/core/screens/bots_screen.dart').readAsStringSync();
    expect(
      'generation != _canaryGeneration'.allMatches(bots),
      hasLength(2),
      reason: 'events + reconnected callbacks both generation-gated',
    );
    expect(bots, contains('final generation = ++_canaryGeneration;'));
    expect(bots, contains('_canaryGeneration++;'));
    // Kanban board cursor is per connection/profile scope: both
    // switch sites clear it and bump the board epoch.
    final board = File(
      'lib/core/screens/kanban_board_screen.dart',
    ).readAsStringSync();
    expect('_cursorByBoard.clear();'.allMatches(board), hasLength(2));
    expect('_boardEpoch++;'.allMatches(board).length, greaterThanOrEqualTo(2));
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

  testWidgets('canary OFF: manual refresh failure after a successful '
      'load shows the old full error page', (tester) async {
    await openRoom(tester, canary: false);
    gateway.roomStateFails = true;
    await tester.tap(find.byIcon(Icons.refresh));
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(find.textContaining('Could not load room'), findsOneWidget);
    expect(find.textContaining('revision 3'), findsNothing);
  });

  testWidgets('canary ON: manual refresh failure is non-silent and '
      'shows the full error page', (tester) async {
    await openRoom(tester, canary: true);
    gateway.roomStateFails = true;
    await tester.tap(find.byIcon(Icons.refresh));
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(find.textContaining('Could not load room'), findsOneWidget);
    expect(find.textContaining('revision 3'), findsNothing);
  });

  testWidgets('toggle OFF to ON while the room is open wires recovery '
      'live', (tester) async {
    await openRoom(tester, canary: false);
    reconnected.add(null);
    await botsStep(tester);
    expect(stateCalls(), 1);

    gateway.roomRevision = 9;
    await RoomRecoveryCanaryStore.setEnabled(true);
    await tester.pump();
    reconnected.add(null);
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(find.textContaining('revision 9'), findsWidgets);
  });

  testWidgets('didUpdateWidget stream swap rebinds without reloading', (
    tester,
  ) async {
    final owner = await openRoom(tester, canary: true);
    final events2 = StreamController<StreamEvent>.broadcast();
    final reconnected2 = StreamController<void>.broadcast();
    addTearDown(events2.close);
    addTearDown(reconnected2.close);

    await tester.pumpWidget(
      botsRoomApp(
        owner,
        events: events2.stream,
        reconnected: reconnected2.stream,
      ),
    );
    await botsStep(tester);
    // Rebind only: the room is not reloaded.
    expect(stateCalls(), 1);
    expect(find.textContaining('revision 3'), findsWidgets);

    // The old streams are dead.
    reconnected.add(null);
    groupsChanged('b-old-stream', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 1);

    // The new streams drive recovery.
    gateway.roomRevision = 11;
    reconnected2.add(null);
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(find.textContaining('revision 11'), findsWidgets);

    events2.add(
      StreamEvent(
        type: 'groups.changed',
        data: {
          'broadcast_id': 'b-new-stream',
          'room_ids': ['room-ops'],
        },
      ),
    );
    await botsStep(tester);
    expect(stateCalls(), 3);
  });

  testWidgets('didUpdateWidget room swap invalidates and loads the new '
      'room', (tester) async {
    final owner = await openRoom(tester, canary: true);
    groupsChanged('b-same', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);

    gateway.roomRevision = 5;
    await tester.pumpWidget(
      botsRoomApp(
        owner,
        events: events.stream,
        reconnected: reconnected.stream,
        room: const RoomSummary(
          roomId: 'room-other',
          name: 'Other Room',
          revision: 1,
        ),
      ),
    );
    await botsShown(tester, find.textContaining('revision 5'));
    await botsStep(tester);
    expect(stateCalls(), 3);
    expect(gateway.named('groups.state').last.params['room_id'], 'room-other');

    // The deduper was cleared on the room change: the same broadcast
    // id, now for the new room, refreshes again.
    groupsChanged('b-same', ['room-other']);
    await botsStep(tester);
    expect(stateCalls(), 4);

    // Broadcasts for the old room no longer match.
    groupsChanged('b-old-room', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 4);
  });

  testWidgets('live region is a 1x1 sibling that overlaps no control', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    await openRoom(tester, canary: true);

    const key = Key('room-recovery-live-region');
    // Present (empty) from the first frame, already 1x1.
    expect(tester.getRect(find.byKey(key)).size, const Size(1, 1));

    reconnected.add(null);
    await botsStep(tester);
    const label = 'Reconnected. This room is up to date.';
    final finder = find.bySemanticsLabel(label);
    expect(finder, findsOneWidget);
    final node = tester.getSemantics(finder);
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    expect(node.rect.width, lessThanOrEqualTo(1));
    expect(node.rect.height, lessThanOrEqualTo(1));

    final regionRect = tester.getRect(find.byKey(key));
    expect(regionRect.size, const Size(1, 1));
    expect(
      regionRect.overlaps(tester.getRect(find.byType(TextField))),
      isFalse,
    );
    expect(regionRect.overlaps(tester.getRect(find.text('Send'))), isFalse);
    semantics.dispose();
  });

  testWidgets('manual refresh queued behind a held silent load keeps '
      'its full error surface when the trailing load fails', (tester) async {
    await openRoom(tester, canary: true);
    final hold = Completer<void>();
    gateway.holds['groups.state:null:'] = hold;
    groupsChanged('b-held-silent', ['room-ops']);
    await botsStep(tester);
    // The silent load is in flight, held at the gateway.
    expect(stateCalls(), 2);
    expect(find.textContaining('revision 3'), findsWidgets);

    // Manual refresh queues behind it as a non-silent trailing load.
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    gateway.roomStateFails = true;
    gateway.holds.remove('groups.state:null:');
    hold.complete();
    await botsStep(tester);

    // The trailing load ran and, being non-silent, its failure shows
    // the full error page instead of silently keeping the content.
    expect(stateCalls(), 3);
    expect(find.textContaining('Could not load room'), findsOneWidget);
    expect(find.textContaining('revision 3'), findsNothing);
  });

  testWidgets('toggle OFF preserves a queued manual refresh: it still '
      'runs and fails with the old full error surface', (tester) async {
    await openRoom(tester, canary: true);
    final hold = Completer<void>();
    gateway.holds['groups.state:null:'] = hold;
    groupsChanged('b-held-before-off', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pump();
    // Teardown must not discard the user's queued manual refresh.
    await RoomRecoveryCanaryStore.setEnabled(false);
    await tester.pump();

    gateway.roomStateFails = true;
    gateway.holds.remove('groups.state:null:');
    hold.complete();
    await botsStep(tester);

    expect(stateCalls(), 3);
    expect(find.textContaining('Could not load room'), findsOneWidget);
    expect(find.textContaining('revision 3'), findsNothing);
  });

  testWidgets('toggle OFF drops a queued silent-only trailing load', (
    tester,
  ) async {
    await openRoom(tester, canary: true);
    final hold = Completer<void>();
    gateway.holds['groups.state:null:'] = hold;
    // A held manual load: the refresher is idle, so a silent trigger
    // queues directly as a silent-only trailing re-read in _load.
    await tester.tap(find.byIcon(Icons.refresh));
    await botsStep(tester);
    expect(stateCalls(), 2);

    groupsChanged('b-queued-silent', ['room-ops']);
    await tester.pump(const Duration(milliseconds: 400));
    await botsStep(tester);
    expect(stateCalls(), 2);

    await RoomRecoveryCanaryStore.setEnabled(false);
    await tester.pump();
    gateway.holds.remove('groups.state:null:');
    hold.complete();
    await botsStep(tester);

    // The silent trailing re-read was canary work: dropped on OFF.
    expect(stateCalls(), 2);
    expect(find.textContaining('revision 3'), findsWidgets);
  });

  testWidgets('account change clears the deduper: the same broadcast '
      'id refreshes again under the new owner', (tester) async {
    final owner = await openRoom(tester, canary: true);
    groupsChanged('b-acct', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 2);

    // Account mutation on this connection: the room is invalidated.
    final lease = ConnectionMutationBarrier.begin(['c-bots']);
    await tester.pump();
    expect(
      find.textContaining('Account changed. Refresh before continuing.'),
      findsOneWidget,
    );
    lease.release();

    // The stale owner can never bind again, so the parent supplies a
    // fresh owner for the same room; it loads once...
    final owner2 = botsReviewOwner(gateway);
    addTearDown(owner2.close);
    await tester.pumpWidget(
      botsRoomApp(
        owner2,
        events: events.stream,
        reconnected: reconnected.stream,
      ),
    );
    await botsShown(tester, find.textContaining('revision 3'));
    await botsStep(tester);
    expect(stateCalls(), 3);
    expect(owner, isNot(same(owner2)));

    // ...and the same broadcast id refreshes again instead of being
    // deduped against the pre-change account.
    groupsChanged('b-acct', ['room-ops']);
    await botsStep(tester);
    expect(stateCalls(), 4);

    // Behaviour alone cannot isolate the _onAccountChanged clear:
    // the forced owner swap above also clears in didUpdateWidget.
    // Pin the account-change site itself so removing it goes red.
    final source = File('lib/core/screens/bots_screen.dart').readAsStringSync();
    final roomState = source.substring(
      source.indexOf('class _BotRoomScreenState'),
    );
    final onAccountChanged = roomState.substring(
      roomState.indexOf('void _onAccountChanged()'),
      roomState.indexOf('Future<WorkspaceTarget> _bound()'),
    );
    expect(onAccountChanged, contains('_deduper.clear();'));
  });

  testWidgets('didUpdateWidget room and stream swap together rebinds '
      'to the new streams and loads the new room', (tester) async {
    final owner = await openRoom(tester, canary: true);
    final events2 = StreamController<StreamEvent>.broadcast();
    final reconnected2 = StreamController<void>.broadcast();
    addTearDown(events2.close);
    addTearDown(reconnected2.close);

    gateway.roomRevision = 5;
    await tester.pumpWidget(
      botsRoomApp(
        owner,
        events: events2.stream,
        reconnected: reconnected2.stream,
        room: const RoomSummary(
          roomId: 'room-other',
          name: 'Other Room',
          revision: 1,
        ),
      ),
    );
    await botsShown(tester, find.textContaining('revision 5'));
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(gateway.named('groups.state').last.params['room_id'], 'room-other');

    // The old streams are dead even though the room also changed.
    reconnected.add(null);
    groupsChanged('b-old-combo', ['room-other']);
    await botsStep(tester);
    expect(stateCalls(), 2);

    // The new streams drive recovery for the new room.
    reconnected2.add(null);
    await botsStep(tester);
    expect(stateCalls(), 3);

    events2.add(
      StreamEvent(
        type: 'groups.changed',
        data: {
          'broadcast_id': 'b-new-combo',
          'room_ids': ['room-other'],
        },
      ),
    );
    await botsStep(tester);
    expect(stateCalls(), 4);
  });

  testWidgets('debounce wiring is 300 ms: no refresh at 299 ms, one '
      'refresh 2 ms later', (tester) async {
    await openRoom(tester, canary: true);
    expect(stateCalls(), 1);

    groupsChanged('b-debounce', ['room-ops']);
    // Deliver the stream event and schedule the debounce timer
    // without advancing fake time.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    expect(stateCalls(), 1);

    await tester.pump(const Duration(milliseconds: 2));
    expect(stateCalls(), 2);
    await botsStep(tester);
    expect(stateCalls(), 2);
    expect(find.textContaining('revision 3'), findsWidgets);
  });

  testWidgets('isVisible wiring: a covering route suppresses '
      'groups.changed and the 15 s poll', (tester) async {
    await openRoom(tester, canary: true);
    expect(stateCalls(), 1);

    final roomContext = tester.element(find.byType(BotRoomScreen));
    Navigator.of(roomContext).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            const Scaffold(body: Center(child: Text('covering route'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('covering route'), findsOneWidget);

    // The broadcast matches this room, but its route is not current:
    // the refresher must not even schedule a refresh.
    groupsChanged('b-covered', ['room-ops']);
    await tester.pump(const Duration(milliseconds: 400));
    await botsStep(tester);
    expect(stateCalls(), 1);

    // The poll still ticks while covered; visibility gating must
    // suppress it too, past the full 15 s interval.
    await tester.pump(const Duration(seconds: 16));
    await botsStep(tester);
    expect(stateCalls(), 1);
  });

  testWidgets('trailing announce: reconnect queued behind a held load '
      'announces only after the trailing re-read completes', (tester) async {
    final semantics = tester.ensureSemantics();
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
    const label = 'Reconnected. This room is up to date.';
    expect(find.bySemanticsLabel(label), findsNothing);

    // The reconnect refresh queues as the trailing re-read of the
    // held initial load (the refresher itself is idle), carrying the
    // announcement with it. Nothing announces while it is queued.
    reconnected.add(null);
    await tester.pump(const Duration(milliseconds: 400));
    await botsStep(tester);
    expect(stateCalls(), 1);
    expect(find.bySemanticsLabel(label), findsNothing);

    gateway.holds.remove('groups.state:null:');
    hold.complete();
    await botsShown(tester, find.textContaining('revision 3'));
    await botsStep(tester);

    // The trailing singleflight re-read ran and only then did the
    // live-region label appear, exactly once.
    expect(stateCalls(), 2);
    final finder = find.bySemanticsLabel(label);
    expect(finder, findsOneWidget);
    final node = tester.getSemantics(finder);
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    semantics.dispose();
  });
}
