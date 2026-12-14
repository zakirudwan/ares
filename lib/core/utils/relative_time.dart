/// Compact relative time shared by conversation rows and activity lists.
///
/// The Gateway timestamps are seconds since the epoch; `now` is injectable
/// so window boundaries stay deterministic in widget tests.
library;

import '../../src/rust/api/layout_time.dart' as rust_layout;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class RelativeTimePlanError extends StateError {
  RelativeTimePlanError(super.message);
}

T _relativeTimePlan<T>(T Function() call) {
  try {
    return call();
  } on RelativeTimePlanError {
    rethrow;
  } catch (err) {
    throw RelativeTimePlanError('plan failed: $err');
  }
}

String formatRelativeTime(DateTime now, double lastActiveSeconds) {
  final activity = DateTime.fromMillisecondsSinceEpoch(
    (lastActiveSeconds * 1000).round(),
  );
  final plan = _relativeTimePlan(
    () => rust_layout.relativeTimePlan(
      nowMs: now.millisecondsSinceEpoch.toDouble(),
      activityMs: activity.millisecondsSinceEpoch.toDouble(),
    ),
  );
  if (plan.length != 2) {
    throw RelativeTimePlanError('relative time plan malformed: $plan');
  }
  final result = switch (plan[0]) {
    0 => 'now',
    1 => '${plan[1]}m',
    2 => '${plan[1]}h',
    3 => '${plan[1]}d',
    4 => '${activity.day}/${activity.month}',
    _ => throw RelativeTimePlanError('relative time code: ${plan[0]}'),
  };
  if (result != _dartFormatRelativeTime(now, activity)) {
    throw RelativeTimePlanError('relative time plan mismatch: $plan');
  }
  return result;
}

String _dartFormatRelativeTime(DateTime now, DateTime activity) {
  final elapsed = now.difference(activity);
  if (elapsed.inMinutes < 1) return 'now';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes}m';
  if (elapsed.inDays < 1) return '${elapsed.inHours}h';
  if (elapsed.inDays < 7) return '${elapsed.inDays}d';
  return '${activity.day}/${activity.month}';
}
