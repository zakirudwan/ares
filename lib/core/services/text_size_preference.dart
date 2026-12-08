import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/presentation_prefs.dart' as rust_prefs;
import '../../src/rust/frb_generated.dart' show RustLib;

/// App-wide, non-secret reading-size choices stored independently of profiles.
///
/// Explicit choices multiply the Android/OS [TextScaler], including its
/// nonlinear accessibility behavior. The multiplier is deliberately bounded
/// from 0.90 to 1.30 so the app can offer a predictable adjustment without
/// disabling the system accessibility setting.
enum TextSizePreference {
  system('system', 'System', 1.0),
  small('small', 'Small', 0.90),
  standard('default', 'Default', 1.0),
  large('large', 'Large', 1.15),
  extraLarge('extra_large', 'Extra large', 1.30);

  const TextSizePreference(this.storageValue, this.label, this.multiplier);

  static const preferenceKey = 'app_text_size_preference';
  static const minimumExplicitMultiplier = 0.90;
  static const maximumExplicitMultiplier = 1.30;

  final String storageValue;
  final String label;
  final double multiplier;

  bool get followsSystemExactly => this == TextSizePreference.system;

  String get description {
    if (followsSystemExactly) {
      return 'Use Android accessibility text size exactly.';
    }
    var percent = (multiplier * 100).round();
    try {
      final rustMultiplier = rust_prefs.textSizeMultiplier(code: index);
      final plan = rust_prefs.textSizePercent(
        multiplier: rustMultiplier >= 0 ? rustMultiplier : multiplier,
      );
      if (plan >= 0) percent = plan;
    } catch (_) {
      _noteRustPrefsFailure();
    }
    return '$percent% of the Android text size.';
  }

  static TextSizePreference fromStorage(String? value) {
    try {
      final code = rust_prefs.textSizeCode(storage: value);
      if (code >= 0 && code < TextSizePreference.values.length) {
        return TextSizePreference.values[code];
      }
    } catch (_) {
      _noteRustPrefsFailure();
    }
    return TextSizePreference.values.firstWhere(
      (preference) => preference.storageValue == value,
      orElse: () => TextSizePreference.system,
    );
  }

  /// Applies the explicit multiplier on top of the OS scaler. System returns
  /// the original instance, rather than a reconstructed approximation.
  TextScaler applyTo(TextScaler systemTextScaler) {
    if (followsSystemExactly) return systemTextScaler;
    return _MultiplierTextScaler(systemTextScaler, multiplier);
  }
}

class TextSizePreferenceStore {
  TextSizePreferenceStore(this._preferences);

  final SharedPreferences _preferences;

  TextSizePreference read() {
    return TextSizePreference.fromStorage(
      _preferences.getString(TextSizePreference.preferenceKey),
    );
  }

  Future<void> save(TextSizePreference preference) {
    return _preferences.setString(
      TextSizePreference.preferenceKey,
      preference.storageValue,
    );
  }
}

@immutable
class _MultiplierTextScaler extends TextScaler {
  const _MultiplierTextScaler(this.systemTextScaler, this.multiplier)
    : assert(
        multiplier >= TextSizePreference.minimumExplicitMultiplier &&
            multiplier <= TextSizePreference.maximumExplicitMultiplier,
      );

  final TextScaler systemTextScaler;
  final double multiplier;

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  double scale(double fontSize) =>
      systemTextScaler.scale(fontSize) * multiplier;

  @override
  bool operator ==(Object other) {
    return other is _MultiplierTextScaler &&
        other.systemTextScaler == systemTextScaler &&
        other.multiplier == multiplier;
  }

  @override
  int get hashCode => Object.hash(systemTextScaler, multiplier);
}

bool _rustPrefsInitStarted = false;

void _noteRustPrefsFailure() {
  if (!_rustPrefsInitStarted) {
    _rustPrefsInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}
