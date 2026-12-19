import 'dart:async';

import 'package:flutter/services.dart';

/// Android `ACTION_AUDIO_BECOMING_NOISY` (headset unplug / route loss)
/// as a Dart stream. Native side registers the receiver only while a
/// listener is subscribed, so an idle app holds no receiver.
const becomingNoisyChannel = EventChannel(
  'com.hermesagent.hermes_android/audio/becoming-noisy',
);

int _noisyTokenCounter = 0;

Stream<void> becomingNoisyEvents() {
  // Unique token per subscription: native refcounts sinks by token, so a
  // stale cancel from a previous read can never unregister the receiver
  // a newer read just armed.
  final token = 'noisy-${++_noisyTokenCounter}';
  late StreamController<void> controller;
  StreamSubscription<dynamic>? subscription;
  controller = StreamController<void>(
    onListen: () {
      subscription = becomingNoisyChannel.receiveBroadcastStream(token).listen(
        (_) {
          if (!controller.isClosed) controller.add(null);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!controller.isClosed) controller.addError(error, stackTrace);
        },
      );
    },
    // Teardown must not gate the caller: read-aloud awaits this cancel in
    // its finally before clearing the live-mic indicator and reading
    // state, so a slow platform-channel cancel would leave the mic
    // indicator (and Stop) up after playback already ended. Unregister
    // the native receiver in the background instead; events arriving
    // after cancel are dropped by the closed controller.
    onCancel: () {
      final current = subscription;
      subscription = null;
      if (current != null) unawaited(current.cancel());
    },
  );
  return controller.stream;
}
