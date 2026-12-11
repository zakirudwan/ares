import 'dart:convert';

import '../../src/rust/api/gateway_bounded.dart' as rust_gateway;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/gateway_turn_contract.dart';

bool _rustRecoveryInitStarted = false;

void _noteRustRecoveryFailure() {
  if (!_rustRecoveryInitStarted) {
    _rustRecoveryInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _gtrNativeFailed = false;
void _gtrNoteFailure(Object error) {
  if (_gtrNativeFailed) return;
  _gtrNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _gtrNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _gtrNativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _gtrPlan(Object Function() call, int Function() fallback, int max) {
  if (_gtrNativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _gtrNoteFailure(e);
    return fallback();
  }
}

enum GatewayTurnRecoveryAction { none, reconcile, stopFailClosed }

enum GatewayTurnRecoveryFailure {
  turnUnknown,
  replayPruned,
  turnMismatch,
  clientTurnMismatch,
  duplicateConflict,
  sequenceGap,
  invalidTransition,
  protocolViolation,
}

/// Minimal terminal assistant material retained by the encrypted journal.
///
/// Prompt text, tool output, reasoning, attachments, and event history remain
/// excluded. The UTF-8 limit bounds both secure-storage use and process-memory
/// retention without truncating an authoritative response.
class GatewayTurnTerminalResult {
  static const maxAssistantTextBytes = 32 * 1024;

  final String messageId;
  final String assistantText;

  factory GatewayTurnTerminalResult({
    required String messageId,
    required String assistantText,
  }) {
    final validReference = _validRecoveryReference(messageId);
    final containsZero = validReference && assistantText.codeUnits.contains(0);
    final overCap =
        validReference &&
        !containsZero &&
        utf8.encode(assistantText).length > maxAssistantTextBytes;
    final createGate = _gtrPlan(
      () => rust_gateway.gtrTerminalCreateGate(
        validReference: validReference,
        containsZero: containsZero,
        overCap: overCap,
      ),
      () =>
          !_validRecoveryReference(messageId) ||
              assistantText.codeUnits.contains(0) ||
              utf8.encode(assistantText).length > maxAssistantTextBytes
          ? 0
          : 1,
      1,
    );
    if (createGate == 0) {
      throw ArgumentError('Invalid durable terminal result.');
    }
    return GatewayTurnTerminalResult._(
      messageId: messageId,
      assistantText: assistantText,
    );
  }

  const GatewayTurnTerminalResult._({
    required this.messageId,
    required this.assistantText,
  });

  static GatewayTurnTerminalResult? tryCreate({
    required String messageId,
    required String assistantText,
  }) {
    try {
      return GatewayTurnTerminalResult(
        messageId: messageId,
        assistantText: assistantText,
      );
    } on ArgumentError {
      return null;
    }
  }

  bool sameResult(GatewayTurnTerminalResult other) =>
      messageId == other.messageId && assistantText == other.assistantText;
}

/// Immutable, transport-free state for one server-authoritative turn.
///
/// There is intentionally no submit/resubmit action. Once a write-ahead entry
/// exists, an uncertain acknowledgement, disconnect, or process restart may
/// only reconcile by `client_turn_id`/`turn_id` from the durable server.
class GatewayTurnRecoveryState {
  final String clientTurnId;
  final String? turnId;
  final GatewayRecoveryTurnStatus? status;
  final int lastSeq;
  final int eventPayloadBytes;
  final bool terminalEventRecorded;
  final GatewayTurnTerminalResult? terminalResult;
  final Map<int, GatewayTurnEvent> eventsBySeq;
  final GatewayTurnSnapshot? snapshot;
  final bool ackUncertain;
  final bool reconcilePending;
  final GatewayTurnRecoveryFailure? failure;
  // UI-only live observations. Rehydrate/reconcile never infer these times.
  final DateTime? liveReceivedAt;
  final String? liveMessageId;

  GatewayTurnRecoveryState.initial({required this.clientTurnId})
    : turnId = null,
      status = null,
      lastSeq = 0,
      eventPayloadBytes = 0,
      terminalEventRecorded = false,
      terminalResult = null,
      eventsBySeq = const {},
      snapshot = null,
      ackUncertain = false,
      reconcilePending = false,
      failure = null,
      liveReceivedAt = null,
      liveMessageId = null;

  /// Restores the metadata-only reducer baseline stored by the durable
  /// journal. Historical payloads remain absent; the next accepted event must
  /// begin at exactly `lastSeq + 1`, or recovery fails closed.
  factory GatewayTurnRecoveryState.rehydrate({
    required String clientTurnId,
    required String? turnId,
    required GatewayRecoveryTurnStatus? status,
    required int lastSeq,
    required bool ackUncertain,
    int eventPayloadBytes = 0,
    bool terminalEventRecorded = false,
    GatewayTurnTerminalResult? terminalResult,
    GatewayTurnRecoveryFailure? failure,
  }) {
    final initial = GatewayTurnRecoveryState.initial(
      clientTurnId: clientTurnId,
    );
    final canonicalClientId = _canonicalRecoveryUuid(clientTurnId);
    final validTurnId = turnId == null || _validRecoveryReference(turnId);
    final hasServerState = turnId != null;
    final structurallyValid =
        canonicalClientId &&
        validTurnId &&
        lastSeq >= 0 &&
        eventPayloadBytes >= 0 &&
        (!terminalEventRecorded ||
            status?.isTerminal == true && turnId != null && lastSeq > 0) &&
        (terminalResult == null ||
            status?.isTerminal == true &&
                turnId != null &&
                lastSeq > 0 &&
                failure == null) &&
        (status != GatewayRecoveryTurnStatus.completed ||
            failure != null ||
            terminalResult != null) &&
        (hasServerState || status == null && lastSeq == 0) &&
        (status != null || lastSeq == 0) &&
        (failure == null || !ackUncertain);
    final activeCombination =
        failure != null ||
        ((hasServerState || ackUncertain) &&
            (status != null || ackUncertain) &&
            !(status?.isTerminal == true && ackUncertain));
    bool validCombination;
    try {
      final rehydrateCode = rust_gateway.gatewayRecoveryRehydrateOk(
        canonicalClientId: canonicalClientId,
        validTurnId: validTurnId,
        hasTurnId: hasServerState,
        statusCode: status == null ? -1 : _recoveryStatusCode(status),
        lastSeq: lastSeq,
        eventPayloadBytes: eventPayloadBytes,
        terminalEventRecorded: terminalEventRecorded,
        hasTerminalResult: terminalResult != null,
        hasFailure: failure != null,
        ackUncertain: ackUncertain,
      );
      if (rehydrateCode != 0 && rehydrateCode != 1 && rehydrateCode != -1) {
        throw StateError('rehydrate plan invalid');
      }
      validCombination = rehydrateCode == -1
          ? structurallyValid && activeCombination
          : rehydrateCode == 1;
    } catch (_) {
      _noteRustRecoveryFailure();
      validCombination = structurallyValid && activeCombination;
    }
    if (!validCombination) {
      return initial._fail(GatewayTurnRecoveryFailure.protocolViolation);
    }
    return GatewayTurnRecoveryState._(
      clientTurnId: clientTurnId,
      turnId: turnId,
      status: status,
      lastSeq: lastSeq,
      eventPayloadBytes: eventPayloadBytes,
      terminalEventRecorded: terminalEventRecorded,
      terminalResult: terminalResult,
      eventsBySeq: const {},
      snapshot: null,
      ackUncertain: ackUncertain,
      reconcilePending:
          _gtrPlan(
            () => rust_gateway.gtrRehydratePending(
              hasFailure: failure != null,
              statusTerminal: status?.isTerminal == true,
            ),
            () => failure == null && status?.isTerminal != true ? 1 : 0,
            1,
          ) ==
          1,
      failure: failure,
    );
  }

  const GatewayTurnRecoveryState._({
    required this.clientTurnId,
    required this.turnId,
    required this.status,
    required this.lastSeq,
    required this.eventPayloadBytes,
    required this.terminalEventRecorded,
    required this.terminalResult,
    required this.eventsBySeq,
    required this.snapshot,
    required this.ackUncertain,
    required this.reconcilePending,
    required this.failure,
    this.liveReceivedAt,
    this.liveMessageId,
  });

  /// Called only for a newly accepted live socket message, not replay pages.
  GatewayTurnRecoveryState observeLiveMessage(String messageId, DateTime at) {
    final observe = _gtrPlan(
      () => rust_gateway.gtrObserveLive(
        hasFailure: failure != null,
        sameMessage: liveMessageId == messageId,
      ),
      () => failure != null || liveMessageId == messageId ? 0 : 1,
      1,
    );
    if (observe == 0) return this;
    return _copyWith(liveMessageId: messageId, liveReceivedAt: at);
  }

  bool get isFailClosed => failure != null;

  bool get isTerminal => status?.isTerminal == true;

  GatewayTurnRecoveryAction get requiredAction {
    final action = _gtrPlan(
      () => rust_gateway.gtrRequiredAction(
        hasFailure: failure != null,
        ackUncertain: ackUncertain,
        reconcilePending: reconcilePending,
      ),
      () => failure != null
          ? 2
          : ackUncertain || reconcilePending
          ? 1
          : 0,
      2,
    );
    return switch (action) {
      2 => GatewayTurnRecoveryAction.stopFailClosed,
      1 => GatewayTurnRecoveryAction.reconcile,
      _ => GatewayTurnRecoveryAction.none,
    };
  }

  List<GatewayTurnEvent> get events {
    final values = eventsBySeq.values.toList(growable: false);
    values.sort((left, right) => left.seq.compareTo(right.seq));
    return values;
  }

  static int payloadBytesFor(GatewayTurnEvent event) =>
      utf8.encode(jsonEncode(event.payload)).length;

  GatewayTurnRecoveryState markSubmissionStarted() {
    final mark = _gtrPlan(
      () => rust_gateway.gtrMarkUncertain(
        hasFailure: failure != null,
        isTerminal: isTerminal,
      ),
      () => failure != null || isTerminal ? 0 : 1,
      1,
    );
    if (mark == 0) return this;
    return _copyWith(ackUncertain: true, reconcilePending: false);
  }

  GatewayTurnRecoveryState markDisconnected() {
    final mark = _gtrPlan(
      () => rust_gateway.gtrMarkUncertain(
        hasFailure: failure != null,
        isTerminal: isTerminal,
      ),
      () => failure != null || isTerminal ? 0 : 1,
      1,
    );
    if (mark == 0) return this;
    return _copyWith(ackUncertain: true, reconcilePending: false);
  }

  /// Retains only metadata needed for bounded terminal/failure introspection.
  GatewayTurnRecoveryState releasePayloads() {
    final release = _gtrPlan(
      () => rust_gateway.gtrReleasePayloads(
        eventsEmpty: eventsBySeq.isEmpty,
        snapshotNull: snapshot == null,
      ),
      () => eventsBySeq.isEmpty && snapshot == null ? 0 : 1,
      1,
    );
    if (release == 0) return this;
    return _copyWith(eventsBySeq: const {}, clearSnapshot: true);
  }

  GatewayTurnRecoveryState applyAck(GatewayTurnAck ack) {
    final currentStatus = status;
    try {
      final plan = rust_gateway.gatewayRecoveryAckPlan(
        hasFailure: failure != null,
        clientMatches: ack.clientTurnId == clientTurnId,
        turnMatches: turnId == null || turnId == ack.turnId,
        ackLastSeq: ack.lastSeq,
        lastSeq: lastSeq,
        statusCode: currentStatus == null
            ? -1
            : _recoveryStatusCode(currentStatus),
        ackStatusCode: _recoveryStatusCode(ack.status),
        hasTerminalResult: terminalResult != null,
      );
      if (plan >= 0 && plan <= 7) {
        switch (plan) {
          case 0:
            return this;
          case 1:
            return _fail(GatewayTurnRecoveryFailure.clientTurnMismatch);
          case 2:
            return _fail(GatewayTurnRecoveryFailure.turnMismatch);
          case 3:
            return _fail(GatewayTurnRecoveryFailure.protocolViolation);
          case 4:
            return _copyWith(
              turnId: ack.turnId,
              ackUncertain: true,
              reconcilePending: false,
            );
          case 5:
            return _fail(GatewayTurnRecoveryFailure.invalidTransition);
          case 6:
          case 7:
            final completedWithoutMaterial = plan == 7;
            return _copyWith(
              turnId: ack.turnId,
              status: completedWithoutMaterial ? status : ack.status,
              ackUncertain: completedWithoutMaterial,
              reconcilePending: completedWithoutMaterial,
            );
        }
      }
    } catch (_) {
      _noteRustRecoveryFailure();
    }
    if (failure != null) return this;
    if (ack.clientTurnId != clientTurnId) {
      return _fail(GatewayTurnRecoveryFailure.clientTurnMismatch);
    }
    if (turnId != null && turnId != ack.turnId) {
      return _fail(GatewayTurnRecoveryFailure.turnMismatch);
    }
    if (ack.lastSeq < lastSeq) {
      return _fail(GatewayTurnRecoveryFailure.protocolViolation);
    }
    if (ack.lastSeq > lastSeq) {
      // The server has committed events not yet applied locally. Preserve the
      // local cursor and reconcile; never infer that the prompt should be sent.
      return _copyWith(
        turnId: ack.turnId,
        ackUncertain: true,
        reconcilePending: false,
      );
    }
    if (status != null && !_transitionAllowed(status!, ack.status)) {
      return _fail(GatewayTurnRecoveryFailure.invalidTransition);
    }
    final completedWithoutMaterial =
        ack.status == GatewayRecoveryTurnStatus.completed &&
        terminalResult == null;
    return _copyWith(
      turnId: ack.turnId,
      // A completed ACK proves that execution is terminal, but it does not
      // carry the assistant payload. Keep the last materialized status until
      // reconcile supplies an events page or snapshot that can be rendered.
      status: completedWithoutMaterial ? status : ack.status,
      // The ACK proves acceptance, but until reconcile materializes the
      // terminal payload a restart must still recover this turn. This flag is
      // part of the durable journal contract; reconcilePending is in-memory.
      ackUncertain: completedWithoutMaterial,
      reconcilePending: completedWithoutMaterial,
    );
  }

  GatewayTurnRecoveryState applyEvent(
    GatewayTurnEvent event, {
    int? payloadBytes,
  }) {
    final duplicate = eventsBySeq[event.seq];
    try {
      final plan = rust_gateway.gatewayRecoveryEventPlan(
        hasFailure: failure != null,
        turnMatches: turnId == null || turnId == event.turnId,
        duplicate: duplicate == null
            ? 0
            : duplicate.sameWireEvent(event)
            ? 1
            : 2,
        isTerminal: isTerminal,
        seq: event.seq,
        lastSeq: lastSeq,
        payloadNegative: (payloadBytes ?? 0) < 0,
      );
      switch (plan) {
        case 0:
          return this;
        case 1:
          return _fail(GatewayTurnRecoveryFailure.turnMismatch);
        case 2:
          return _fail(GatewayTurnRecoveryFailure.duplicateConflict);
        case 3:
          return _fail(GatewayTurnRecoveryFailure.invalidTransition);
        case 4:
          return _copyWith(reconcilePending: true);
        case 5:
          return _fail(GatewayTurnRecoveryFailure.protocolViolation);
      }
    } catch (_) {
      _noteRustRecoveryFailure();
      if (failure != null) return this;
      if (turnId != null && turnId != event.turnId) {
        return _fail(GatewayTurnRecoveryFailure.turnMismatch);
      }
    }
    if (duplicate != null) {
      return duplicate.sameWireEvent(event)
          ? this
          : _fail(GatewayTurnRecoveryFailure.duplicateConflict);
    }
    if (isTerminal) {
      // A terminal turn is immutable. Only the exact duplicate handled above
      // is idempotent; any unseen sequence (including a gap) is a violation.
      return _fail(GatewayTurnRecoveryFailure.invalidTransition);
    }
    if (event.seq <= lastSeq) {
      // A terminal snapshot may cover sequences whose individual events were
      // compacted. They are already materialized from the client's view.
      return this;
    }
    if (event.seq != lastSeq + 1) {
      // Live delivery may race listener installation or a transport break.
      // Keep the last contiguous cursor and recover the missing range from the
      // durable server. A sequence gap never authorizes another submit.
      return _copyWith(reconcilePending: true);
    }
    final acceptedPayloadBytes = payloadBytes ?? payloadBytesFor(event);
    if (acceptedPayloadBytes < 0) {
      return _fail(GatewayTurnRecoveryFailure.protocolViolation);
    }

    var nextStatus = status;
    GatewayRecoveryTurnStatus? eventStatus;
    if (event.type == 'message.start') {
      eventStatus = GatewayRecoveryTurnStatus.running;
    } else if (event.type == 'message.complete' ||
        event.type == 'turn.status') {
      final parsed = GatewayRecoveryTurnStatus.fromWire(
        event.payload['status'],
      );
      if (parsed == null) {
        return _fail(GatewayTurnRecoveryFailure.protocolViolation);
      }
      eventStatus = parsed;
    }
    if (eventStatus != null) {
      if (nextStatus != null && !_transitionAllowed(nextStatus, eventStatus)) {
        return _fail(GatewayTurnRecoveryFailure.invalidTransition);
      }
      nextStatus = eventStatus;
    }

    final nextEvents = Map<int, GatewayTurnEvent>.from(eventsBySeq)
      ..[event.seq] = event;
    final nextTerminalResult = nextStatus?.isTerminal == true
        ? terminalResult ?? _terminalResultFromEvents(nextEvents.values)
        : terminalResult;
    final next = _copyWith(
      turnId: turnId ?? event.turnId,
      status: nextStatus,
      lastSeq: event.seq,
      eventPayloadBytes: eventPayloadBytes + acceptedPayloadBytes,
      terminalEventRecorded:
          _gtrPlan(
                () => rust_gateway.gtrEventRecordedMask(
                  alreadyRecorded: terminalEventRecorded,
                  typeTurnStatus: event.type == 'turn.status',
                  eventStatusTerminal:
                      event.type == 'turn.status' &&
                      eventStatus?.isTerminal == true,
                ),
                () =>
                    terminalEventRecorded ||
                        event.type == 'turn.status' &&
                            eventStatus?.isTerminal == true
                    ? 1
                    : 0,
                1,
              ) &
              1 !=
          0,
      terminalResult: nextTerminalResult,
      eventsBySeq: Map<int, GatewayTurnEvent>.unmodifiable(nextEvents),
      ackUncertain: false,
      reconcilePending: false,
    );
    final tail = _gtrPlan(
      () => rust_gateway.gtrEventTail(
        statusCompleted: next.status == GatewayRecoveryTurnStatus.completed,
        hasTerminalResult: next.terminalResult != null,
      ),
      () =>
          next.status == GatewayRecoveryTurnStatus.completed &&
              next.terminalResult == null
          ? 1
          : 0,
      1,
    );
    return tail == 1
        ? next._fail(GatewayTurnRecoveryFailure.protocolViolation)
        : next;
  }

  GatewayTurnRecoveryState applyReconcilePage(
    GatewayTurnReconcilePage page, {
    Map<int, int>? payloadBytesBySeq,
  }) {
    final entry = _gtrPlan(
      () => rust_gateway.gtrReconcileEntry(
        hasFailure: failure != null,
        turnMismatch:
            failure == null && turnId != null && turnId != page.turnId,
        isSnapshot:
            failure == null &&
            !(turnId != null && turnId != page.turnId) &&
            page.mode == GatewayTurnReconcileMode.snapshot,
      ),
      () => failure != null
          ? 0
          : turnId != null && turnId != page.turnId
          ? 1
          : page.mode == GatewayTurnReconcileMode.snapshot
          ? 2
          : 3,
      3,
    );
    if (entry == 0) return this;
    if (entry == 1) {
      return _fail(GatewayTurnRecoveryFailure.turnMismatch);
    }
    if (entry == 2) {
      final nextSnapshot = page.snapshot;
      final snapshotNull = nextSnapshot == null;
      final clientMismatch =
          !snapshotNull && nextSnapshot.clientTurnId != clientTurnId;
      final seqRegressed =
          !snapshotNull && !clientMismatch && nextSnapshot.lastSeq < lastSeq;
      final transitionBlocked =
          !snapshotNull &&
          !clientMismatch &&
          !seqRegressed &&
          status != null &&
          !_snapshotTransitionAllowed(status!, nextSnapshot.status);
      final blocked =
          snapshotNull || clientMismatch || seqRegressed || transitionBlocked;
      final terminalResult = blocked
          ? null
          : GatewayTurnTerminalResult.tryCreate(
              messageId: nextSnapshot.assistant.messageId,
              assistantText: nextSnapshot.assistant.text,
            );
      final snapshotGate = _gtrPlan(
        () => rust_gateway.gtrReconcileSnapshot(
          snapshotNull: snapshotNull,
          clientMismatch: clientMismatch,
          seqRegressed: seqRegressed,
          transitionBlocked: transitionBlocked,
          completedNoMaterial:
              !blocked &&
              nextSnapshot.status == GatewayRecoveryTurnStatus.completed &&
              terminalResult == null,
        ),
        () =>
            nextSnapshot == null ||
                nextSnapshot.clientTurnId != clientTurnId ||
                nextSnapshot.lastSeq < lastSeq ||
                status != null &&
                    !_snapshotTransitionAllowed(status!, nextSnapshot.status)
            ? 1
            : nextSnapshot.status == GatewayRecoveryTurnStatus.completed &&
                  terminalResult == null
            ? 2
            : 0,
        2,
      );
      if (snapshotGate == 1) {
        return _fail(GatewayTurnRecoveryFailure.protocolViolation);
      }
      final next = _copyWith(
        turnId: nextSnapshot!.turnId,
        status: nextSnapshot.status,
        lastSeq: nextSnapshot.lastSeq,
        terminalResult: terminalResult,
        eventsBySeq: const {},
        snapshot: nextSnapshot,
        ackUncertain: false,
        reconcilePending: false,
      );
      return snapshotGate == 2
          ? next._fail(GatewayTurnRecoveryFailure.protocolViolation)
          : next;
    }

    var next = _copyWith(
      turnId: page.turnId,
      ackUncertain: false,
      reconcilePending: false,
    );
    for (final event in page.events) {
      next = next.applyEvent(
        event,
        payloadBytes: payloadBytesBySeq?[event.seq],
      );
      if (next.failure != null) return next;
    }
    final tailGate = _gtrPlan(
      () => rust_gateway.gtrReconcilePageTail(
        hasFailure: next.failure != null,
        nextSeqMatches:
            next.failure == null && next.lastSeq == page.nextAfterSeq,
        hasMore:
            next.failure == null &&
            next.lastSeq == page.nextAfterSeq &&
            page.hasMore,
        pageSeqMatches:
            next.failure == null &&
            next.lastSeq == page.nextAfterSeq &&
            !page.hasMore &&
            page.lastSeq == next.lastSeq,
        transitionBlocked:
            next.failure == null &&
            next.lastSeq == page.nextAfterSeq &&
            !page.hasMore &&
            page.lastSeq == next.lastSeq &&
            next.status != null &&
            !_transitionAllowed(next.status!, page.status),
        completedNoMaterial:
            next.failure == null &&
            next.lastSeq == page.nextAfterSeq &&
            !page.hasMore &&
            page.lastSeq == next.lastSeq &&
            !(next.status != null &&
                !_transitionAllowed(next.status!, page.status)) &&
            page.status == GatewayRecoveryTurnStatus.completed &&
            next.terminalResult == null,
      ),
      () => next.failure != null
          ? 1
          : next.lastSeq != page.nextAfterSeq
          ? 2
          : page.hasMore
          ? 3
          : page.lastSeq != next.lastSeq
          ? 2
          : next.status != null &&
                !_transitionAllowed(next.status!, page.status)
          ? 4
          : page.status == GatewayRecoveryTurnStatus.completed &&
                next.terminalResult == null
          ? 5
          : 0,
      5,
    );
    if (tailGate == 1) return next;
    if (tailGate == 2) {
      return next._fail(GatewayTurnRecoveryFailure.protocolViolation);
    }
    if (tailGate == 3) {
      return next._copyWith(reconcilePending: true);
    }
    if (tailGate == 4) {
      return next._fail(GatewayTurnRecoveryFailure.invalidTransition);
    }
    next = next._copyWith(status: page.status, reconcilePending: false);
    return tailGate == 5
        ? next._fail(GatewayTurnRecoveryFailure.protocolViolation)
        : next;
  }

  GatewayTurnRecoveryState failReconcile(GatewayTurnRecoveryFailure reason) {
    final gate = _gtrPlan(
      () => rust_gateway.gtrFailReconcileGate(reasonCode: reason.index),
      () =>
          reason != GatewayTurnRecoveryFailure.turnUnknown &&
              reason != GatewayTurnRecoveryFailure.replayPruned &&
              reason != GatewayTurnRecoveryFailure.protocolViolation
          ? 0
          : 1,
      1,
    );
    if (gate == 0) {
      throw ArgumentError.value(reason, 'reason', 'invalid reconcile failure');
    }
    return _fail(reason);
  }

  GatewayTurnRecoveryState _fail(GatewayTurnRecoveryFailure reason) {
    final gate = _gtrPlan(
      () => rust_gateway.gtrFailGate(hasFailure: failure != null),
      () => failure != null ? 0 : 1,
      1,
    );
    if (gate == 0) return this;
    return _copyWith(
      failure: reason,
      ackUncertain: false,
      reconcilePending: false,
    );
  }

  GatewayTurnRecoveryState _copyWith({
    DateTime? liveReceivedAt,
    String? liveMessageId,
    String? turnId,
    GatewayRecoveryTurnStatus? status,
    int? lastSeq,
    int? eventPayloadBytes,
    bool? terminalEventRecorded,
    GatewayTurnTerminalResult? terminalResult,
    Map<int, GatewayTurnEvent>? eventsBySeq,
    GatewayTurnSnapshot? snapshot,
    bool clearSnapshot = false,
    bool? ackUncertain,
    bool? reconcilePending,
    GatewayTurnRecoveryFailure? failure,
  }) {
    return GatewayTurnRecoveryState._(
      clientTurnId: clientTurnId,
      liveReceivedAt: liveReceivedAt ?? this.liveReceivedAt,
      liveMessageId: liveMessageId ?? this.liveMessageId,
      turnId: turnId ?? this.turnId,
      status: status ?? this.status,
      lastSeq: lastSeq ?? this.lastSeq,
      eventPayloadBytes: eventPayloadBytes ?? this.eventPayloadBytes,
      terminalEventRecorded:
          terminalEventRecorded ?? this.terminalEventRecorded,
      terminalResult: terminalResult ?? this.terminalResult,
      eventsBySeq: eventsBySeq ?? this.eventsBySeq,
      snapshot: clearSnapshot ? null : snapshot ?? this.snapshot,
      ackUncertain: ackUncertain ?? this.ackUncertain,
      reconcilePending: reconcilePending ?? this.reconcilePending,
      failure: failure ?? this.failure,
    );
  }
}

class _TerminalPlanDeclined implements Exception {
  const _TerminalPlanDeclined();
}

GatewayTurnTerminalResult? _terminalResultFromEvents(
  Iterable<GatewayTurnEvent> events,
) {
  try {
    // Sort exactly as the Dart fallback does; Rust folds in this order.
    final list = events.toList(growable: false)
      ..sort((left, right) => left.seq.compareTo(right.seq));
    final firstIndexByMessage = <String, int>{};
    for (var i = 0; i < list.length; i++) {
      firstIndexByMessage.putIfAbsent(list[i].messageId, () => i);
    }
    final plan = rust_gateway.gatewayTerminalResultPlan(
      typeCodes: [
        for (final event in list)
          switch (event.type) {
            'message.start' => 0,
            'message.delta' => 1,
            'message.complete' => 2,
            'turn.status' => 3,
            _ => -1,
          },
      ],
      textIsString: [for (final event in list) event.payload['text'] is String],
      messageFirstIndex: [
        for (final event in list) firstIndexByMessage[event.messageId]!,
      ],
    );
    if (plan.isEmpty) return null;
    if (plan.length == 1 && plan.first == -1) {
      // Decline: fall through to the Dart original without a failure note.
      throw const _TerminalPlanDeclined();
    }
    final messageIndex = plan.first;
    final segments = plan.skip(1).toList(growable: false);
    var previousSegment = -1;
    var segmentsValid = true;
    for (final index in segments) {
      final segmentOk = _gtrPlan(
        () => rust_gateway.gtrTerminalSegmentsValid(
          prevIndex: previousSegment,
          index: index,
          len: list.length,
          typeOk:
              index > previousSegment &&
              index < list.length &&
              (list[index].type == 'message.delta' ||
                  list[index].type == 'message.complete'),
          textIsString:
              index > previousSegment &&
              index < list.length &&
              list[index].payload['text'] is String,
        ),
        () =>
            index <= previousSegment ||
                index >= list.length ||
                (list[index].type != 'message.delta' &&
                    list[index].type != 'message.complete') ||
                list[index].payload['text'] is! String
            ? 0
            : 1,
        1,
      );
      if (segmentOk == 0) {
        segmentsValid = false;
        break;
      }
      previousSegment = index;
    }
    if (messageIndex < 0 ||
        messageIndex >= list.length ||
        list[messageIndex].type == 'turn.status' ||
        !segmentsValid) {
      throw StateError('terminal plan invalid');
    }
    return GatewayTurnTerminalResult.tryCreate(
      messageId: list[messageIndex].messageId,
      assistantText: [
        for (final index in segments) list[index].payload['text'] as String,
      ].join(),
    );
  } on _TerminalPlanDeclined {
    // Design-path decline: Dart original below, no failure note.
  } catch (_) {
    _noteRustRecoveryFailure();
  }
  final ordered = events.toList(growable: false)
    ..sort((left, right) => left.seq.compareTo(right.seq));
  String? messageId;
  var assistantText = '';
  for (final event in ordered) {
    switch (event.type) {
      case 'message.start':
        if (messageId != event.messageId) assistantText = '';
        messageId = event.messageId;
        break;
      case 'message.delta':
        if (messageId != event.messageId) {
          messageId = event.messageId;
          assistantText = '';
        }
        assistantText += event.payload['text'] as String;
        break;
      case 'message.complete':
        messageId = event.messageId;
        assistantText = event.payload['text'] as String;
        break;
      case 'turn.status':
        break;
    }
  }
  if (messageId == null) return null;
  return GatewayTurnTerminalResult.tryCreate(
    messageId: messageId,
    assistantText: assistantText,
  );
}

bool _canonicalRecoveryUuid(String value) =>
    RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    ).hasMatch(value) &&
    value != '00000000-0000-0000-0000-000000000000';

bool _validRecoveryReference(String value) =>
    value.isNotEmpty &&
    value.length <= 256 &&
    value.trim() == value &&
    !value.codeUnits.any((unit) => unit < 32 || unit >= 127 && unit <= 159);

int _recoveryStatusCode(GatewayRecoveryTurnStatus status) => switch (status) {
  GatewayRecoveryTurnStatus.accepted => 0,
  GatewayRecoveryTurnStatus.running => 1,
  GatewayRecoveryTurnStatus.waitingInput => 2,
  GatewayRecoveryTurnStatus.completed => 3,
  GatewayRecoveryTurnStatus.failed => 4,
  GatewayRecoveryTurnStatus.interrupted => 5,
};

bool _transitionAllowed(
  GatewayRecoveryTurnStatus from,
  GatewayRecoveryTurnStatus to,
) {
  try {
    final code = rust_gateway.gatewayRecoveryTransitionAllowed(
      fromCode: _recoveryStatusCode(from),
      toCode: _recoveryStatusCode(to),
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('transition plan invalid');
    // Decline: fall through to the Dart original without a failure note.
  } catch (_) {
    _noteRustRecoveryFailure();
  }
  if (from == to) return true;
  if (from.isTerminal) return false;
  return switch (from) {
    GatewayRecoveryTurnStatus.accepted =>
      to == GatewayRecoveryTurnStatus.running ||
          to == GatewayRecoveryTurnStatus.failed ||
          to == GatewayRecoveryTurnStatus.interrupted,
    GatewayRecoveryTurnStatus.running =>
      to == GatewayRecoveryTurnStatus.waitingInput ||
          to == GatewayRecoveryTurnStatus.completed ||
          to == GatewayRecoveryTurnStatus.failed ||
          to == GatewayRecoveryTurnStatus.interrupted,
    GatewayRecoveryTurnStatus.waitingInput =>
      to == GatewayRecoveryTurnStatus.running ||
          to == GatewayRecoveryTurnStatus.failed ||
          to == GatewayRecoveryTurnStatus.interrupted,
    GatewayRecoveryTurnStatus.completed ||
    GatewayRecoveryTurnStatus.failed ||
    GatewayRecoveryTurnStatus.interrupted => false,
  };
}

bool _snapshotTransitionAllowed(
  GatewayRecoveryTurnStatus from,
  GatewayRecoveryTurnStatus to,
) {
  final allowed = _gtrPlan(
    () => rust_gateway.gtrSnapshotTransition(
      fromCode: _recoveryStatusCode(from),
      toCode: _recoveryStatusCode(to),
    ),
    () {
      if (from == to) return 1;
      if (from.isTerminal) return 0;
      // A server-selected snapshot may skip replayed intermediate states but
      // can never regress to accepted or leave a terminal state.
      return to.isTerminal ? 1 : 0;
    },
    1,
  );
  return allowed == 1;
}
