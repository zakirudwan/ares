import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../../src/rust/api/scope_keys.dart' as rust_scope;
import '../models/session.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class CopySessionPlanError extends StateError {
  CopySessionPlanError(super.message);
}

T _copySessionPlan<T>(T Function() call) {
  try {
    return call();
  } on CopySessionPlanError {
    rethrow;
  } catch (err) {
    throw CopySessionPlanError('plan failed: $err');
  }
}

/// A temporary draft ID is not a shareable gateway identifier.
bool canCopySessionId(Session session) {
  final code = _copySessionPlan(
    () => rust_scope.canCopySessionIdCode(
      isLocalDraft: session.isLocalDraft,
      id: session.id,
    ),
  );
  final want = !session.isLocalDraft && session.id.trim().isNotEmpty;
  // Decline sah: non-ASCII id keeps Dart trim semantics.
  if (code == -1) {
    if (session.id.codeUnits.every((unit) => unit <= 127)) {
      throw CopySessionPlanError('copy declined plain input');
    }
    return want;
  }
  if (code != (want ? 1 : 0)) {
    throw CopySessionPlanError('copy plan mismatch: $code');
  }
  return want;
}

Future<void> copySessionId(BuildContext context, Session session) async {
  if (!canCopySessionId(session)) return;
  var copied = false;
  try {
    await Clipboard.setData(ClipboardData(text: session.id));
    copied = true;
  } on PlatformException {
    // Clipboard access can be denied by the host.
  } on MissingPluginException {
    // A client without a clipboard backend must not claim success.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        copied ? context.l10n.ng_copied : context.l10n.copy_session_id_failed,
      ),
    ),
  );
}
