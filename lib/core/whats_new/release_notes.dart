// The in-app "What's new" notes, newest release first.
//
// Every release adds its entry at the top: test/release_identity_test.dart
// fails when the first entry is not the pubspec version. Keep earlier
// entries of the same release line so a user who skipped one still sees it.
import 'package:flutter/foundation.dart';

import '../../l10n/app_localizations.dart';
import '../../src/rust/api/preview_release.dart' as rust_preview;

class ReleaseNoteItem {
  const ReleaseNoteItem(this.text, {this.platforms});

  final String Function(AppLocalizations l10n) text;

  /// Platforms the item applies to; null means every platform.
  final Set<TargetPlatform>? platforms;
}

class ReleaseNote {
  const ReleaseNote(this.version, this.items);

  final String version;
  final List<ReleaseNoteItem> items;
}

String _nextgen510(AppLocalizations l) => l.whats_new_510_nextgen;
String _picker510(AppLocalizations l) => l.whats_new_510_picker;
String _slider510(AppLocalizations l) => l.whats_new_510_slider;
String _notifications510(AppLocalizations l) => l.whats_new_510_notifications;
String _phoneUse510(AppLocalizations l) => l.whats_new_510_phone_use;
String _phoneUse510Ios(AppLocalizations l) => l.whats_new_510_phone_use_ios;

const List<ReleaseNote> releaseNotes = [
  ReleaseNote('1.1.0', [ReleaseNoteItem(_slider510)]),
  ReleaseNote('1.0.0', [
    ReleaseNoteItem(_nextgen510),
    ReleaseNoteItem(_picker510),
    ReleaseNoteItem(_slider510),
    ReleaseNoteItem(_notifications510),
    ReleaseNoteItem(_phoneUse510, platforms: {TargetPlatform.android}),
    ReleaseNoteItem(_phoneUse510Ios, platforms: {TargetPlatform.iOS}),
  ]),
];

/// Negative, zero or positive as [a] is older than, equal to or newer than
/// [b]. Compares the dotted numbers; anything after a `-` or `+` is ignored.
/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ReleaseNotesPlanError extends StateError {
  ReleaseNotesPlanError(super.message);
}

T _releasePlan<T>(T Function() call) {
  try {
    return call();
  } on ReleaseNotesPlanError {
    rethrow;
  } catch (err) {
    throw ReleaseNotesPlanError('plan failed: $err');
  }
}

int compareReleaseVersions(String a, String b) {
  List<int> parts(String v) => [
    for (final p in v.split(RegExp(r'[-+]')).first.split('.'))
      int.tryParse(p) ?? 0,
  ];
  final x = parts(a);
  final y = parts(b);
  var want = 0;
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) {
      want = d;
      break;
    }
  }
  final code = _releasePlan(
    () => rust_preview.compareReleaseVersionsCode(a: a, b: b),
  );
  // Decline sah: non-ASCII version keeps Dart plain parse.
  if (code == null) {
    if ('$a$b'.codeUnits.every((unit) => unit <= 127)) {
      throw ReleaseNotesPlanError('version declined plain input');
    }
    return want;
  }
  final clamped = want.clamp(-2147483648, 2147483647);
  if (code != clamped) {
    throw ReleaseNotesPlanError('version mismatch: $code');
  }
  return code;
}
