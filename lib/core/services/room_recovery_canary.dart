import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Canary flag for room recovery wiring (reconnect/groups.changed/poll
/// refresh of an open [BotRoomScreen]-style room view).
///
/// Default OFF: with the flag off the room screen behaves exactly as
/// before (load once, manual refresh only, zero subscriptions/timers).
/// Stored in [SharedPreferences] so it survives restarts and never
/// leaves the device. This is our own dormant wiring, not a port of
/// any upstream room feature.
final ValueNotifier<bool> roomRecoveryCanaryEnabled = ValueNotifier(false);

/// Loads and persists [roomRecoveryCanaryEnabled] on this device.
/// Every failure path is fail-soft OFF: a broken store must never
/// turn the canary on by accident.
abstract final class RoomRecoveryCanaryStore {
  static const storageKey = 'hermes_room_recovery_canary_enabled';

  /// True once the user toggles during a [load] still in flight: the
  /// load must not overwrite that toggle with the stored value it
  /// read. Reset at the start of each load.
  static bool _userTouched = false;

  static Future<void> load() async {
    _userTouched = false;
    try {
      final store = await SharedPreferences.getInstance();
      if (_userTouched) return;
      final value = store.get(storageKey);
      roomRecoveryCanaryEnabled.value = value is bool ? value : false;
    } catch (_) {
      if (!_userTouched) roomRecoveryCanaryEnabled.value = false;
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    _userTouched = true;
    roomRecoveryCanaryEnabled.value = enabled;
    try {
      final store = await SharedPreferences.getInstance();
      await store.setBool(storageKey, enabled);
    } catch (_) {
      // The live value already changed; persistence can retry later.
    }
  }
}
