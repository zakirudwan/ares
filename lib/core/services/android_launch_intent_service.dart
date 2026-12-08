import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../src/rust/api/launch_chat_end.dart' as rust_launch;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustLaunchInitStarted = false;

bool _isQuickChatAction(String? action) {
  try {
    return rust_launch.launchActionCode(action: action) == 1;
  } catch (_) {
    if (!_rustLaunchInitStarted) {
      _rustLaunchInitStarted = true;
      RustLib.init().catchError((_) {});
    }
  }
  return action == 'quickChat';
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
    _initialized = true;
    _channel.setMethodCallHandler(_handleMethodCall);
    try {
      _publish(await _channel.invokeMethod<String>('getInitialLaunchAction'));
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
