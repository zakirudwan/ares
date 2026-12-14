import '../../src/rust/api/chat_pins.dart' as rust_chat_pins;
import '../models/session.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ChatPinsPlanError extends StateError {
  ChatPinsPlanError(super.message);
}

T _chatPinsPlan<T>(T Function() call) {
  try {
    return call();
  } on ChatPinsPlanError {
    rethrow;
  } catch (err) {
    throw ChatPinsPlanError('plan failed: $err');
  }
}

/// Whether [session] belongs in the Pinned section. [Session.pinned] is the
/// server flag Hermes Desktop also uses; an archived chat is never shown as
/// pinned, matching Desktop, which clears the pin when archiving.
bool isPinnedChat(Session session) => session.pinned && !session.archived;

/// Pinned chats first, keeping the incoming (activity) order within each
/// group. The gateway back-fills pinned rows onto every page, so a row can
/// arrive twice; the first occurrence wins.
List<Session> orderPinnedChatsFirst(Iterable<Session> sessions) {
  final rows0 = sessions.toList();
  final seen = <String>{};
  final rows = [
    for (final session in rows0)
      if (seen.add(session.id)) session,
  ];
  final want = [
    ...rows.where(isPinnedChat),
    ...rows.where((s) => !isPinnedChat(s)),
  ];
  final plan = _chatPinsPlan(
    () => rust_chat_pins.chatPinsOrderPlan(
      ids: [for (final session in rows0) session.id],
      pinned: [for (final session in rows0) isPinnedChat(session)],
    ),
  );
  if (plan.length != want.length ||
      plan.any((i) => i < 0 || i >= rows0.length) ||
      plan.asMap().entries.any((e) => rows0[e.value] != want[e.key])) {
    throw ChatPinsPlanError('pins order mismatch: $plan');
  }
  return [for (final index in plan) rows0[index]];
}

typedef _ConfirmedPin = ({int revision, bool pinned, String? rootId});

/// Server-confirmed pin writes, for presentation reconciliation only.
///
/// A list read captures the caller's revision before its I/O. A write
/// confirmed after that point overrides the older read's flag, so a page
/// that was already in flight cannot undo the user's pin or unpin. Reads
/// that begin later stay authoritative, including pins changed on Hermes
/// Desktop or another device.
class ConfirmedChatPins {
  final _pins = <String, _ConfirmedPin>{};

  bool get isEmpty => _pins.isEmpty;

  static bool _matches(String id, _ConfirmedPin pin, Session row) =>
      row.id == id ||
      row.lineageRootId == id ||
      (pin.rootId != null &&
          (row.id == pin.rootId || row.lineageRootId == pin.rootId));

  /// Records [pinned] for [session]'s whole lineage at [revision].
  void record(Session session, bool pinned, int revision) {
    final entries = _pins.entries.toList();
    final wantRemove = [
      for (var i = 0; i < entries.length; i++)
        if (_matches(entries[i].key, entries[i].value, session)) i,
    ];
    final plan = _chatPinsPlan(
      () => rust_chat_pins.chatPinRecordRemovePlan(
        keys: [for (final entry in entries) entry.key],
        rootIds: [for (final entry in entries) entry.value.rootId ?? ''],
        hasRoot: [for (final entry in entries) entry.value.rootId != null],
        sessionId: session.id,
        sessionRootId: session.lineageRootId ?? '',
        sessionHasRoot: session.lineageRootId != null,
      ),
    );
    // Validate exact before any removal.
    if (plan.length != wantRemove.length ||
        plan.asMap().entries.any((e) => e.value != wantRemove[e.key])) {
      throw ChatPinsPlanError('pin record mismatch: $plan');
    }
    for (final index in plan) {
      _pins.remove(entries[index].key);
    }
    _pins[session.id] = (
      revision: revision,
      pinned: pinned,
      rootId: session.lineageRootId,
    );
  }

  /// The newest confirmed flag for [row] written after [observedRevision].
  bool? pinnedAfter(Session row, int observedRevision) {
    _ConfirmedPin? latest;
    for (final entry in _pins.entries) {
      final pin = entry.value;
      if (pin.revision > observedRevision &&
          (latest == null || pin.revision > latest.revision) &&
          _matches(entry.key, pin, row)) {
        latest = pin;
      }
    }
    final want = latest?.pinned;
    final entries = _pins.entries.toList();
    final plan = _chatPinsPlan(
      () => rust_chat_pins.chatPinLatestPlan(
        keys: [for (final entry in entries) entry.key],
        rootIds: [for (final entry in entries) entry.value.rootId ?? ''],
        hasRoot: [for (final entry in entries) entry.value.rootId != null],
        revisions: [
          for (final entry in entries) entry.value.revision.toDouble(),
        ],
        pinned: [for (final entry in entries) entry.value.pinned],
        rowId: row.id,
        rowRootId: row.lineageRootId ?? '',
        rowHasRoot: row.lineageRootId != null,
        observedRevision: observedRevision.toDouble(),
      ),
    );
    final wantCode = want == null ? -1 : (want ? 1 : 0);
    if (plan != wantCode) {
      throw ChatPinsPlanError('pin latest mismatch: $plan');
    }
    return want;
  }

  Session apply(Session row, int observedRevision) {
    final pinned = pinnedAfter(row, observedRevision);
    return pinned == null || (pinned == row.pinned && row.pinKnown)
        ? row
        : row.withPinned(pinned);
  }

  List<Session> applyAll(Iterable<Session> rows, int observedRevision) => [
    for (final row in rows) apply(row, observedRevision),
  ];
}
