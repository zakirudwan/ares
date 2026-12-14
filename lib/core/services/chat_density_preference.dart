import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/presentation_prefs.dart' as rust_prefs;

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

  List<double> get _rustGeometry {
    final List<double> plan;
    try {
      plan = rust_prefs.chatDensityGeometry(code: isCompact ? 1 : 0);
    } catch (e) {
      throw ChatDensityPlanError('chat density geometry plan failed: $e');
    }
    if (plan.length != 10 ||
        plan.any((v) => !v.isFinite) ||
        (plan[9] != 0 && plan[9] != 1)) {
      throw ChatDensityPlanError(
        'chat density geometry plan malformed: ${plan.length}',
      );
    }
    return plan;
  }

  /// Alignment and bubble colour already identify the speaker, so the
  /// "You"/"Hermes" header only costs vertical space in compact mode.
  bool get showsSenderLabel => _rustGeometry[9] == 1;

  EdgeInsets get bubbleMargin => EdgeInsets.symmetric(
    horizontal: _rustGeometry[0],
    vertical: _rustGeometry[1],
  );

  EdgeInsets get bubblePadding => EdgeInsets.symmetric(
    horizontal: _rustGeometry[2],
    vertical: _rustGeometry[3],
  );

  double get bubbleRadius => _rustGeometry[4];

  /// Horizontal room left free so consecutive bubbles stay visually distinct
  /// instead of spanning the full width.
  double get maxWidthInset => _rustGeometry[5];

  /// Gap between the sender label and the message body.
  double get senderLabelGap => _rustGeometry[6];

  /// Trailing gap inside the bubble, below the message body.
  double get bodyBottomGap => _rustGeometry[7];

  /// Bottom padding of the message list itself.
  double get listEndPadding => _rustGeometry[8];

  static ChatDensity fromStorage(String? value) {
    final int code;
    try {
      code = rust_prefs.chatDensityCode(storage: value);
    } catch (e) {
      throw ChatDensityPlanError('chat density code plan failed: $e');
    }
    return switch (code) {
      0 => ChatDensity.comfortable,
      1 => ChatDensity.compact,
      _ => throw ChatDensityPlanError(
        'chat density code plan out-of-range: $code',
      ),
    };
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

/// Rust-only preference plan failure; never masked as a Dart fallback.
final class ChatDensityPlanError extends StateError {
  ChatDensityPlanError(super.message);
}
