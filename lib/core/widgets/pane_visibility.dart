import 'package:flutter/widgets.dart';

import '../../src/rust/api/screen_pane.dart' as rust_pane;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class PaneVisibilityPlanError extends StateError {
  PaneVisibilityPlanError(super.message);
}

T _panePlan<T>(T Function() call) {
  try {
    return call();
  } on PaneVisibilityPlanError {
    rethrow;
  } catch (err) {
    throw PaneVisibilityPlanError('plan failed: $err');
  }
}

/// Exposes whether the pane it wraps is currently visible.
///
/// Widgets that poll or hold active presence read this so hidden panes pause
/// their background work. Standalone hosts without a visibility wrapper see
/// `true`.
class HermesPaneVisibility extends InheritedWidget {
  const HermesPaneVisibility({
    required this.active,
    required super.child,
    super.key,
  });

  /// Whether this pane is currently active/visible.
  final bool active;

  /// True when the calling pane is active/visible.
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<HermesPaneVisibility>()
          ?.active ??
      true;

  @override
  bool updateShouldNotify(HermesPaneVisibility oldWidget) {
    final code = _panePlan(
      () => rust_pane.paneNotifyCode(
        oldActive: oldWidget.active,
        newActive: active,
      ),
    );
    final want = oldWidget.active != active;
    if (code != (want ? 1 : 0)) {
      throw PaneVisibilityPlanError('pane notify mismatch: $code');
    }
    return want;
  }
}
