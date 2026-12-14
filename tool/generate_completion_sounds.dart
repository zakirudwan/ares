// Checks the bundled completion sounds agree with each other.
//
//   dart run tool/generate_completion_sounds.dart --check  # exit 1 on drift
//
// The tones are synthesised in the Rust core (completion_tones.dart is a
// Rust-only wrapper), so this plain-Dart tool cannot regenerate them;
// test/completion_tones_test.dart checks the bundled WAVs against the
// Rust output byte for byte. Regenerate by writing completionToneWav
// bytes from a flutter test/tool run with the native library loaded.
import 'dart:io';

import 'package:hermes_android/core/services/completion_tones.dart';

/// Every bundled copy, relative to the repository root.
const bundledCompletionSounds = <String, CompletionTone>{
  'android/app/src/main/res/raw/ares_mail.wav': CompletionTone.mail,
  'android/app/src/main/res/raw/ares_reminder.wav': CompletionTone.reminder,
  'ios/Runner/ares_mail.wav': CompletionTone.mail,
  'ios/Runner/ares_reminder.wav': CompletionTone.reminder,
  'macos/Runner/ares_mail.wav': CompletionTone.mail,
  'macos/Runner/ares_reminder.wav': CompletionTone.reminder,
};

void main(List<String> args) {
  if (!args.contains('--check')) {
    stderr.writeln(
      'check-only: tones are synthesised in Rust; run with --check, or '
      'regenerate from a flutter run with the native library loaded.',
    );
    exitCode = 2;
    return;
  }
  var drift = false;
  final first = <CompletionTone, List<int>>{};
  for (final MapEntry(key: path, value: tone)
      in bundledCompletionSounds.entries) {
    final file = File(path);
    if (!file.existsSync()) {
      stderr.writeln('$path missing');
      drift = true;
      continue;
    }
    final bytes = file.readAsBytesSync();
    final reference = first[tone];
    if (reference == null) {
      first[tone] = bytes;
    } else if (!_equal(reference, bytes)) {
      stderr.writeln('$path differs from the other ${tone.name} copies');
      drift = true;
    }
  }
  if (drift) exitCode = 1;
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
