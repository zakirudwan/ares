import '../l10n/l10n.dart';
import '../l10n/service_strings.dart';
import '../../src/rust/api/held_tree.dart' as rust_held;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustHeldInitStarted = false;

void _rustHeldFallbackInit() {
  if (_rustHeldInitStarted) return;
  _rustHeldInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

/// Rust trim when it decides; null declines to the Dart original.
String? _rustTrimmed(String text) {
  try {
    final plan = rust_held.heldTrimPlan(text: text);
    if (plan[0] == '1') return plan[1];
    if (plan[0] == '0') return '';
  } catch (_) {
    _rustHeldFallbackInit();
  }
  return null;
}

/// Prompts this client has not admitted yet.
///
/// Desktop 0.23.4 keeps this list in the composer and parks it on Stop or
/// Esc. A healthy gateway FIFO is a different queue: nothing here holds,
/// releases or reorders it. Classic persists the texts beside the draft;
/// reopening restores them parked and does not send them.
final class ClientHeldPrompt {
  ClientHeldPrompt(this.id, this.text, {this.uncertainTurnId});

  final String id;
  final String text;

  /// The recovery-v2 `client_turn_id` of an automatic send whose socket
  /// dropped after `prompt.submit` was written but before the gateway
  /// acknowledged it. The gateway may already be running it, so the row is
  /// held until recovery reports that turn: found means it ran and the row is
  /// dropped; `turn_unknown` means it never arrived and the row becomes an
  /// ordinary parked prompt again. Until then no drain, Resume or empty Enter
  /// sends it; only an explicitly confirmed row send does.
  final String? uncertainTurnId;

  bool get deliveryUncertain => uncertainTurnId != null;
}

final class ClientHeldQueue {
  final List<ClientHeldPrompt> entries = [];
  bool parked = false;
  var _sequence = 0;

  bool get isEmpty => entries.isEmpty;

  /// Whether any row may be sent without first resolving an uncertain
  /// delivery.
  bool get hasSendable {
    try {
      return rust_held.heldFirstSendableIndex(
            uncertain: [for (final e in entries) e.deliveryUncertain],
          ) >=
          0;
    } catch (_) {
      _rustHeldFallbackInit();
    }
    return entries.any((entry) => !entry.deliveryUncertain);
  }

  ClientHeldPrompt? get firstSendable {
    try {
      final index = rust_held.heldFirstSendableIndex(
        uncertain: [for (final e in entries) e.deliveryUncertain],
      );
      return index < 0 ? null : entries[index];
    } catch (_) {
      _rustHeldFallbackInit();
    }
    for (final entry in entries) {
      if (!entry.deliveryUncertain) return entry;
    }
    return null;
  }

  /// A newly typed prompt is fresh intent, so it lifts a park from an earlier
  /// Stop. It does not itself send.
  void enqueue(String text) {
    final trimmed = _rustTrimmed(text) ?? text.trim();
    if (trimmed.isEmpty) return;
    entries.add(ClientHeldPrompt('held-$_sequence', trimmed));
    _sequence += 1;
    parked = false;
  }

  /// Stop or Esc. An empty list cannot be parked, or a later prompt would
  /// inherit a stale hold.
  bool park() {
    try {
      if (rust_held.heldParkCode(count: entries.length) == 0) return false;
    } catch (_) {
      _rustHeldFallbackInit();
      if (entries.isEmpty) return false;
    }
    parked = true;
    return true;
  }

  void unpark() => parked = false;

  /// Reopen. The texts come back parked, so nothing is sent until Resume or
  /// a row send.
  ///
  /// [uncertainTurnIds] is index-aligned with [texts]; a non-null value
  /// restores that row as an unresolved uncertain delivery.
  void restoreParked(
    Iterable<String> texts, {
    List<String?> uncertainTurnIds = const [],
  }) {
    entries.clear();
    _sequence = 0;
    parked = false;
    var index = -1;
    for (final text in texts) {
      index += 1;
      final trimmed = _rustTrimmed(text) ?? text.trim();
      if (trimmed.isEmpty) continue;
      final uncertain = index < uncertainTurnIds.length
          ? uncertainTurnIds[index]
          : null;
      entries.add(
        ClientHeldPrompt(
          'held-$_sequence',
          trimmed,
          uncertainTurnId: uncertain == null || uncertain.isEmpty
              ? null
              : uncertain,
        ),
      );
      _sequence += 1;
    }
    parked = entries.isNotEmpty;
  }

  /// Next automatic drain. [skipId] is the row whose editor is open; later
  /// rows may still drain, in their original order. The entry stays until
  /// the send is accepted.
  /// Rows with an uncertain delivery are never taken here.
  ClientHeldPrompt? peekAuto({String? skipId}) {
    try {
      final index = rust_held.heldPeekIndex(
        ids: [for (final e in entries) e.id],
        uncertain: [for (final e in entries) e.deliveryUncertain],
        parked: parked,
        hasSkip: skipId != null,
        skipId: skipId ?? '',
      );
      return index < 0 ? null : entries[index];
    } catch (_) {
      _rustHeldFallbackInit();
    }
    if (parked) return null;
    for (final entry in entries) {
      if (entry.id == skipId || entry.deliveryUncertain) continue;
      return entry;
    }
    return null;
  }

  bool promote(String id) {
    var index = -2;
    try {
      index = rust_held.heldIndexOf(
        ids: [for (final e in entries) e.id],
        id: id,
      );
    } catch (_) {
      _rustHeldFallbackInit();
    }
    if (index == -2) {
      index = entries.indexWhere((entry) => entry.id == id);
    }
    if (index < 0) return false;
    if (index == 0) return true;
    entries.insert(0, entries.removeAt(index));
    return true;
  }

  /// [manual] is Resume, Enter or a row send: it lifts the park. An automatic
  /// drain leaves a park in place and takes nothing.
  /// A row whose delivery is uncertain is skipped, never taken.
  ClientHeldPrompt? takeHead({required bool manual}) {
    try {
      final plan = rust_held.heldTakePlan(
        uncertain: [for (final e in entries) e.deliveryUncertain],
        parked: parked,
        manual: manual,
      );
      if (plan[0] < 0) return null;
      final head = entries.removeAt(plan[0]);
      parked = plan[1] == 1;
      return head;
    } catch (_) {
      _rustHeldFallbackInit();
    }
    if (entries.isEmpty) return null;
    if (!manual && parked) return null;
    final index = entries.indexWhere((entry) => !entry.deliveryUncertain);
    if (index < 0) return null;
    final head = entries.removeAt(index);
    if (manual || entries.isEmpty) parked = false;
    return head;
  }

  /// The send of [id] went out but its acknowledgement was lost.
  bool markUncertain(String id, String clientTurnId) {
    var index = -2;
    try {
      index = rust_held.heldIndexOf(
        ids: [for (final e in entries) e.id],
        id: id,
      );
    } catch (_) {
      _rustHeldFallbackInit();
    }
    if (index == -2) {
      index = entries.indexWhere((entry) => entry.id == id);
    }
    if (index < 0 || clientTurnId.isEmpty) return false;
    final entry = entries[index];
    entries[index] = ClientHeldPrompt(
      entry.id,
      entry.text,
      uncertainTurnId: clientTurnId,
    );
    return true;
  }

  /// Recovery reported [clientTurnId]. An accepted turn already ran, so its
  /// row is dropped; a turn the gateway does not know never arrived, so the
  /// row stays as an ordinary (still parked) prompt. Returns whether a row
  /// matched.
  bool resolveUncertain(String clientTurnId, {required bool accepted}) {
    var index = -2;
    var drop = accepted;
    try {
      final plan = rust_held.heldResolvePlan(
        turnIds: [for (final e in entries) e.uncertainTurnId ?? ''],
        has: [for (final e in entries) e.deliveryUncertain],
        clientTurnId: clientTurnId,
        accepted: accepted,
        parked: parked,
      );
      index = plan[0];
      drop = plan[1] == 1;
      if (index >= 0 && drop) parked = plan[2] == 1;
    } catch (_) {
      _rustHeldFallbackInit();
    }
    if (index == -2) {
      index = entries.indexWhere(
        (entry) => entry.uncertainTurnId == clientTurnId,
      );
    }
    if (index < 0) return false;
    if (drop) {
      entries.removeAt(index);
      if (entries.isEmpty) parked = false;
    } else {
      final entry = entries[index];
      entries[index] = ClientHeldPrompt(entry.id, entry.text);
    }
    return true;
  }

  /// The user confirmed sending [id] again despite the uncertain delivery.
  bool clearUncertain(String id) {
    var index = -2;
    try {
      index = rust_held.heldIndexOf(
        ids: [for (final e in entries) e.id],
        id: id,
      );
    } catch (_) {
      _rustHeldFallbackInit();
    }
    if (index == -2) {
      index = entries.indexWhere((entry) => entry.id == id);
    }
    if (index < 0 || !entries[index].deliveryUncertain) return false;
    final entry = entries[index];
    entries[index] = ClientHeldPrompt(entry.id, entry.text);
    return true;
  }

  bool remove(String id) {
    try {
      final plan = rust_held.heldRemovePlan(
        ids: [for (final e in entries) e.id],
        id: id,
        parked: parked,
      );
      entries.removeWhere((entry) => entry.id == id);
      parked = plan[1] == 1;
      return plan[0] == 1;
    } catch (_) {
      _rustHeldFallbackInit();
    }
    final before = entries.length;
    entries.removeWhere((entry) => entry.id == id);
    if (entries.isEmpty) parked = false;
    return entries.length != before;
  }

  bool edit(String id, String text) {
    final trimmed = _rustTrimmed(text) ?? text.trim();
    if (trimmed.isEmpty) return false;
    var index = -2;
    try {
      index = rust_held.heldIndexOf(
        ids: [for (final e in entries) e.id],
        id: id,
      );
    } catch (_) {
      _rustHeldFallbackInit();
    }
    if (index == -2) {
      index = entries.indexWhere((entry) => entry.id == id);
    }
    if (index < 0) return false;
    // An edit does not prove the earlier send never ran.
    entries[index] = ClientHeldPrompt(
      id,
      trimmed,
      uncertainTurnId: entries[index].uncertainTurnId,
    );
    return true;
  }
}

String clientHeldQueueLabel({
  required int count,
  required bool parked,
  AppLocalizations? strings,
}) {
  final l10n = strings ?? serviceStrings;
  return parked
      ? l10n.release_core_client_queue_paused_count(count)
      : l10n.release_core_client_queue_count(count);
}

const heldPromptMissingMessage =
    'That unsent prompt is no longer in the queue.';
