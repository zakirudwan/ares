import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../../src/rust/api/scope_keys.dart' as rust_scope;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/session.dart';

bool _rustScopeInitStarted = false;

void _noteRustScopeFailure() {
  if (!_rustScopeInitStarted) {
    _rustScopeInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// A temporary draft ID is not a shareable gateway identifier.
bool canCopySessionId(Session session) {
  try {
    final code = rust_scope.canCopySessionIdCode(
      isLocalDraft: session.isLocalDraft,
      id: session.id,
    );
    if (code >= 0) return code == 1;
  } catch (_) {
    _noteRustScopeFailure();
  }
  return !session.isLocalDraft && session.id.trim().isNotEmpty;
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
