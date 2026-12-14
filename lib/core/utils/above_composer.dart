import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../src/rust/api/layout_time.dart' as rust_layout;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class AboveComposerPlanError extends StateError {
  AboveComposerPlanError(super.message);
}

T _aboveComposerPlan<T>(T Function() call) {
  try {
    return call();
  } on AboveComposerPlanError {
    rethrow;
  } catch (err) {
    throw AboveComposerPlanError('plan failed: $err');
  }
}

/// The tallest a card stacked above the composer may be. Classic's Kanban
/// strip uses it; it is the same rule as NextGen's `ngAboveComposerMaxHeight`
/// (lib/nextgen/ui/session_dock.dart), which core code cannot import.
///
/// [available] is the height the chat body really has: Scaffold has already
/// taken the on-screen keyboard off it. Never use the window height: it does
/// not shrink when the keyboard opens, and Scaffold also removes the keyboard
/// from the MediaQuery its body sees, so a share of the window pushed the
/// composer under the keyboard. The keyboard itself is read from the View,
/// which Scaffold leaves untouched. With no bounded [available] (a card shown
/// on its own), the window less the keyboard and status bar is used.
double aboveComposerMaxHeight(
  BuildContext context, {
  double available = double.infinity,
  required double fraction,
  double? withKeyboard,
}) {
  final media = MediaQuery.of(context);
  final view = View.maybeOf(context);
  final viewKeyboard = view == null
      ? 0.0
      : view.viewInsets.bottom / view.devicePixelRatio;
  final keyboard = math.max(media.viewInsets.bottom, viewKeyboard);
  final height = available.isFinite
      ? available
      : math.max(0.0, media.size.height - keyboard - media.padding.top);
  final want = height * (keyboard > 0 ? (withKeyboard ?? fraction) : fraction);
  final plan = _aboveComposerPlan(
    () => rust_layout.aboveComposerHeightPlan(
      available: available,
      fraction: fraction,
      hasWithKeyboard: withKeyboard != null,
      withKeyboard: withKeyboard ?? 0,
      mediaHeight: media.size.height,
      mediaKeyboard: media.viewInsets.bottom,
      viewKeyboard: viewKeyboard,
      paddingTop: media.padding.top,
    ),
  );
  // Decline sah: any NaN input (even unused withKeyboard) keeps Dart plain.
  if (plan.isNaN) {
    final anyNaN = [
      available,
      fraction,
      withKeyboard ?? 0,
      media.size.height,
      media.viewInsets.bottom,
      viewKeyboard,
      media.padding.top,
    ].any((value) => value.isNaN);
    if (!anyNaN) throw AboveComposerPlanError('height declined finite input');
    return want;
  }
  if (plan != want) throw AboveComposerPlanError('height mismatch: $plan');
  return plan;
}
