import 'dart:async';

import 'package:flutter/services.dart';

/// Android `ACTION_AUDIO_BECOMING_NOISY` (headset unplug / route loss)
/// as a Dart stream. Native side registers the receiver only while a
/// listener is subscribed, so an idle app holds no receiver.
const becomingNoisyChannel = EventChannel(
  'com.hermesagent.hermes_android/audio/becoming-noisy',
);

/// One shared native subscription for every Dart listener, refcounted.
///
/// `EventChannel.receiveBroadcastStream` installs a single binary
/// messenger handler per channel name: a second subscription replaces
/// the first one's handler, and cancelling the older subscription
/// nulls the handler the newer one relies on — native token fencing
/// alone cannot save it. So Dart keeps exactly one native
/// subscription, broadcasts its events to all listeners, and only
/// cancels natively when the last listener goes away. A stale cancel
/// (previous read tearing down after a newer read armed) therefore
/// just drops the refcount and can never kill the newer handler.
StreamController<void>? _sharedController;
StreamSubscription<dynamic>? _nativeSubscription;
int _listenerRefCount = 0;
int _noisyTokenCounter = 0;

Stream<void> becomingNoisyEvents() {
  final shared = _sharedController ??= StreamController<void>.broadcast();
  late StreamController<void> controller;
  StreamSubscription<void>? forwarding;
  var cancelled = false;
  controller = StreamController<void>(
    onListen: () {
      _retainNative(shared);
      forwarding = shared.stream.listen(
        (_) {
          if (!cancelled && !controller.isClosed) controller.add(null);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!cancelled && !controller.isClosed) {
            controller.addError(error, stackTrace);
          }
        },
      );
    },
    // Teardown must not gate the caller: read-aloud clears its
    // live-mic indicator and reading state without awaiting this
    // cancel. Dropping the refcount is synchronous; the native
    // unregister (only when it reaches zero) runs in the background
    // and events arriving after cancel are dropped above.
    onCancel: () {
      cancelled = true;
      final current = forwarding;
      forwarding = null;
      if (current != null) unawaited(current.cancel());
      _releaseNative();
    },
  );
  return controller.stream;
}

void _retainNative(StreamController<void> shared) {
  if (++_listenerRefCount > 1) return;
  // Unique token per native listen: native refcounts sinks by token,
  // so a late cancel for an earlier token can never unregister the
  // receiver a newer listen just armed.
  final token = 'noisy-${++_noisyTokenCounter}';
  late StreamSubscription<dynamic> subscription;
  subscription = becomingNoisyChannel
      .receiveBroadcastStream(token)
      .listen(
        (_) {
          if (!shared.isClosed) shared.add(null);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!shared.isClosed) shared.addError(error, stackTrace);
        },
        onDone: () {
          if (identical(_nativeSubscription, subscription)) {
            _nativeSubscription = null;
          }
        },
      );
  _nativeSubscription = subscription;
}

void _releaseNative() {
  if (--_listenerRefCount > 0) return;
  final current = _nativeSubscription;
  _nativeSubscription = null;
  // cancel() runs the EventChannel teardown synchronously up to the
  // platform call (handler nulled, cancel(token) sent), so a retain
  // right after this installs its handler and listen(newToken) after
  // them, never before.
  if (current != null) unawaited(current.cancel());
}
