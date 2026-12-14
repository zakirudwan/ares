// Responsive layout helpers.
// Breakpoints: phone < 600dp, tablet >= 600dp.
import 'package:flutter/material.dart';

import '../../src/rust/api/layout_time.dart' as rust_layout;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class LayoutPlanError extends StateError {
  LayoutPlanError(super.message);
}

T _layoutPlan<T>(T Function() call) {
  try {
    return call();
  } on LayoutPlanError {
    rethrow;
  } catch (err) {
    throw LayoutPlanError('plan failed: $err');
  }
}

class Responsive {
  /// 600dp breakpoint — the Material Design standard for phone/tablet.
  static const double tabletBreakpoint = 600;

  /// Whether the current screen is wide enough for tablet layout.
  static bool isTablet(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final plan = _layoutPlan(() => rust_layout.layoutIsTablet(width: width));
    if (plan != (width >= tabletBreakpoint)) {
      throw LayoutPlanError('isTablet plan mismatch');
    }
    return plan;
  }

  /// Returns appropriate cross-axis count for grid layouts.
  static int gridColumns(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final want = width >= 1200
        ? 4
        : width >= 900
        ? 3
        : width >= 600
        ? 2
        : 1;
    final plan = _layoutPlan(() => rust_layout.layoutGridColumns(width: width));
    if (plan != want) throw LayoutPlanError('gridColumns mismatch: $plan');
    return plan;
  }
}
