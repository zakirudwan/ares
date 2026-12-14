/// Speech-recognition locale derived from the voice the user picked in
/// Settings → Voice.
///
/// Both composers ask the platform recognizer for a language. Classic reads
/// the saved pair once while it initialises its voice engine; NextGen reads it
/// on demand. Keeping the derivation in one place stops the two interfaces
/// from drifting apart, which is how NextGen ended up starting dictation
/// without any locale and falling back to the device language.
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/locale.dart' as rust_locale;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class VoiceLocalePlanError extends StateError {
  VoiceLocalePlanError(super.message);
}

T _localePlan<T>(T Function() call) {
  try {
    return call();
  } on VoiceLocalePlanError {
    rethrow;
  } catch (err) {
    throw VoiceLocalePlanError('plan failed: $err');
  }
}

/// Converts a stored voice locale (`es-ES`) into the identifier the speech
/// plugin expects (`es_ES`). Returns null when no voice is selected, which
/// leaves the recognizer on its own default.
String? sttLocaleIdFromVoiceLocale(String? voiceLocale) {
  final want = _dartSttLocaleIdFromVoiceLocale(voiceLocale);
  final plan = _localePlan(
    () => rust_locale.sttLocaleIdPlan(voiceLocale: voiceLocale),
  );
  // Decline sah: non-ASCII locale keeps Dart trim.
  if (plan.isEmpty) {
    if ((voiceLocale ?? '').codeUnits.every((unit) => unit <= 127)) {
      throw VoiceLocalePlanError('locale declined plain input');
    }
    return want;
  }
  if (plan.length != 1 || plan.single != (want ?? '')) {
    throw VoiceLocalePlanError('locale mismatch');
  }
  return want;
}

String? _dartSttLocaleIdFromVoiceLocale(String? voiceLocale) {
  final locale = voiceLocale?.trim();
  if (locale == null || locale.isEmpty) return null;
  return locale.replaceAll('-', '_');
}

/// [sttLocaleIdFromVoiceLocale] for the currently selected voice.
String? sttLocaleIdFromPreferences(SharedPreferences prefs) =>
    sttLocaleIdFromVoiceLocale(prefs.getString('voice_locale'));
