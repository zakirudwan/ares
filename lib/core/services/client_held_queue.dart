import '../l10n/l10n.dart';
import '../l10n/service_strings.dart';
import '../../src/rust/api/held_tree.dart' as rust_held;

final class _HeldPlanError extends StateError {
  _HeldPlanError(super.m);
}

T _held<T>(T Function() f) {
  try {
    return f();
  } on _HeldPlanError {
    rethrow;
  } catch (e) {
    throw _HeldPlanError('held plan: $e');
  }
}

int _heldIndex(int i, int len) {
  if (i < -1 || i >= len) {
    throw _HeldPlanError('held index $i/$len');
  }
  return i;
}

String _rustTrimmed(String text) {
  final plan = _held(() => rust_held.heldTrimPlan(text: text));
  if (plan.isEmpty || (plan[0] != '0' && plan[0] != '1' && plan[0] != '-1')) {
    throw _HeldPlanError('held trim plan');
  }
  if (plan[0] == '-1') {
    // Non-ASCII edge: Unicode trim stays Dart plain authority.
    if (plan.length != 1) {
      throw _HeldPlanError('held trim plan');
    }
    return text.trim();
  }
  if (plan[0] == '0') {
    if (plan.length != 1) {
      throw _HeldPlanError('held trim plan');
    }
    return '';
  }
  if (plan.length != 2) {
    throw _HeldPlanError('held trim plan');
  }
  return plan[1];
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
  bool get hasSendable =>
      _heldIndex(
        _held(
          () => rust_held.heldFirstSendableIndex(
            uncertain: [for (final e in entries) e.deliveryUncertain],
          ),
        ),
        entries.length,
      ) >=
      0;

  ClientHeldPrompt? get firstSendable {
    final i = _heldIndex(
      _held(
        () => rust_held.heldFirstSendableIndex(
          uncertain: [for (final e in entries) e.deliveryUncertain],
        ),
      ),
      entries.length,
    );
    return i < 0 ? null : entries[i];
  }

  /// A newly typed prompt is fresh intent, so it lifts a park from an earlier
  /// Stop. It does not itself send.
  void enqueue(String text) {
    final trimmed = _rustTrimmed(text);
    if (trimmed.isEmpty) return;
    entries.add(ClientHeldPrompt('held-$_sequence', trimmed));
    _sequence += 1;
    parked = false;
  }

  /// Stop or Esc. An empty list cannot be parked, or a later prompt would
  /// inherit a stale hold.
  bool park() {
    final c = _held(() => rust_held.heldParkCode(count: entries.length));
    if (c != 0 && c != 1) throw _HeldPlanError('held park $c');
    if (c == 0) return false;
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
    final materialized = texts.toList();
    final trimmedAll = [for (final text in materialized) _rustTrimmed(text)];
    entries.clear();
    _sequence = 0;
    parked = false;
    var index = -1;
    for (final trimmed in trimmedAll) {
      index += 1;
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
    final i = _heldIndex(
      _held(
        () => rust_held.heldPeekIndex(
          ids: [for (final e in entries) e.id],
          uncertain: [for (final e in entries) e.deliveryUncertain],
          parked: parked,
          hasSkip: skipId != null,
          skipId: skipId ?? '',
        ),
      ),
      entries.length,
    );
    return i < 0 ? null : entries[i];
  }

  bool promote(String id) {
    final index = _heldIndex(
      _held(
        () =>
            rust_held.heldIndexOf(ids: [for (final e in entries) e.id], id: id),
      ),
      entries.length,
    );
    if (index < 0) return false;
    if (index == 0) return true;
    entries.insert(0, entries.removeAt(index));
    return true;
  }

  /// [manual] is Resume, Enter or a row send: it lifts the park. An automatic
  /// drain leaves a park in place and takes nothing.
  /// A row whose delivery is uncertain is skipped, never taken.
  ClientHeldPrompt? takeHead({required bool manual}) {
    final plan = _held(
      () => rust_held.heldTakePlan(
        uncertain: [for (final e in entries) e.deliveryUncertain],
        parked: parked,
        manual: manual,
      ),
    );
    if (plan.length != 2 || (plan[1] != 0 && plan[1] != 1)) {
      throw _HeldPlanError('held take plan');
    }
    final i = _heldIndex(plan[0], entries.length);
    if (i < 0) return null;
    final head = entries.removeAt(i);
    parked = plan[1] == 1;
    return head;
  }

  /// The send of [id] went out but its acknowledgement was lost.
  bool markUncertain(String id, String clientTurnId) {
    final index = _heldIndex(
      _held(
        () =>
            rust_held.heldIndexOf(ids: [for (final e in entries) e.id], id: id),
      ),
      entries.length,
    );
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
    final plan = _held(
      () => rust_held.heldResolvePlan(
        turnIds: [for (final e in entries) e.uncertainTurnId ?? ''],
        has: [for (final e in entries) e.deliveryUncertain],
        clientTurnId: clientTurnId,
        accepted: accepted,
        parked: parked,
      ),
    );
    if (plan.length != 3 ||
        (plan[1] != 0 && plan[1] != 1) ||
        (plan[2] != 0 && plan[2] != 1)) {
      throw _HeldPlanError('held resolve plan');
    }
    final index = _heldIndex(plan[0], entries.length);
    if (index < 0) return false;
    if (plan[1] == 1) {
      entries.removeAt(index);
      parked = entries.isEmpty ? false : plan[2] == 1;
    } else {
      final e = entries[index];
      entries[index] = ClientHeldPrompt(e.id, e.text);
    }
    return true;
  }

  /// The user confirmed sending [id] again despite the uncertain delivery.
  bool clearUncertain(String id) {
    final index = _heldIndex(
      _held(
        () =>
            rust_held.heldIndexOf(ids: [for (final e in entries) e.id], id: id),
      ),
      entries.length,
    );
    if (index < 0 || !entries[index].deliveryUncertain) return false;
    final entry = entries[index];
    entries[index] = ClientHeldPrompt(entry.id, entry.text);
    return true;
  }

  bool remove(String id) {
    final plan = _held(
      () => rust_held.heldRemovePlan(
        ids: [for (final e in entries) e.id],
        id: id,
        parked: parked,
      ),
    );
    if (plan.length != 2 ||
        (plan[0] != 0 && plan[0] != 1) ||
        (plan[1] != 0 && plan[1] != 1)) {
      throw _HeldPlanError('held remove plan');
    }
    entries.removeWhere((e) => e.id == id);
    parked = plan[1] == 1;
    return plan[0] == 1;
  }

  bool edit(String id, String text) {
    final trimmed = _rustTrimmed(text);
    if (trimmed.isEmpty) return false;
    final index = _heldIndex(
      _held(
        () =>
            rust_held.heldIndexOf(ids: [for (final e in entries) e.id], id: id),
      ),
      entries.length,
    );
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
