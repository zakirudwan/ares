/// Compact relative time shared by conversation rows and activity lists.
///
/// The Gateway timestamps are seconds since the epoch; `now` is injectable
/// so window boundaries stay deterministic in widget tests.
library;

import '../../src/rust/api/layout_time.dart' as rust_layout;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustLayoutInitStarted = false;

void _noteRustLayoutFailure() {
  if (!_rustLayoutInitStarted) {
    _rustLayoutInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

String formatRelativeTime(DateTime now, double lastActiveSeconds) {
  final activity = DateTime.fromMillisecondsSinceEpoch(
    (lastActiveSeconds * 1000).round(),
  );
  try {
    final plan = rust_layout.relativeTimePlan(
      nowMs: now.millisecondsSinceEpoch.toDouble(),
      activityMs: activity.millisecondsSinceEpoch.toDouble(),
    );
    if (plan.length == 2) {
      return switch (plan[0]) {
        0 => 'now',
        1 => '${plan[1]}m',
        2 => '${plan[1]}h',
        3 => '${plan[1]}d',
        _ => '${activity.day}/${activity.month}',
      };
    }
  } catch (_) {
    _noteRustLayoutFailure();
  }
  return _dartFormatRelativeTime(now, activity);
}

String _dartFormatRelativeTime(DateTime now, DateTime activity) {
  final elapsed = now.difference(activity);
  if (elapsed.inMinutes < 1) return 'now';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes}m';
  if (elapsed.inDays < 1) return '${elapsed.inHours}h';
  if (elapsed.inDays < 7) return '${elapsed.inDays}d';
  return '${activity.day}/${activity.month}';
}
