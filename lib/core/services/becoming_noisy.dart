import 'dart:async';

import 'package:flutter/services.dart';

/// Android `ACTION_AUDIO_BECOMING_NOISY` (headset unplug / route loss)
/// as a Dart stream. Native side registers the receiver only while a
/// listener is subscribed, so an idle app holds no receiver.
const becomingNoisyChannel = EventChannel(
  'com.hermesagent.hermes_android/audio/becoming-noisy',
);

Stream<void> becomingNoisyEvents() =>
    becomingNoisyChannel.receiveBroadcastStream().map((_) {});
