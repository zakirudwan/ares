import 'dart:convert';

import '../../src/rust/api/gateway_bounded.dart' as rust_gateway;
import '../models/gateway_turn_contract.dart';

/// Rust recovery plan failed or was malformed; never fall back to a
/// Dart twin for a durable turn decision.
final class GatewayTurnRecoveryPlanError extends StateError {
  GatewayTurnRecoveryPlanError(super.message);
}

/// Rust-only plan code validated to 0..max before any side effect;
/// decline, out-of-range, or a native failure throws fail-loud.
int _gtrPlan(Object Function() call, int max) {
  final int code;
  try {
    final v = call();
    code = v is int ? v : (v as dynamic).toInt() as int;
  } on GatewayTurnRecoveryPlanError {
    rethrow;
  } catch (e) {
    throw GatewayTurnRecoveryPlanError(
      'gateway_recovery plan native failure: $e',
    );
  }
  if (code < 0 || code > max) {
    throw GatewayTurnRecoveryPlanError(
      'gateway_recovery plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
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
    if (!(validReference && !containsZero && !overCap)) {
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
    final validCombination =
        _gtrPlan(
          () => rust_gateway.gatewayRecoveryRehydrateOk(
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
          ),
          1,
        ) ==
        1;
    // Exactness: the Dart combination formula is the oracle.
    if (validCombination != (structurallyValid && activeCombination)) {
      throw GatewayTurnRecoveryPlanError('rehydrate plan malformed');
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
      1,
    );
    if (mark == 0) return this;
    return _copyWith(ackUncertain: true, reconcilePending: false);
  }

  GatewayTurnRecoveryState markDisconnected() {
    if (failure != null || isTerminal) return this;
    return _copyWith(ackUncertain: true, reconcilePending: false);
  }

  /// Retains only metadata needed for bounded terminal/failure introspection.
  GatewayTurnRecoveryState releasePayloads() {
    if (eventsBySeq.isEmpty && snapshot == null) return this;
    return _copyWith(eventsBySeq: const {}, clearSnapshot: true);
  }

  GatewayTurnRecoveryState applyAck(GatewayTurnAck ack) {
    final currentStatus = status;
    final plan = _gtrPlan(
      () => rust_gateway.gatewayRecoveryAckPlan(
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
      ),
      7,
    );
    final wantAck = failure != null
        ? 0
        : ack.clientTurnId != clientTurnId
        ? 1
        : (turnId != null && turnId != ack.turnId)
        ? 2
        : ack.lastSeq < lastSeq
        ? 3
        : ack.lastSeq > lastSeq
        ? 4
        : (currentStatus != null &&
              !_transitionAllowed(currentStatus, ack.status))
        ? 5
        : (ack.status == GatewayRecoveryTurnStatus.completed &&
              terminalResult == null)
        ? 7
        : 6;
    if (plan != wantAck) {
      throw GatewayTurnRecoveryPlanError('ack plan malformed');
    }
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
        // The server has committed events not yet applied locally.
        // Preserve the local cursor and reconcile; never infer that
        // the prompt should be sent.
        return _copyWith(
          turnId: ack.turnId,
          ackUncertain: true,
          reconcilePending: false,
        );
      case 5:
        return _fail(GatewayTurnRecoveryFailure.invalidTransition);
      default:
        final completedWithoutMaterial = plan == 7;
        return _copyWith(
          turnId: ack.turnId,
          status: completedWithoutMaterial ? status : ack.status,
          ackUncertain: completedWithoutMaterial,
          reconcilePending: completedWithoutMaterial,
        );
    }
  }

  GatewayTurnRecoveryState applyEvent(
    GatewayTurnEvent event, {
    int? payloadBytes,
  }) {
    final duplicate = eventsBySeq[event.seq];
    final plan = _gtrPlan(
      () => rust_gateway.gatewayRecoveryEventPlan(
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
      ),
      6,
    );
    final wantEvent = failure != null
        ? 0
        : (turnId != null && turnId != event.turnId)
        ? 1
        : duplicate != null
        ? (duplicate.sameWireEvent(event) ? 0 : 2)
        : isTerminal
        ? 3
        : event.seq <= lastSeq
        ? 0
        : event.seq != lastSeq + 1
        ? 4
        : (payloadBytes ?? 0) < 0
        ? 5
        : 6;
    if (plan != wantEvent) {
      throw GatewayTurnRecoveryPlanError('event plan malformed');
    }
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
    // Plan 6 accept: materialisation below is not a fallback.
    final acceptedPayloadBytes = payloadBytes ?? payloadBytesFor(event);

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
    return _fail(reason);
  }

  GatewayTurnRecoveryState _fail(GatewayTurnRecoveryFailure reason) {
    if (failure != null) return this;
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

GatewayTurnTerminalResult? _terminalResultFromEvents(
  Iterable<GatewayTurnEvent> events,
) {
  final list = events.toList(growable: false)
    ..sort((left, right) => left.seq.compareTo(right.seq));
  final firstIndexByMessage = <String, int>{};
  for (var i = 0; i < list.length; i++) {
    firstIndexByMessage.putIfAbsent(list[i].messageId, () => i);
  }
  final List<int> plan;
  try {
    plan = rust_gateway.gatewayTerminalResultPlan(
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
  } catch (e) {
    throw GatewayTurnRecoveryPlanError('terminal plan native failure: $e');
  }
  if (plan.isEmpty) {
    if (list.any((e) => e.type != 'turn.status')) {
      throw GatewayTurnRecoveryPlanError('terminal plan invalid');
    }
    return null;
  }
  if (plan.length == 1 && plan.first == -1) {
    throw GatewayTurnRecoveryPlanError('terminal plan declined');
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
    throw GatewayTurnRecoveryPlanError('terminal plan invalid');
  }
  // Exactness oracle: fold segments exactly as the original did.
  String? wantMessageId;
  var wantSegments = <int>[];
  var wantGroup = -1;
  for (var i = 0; i < list.length; i++) {
    final event = list[i];
    switch (event.type) {
      case 'message.start':
        if (wantMessageId != event.messageId) wantSegments = [];
        wantMessageId = event.messageId;
        wantGroup = firstIndexByMessage[event.messageId]!;
      case 'message.delta':
        if (wantMessageId != event.messageId) {
          wantMessageId = event.messageId;
          wantSegments = [];
        }
        wantGroup = firstIndexByMessage[event.messageId]!;
        wantSegments.add(i);
      case 'message.complete':
        wantMessageId = event.messageId;
        wantGroup = firstIndexByMessage[event.messageId]!;
        wantSegments = [i];
      case 'turn.status':
        break;
      default:
        throw GatewayTurnRecoveryPlanError('terminal plan invalid');
    }
  }
  if (wantMessageId == null ||
      messageIndex != wantGroup ||
      segments.length != wantSegments.length ||
      !List.generate(
        segments.length,
        (i) => segments[i] == wantSegments[i],
      ).every((e) => e)) {
    throw GatewayTurnRecoveryPlanError('terminal plan invalid');
  }
  return GatewayTurnTerminalResult.tryCreate(
    messageId: list[messageIndex].messageId,
    assistantText: [
      for (final index in segments) list[index].payload['text'] as String,
    ].join(),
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
  final code = _gtrPlan(
    () => rust_gateway.gatewayRecoveryTransitionAllowed(
      fromCode: _recoveryStatusCode(from),
      toCode: _recoveryStatusCode(to),
    ),
    1,
  );
  final want = from == to
      ? 1
      : from.isTerminal
      ? 0
      : switch (from) {
          GatewayRecoveryTurnStatus.accepted =>
            const {
                  GatewayRecoveryTurnStatus.running,
                  GatewayRecoveryTurnStatus.failed,
                  GatewayRecoveryTurnStatus.interrupted,
                }.contains(to)
                ? 1
                : 0,
          GatewayRecoveryTurnStatus.running =>
            const {
                  GatewayRecoveryTurnStatus.waitingInput,
                  GatewayRecoveryTurnStatus.completed,
                  GatewayRecoveryTurnStatus.failed,
                  GatewayRecoveryTurnStatus.interrupted,
                }.contains(to)
                ? 1
                : 0,
          GatewayRecoveryTurnStatus.waitingInput =>
            const {
                  GatewayRecoveryTurnStatus.running,
                  GatewayRecoveryTurnStatus.failed,
                  GatewayRecoveryTurnStatus.interrupted,
                }.contains(to)
                ? 1
                : 0,
          _ => 0,
        };
  if (code != want) {
    throw GatewayTurnRecoveryPlanError('transition plan malformed');
  }
  return code == 1;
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
    1,
  );
  return allowed == 1;
}
