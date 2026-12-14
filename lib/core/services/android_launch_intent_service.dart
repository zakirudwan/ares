import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../src/rust/api/launch_chat_end.dart' as rust_launch;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class LaunchIntentPlanError extends StateError {
  LaunchIntentPlanError(super.message);
}

T _launchPlan<T>(T Function() call) {
  try {
    return call();
  } on LaunchIntentPlanError {
    rethrow;
  } catch (err) {
    throw LaunchIntentPlanError('plan failed: $err');
  }
}

bool _isQuickChatAction(String? action) {
  // Pre-validate all codes before any publish mutation.
  for (final probe in <String?>[null, 'quickChat', 'other']) {
    final code = _launchPlan(() => rust_launch.launchActionCode(action: probe));
    if (code != (probe == 'quickChat' ? 1 : 0)) {
      throw LaunchIntentPlanError('launch code mismatch: $code');
    }
  }
  final code = _launchPlan(() => rust_launch.launchActionCode(action: action));
  final want = action == 'quickChat';
  if (code != (want ? 1 : 0)) {
    throw LaunchIntentPlanError('launch mismatch: $code');
  }
  return want;
}

/// Bridges Android launcher actions into the Flutter navigation lifecycle.
class AndroidLaunchIntentService {
  static const channelName = 'com.hermesagent.hermes_android/launch';

  final MethodChannel _channel;
  final ValueNotifier<bool> pendingQuickChat = ValueNotifier(false);
  bool _initialized = false;

  AndroidLaunchIntentService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  Future<void> initialize() async {
    if (_initialized) return;
    // Validate plan before marking initialized / installing handler.
    _isQuickChatAction(null);
    _initialized = true;
    _channel.setMethodCallHandler(_handleMethodCall);
    try {
      _publish(await _channel.invokeMethod<String>('getInitialLaunchAction'));
    } on LaunchIntentPlanError {
      rethrow;
    } on MissingPluginException {
      // Non-Android builds do not provide launcher shortcuts.
    } on PlatformException {
      // A launcher failure must never prevent the app from opening normally.
    }
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method != 'launchAction') return;
    _publish(call.arguments as String?);
  }

  void _publish(String? action) {
    if (_isQuickChatAction(action)) pendingQuickChat.value = true;
  }

  bool takePendingQuickChat() {
    final pending = pendingQuickChat.value;
    if (pending) pendingQuickChat.value = false;
    return pending;
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    pendingQuickChat.dispose();
  }
}
