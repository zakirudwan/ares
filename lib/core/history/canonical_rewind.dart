/// The canonical session authority's rewind, as Hermes Desktop sends it
/// (b7ee21c14e apps/desktop/src/api/canonical-protocol.ts:155-185 and
/// client.ts:509-520).
///
/// A Hermes 0.23+ gateway that advertises `session_authority` answers
/// `prompt.submit` through `CanonicalSubmitParams`, a closed key set with no
/// truncation keys: any of them is refused with `4001 invalid_params`. There
/// the cut is its own request, a revision-fenced `rewind` mutation on the
/// user row, followed by a plain submit. The legacy sidecar keeps the keys.
///
/// Pure helpers, no socket: the transport ([WsClient.send]) owns the wire.
library;

import '../../src/rust/api/rewind_profile.dart' as rust_rp;
import '../../src/rust/api/shadow_rewind.dart' as rust_sr;

class CanonicalRewindPlanError implements Exception {
  CanonicalRewindPlanError(this.message);
  final String message;
  @override
  String toString() => 'CanonicalRewindPlanError: $message';
}

/// Unpaired surrogates cannot cross FFI as a Rust String; decline.
bool _hasUnpairedSurrogate(String text) {
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= text.length) return true;
      final next = text.codeUnitAt(i + 1);
      if (next < 0xdc00 || next > 0xdfff) return true;
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

/// Desktop's `TRUNCATE_KEYS`: the legacy `prompt.submit` truncation keys
/// (edit, regenerate, restore). The deep-cut confirm guards the legacy
/// sidecar's implicit cut; the owner's rewind names its row and the user
/// already confirmed, so it is dropped as well.
const truncateKeys = <String>[
  'confirm_truncate',
  'confirm_empty_truncate',
  'confirm_deep_truncate',
  'truncate_before_row_id',
  'truncate_before_message_id',
  'truncate_before_user_ordinal',
  'rebind_survivor_row_ids',
];

/// The keys that name a cut. Only the durable row is an address the owner
/// accepts; a message id or an ordinal would be a guess.
const _targetKeys = <String>[
  'truncate_before_row_id',
  'truncate_before_message_id',
  'truncate_before_user_ordinal',
];

/// `JsonRpcError.reason` of a truncating submit that names no durable row.
const rewindTargetUnsavedReason = 'rewind_target_unsaved';

/// Desktop's refusal text for [rewindTargetUnsavedReason].
const rewindTargetUnsavedMessage =
    'This message is not saved yet; wait for it to settle, then edit it '
    'again';

/// `JsonRpcError.reason` of a rewind on a session whose revision or
/// execution generation this socket has not been told.
const rewindFencesUnknownReason = 'rewind_fences_unknown';

/// Desktop's refusal text for [rewindFencesUnknownReason].
const rewindFencesUnknownMessage =
    'Session revision unavailable; reopen the session before editing it';

/// A truncating submit names no durable row to cut at.
class RewindTargetUnsaved implements Exception {
  const RewindTargetUnsaved();

  @override
  String toString() => rewindTargetUnsavedMessage;
}

/// Desktop's `splitRewindSubmit`: the `session.rewind` request (null when
/// the submit names no cut) and the plain submit that follows it.
typedef RewindSubmitSplit = ({
  Map<String, dynamic>? rewind,
  Map<String, dynamic> submit,
});

/// Splits a truncating `prompt.submit` into the owner's rewind and a plain
/// submit, exactly as Desktop's `splitRewindSubmit`:
///
///  * no truncation key: null, the submit goes as it is;
///  * `truncate_before_row_id` a positive int: rewind to that row
///    (`{session_id, target_message_id, profile?}`), then the submit without
///    any truncation key;
///  * a message id or ordinal without a durable row: [RewindTargetUnsaved];
///  * only confirmation flags: the plain submit, no rewind.
RewindSubmitSplit? splitRewindSubmit(Map<String, dynamic> params) {
  final rowValue = params['truncate_before_row_id'];
  // Exact-oracle want, computed Dart-plain before any Rust call.
  final wantCode = !truncateKeys.any(params.containsKey)
      ? 0
      : (rowValue is int && rowValue > 0)
      ? 1
      : _targetKeys.any(params.containsKey)
      ? 2
      : 3;
  // Decline sah: row magnitude beyond exact f64 (Rust returns -1), or a
  // params key that cannot cross FFI as a Rust String.
  final decline =
      (rowValue is int &&
          (rowValue > 9007199254740992 || rowValue < -9007199254740992)) ||
      params.keys.any(_hasUnpairedSurrogate);
  if (!decline) {
    final int code;
    try {
      code = rust_rp.rewindSplitCode(
        keys: params.keys.toList(),
        rowIsInt: rowValue is int,
        row: rowValue is int ? rowValue.toDouble() : 0,
      );
    } catch (_) {
      throw CanonicalRewindPlanError('rewind split plan failed');
    }
    if (code == -1) {
      throw CanonicalRewindPlanError('rewind split decline without trigger');
    }
    if (code != wantCode) {
      throw CanonicalRewindPlanError('rewind split plan mismatch');
    }
  }
  if (wantCode == 0) return null;
  if (wantCode == 2) throw const RewindTargetUnsaved();
  final submit = <String, dynamic>{
    for (final entry in params.entries)
      if (!truncateKeys.contains(entry.key)) entry.key: entry.value,
  };
  return (
    rewind: wantCode == 1
        ? <String, dynamic>{
            'session_id': params['session_id'],
            'target_message_id': rowValue,
            if (params['profile'] != null) 'profile': params['profile'],
          }
        : null,
    submit: submit,
  );
}

/// The CAS `revision` a socket has been told for each session, as Desktop's
/// `CanonicalDesktopProtocol` keeps it: every fenced mutation presents it,
/// with the session's `execution_generation` (which the socket tracks from
/// its frames).
class CanonicalSessionRevisions {
  final Map<String, int> _revisions = {};

  // Shadow compare-only harness: Dart is the authority, Rust only
  // checks each note outcome. Anonymous slots per epoch, cap 512
  // poisons (never evicts), session ids never cross.
  final Map<String, int> _shadowSlots = {};
  int _shadowEpoch = 1;
  bool _shadowPoisoned = false;

  int? of(String sessionId) => _revisions[sessionId];

  void clear() {
    _revisions.clear();
    _shadowSlots.clear();
    _shadowPoisoned = false;
    if (_shadowEpoch >= 0x7fffffffffffffff) {
      _shadowPoisoned = true;
    } else {
      _shadowEpoch++;
    }
  }

  void _shadowCompare(
    int mode,
    bool matches,
    String sessionId,
    int revision,
    bool hadKnown,
    int known,
  ) {
    if (_shadowPoisoned) return;
    try {
      var slot = _shadowSlots[sessionId];
      if (slot == null) {
        final verdict = rust_sr.srSlotCode(
          slot: _shadowSlots.length,
          allocated: _shadowSlots.length,
        );
        if (verdict != 1) {
          _shadowPoisoned = true;
          return;
        }
        slot = _shadowSlots.length;
        _shadowSlots[sessionId] = slot;
      }
      final result = _revisions[sessionId];
      final code = rust_sr.srCompare(
        mode: mode,
        matches: matches,
        hasKnown: hadKnown,
        known: known,
        revision: revision,
        resultHas: result != null,
        result: result ?? 0,
      );
      if (code != 1) _shadowPoisoned = true;
    } catch (_) {
      // Shadow compare-only: native failure poisons, never throws.
      _shadowPoisoned = true;
    }
  }

  /// `session.info` states the revision; `session.updated` (another
  /// viewer's committed mutation) only ever moves it forwards.
  void _note(int mode, bool matches, String sessionId, int revision) {
    final hadKnown = _revisions.containsKey(sessionId);
    final known = _revisions[sessionId] ?? 0;
    // Exact-oracle want (mode 1 !matches never stores, unlike the old
    // Dart fallback raise).
    final wantStore = (mode == 0 || mode == 3)
        ? true
        : (mode == 1 && !matches)
        ? false
        : (!hadKnown || revision > known);
    final decline =
        revision > 9007199254740992 ||
        revision < -9007199254740992 ||
        (hadKnown && (known > 9007199254740992 || known < -9007199254740992));
    if (!decline) {
      final int code;
      try {
        code = rust_rp.rewindRevisionCode(
          mode: mode,
          matches: matches,
          hasKnown: hadKnown,
          known: known.toDouble(),
          revision: revision.toDouble(),
        );
      } catch (_) {
        throw CanonicalRewindPlanError('rewind revision plan failed');
      }
      if (code == -1) {
        throw CanonicalRewindPlanError(
          'rewind revision decline without trigger',
        );
      }
      if ((code == 1) != wantStore || (code != 0 && code != 1)) {
        throw CanonicalRewindPlanError('rewind revision plan mismatch');
      }
    }
    if (wantStore) _revisions[sessionId] = revision;
    _shadowCompare(mode, matches, sessionId, revision, hadKnown, known);
  }

  void noteEvent(String type, String? sessionId, Map<String, dynamic> payload) {
    if (sessionId == null || sessionId.isEmpty) return;
    final revision = payload['revision'];
    if (revision is! int) return;
    if (type == 'session.info') {
      _note(0, true, sessionId, revision);
    } else if (type == 'session.updated') {
      // The envelope session is authoritative when payload.session_id is
      // absent. A present value must be a non-empty String equal to the
      // envelope session; malformed or mismatched values decline the event.
      final payloadHasSessionId = payload.containsKey('session_id');
      final payloadSessionId = payload['session_id'];
      _note(
        1,
        !payloadHasSessionId ||
            (payloadSessionId is String &&
                payloadSessionId.isNotEmpty &&
                payloadSessionId == sessionId),
        sessionId,
        revision,
      );
    }
  }

  /// A reply that names its session and revision (a resume or create
  /// snapshot, a mutation receipt). An exact-retry mutation receipt replays
  /// its original revision, so a mutation never moves the value backwards.
  void noteResult(String method, Object? result) {
    if (result is! Map) return;
    final sessionId = result['session_id'];
    final revision = result['revision'];
    if (sessionId is! String || sessionId.isEmpty || revision is! int) return;
    if (method == 'session.mutate') {
      _note(2, true, sessionId, revision);
    } else {
      _note(3, true, sessionId, revision);
    }
  }

  /// A fence refusal names the owner's current revision: the next attempt
  /// presents it. Never backwards (an older refusal can arrive late).
  void noteRefusal(Object? sessionId, Object? data) {
    if (sessionId is! String || sessionId.isEmpty || data is! Map) return;
    if (!isFenceRefusal(data)) return;
    final revision = data['revision'];
    if (revision is int) {
      _note(4, true, sessionId, revision);
    }
  }
}

/// Whether an error's `data` is a fence refusal: nothing was written, and
/// it names the owner's current fences.
bool isFenceRefusal(Map<dynamic, dynamic> data) {
  final reason = data['reason'];
  final want = reason == 'revision_conflict' || reason == 'stale_generation';
  if (reason is! String || _hasUnpairedSurrogate(reason)) return want;
  final int code;
  try {
    code = rust_rp.fenceRefusalCode(reason: reason);
  } catch (_) {
    throw CanonicalRewindPlanError('fence refusal plan failed');
  }
  if ((code == 1) != want || (code != 0 && code != 1)) {
    throw CanonicalRewindPlanError('fence refusal plan mismatch');
  }
  return want;
}

/// The wire form of Desktop's `session.rewind`: a `session.mutate` with
/// operation `rewind`, fenced by the session's revision and generation
/// (`gateway/session_mutations.py` `_FIELDS` plus `expected_generation`).
Map<String, dynamic> rewindMutation(
  Map<String, dynamic> rewind, {
  required String requestId,
  required int revision,
  required int generation,
}) => <String, dynamic>{
  'session_id': rewind['session_id'],
  'request_id': requestId,
  'expected_revision': revision,
  'expected_generation': generation,
  'operation': 'rewind',
  'payload': <String, dynamic>{
    'target_message_id': rewind['target_message_id'],
  },
  if (rewind['profile'] != null) 'profile': rewind['profile'],
};
