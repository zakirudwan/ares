// Becoming-noisy: one shared native subscription, refcounted in Dart.
// EventChannel keeps a single messenger handler per channel name, so
// per-listener native subscriptions let a stale cancel null the
// handler a newer read relies on. These tests pin the mock channel
// arguments: one listen token while any listener lives, one cancel
// with that same token when the last listener leaves, and a fresh
// token for the next native listen.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/becoming_noisy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final listenArguments = <Object?>[];
  final cancelArguments = <Object?>[];
  final sinks = <MockStreamHandlerEventSink>[];

  setUp(() {
    listenArguments.clear();
    cancelArguments.clear();
    sinks.clear();
    messenger.setMockStreamHandler(
      becomingNoisyChannel,
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          listenArguments.add(arguments);
          sinks.add(events);
        },
        onCancel: cancelArguments.add,
      ),
    );
  });

  tearDown(() {
    messenger.setMockStreamHandler(becomingNoisyChannel, null);
  });

  test(
    'shared native subscription: refcount holds until last cancel',
    () async {
      var firstEvents = 0;
      var secondEvents = 0;
      final first = becomingNoisyEvents().listen((_) => firstEvents++);
      final second = becomingNoisyEvents().listen((_) => secondEvents++);
      await pumpEventQueue();

      expect(
        listenArguments,
        hasLength(1),
        reason: 'two Dart listeners share one native listen',
      );
      final token = listenArguments.single;
      expect(token, isA<String>());
      expect(token as String, startsWith('noisy-'));
      expect(cancelArguments, isEmpty);

      sinks.single.success(null);
      await pumpEventQueue();
      expect(firstEvents, 1);
      expect(secondEvents, 1, reason: 'broadcast reaches every listener');

      // Stale cancel: the older listener leaves while the newer one is
      // still armed. Native must not be cancelled and the newer
      // listener must keep receiving events.
      await first.cancel();
      await pumpEventQueue();
      expect(
        cancelArguments,
        isEmpty,
        reason: 'refcount still held by the second listener',
      );
      sinks.single.success(null);
      await pumpEventQueue();
      expect(firstEvents, 1, reason: 'cancelled listener stays silent');
      expect(
        secondEvents,
        2,
        reason: 'old cancel did not kill the new handler',
      );

      await second.cancel();
      await pumpEventQueue();
      expect(cancelArguments, [
        token,
      ], reason: 'last cancel unregisters with the listen token');
    },
  );

  test('next native listen after full teardown uses a fresh token', () async {
    var events = 0;
    final first = becomingNoisyEvents().listen((_) => events++);
    await pumpEventQueue();
    expect(listenArguments, hasLength(1));
    final firstToken = listenArguments.single;

    await first.cancel();
    // Re-arm immediately, before the platform cancel settles: the new
    // handler must survive the old cancel landing.
    final second = becomingNoisyEvents().listen((_) => events++);
    await pumpEventQueue();

    expect(listenArguments, hasLength(2));
    final secondToken = listenArguments[1];
    expect(secondToken, isA<String>());
    expect(
      secondToken,
      isNot(firstToken),
      reason: 'each native listen carries its own token',
    );
    expect(cancelArguments, [
      firstToken,
    ], reason: 'only the stale token was cancelled natively');

    sinks.last.success(null);
    await pumpEventQueue();
    expect(events, 1, reason: 'new handler receives after old cancel');

    await second.cancel();
    await pumpEventQueue();
    expect(cancelArguments, [firstToken, secondToken]);
  });
}
