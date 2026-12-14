import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/retired_search.dart' as rust_retired;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class RetiredPreferencesPlanError extends StateError {
  RetiredPreferencesPlanError(super.message);
}

T _retiredPlan<T>(T Function() call) {
  try {
    return call();
  } on RetiredPreferencesPlanError {
    rethrow;
  } catch (err) {
    throw RetiredPreferencesPlanError('plan failed: $err');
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
  final present = [
    for (final key in retiredPreferenceKeys) preferences.containsKey(key),
  ];
  final want = [
    for (var i = 0; i < retiredPreferenceKeys.length; i++)
      if (present[i]) i,
  ];
  final plan = _retiredPlan(
    () => rust_retired.retiredRemovePlan(
      keys: retiredPreferenceKeys,
      present: present,
    ),
  );
  if (plan.length != want.length ||
      plan.asMap().entries.any((e) => e.value != want[e.key])) {
    throw RetiredPreferencesPlanError('retired mismatch: $plan');
  }
  final indices = plan;
  for (final i in indices) {
    try {
      await preferences.remove(retiredPreferenceKeys[i]);
    } catch (_) {}
  }
}
