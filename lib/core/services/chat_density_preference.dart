import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/presentation_prefs.dart' as rust_prefs;
import '../../src/rust/frb_generated.dart' show RustLib;

/// App-wide chat layout density, stored independently of profiles.
///
/// Bubble geometry lives on the enum so the chat list and the settings copy
/// read one source of truth: [ChatDensity.compact] drops the sender label and
/// tightens every inset that separates consecutive messages, which is what a
/// phone screen actually runs out of.
enum ChatDensity {
  comfortable('comfortable'),
  compact('compact');

  const ChatDensity(this.storageValue);

  static const preferenceKey = 'chat_density';

  final String storageValue;

  bool get isCompact => this == ChatDensity.compact;

  List<double>? get _rustGeometry {
    try {
      final plan = rust_prefs.chatDensityGeometry(code: isCompact ? 1 : 0);
      if (plan.length == 10) return plan;
    } catch (_) {
      _noteRustPrefsFailure();
    }
    return null;
  }

  /// Alignment and bubble colour already identify the speaker, so the
  /// "You"/"Hermes" header only costs vertical space in compact mode.
  bool get showsSenderLabel {
    final plan = _rustGeometry;
    return plan != null ? plan[9] == 1 : !isCompact;
  }

  EdgeInsets get bubbleMargin {
    final plan = _rustGeometry;
    if (plan != null) {
      return EdgeInsets.symmetric(horizontal: plan[0], vertical: plan[1]);
    }
    return isCompact
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 2)
        : const EdgeInsets.symmetric(horizontal: 16, vertical: 4);
  }

  EdgeInsets get bubblePadding {
    final plan = _rustGeometry;
    if (plan != null) {
      return EdgeInsets.symmetric(horizontal: plan[2], vertical: plan[3]);
    }
    return isCompact
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 16, vertical: 12);
  }

  double get bubbleRadius => _rustGeometry?[4] ?? (isCompact ? 14 : 18);

  /// Horizontal room left free so consecutive bubbles stay visually distinct
  /// instead of spanning the full width.
  double get maxWidthInset => _rustGeometry?[5] ?? (isCompact ? 48 : 80);

  /// Gap between the sender label and the message body.
  double get senderLabelGap => _rustGeometry?[6] ?? (isCompact ? 0 : 6);

  /// Trailing gap inside the bubble, below the message body.
  double get bodyBottomGap => _rustGeometry?[7] ?? (isCompact ? 0 : 4);

  /// Bottom padding of the message list itself.
  double get listEndPadding => _rustGeometry?[8] ?? (isCompact ? 0 : 4);

  static ChatDensity fromStorage(String? value) {
    try {
      return rust_prefs.chatDensityCode(storage: value) == 1
          ? ChatDensity.compact
          : ChatDensity.comfortable;
    } catch (_) {
      _noteRustPrefsFailure();
    }
    return ChatDensity.values.firstWhere(
      (density) => density.storageValue == value,
      orElse: () => ChatDensity.comfortable,
    );
  }
}

/// Current selection, broadcast so a chat that is already on screen re-lays out
/// the moment Settings changes it instead of waiting for the route to be
/// reopened.
final ValueNotifier<ChatDensity> chatDensitySelection = ValueNotifier(
  ChatDensity.comfortable,
);

/// Reads and writes [ChatDensity] in [SharedPreferences]. Both directions keep
/// [chatDensitySelection] in sync, so the store is the only thing callers need.
class ChatDensityStore {
  ChatDensityStore(this._preferences);

  final SharedPreferences _preferences;

  ChatDensity read() {
    final density = ChatDensity.fromStorage(
      _preferences.getString(ChatDensity.preferenceKey),
    );
    chatDensitySelection.value = density;
    return density;
  }

  Future<void> save(ChatDensity density) async {
    await _preferences.setString(
      ChatDensity.preferenceKey,
      density.storageValue,
    );
    chatDensitySelection.value = density;
  }
}

bool _rustPrefsInitStarted = false;

void _noteRustPrefsFailure() {
  if (!_rustPrefsInitStarted) {
    _rustPrefsInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}
