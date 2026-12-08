/// Platform capability reporting for features that only exist on Android.
///
/// Apple builds keep the shared chat/gateway code but must not offer Android
/// foreground services, battery-optimisation prompts, or the
/// embedded Android push bridge. Nothing here changes Android behaviour.
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import '../../src/rust/api/adaptive_platform.dart' as rust_platform;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustPlatformInitStarted = false;

void _noteRustPlatformFailure() {
  if (!_rustPlatformInitStarted) {
    _rustPlatformInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _capability(int bit, bool fallback) {
  final mask = _capabilityMask();
  return mask == null ? fallback : mask & bit != 0;
}

int? _capabilityMask() {
  try {
    final mask = rust_platform.platformCapabilityMask(
      platformIndex: defaultTargetPlatform.index,
    );
    return mask < 0 ? null : mask;
  } catch (_) {
    _noteRustPlatformFailure();
    return null;
  }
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
