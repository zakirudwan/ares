/// Retry of a turn the gateway already accepted, as Desktop's regenerate
/// (`runReload` in use-prompt-actions/index.ts): the same prompt again with
/// a durable truncation target, so the failed turn is replaced rather than
/// repeated. A plain second `prompt.submit` would append a duplicate turn.
library;

import '../../src/rust/api/regenerate.dart' as rust_regenerate;
import '../models/background_report.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class RegeneratePlanError extends StateError {
  RegeneratePlanError(super.message);
}

T _regenPlan<T>(T Function() call) {
  try {
    return call();
  } on RegeneratePlanError {
    rethrow;
  } catch (err) {
    throw RegeneratePlanError('plan failed: $err');
  }
}

typedef GatewayRpc =
    Future<Map<String, dynamic>> Function(
      String method,
      Map<String, dynamic> params,
    );

/// Desktop's `truncateSubmitParams` (b7ee21c14e
/// apps/desktop/src/app/session/hooks/use-prompt-actions/rewind.ts:174-197):
/// `confirm_truncate` states that this submit really is a rewind, edit or
/// regenerate; the cut is the user [ordinal] and/or the durable [rowId].
/// Only an ordinal-0 cut (an empty transcript) adds `confirm_empty_truncate`.
/// The builder for a truncating action that is not a retry; Ares's only
/// truncating action today is retry/regenerate ([regenerateSubmitParams]).
Map<String, Object> truncateSubmitParams({int? ordinal, int? rowId}) {
  final hasOrdinal = ordinal != null && ordinal >= 0;
  final want = (!hasOrdinal && rowId == null)
      ? 0
      : 1 |
            (hasOrdinal ? 2 : 0) |
            (rowId != null ? 4 : 0) |
            (ordinal == 0 ? 8 : 0);
  final plan = _regenPlan(
    () => rust_regenerate.regenerateTruncatePlan(
      ordinal: ordinal ?? -1,
      hasRowId: rowId != null,
    ),
  );
  if (plan != want) {
    throw RegeneratePlanError('truncate plan mismatch: $plan');
  }
  if (plan == 0) return const {};
  return {
    if (plan & 1 != 0) 'confirm_truncate': true,
    if (plan & 2 != 0) 'truncate_before_user_ordinal': ordinal!,
    if (plan & 4 != 0) 'truncate_before_row_id': rowId!,
    if (plan & 8 != 0) 'confirm_empty_truncate': true,
  };
}

/// Retry/regenerate's submit params, as Desktop's `runReload` sends them
/// through `runRewindSubmit` (rewind.ts:275-369). With the durable row
/// resolved, the tail-local ordinal is dropped (rewind.ts:313-324: a
/// client-side ordinal can disagree with the gateway's and trip its
/// cross-check), so the params are [truncateSubmitParams] for the row alone
/// plus `confirm_empty_truncate` on every resolved-row submit
/// (rewind.ts:361-369): the durable target is authoritative, a cut at the
/// first active turn is allowed, and the gateway ignores the flag when the
/// kept prefix is non-empty.
Map<String, Object> regenerateSubmitParams(int rowId) => {
  ...truncateSubmitParams(rowId: rowId),
  'confirm_empty_truncate': true,
};

/// The turn to regenerate: its durable row id and its place among the
/// session's durable user rows (0 = the first turn).
typedef RegenerateTarget = ({int rowId, int ordinal});

/// The turn to regenerate: the newest persisted user row of [sessionId]
/// (`session.history` stamps `row_id` on each), and only when its text is
/// [text]. Anything else (a failed read, an unpersisted turn, an older
/// identical prompt) is null: the caller must not guess a cut and must not
/// fall back to a plain resend.
///
/// A history that starts mid-transcript can only call a later turn the
/// first, never the first turn a later one: at worst
/// `confirm_empty_truncate` goes out where the gateway ignores it (a
/// non-empty prefix).
Future<RegenerateTarget?> resolveRegenerateTarget({
  required GatewayRpc rpc,
  required String sessionId,
  required String text,
}) async {
  final wanted = text.trim();
  if (wanted.isEmpty) return null;
  Map<String, dynamic> reply;
  try {
    reply = await rpc('session.history', {'session_id': sessionId});
  } catch (_) {
    return null;
  }
  final messages = reply['messages'];
  if (messages is! List) return null;
  final flags = [
    for (final row in messages)
      (row is Map && row['role'] == 'user' ? 1 : 0) |
          // Tier 14: a hidden display row (display_kind hidden /
          // malformed, model_only carrier) is never the truncate
          // target, exactly like any other display_kind row.
          (row is Map &&
                  (row['display_kind'] != null ||
                      BackgroundReport.isHiddenDisplayRow(row))
              ? 2
              : 0) |
          (row is Map && row['row_id'] is int ? 4 : 0),
  ];
  final picked = _regenPlan(
    () => rust_regenerate.regenerateNewestUserRow(flags: flags),
  );
  // Exact oracle: newest qualifying row and its ordinal among qualifiers.
  var wantIndex = -1;
  var wantOrdinal = -1;
  for (var i = 0; i < flags.length; i++) {
    if (flags[i] == 5) {
      wantIndex = i;
      wantOrdinal++;
    }
  }
  if (wantIndex < 0) {
    if (picked.isNotEmpty) {
      throw RegeneratePlanError('newest row plan mismatch: $picked');
    }
    return null;
  }
  if (picked.length != 2 ||
      picked[0] != wantIndex ||
      picked[1] != wantOrdinal) {
    throw RegeneratePlanError('newest row plan mismatch: $picked');
  }
  final newest = messages[picked[0]] as Map<dynamic, dynamic>;
  final ordinal = picked[1];
  // A present display projection is the only text, and only as
  // a String; otherwise text??content, only as a String. A
  // malformed projection/carrier never stringifies into a match.
  final rawBody = newest.containsKey('display_content')
      ? newest['display_content']
      : (newest['text'] ?? newest['content']);
  final body = rawBody is String ? rawBody.trim() : '';
  if (body != wanted) return null;
  return (rowId: newest['row_id'] as int, ordinal: ordinal);
}

/// [resolveRegenerateTarget]'s row id alone.
Future<int?> resolveRegenerateRow({
  required GatewayRpc rpc,
  required String sessionId,
  required String text,
}) async => (await resolveRegenerateTarget(
  rpc: rpc,
  sessionId: sessionId,
  text: text,
))?.rowId;
