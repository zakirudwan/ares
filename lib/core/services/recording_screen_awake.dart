import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../src/rust/api/screen_pane.dart' as rust_screen;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class RecordingAwakePlanError extends StateError {
  RecordingAwakePlanError(super.message);
}

T _awakePlan<T>(T Function() call) {
  try {
    return call();
  } on RecordingAwakePlanError {
    rethrow;
  } catch (err) {
    throw RecordingAwakePlanError('plan failed: $err');
  }
}

/// An Activity-window flag, held only during active microphone capture.
/// Each controller has its own owner so closing an old chat cannot release a
/// newer chat's recording. This does not change the device's screen timeout.
class RecordingScreenAwake {
  static const channel = MethodChannel(
    'com.hermesagent.hermes_android/recording_screen',
  );

  final String _owner = const Uuid().v4();
  bool _enabled = false;

  void setEnabled(bool enabled) {
    final supported =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final want = (!supported || _enabled == enabled) ? 0 : (enabled ? 1 : 2);
    final plan = _awakePlan(
      () => rust_screen.recordingAwakePlan(
        isWeb: kIsWeb,
        platformIndex: defaultTargetPlatform.index,
        current: _enabled,
        requested: enabled,
      ),
    );
    if (plan != want) throw RecordingAwakePlanError('awake mismatch: $plan');
    if (plan == 0) return;
    _enabled = enabled;
    // MethodChannel preserves request order, including a release sent before
    // the preceding enable reply returns. Never let a platform failure stop
    // microphone finalization or lose a saved draft.
    unawaited(_send(enabled));
  }

  Future<void> _send(bool enabled) async {
    try {
      await channel.invokeMethod<void>('setEnabled', {
        'owner': _owner,
        'enabled': enabled,
      });
    } on MissingPluginException {
      // No Android Activity on unsupported hosts or in headless tests.
    } on PlatformException {
      // Recording/draft cleanup must still finish if the Activity is gone.
    }
  }
}
