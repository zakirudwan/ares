import 'dart:typed_data';

import '../../src/rust/api/completion_tones.dart' as rust_tones;

/// Ares's own completion tones, synthesised in Rust. No recorded or
/// third-party audio is involved.
///
/// [mail] and [reminder] are also bundled as `ares_mail.wav` and
/// `ares_reminder.wav` for notification sounds (Android `res/raw`, the iOS
/// and macOS app bundles); a test checks they match byte for byte.
/// [chime] is the in-app cue for the "System default" choice: an app cannot
/// play the platform's notification sound itself.
enum CompletionTone { chime, mail, reminder }

/// Sample rate of every tone: mono, 16-bit PCM.
const completionToneSampleRate = 22050;

/// Rust tone synthesis failed or returned malformed bytes.
final class CompletionTonePlanError extends StateError {
  CompletionTonePlanError(super.message);
}

/// The tone as a complete WAV file (RIFF, PCM, no metadata chunks),
/// synthesised in Rust with deterministic bytes.
Uint8List completionToneWav(CompletionTone tone) {
  final Uint8List wav;
  try {
    wav = rust_tones.completionToneWav(toneIndex: tone.index);
  } catch (e) {
    throw CompletionTonePlanError('tone plan native failure: $e');
  }
  // Golden length/sums recorded from the original synthesis; a swapped
  // or truncated tone cannot pass.
  const golden = <(int, int, int)>[
    (13274, 1646731, 10772075365),
    (15038, 1889133, 14010701031),
    (18566, 2330477, 21453660898),
  ];
  var sum = 0;
  var weighted = 0;
  for (var i = 0; i < wav.length; i++) {
    sum += wav[i];
    weighted += wav[i] * (i + 1);
  }
  final want = golden[tone.index];
  if (wav.length != want.$1 || sum != want.$2 || weighted != want.$3) {
    throw CompletionTonePlanError('tone plan malformed');
  }
  return wav;
}
