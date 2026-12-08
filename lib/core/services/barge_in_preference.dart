import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/bool_prefs.dart' as rust_bool_prefs;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustBoolPrefsInitStarted = false;

void _noteRustBoolPrefsFailure() {
  if (!_rustBoolPrefsInitStarted) {
    _rustBoolPrefsInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _resolveBoolPref(bool? value, bool current) {
  try {
    return rust_bool_prefs.boolPrefResolve(
      storedCode: value == null ? -1 : (value ? 1 : 0),
      defaultValue: current,
    );
  } catch (_) {
    _noteRustBoolPrefsFailure();
  }
  return value ?? current;
}

/// Whether speaking during read-aloud playback cuts the playback.
///
/// Opt-in, off by default: asking for the microphone to stay live while the
/// engine speaks is a visible side effect, so it never turns on by default.
/// Stored in [SharedPreferences] so it survives restarts and never leaves the
/// device. Distinct from the auto-read toggle — this only interrupts an
/// existing read, it never starts a turn.
final ValueNotifier<bool> bargeInEnabled = ValueNotifier(false);

/// Loads and persists [bargeInEnabled] on this device.
abstract final class BargeInPreferenceStore {
  static const storageKey = 'hermes_barge_in_enabled';

  static Future<void> load() async {
    try {
      final store = await SharedPreferences.getInstance();
      final value = store.getBool(storageKey);
      bargeInEnabled.value = _resolveBoolPref(value, bargeInEnabled.value);
    } catch (_) {
      // A failed read must never block startup; the default stays in place.
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    bargeInEnabled.value = enabled;
    try {
      final store = await SharedPreferences.getInstance();
      await store.setBool(storageKey, enabled);
    } catch (_) {
      // The live value already changed; persistence can retry on a later write.
    }
  }
}
