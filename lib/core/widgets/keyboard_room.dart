import 'package:flutter/widgets.dart';

import '../../src/rust/api/keyboard_room.dart' as rust_keyboard;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class KeyboardRoomPlanError extends StateError {
  KeyboardRoomPlanError(super.message);
}

T _keyboardPlan<T>(T Function() call) {
  try {
    return call();
  } on KeyboardRoomPlanError {
    rethrow;
  } catch (err) {
    throw KeyboardRoomPlanError('plan failed: $err');
  }
}

/// Fold mask while typing: bit 1 workspace strip, bit 2
/// workspace bar, bit 4 chat chrome, bit 8 composer status.
int keyboardFoldMask({required bool typing, required double room}) {
  final want = !typing
      ? 0
      : (room < foldWorkspaceStripBelow ? 1 : 0) |
            (room < foldWorkspaceBarBelow ? 2 : 0) |
            (room < foldChatChromeBelow ? 4 : 0) |
            (room < foldComposerStatusBelow ? 8 : 0);
  final mask = _keyboardPlan(
    () => rust_keyboard.keyboardFoldMask(typing: typing, room: room),
  );
  if (mask != want) throw KeyboardRoomPlanError('fold mask mismatch: $mask');
  return mask;
}

/// The on-screen keyboard's height over this window, in logical pixels.
///
/// Unlike `MediaQuery.viewInsetsOf`, this also sees a keyboard that an
/// ancestor Scaffold has already resized for: that Scaffold removes the
/// bottom inset from its body's MediaQuery, so a chat nested in it (a
/// Parallel workspace pane, a tab of another page) would otherwise never
/// know the keyboard is up and keep chrome it has no room for.
double keyboardHeightOf(BuildContext context) {
  final local = MediaQuery.viewInsetsOf(context).bottom;
  final view = View.maybeOf(context);
  final want = local > 0
      ? local
      : (view == null || view.devicePixelRatio <= 0)
      ? 0.0
      : view.viewInsets.bottom / view.devicePixelRatio;
  final plan = _keyboardPlan(
    () => rust_keyboard.keyboardHeightPlan(
      localBottom: local,
      hasView: view != null,
      viewInsetsBottom: view?.viewInsets.bottom ?? 0,
      devicePixelRatio: view?.devicePixelRatio ?? 0,
    ),
  );
  if (plan != want && !(plan.isNaN && want.isNaN)) {
    throw KeyboardRoomPlanError('keyboard height mismatch: $plan');
  }
  return plan;
}

/// Under this much height above the keyboard (the whole chat, its own app
/// bar included), a chat folds its header chrome while the keyboard is up.
const double foldChatChromeBelow = 440;

/// Under this much height for the transcript and composer together, the
/// composer folds its model/status row while the keyboard is up.
const double foldComposerStatusBelow = 200;

/// Under this much height above the keyboard, a workspace folds its tab
/// strip and pane switcher while the keyboard is up.
const double foldWorkspaceStripBelow = 480;

/// Under this much height above the keyboard, a workspace also folds its
/// own app bar while the keyboard is up (landscape phones).
const double foldWorkspaceBarBelow = 280;
