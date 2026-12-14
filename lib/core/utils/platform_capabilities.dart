/// Platform capability reporting for features that only exist on Android.
///
/// Apple builds keep the shared chat/gateway code but must not offer Android
/// foreground services, battery-optimisation prompts, or the
/// embedded Android push bridge. Nothing here changes Android behaviour.
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import '../../src/rust/api/adaptive_platform.dart' as rust_platform;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class PlatformPlanError extends StateError {
  PlatformPlanError(super.message);
}

T _platformPlan<T>(T Function() call) {
  try {
    return call();
  } on PlatformPlanError {
    rethrow;
  } catch (err) {
    throw PlatformPlanError('plan failed: $err');
  }
}

bool _capability(int bit, bool fallback) {
  final mask = _capabilityMask();
  if ((mask & bit != 0) != fallback) {
    throw PlatformPlanError('capability mismatch: $mask');
  }
  return fallback;
}

int _capabilityMask() {
  final mask = _platformPlan(
    () => rust_platform.platformCapabilityMask(
      platformIndex: defaultTargetPlatform.index,
    ),
  );
  const wantByIndex = [60, 4, 5, 4, 5, 6];
  final index = defaultTargetPlatform.index;
  if (index < 0 || index >= wantByIndex.length || mask != wantByIndex[index]) {
    throw PlatformPlanError('capability mask mismatch: $mask');
  }
  return mask;
}

/// True when the app is running on iOS or macOS.
bool get isApplePlatform => _capability(
  1,
  defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS,
);

/// True when the app is running on Windows.
bool get isWindowsPlatform =>
    _capability(2, defaultTargetPlatform == TargetPlatform.windows);

/// Windows implements local toasts in the runner rather than FLN v18.
bool get supportsLocalNotifications => _capability(4, true);

/// Android foreground service / battery-optimisation background work.
bool get supportsAndroidBackgroundWork =>
    _capability(8, defaultTargetPlatform == TargetPlatform.android);

/// Embedded FCM / companion push app is an Android-only transport.
bool get supportsEmbeddedMobilePush =>
    _capability(16, defaultTargetPlatform == TargetPlatform.android);

/// The Android hands-free wake word service. Voice replies themselves use
/// flutter_tts and work on every platform.
bool get supportsHandsFreeWakeService =>
    _capability(32, defaultTargetPlatform == TargetPlatform.android);
