// The in-app "What's new" notes, newest release first.
//
// Every release adds its entry at the top: test/release_identity_test.dart
// fails when the first entry is not the pubspec version. Keep earlier
// entries of the same release line so a user who skipped one still sees it.
import 'package:flutter/foundation.dart';

import '../../l10n/app_localizations.dart';
import '../../src/rust/api/preview_release.dart' as rust_preview;
import '../../src/rust/frb_generated.dart' show RustLib;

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
  ReleaseNote('1.1.0', [
    ReleaseNoteItem(_slider510),
  ]),
  ReleaseNote('1.0.0', [
    ReleaseNoteItem(_nextgen510),
    ReleaseNoteItem(_picker510),
    ReleaseNoteItem(_slider510),
    ReleaseNoteItem(_notifications510),
    ReleaseNoteItem(
      _phoneUse510,
      platforms: {TargetPlatform.android},
    ),
    ReleaseNoteItem(
      _phoneUse510Ios,
      platforms: {TargetPlatform.iOS},
    ),
  ]),
];

/// Negative, zero or positive as [a] is older than, equal to or newer than
/// [b]. Compares the dotted numbers; anything after a `-` or `+` is ignored.
bool _rustReleaseInitStarted = false;

void _noteRustReleaseFailure() {
  if (!_rustReleaseInitStarted) {
    _rustReleaseInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

int compareReleaseVersions(String a, String b) {
  try {
    final code = rust_preview.compareReleaseVersionsCode(a: a, b: b);
    if (code != null) return code;
  } catch (_) {
    _noteRustReleaseFailure();
  }
  List<int> parts(String v) => [
    for (final p in v.split(RegExp(r'[-+]')).first.split('.'))
      int.tryParse(p) ?? 0,
  ];
  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}
