/// Window-size-driven adaptive layout breakpoints shared by the Classic and
/// NextGen shells on every platform (phone, foldable, tablet, desktop).
///
/// Layout is decided strictly by the current window width — never by a
/// device-name or model check — so the same code serves an unfolded foldable,
/// an iPad in Split View, and an arbitrarily resized Mac window.
library;

import 'package:flutter/widgets.dart';

import '../../src/rust/api/adaptive_platform.dart' as rust_adaptive;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class AdaptiveLayoutPlanError extends StateError {
  AdaptiveLayoutPlanError(super.message);
}

T _adaptivePlan<T>(T Function() call) {
  try {
    return call();
  } on AdaptiveLayoutPlanError {
    rethrow;
  } catch (err) {
    throw AdaptiveLayoutPlanError('plan failed: $err');
  }
}

/// The three adaptive size classes the Apple port (and Android foldables)
/// share.
enum AdaptiveSizeClass {
  /// Phone / compact outer window: normal stacked navigation.
  compact,

  /// Medium window (large phone landscape, small tablet, half Split View):
  /// a navigation rail / sidebar where appropriate.
  medium,

  /// Wide window with useful height (unfolded foldable, iPad landscape, Mac):
  /// list+detail / two-pane / docked sidebar.
  expanded,
}

/// Breakpoints in logical points, per the Apple port contract.
abstract final class AdaptiveBreakpoints {
  /// Below this width the window is compact (phone navigation/stack).
  static const double medium = 600;

  /// At or above this width (with useful height) the window is expanded
  /// (two-pane / docked sidebar).
  static const double expanded = 840;

  /// Minimum height for a productive multi-column / two-pane layout. Below
  /// this an otherwise-wide window falls back to the medium rail so a short
  /// landscape phone does not get a cramped split view.
  static const double expandedMinHeight = 480;

  /// Width of the docked NextGen sessions sidebar / Classic detail rail.
  static const double dockedSidebarWidth = 300;
}

/// Classifies a window [size] into an [AdaptiveSizeClass].
AdaptiveSizeClass adaptiveSizeClassOf(Size size) {
  final want =
      (size.width >= AdaptiveBreakpoints.expanded &&
          size.height >= AdaptiveBreakpoints.expandedMinHeight)
      ? AdaptiveSizeClass.expanded
      : size.width >= AdaptiveBreakpoints.medium
      ? AdaptiveSizeClass.medium
      : AdaptiveSizeClass.compact;
  final code = _adaptivePlan(
    () => rust_adaptive.adaptiveSizeClassCode(
      width: size.width,
      height: size.height,
    ),
  );
  final wantCode = switch (want) {
    AdaptiveSizeClass.expanded => 2,
    AdaptiveSizeClass.medium => 1,
    AdaptiveSizeClass.compact => 0,
  };
  if (code != wantCode) {
    throw AdaptiveLayoutPlanError('size class mismatch: $code');
  }
  return want;
}

/// Convenience accessor reading the current [MediaQuery] window size.
AdaptiveSizeClass adaptiveSizeClassOfContext(BuildContext context) =>
    adaptiveSizeClassOf(MediaQuery.sizeOf(context));

/// Whether the window is wide enough (and tall enough) for a docked
/// two-pane / list+detail layout.
bool isExpandedWindow(BuildContext context) =>
    adaptiveSizeClassOfContext(context) == AdaptiveSizeClass.expanded;
