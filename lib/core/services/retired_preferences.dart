import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/retired_search.dart' as rust_retired;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustRetiredInitStarted = false;

void _noteRustRetiredFailure() {
  if (!_rustRetiredInitStarted) {
    _rustRetiredInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Preference keys written by features that no longer exist.
///
/// The GitHub update check (removed in 4.0.18) kept its throttle, cached
/// release, skipped version and launch switch here.
const retiredPreferenceKeys = <String>[
  'app_update_last_check_v1',
  'app_update_etag_v1',
  'app_update_cached_release_v1',
  'app_update_skipped_version_v1',
  'app_update_check_on_launch_v1',
];

/// Deletes [retiredPreferenceKeys]. Safe to run on every launch: a missing
/// key costs nothing, and a failure only leaves unused data behind.
Future<void> clearRetiredPreferences(SharedPreferences preferences) async {
  List<int>? plan;
  try {
    plan = rust_retired.retiredRemovePlan(
      keys: retiredPreferenceKeys,
      present: [
        for (final key in retiredPreferenceKeys) preferences.containsKey(key),
      ],
    );
    if (plan.contains(-1)) plan = null;
  } catch (_) {
    _noteRustRetiredFailure();
  }
  final indices =
      plan ??
      [
        for (var i = 0; i < retiredPreferenceKeys.length; i++)
          if (preferences.containsKey(retiredPreferenceKeys[i])) i,
      ];
  for (final i in indices) {
    try {
      await preferences.remove(retiredPreferenceKeys[i]);
    } catch (_) {}
  }
}
