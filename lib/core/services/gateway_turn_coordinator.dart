import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;

import 'package:uuid/uuid.dart';

import '../../src/rust/api/gateway_bounded.dart' as rust_gateway;
import '../../src/rust/api/gateway_turn.dart' as rust_turn;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/gateway_turn_contract.dart';
import 'gateway_turn_journal.dart';
import 'gateway_turn_recovery.dart';
import 'ws_client.dart';

typedef GatewayTurnFreshSocketFactory = Future<WsClient> Function();
typedef GatewayTurnIdFactory = String Function();
typedef GatewayTurnClock = DateTime Function();
bool _rustGatewayBoundedInitStarted = false;

/// The bounded-apply capability arithmetic lives in Rust
/// (`rust/src/api/gateway_bounded.rs`); any native failure falls back to
/// the Dart arithmetic in this file. The reducer stays Dart.
void _noteRustGatewayBoundedFailure() {
  if (!_rustGatewayBoundedInitStarted) {
    _rustGatewayBoundedInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Gateway turn decisions live in Rust (`rust/src/api/gateway_turn.rs`);
/// any native failure falls back to the Dart original passed in. The
/// fallback is the original expression, never this wrapper.
bool _gatewayTurnBool(bool Function() call, bool fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustGatewayBoundedFailure();
    return fallback;
  }
}

int _gatewayTurnCode(int Function() call, int fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustGatewayBoundedFailure();
    return fallback;
  }
}

/// Lazy-fallback variant for plans whose Dart original short-circuits:
/// the fallback runs only when Rust declines or fails, never eagerly.
int _gatewayTurnCodeLazy(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustGatewayBoundedFailure();
    return fallback();
  }
}

bool _gtc2NativeFailed = false;
void _gtc2NoteFailure(Object error) {
  if (_gtc2NativeFailed) return;
  _gtc2NativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _gtc2NativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _gtc2NativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure latches native off and runs the
/// verbatim Dart fallback lazily (never this wrapper, never recursive).
int _gtc2Plan(Object Function() call, int Function() fallback, int max) {
  if (_gtc2NativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    if (code < 0 || code > max) {
      _gtc2NativeFailed = true;
      return fallback();
    }
    return code;
  } catch (e) {
    _gtc2NoteFailure(e);
    return fallback();
  }
}

bool _gatewayTurnCanReconcile(bool sameClient, bool connected) =>
    _gatewayTurnBool(
      () => rust_turn.gatewayTurnCanReconcileSameClient(
        sameClient: sameClient,
        connected: connected,
      ),
      sameClient && connected,
    );

bool _gatewayTurnActionIsReconcile(GatewayTurnRecoveryState state) =>
    _gatewayTurnBool(
      () => rust_turn.gatewayTurnActionIsReconcile(
        requiredActionCode: state.requiredAction.index,
      ),
      state.requiredAction == GatewayTurnRecoveryAction.reconcile,
    );

bool _gatewayTurnAdmissionRevoked(bool Function()? maySubmit) {
  final result = maySubmit?.call();
  return _gatewayTurnBool(
    () => rust_turn.gatewayTurnAdmissionRevoked(
      maySubmitCode: result == null ? -1 : (result ? 1 : 0),
    ),
    result == false,
  );
}

typedef GatewayTurnStateCallback =
    void Function(GatewayTurnRecoveryState state);
typedef GatewayTurnSettledCallback =
    void Function(GatewayTurnRecoveryState state);

/// Fired whenever `session.open` authoritatively binds a draft (local) session
/// id to the server's durable stored id. Lets an owning layer reconcile
/// server-side records after both first persistence and reconnect.
typedef GatewayTurnSessionBoundCallback =
    void Function(String localSessionId, String storedSessionId);

/// Fired whenever a coordinator socket binds a local session to the live
/// runtime id carried by server-request and event frames.
typedef GatewayTurnRuntimeBoundCallback =
    void Function(String localSessionId, String runtimeSessionId);

class GatewayTurnAdmissionRevoked implements Exception {
  const GatewayTurnAdmissionRevoked();
  @override
  String toString() => 'Local turn admission was revoked before submission.';
}

enum GatewayTurnCoordinatorFailure {
  closed,
  transportUnavailable,
  unsupportedCapability,
  unsupportedCapabilityWithPendingTurns,
  invalidBinding,
  invalidResponse,
  turnUnknown,
  replayPruned,
}

class GatewayTurnCoordinatorException implements Exception {
  final GatewayTurnCoordinatorFailure failure;

  /// True when the failure came from a gateway whose `gateway.ready` greeting
  /// cleanly lacks the durable turn-recovery contract (a stock Hermes server),
  /// as opposed to a v2-capable gateway rejecting one feature (attachments)
  /// or an unsafe/malformed advertisement. Only the clean-absence case may
  /// be surfaced to the user as "this server doesn't offer recovery" rather
  /// than a failure.
  final bool stockGateway;

  const GatewayTurnCoordinatorException(
    this.failure, {
    this.stockGateway = false,
  });

  @override
  String toString() => 'Gateway turn coordinator stopped: ${failure.name}.';
}

enum GatewayTurnAttachmentKind { image, file }

/// Opaque receipt issued by the recovery runtime that staged the attachment.
///
/// Paths, `@file:` references, payload bytes, and display names never enter the
/// durable turn contract. A receipt is accepted by [GatewayTurnCoordinator]
/// only while the exact transport generation that issued it is still active.
class GatewayTurnAttachmentReceipt {
  final String attachmentId;
  final String clientAttachmentId;
  final String sha256;
  final int byteLength;
  final String mediaType;
  final GatewayTurnAttachmentKind kind;
  final int _transportGeneration;

  const GatewayTurnAttachmentReceipt._({
    required this.attachmentId,
    required this.clientAttachmentId,
    required this.sha256,
    required this.byteLength,
    required this.mediaType,
    required this.kind,
    required this._transportGeneration,
  });

  Map<String, Object> toWire() => <String, Object>{
    'attachment_id': attachmentId,
    'client_attachment_id': clientAttachmentId,
    'sha256': sha256,
    'byte_length': byteLength,
    'media_type': mediaType,
  };
}

/// Count-only retention view for bounded lifecycle tests and diagnostics.
class GatewayTurnCoordinatorRetentionSnapshot {
  final int activeStates;
  final int settledTombstones;
  final int observers;
  final int activeTurnMappings;
  final int durableTimestampFloors;
  final int retainedEventCount;
  final int retainedSnapshots;
  final bool poisoned;

  const GatewayTurnCoordinatorRetentionSnapshot({
    required this.activeStates,
    required this.settledTombstones,
    required this.observers,
    required this.activeTurnMappings,
    required this.durableTimestampFloors,
    required this.retainedEventCount,
    required this.retainedSnapshots,
    required this.poisoned,
  });
}

/// Opt-in registry for recovery-v2 transports.
///
/// Each local chat owns a distinct physical socket. The registry is deliberately
/// separate from the legacy Desktop transport until a later activation slice.
class GatewayTurnCoordinatorRegistry {
  final String connectionId;
  final String endpointDigest;
  final GatewayTurnJournal journal;
  final GatewayTurnFreshSocketFactory freshSocketFactory;
  final GatewayTurnIdFactory uuidFactory;
  final GatewayTurnClock clock;
  final Map<String, GatewayTurnCoordinator> _coordinators = {};
  final Expando<bool> _leasedSockets = Expando<bool>();
  final Map<String, int> _sessionGenerations = {};
  final Map<String, _GatewayTurnSettledRegistration> _turnSettledListeners = {};
  final Map<Object, void Function()> _turnActivityListeners = {};
  final Map<String, _GatewayTurnSessionBoundRegistration>
  _sessionBoundListeners = {};
  Future<void> _tail = Future<void>.value();
  int _generation = 0;
  bool _closed = false;

  /// Set on every coordinator so request/event routing can translate the live
  /// runtime session id back to the app's local session id.
  GatewayTurnRuntimeBoundCallback? onRuntimeBound;

  GatewayTurnCoordinatorRegistry({
    required this.connectionId,
    required this.endpointDigest,
    required this.journal,
    required this.freshSocketFactory,
    GatewayTurnIdFactory? uuidFactory,
    GatewayTurnClock? clock,
  }) : uuidFactory = uuidFactory ?? const Uuid().v4,
       clock = clock ?? (() => DateTime.now().toUtc()) {
    if (!_boundedIdentity(connectionId) || !_lowerHexDigest(endpointDigest)) {
      throw ArgumentError('Invalid coordinator registry identity.');
    }
  }

  /// Registers the current route owner for one local session's settlements.
  ///
  /// Replacing a route returns a new token. A late dispose from the previous
  /// route cannot unregister its replacement because removal is token-checked.
  Object setTurnSettledListener(
    String localSessionId,
    GatewayTurnSettledCallback listener,
  ) {
    final gate = _gatewayTurnCodeLazy(() {
      final c = rust_turn.gtRegistryListenerGate(
        identityOk: _boundedIdentity(localSessionId),
        closed: _closed,
      );
      if (c < 0 || c > 2) throw StateError('decline');
      return c;
    }, () => !_boundedIdentity(localSessionId) ? 0 : (_closed ? 1 : 2));
    if (gate == 0) {
      throw ArgumentError.value(
        localSessionId,
        'localSessionId',
        'Invalid local session identity.',
      );
    }
    if (gate == 1) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.closed,
      );
    }
    final token = Object();
    _turnSettledListeners[localSessionId] = _GatewayTurnSettledRegistration(
      token,
      listener,
    );
    return token;
  }

  /// Removes a route's listener only when [registration] still owns it.
  void removeTurnSettledListener(String localSessionId, Object registration) {
    final current = _turnSettledListeners[localSessionId];
    if (_gtc2Plan(
          () => rust_turn.gtc2ListenerPlan(
            registered: current != null,
            sameToken:
                current != null && identical(current.token, registration),
            closed: _closed,
          ),
          () => current != null && identical(current.token, registration)
              ? 1
              : _closed
              ? 3
              : current != null
              ? 2
              : 0,
          3,
        ) !=
        1) {
      return;
    }
    _turnSettledListeners.remove(localSessionId);
  }

  /// True when any retained coordinator has an unresolved turn. The
  /// background keep-alive policy uses this to bound the foreground
  /// service to user-visible work instead of merely-live sockets.
  bool get hasActiveTurn => _gatewayTurnBool(
    () => rust_turn.gatewayTurnAnyActive(
      activeFlags: _coordinators.values.map((c) => c.hasActiveTurn).toList(),
    ),
    _coordinators.values.any((c) => c.hasActiveTurn),
  );

  /// Registers an app-level observer notified whenever any coordinator's
  /// active-turn state may have changed. Listeners recompute [hasActiveTurn]
  /// themselves; notifications are deliberately value-less and idempotent.
  Object addTurnActivityListener(void Function() listener) {
    if (_closed) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.closed,
      );
    }
    final token = Object();
    _turnActivityListeners[token] = listener;
    return token;
  }

  void removeTurnActivityListener(Object token) {
    _turnActivityListeners.remove(token);
  }

  void _notifyTurnActivity() {
    for (final listener in _turnActivityListeners.values.toList(
      growable: false,
    )) {
      listener();
    }
  }

  /// Registers the current route owner for one local session's bindings.
  ///
  /// Retained coordinators dispatch through this map, so replacing a route
  /// takes effect without rebuilding its recovery transport.
  Object setSessionBoundListener(
    String localSessionId,
    GatewayTurnSessionBoundCallback listener,
  ) {
    final gate = _gatewayTurnCodeLazy(() {
      final c = rust_turn.gtRegistryListenerGate(
        identityOk: _boundedIdentity(localSessionId),
        closed: _closed,
      );
      if (c < 0 || c > 2) throw StateError('decline');
      return c;
    }, () => !_boundedIdentity(localSessionId) ? 0 : (_closed ? 1 : 2));
    if (gate == 0) {
      throw ArgumentError.value(
        localSessionId,
        'localSessionId',
        'Invalid local session identity.',
      );
    }
    if (gate == 1) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.closed,
      );
    }
    final token = Object();
    _sessionBoundListeners[localSessionId] =
        _GatewayTurnSessionBoundRegistration(token, listener);
    final durable = _coordinators[localSessionId]?.durableBinding;
    if (durable != null) {
      listener(localSessionId, durable.storedSessionId);
    }
    return token;
  }

  /// Removes a route's listener only when [registration] still owns it.
  void removeSessionBoundListener(String localSessionId, Object registration) {
    final current = _sessionBoundListeners[localSessionId];
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnListenerRemovable(
        currentPresent: current != null,
        tokenIdentical:
            current != null && identical(current.token, registration),
      ),
      current != null && identical(current.token, registration),
    )) {
      return;
    }
    _sessionBoundListeners.remove(localSessionId);
  }

  Future<GatewayTurnCoordinator> open(String localSessionId) {
    if (_gtc2Plan(
          () => rust_turn.gtc2OpenPlan(
            identityBounded: _boundedIdentity(localSessionId),
            registered: _coordinators.containsKey(localSessionId),
            identicalExisting: _coordinators[localSessionId] != null,
            closed: _closed,
          ),
          () => !_boundedIdentity(localSessionId)
              ? 0
              : _closed
              ? 3
              : _coordinators[localSessionId] != null
              ? 1
              : 2,
          3,
        ) ==
        0) {
      throw ArgumentError.value(
        localSessionId,
        'localSessionId',
        'Invalid local session identity.',
      );
    }
    final requestedGeneration = _sessionGenerations[localSessionId] ?? 0;
    final requestedRegistryGeneration = _generation;
    return _serialized(() async {
      _requireOpenGeneration(
        localSessionId,
        requestedGeneration,
        requestedRegistryGeneration,
      );
      final coordinator = _coordinators.putIfAbsent(
        localSessionId,
        () =>
            GatewayTurnCoordinator(
                connectionId: connectionId,
                endpointDigest: endpointDigest,
                localSessionId: localSessionId,
                journal: journal,
                freshSocketFactory: _leaseFreshSocket,
                uuidFactory: uuidFactory,
                clock: clock,
              )
              ..onTurnSettled = (state) {
                _turnSettledListeners[localSessionId]?.listener(state);
              }
              ..onTurnActivityChanged = (_) {
                _notifyTurnActivity();
              }
              ..onSessionBound = (local, stored) {
                _sessionBoundListeners[localSessionId]?.listener(local, stored);
              }
              ..onRuntimeBound = onRuntimeBound,
      );
      Object? firstError;
      StackTrace? firstStack;
      try {
        await coordinator.ensureOpen();
        _requireOpenGeneration(
          localSessionId,
          requestedGeneration,
          requestedRegistryGeneration,
        );
        if (!identical(_coordinators[localSessionId], coordinator)) {
          throw const GatewayTurnCoordinatorException(
            GatewayTurnCoordinatorFailure.closed,
          );
        }
        return coordinator;
      } catch (error, stack) {
        firstError = error;
        firstStack = stack;
      }
      // A fail-closed state that could not be sealed durably is an absorbing
      // same-process stop. Keep this exact coordinator registered until an
      // explicit registry close resets its lifecycle.
      final openErrorPlan = _gtc2Plan(
        () => rust_turn.gtc2OpenErrorPlan(
          poisonedUnpersisted: coordinator._isPoisoned,
          closeOk: true,
          registeredSame: identical(_coordinators[localSessionId], coordinator),
        ),
        () => coordinator._isPoisoned ? 2 : 1,
        2,
      );
      if (openErrorPlan == 2) {
        Error.throwWithStackTrace(firstError, firstStack);
      }
      if (openErrorPlan == 1 &&
          identical(_coordinators[localSessionId], coordinator)) {
        _coordinators.remove(localSessionId);
      }
      try {
        await coordinator.close();
      } catch (_) {
        // The open failure remains the primary result.
      }
      Error.throwWithStackTrace(firstError, firstStack);
    });
  }

  Future<GatewayTurnRecoveryState> submit({
    required String localSessionId,
    required String text,
    List<GatewayTurnAttachmentReceipt> attachments = const [],
    GatewayTurnStateCallback? onState,
    bool Function()? maySubmit,
  }) async {
    if (_gatewayTurnAdmissionRevoked(maySubmit)) {
      throw const GatewayTurnAdmissionRevoked();
    }
    final coordinator = await open(localSessionId);
    // maySubmit is consulted exactly once here, after open, as HEAD does.
    final revokedAfterOpen = _gatewayTurnAdmissionRevoked(maySubmit);
    final admissionPlan = _gtc2Plan(
      () => rust_turn.gtc2SubmitAdmissionPlan(
        revokedBefore: false,
        revokedAfterOpen: revokedAfterOpen,
        closed: _closed,
      ),
      () => revokedAfterOpen
          ? 1
          : _closed
          ? 2
          : 0,
      2,
    );
    if (admissionPlan == 1) {
      throw const GatewayTurnAdmissionRevoked();
    }
    if (admissionPlan == 2) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.closed,
      );
    }
    return coordinator.submit(
      text: text,
      attachments: attachments,
      onState: onState,
      maySubmit: maySubmit,
    );
  }

  Future<GatewayTurnAttachmentReceipt> stageAttachment({
    required String localSessionId,
    required String clientAttachmentId,
    required String name,
    required String dataUrl,
    required int byteLength,
    required String mediaType,
    required GatewayTurnAttachmentKind kind,
  }) async {
    final coordinator = await open(localSessionId);
    return coordinator.stageAttachment(
      clientAttachmentId: clientAttachmentId,
      name: name,
      dataUrl: dataUrl,
      byteLength: byteLength,
      mediaType: mediaType,
      kind: kind,
    );
  }

  Future<void> detachAttachments({
    required String localSessionId,
    required Iterable<GatewayTurnAttachmentReceipt> attachments,
  }) async {
    final coordinator = await open(localSessionId);
    await coordinator.detachAttachments(attachments);
  }

  Future<List<GatewayTurnRecoveryState>> recoverPending(
    String localSessionId, {
    GatewayTurnStateCallback? onState,
  }) async {
    final coordinator = await open(localSessionId);
    return coordinator.recoverPending(onState: onState);
  }

  Future<GatewayTurnRecoveryState> interrupt({
    required String localSessionId,
    required String clientTurnId,
  }) async {
    final coordinator = await open(localSessionId);
    return coordinator.interrupt(clientTurnId);
  }

  Future<void> close(String localSessionId) {
    _sessionGenerations[localSessionId] = _gatewayTurnCode(
      () =>
          rust_turn.gatewayTurnNextGeneration(
            current: _sessionGenerations[localSessionId] ?? 0,
          ) ??
          ((_sessionGenerations[localSessionId] ?? 0) + 1),
      (_sessionGenerations[localSessionId] ?? 0) + 1,
    );
    _turnSettledListeners.remove(localSessionId);
    _sessionBoundListeners.remove(localSessionId);
    return _serialized(() async {
      final coordinator = _coordinators[localSessionId];
      if (coordinator == null) return;
      try {
        await coordinator.close();
      } finally {
        if (_gtc2Plan(
                  () => rust_turn.gtc2RegistryClosePlan(
                    found: true,
                    identicalRegistered: identical(
                      _coordinators[localSessionId],
                      coordinator,
                    ),
                    closeThrew: false,
                  ),
                  () =>
                      1 |
                      (identical(_coordinators[localSessionId], coordinator)
                          ? 2
                          : 0),
                  7,
                ) &
                2 !=
            0) {
          _coordinators.remove(localSessionId);
        }
      }
    });
  }

  Future<void> closeAll() {
    final entryPlan = _gtc2Plan(
      () => rust_turn.gtc2CloseAllPlan(
        closedAlready: _closed,
        coordinatorCount: _coordinators.length,
        firstErrorPresent: false,
      ),
      () => _closed ? 0 : 1,
      2,
    );
    if (entryPlan == 0) return _tail;
    _closed = true;
    _generation += 1;
    _turnSettledListeners.clear();
    _turnActivityListeners.clear();
    _sessionBoundListeners.clear();
    return _serialized(() async {
      final coordinators = _coordinators.values.toList(growable: false);
      Object? firstError;
      StackTrace? firstStack;
      var errorCount = 0;
      for (final coordinator in coordinators) {
        try {
          await coordinator.close();
        } catch (error, stack) {
          errorCount++;
          firstError ??= error;
          firstStack ??= stack;
        }
      }
      _coordinators.clear();
      final closePlan = _gtc2Plan(
        () => rust_turn.gtc2CloseAllPlan(
          closedAlready: false,
          coordinatorCount: errorCount,
          firstErrorPresent: firstError != null,
        ),
        () => firstError != null ? 2 : 1,
        2,
      );
      if (closePlan == 2) {
        Error.throwWithStackTrace(firstError!, firstStack!);
      }
    });
  }

  Future<WsClient> _leaseFreshSocket() async {
    final client = await freshSocketFactory();
    if (_gtc2Plan(
          () => rust_turn.gtc2LeaseSocketPlan(
            reusedTransport: _leasedSockets[client] == true,
            closed: _closed,
            connected: client.isConnected,
          ),
          () => _leasedSockets[client] == true
              ? 1
              : _closed
              ? 2
              : 0,
          2,
        ) ==
        1) {
      throw StateError('The fresh socket factory reused a transport.');
    }
    _leasedSockets[client] = true;
    return client;
  }

  void _requireOpenGeneration(
    String localSessionId,
    int requestedGeneration,
    int requestedRegistryGeneration,
  ) {
    if (_gtc2Plan(
          () => rust_turn.gtc2RequireOpenPlan(
            closed: _closed,
            generationSame:
                _generation == requestedRegistryGeneration &&
                (_sessionGenerations[localSessionId] ?? 0) ==
                    requestedGeneration,
            poisoned: false,
          ),
          () =>
              _closed ||
                  _generation != requestedRegistryGeneration ||
                  (_sessionGenerations[localSessionId] ?? 0) !=
                      requestedGeneration
              ? 1
              : 0,
          2,
        ) !=
        0) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.closed,
      );
    }
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final run = _tail.then((_) => action());
    _tail = run.then<void>((_) {}, onError: (_, _) {});
    return run;
  }
}

class _GatewayTurnSettledRegistration {
  final Object token;
  final GatewayTurnSettledCallback listener;

  const _GatewayTurnSettledRegistration(this.token, this.listener);
}

class _GatewayTurnSessionBoundRegistration {
  final Object token;
  final GatewayTurnSessionBoundCallback listener;

  const _GatewayTurnSessionBoundRegistration(this.token, this.listener);
}

/// Serializes one local chat's open/submit/event/reconcile lifecycle.
class GatewayTurnCoordinator {
  static const int maxSettledTombstones = GatewayTurnJournal.maxEntries;

  final String connectionId;
  final String endpointDigest;
  final String localSessionId;
  final GatewayTurnJournal journal;
  final GatewayTurnFreshSocketFactory freshSocketFactory;
  final GatewayTurnIdFactory uuidFactory;
  final GatewayTurnClock clock;

  final Map<String, GatewayTurnRecoveryState> _states = {};
  final Map<String, String> _clientTurnByTurnId = {};
  final Map<String, GatewayTurnStateCallback> _observers = {};
  final LinkedHashMap<String, GatewayTurnRecoveryState> _settledTombstones =
      LinkedHashMap<String, GatewayTurnRecoveryState>();
  final Map<String, int> _durableTimestampFloors = {};
  final Map<String, GatewayTurnAttachmentReceipt> _stagedAttachments = {};
  final Expando<bool> _usedSockets = Expando<bool>();
  Future<void> _tail = Future<void>.value();
  WsClient? _client;
  GatewaySessionBinding? _runtimeBinding;
  GatewayTurnJournalBinding? _durableBinding;
  int _transportGeneration = 0;
  bool _closed = false;

  /// Called exactly once when a turn is settled into the tombstone,
  /// whether completed successfully or fail-closed.
  GatewayTurnSettledCallback? onTurnSettled;

  /// Called after every mutation that can cross the active/inactive
  /// boundary (submit, settle, discard, recovery restore), reporting the
  /// coordinator's current `hasActiveTurn`. The value is idempotent —
  /// consumers recompute the aggregate — so redundant calls are harmless.
  /// The background keep-alive policy uses this to bound the foreground
  /// service to unresolved turns.
  void Function(bool active)? onTurnActivityChanged;

  /// True while at least one submitted turn is unresolved (in flight or
  /// awaiting reconcile) AND the transport is live. Settled turns live in
  /// tombstones and do not count. A turn whose socket was lost does not
  /// count either: the foreground service exists to protect a live socket,
  /// and with the transport gone there is nothing to protect — reconcile
  /// runs on resume (never an auto-resend), so an FGS on a dead connection
  /// would pin the process for a socket that cannot deliver anything.
  bool get hasActiveTurn => _gatewayTurnBool(
    () => rust_turn.gatewayTurnCoordinatorActive(
      stateCount: _states.length,
      clientConnected: _client?.isConnected == true,
    ),
    _states.isNotEmpty && _client?.isConnected == true,
  );

  void _notifyTurnActivity() => onTurnActivityChanged?.call(hasActiveTurn);

  /// Called after every authoritative durable `session.open` binding.
  GatewayTurnSessionBoundCallback? onSessionBound;

  /// Called whenever this coordinator binds to a live runtime session id.
  GatewayTurnRuntimeBoundCallback? onRuntimeBound;

  GatewayTurnCoordinator({
    required this.connectionId,
    required this.endpointDigest,
    required this.localSessionId,
    required this.journal,
    required this.freshSocketFactory,
    required this.uuidFactory,
    required this.clock,
  }) {
    if (!_boundedIdentity(connectionId) ||
        !_lowerHexDigest(endpointDigest) ||
        !_boundedIdentity(localSessionId)) {
      throw ArgumentError('Invalid turn coordinator identity.');
    }
  }

  GatewaySessionBinding? get runtimeBinding => _runtimeBinding;

  GatewayTurnJournalBinding? get durableBinding => _durableBinding;

  GatewayTurnRecoveryState? stateFor(String clientTurnId) {
    final local = _states[clientTurnId] ?? _settledTombstones[clientTurnId];
    final processFailure = _processPoisonedFailure;
    final source = _gatewayTurnCode(
      () => rust_turn.gatewayTurnStateForSource(
        localPresent: local != null,
        poisonedIdEqual: processFailure?.clientTurnId == clientTurnId,
      ),
      local != null
          ? 0
          : (processFailure?.clientTurnId == clientTurnId ? 1 : 2),
    );
    return switch (source) {
      0 => local,
      1 => processFailure,
      _ => null,
    };
  }

  GatewayTurnCoordinatorRetentionSnapshot get retentionSnapshot {
    final retained = <GatewayTurnRecoveryState>[
      ..._states.values,
      ..._settledTombstones.values,
    ];
    return GatewayTurnCoordinatorRetentionSnapshot(
      activeStates: _states.length,
      settledTombstones: _settledTombstones.length,
      observers: _observers.length,
      activeTurnMappings: _clientTurnByTurnId.length,
      durableTimestampFloors: _durableTimestampFloors.length,
      retainedEventCount: _gatewayTurnCode(
        () =>
            rust_turn.gatewayTurnRetainedEventCount(
              eventCounts: Int64List.fromList(
                retained.map((state) => state.eventsBySeq.length).toList(),
              ),
            ) ??
            retained.fold<int>(
              0,
              (total, state) => total + state.eventsBySeq.length,
            ),
        retained.fold<int>(
          0,
          (total, state) => total + state.eventsBySeq.length,
        ),
      ),
      retainedSnapshots: _gatewayTurnCode(
        () => rust_turn.gatewayTurnRetainedSnapshotCount(
          presentFlags: retained
              .map((state) => state.snapshot != null)
              .toList(),
        ),
        retained.where((state) => state.snapshot != null).length,
      ),
      poisoned: _isPoisoned,
    );
  }

  Future<void> waitForIdle() => _tail;

  Future<void> ensureOpen() => _serialized(() async {
    _requireOperational();
    if (_gtc2Plan(
              () => rust_turn.gtc2EnsureOpenPlan(
                hasClient: _client != null,
                identicalClient: _client != null,
                connected: _client?.isConnected == true,
                closed: _closed,
              ),
              () => _closed
                  ? 3
                  : _client?.isConnected == true
                  ? 0
                  : 1,
              3,
            ) ==
            0 &&
        _runtimeBinding != null) {
      return;
    }
    await _openFreshTransport();
  });

  Future<GatewayTurnRecoveryState> submit({
    required String text,
    List<GatewayTurnAttachmentReceipt> attachments = const [],
    GatewayTurnStateCallback? onState,
    bool Function()? maySubmit,
  }) => _serialized(() async {
    _requireOperational();
    if (_gatewayTurnAdmissionRevoked(maySubmit)) {
      throw const GatewayTurnAdmissionRevoked();
    }
    final transportGate = _gatewayTurnCode(
      () => rust_turn.gatewayTurnTransportGate(
        clientConnected: _client?.isConnected == true,
        runtimePresent: _runtimeBinding != null,
        attachmentsPresent: attachments.isNotEmpty,
      ),
      _client?.isConnected == true && _runtimeBinding != null
          ? 0
          : (attachments.isNotEmpty ? 2 : 1),
    );
    if (transportGate == 2) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.transportUnavailable,
      );
    }
    if (transportGate == 1) {
      await _openFreshTransport();
    }
    if (_gatewayTurnAdmissionRevoked(maySubmit)) {
      throw const GatewayTurnAdmissionRevoked();
    }
    final client = _client!;
    final runtime = _runtimeBinding!;
    final durable = _durableBinding!;
    // The desktop surface hint delivers files; no Android note is appended.
    final promptText = text;
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnPromptWithinLimit(
        promptBytes: utf8.encode(promptText).length,
        maxPromptBytes: runtime.capability.maxPromptBytes!,
      ),
      utf8.encode(promptText).length <= runtime.capability.maxPromptBytes!,
    )) {
      throw ArgumentError.value(text, 'text', 'Prompt exceeds gateway limit.');
    }
    final wireAttachments = _validatedAttachments(attachments, runtime);

    final clientTurnId = uuidFactory();
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnNewClientTurnIdOk(
        canonicalOk: _canonicalV4Uuid(clientTurnId),
        inActive: _states.containsKey(clientTurnId),
        inTombstones: _settledTombstones.containsKey(clientTurnId),
      ),
      _canonicalV4Uuid(clientTurnId) &&
          !_states.containsKey(clientTurnId) &&
          !_settledTombstones.containsKey(clientTurnId),
    )) {
      throw StateError('The coordinator UUID source returned an invalid ID.');
    }
    var state = GatewayTurnRecoveryState.initial(
      clientTurnId: clientTurnId,
    ).markSubmissionStarted();
    _states[clientTurnId] = state;
    if (onState != null) _observers[clientTurnId] = onState;
    _notifyTurnActivity();

    // The durable read-back performed by GatewayTurnJournal completes before
    // the first and only prompt.submit write is allowed onto the socket.
    try {
      await _persistDurableState(durable, state);
    } catch (_) {
      if (_gtc2Plan(
            () => rust_turn.gtc2DiscardPlan(
              submitted: false,
              persisted: false,
              poisoned: _isPoisoned,
            ),
            () => _isPoisoned ? 2 : 1,
            2,
          ) !=
          0) {
        _discardUnsubmittedState(state);
      }
      rethrow;
    }
    _requireNotPoisoned();
    if (_gatewayTurnAdmissionRevoked(maySubmit)) {
      // This exact write-ahead was never dispatched. Remove it before releasing
      // the local reservation; a failed durable removal stays fail-closed.
      await journal.remove(
        _entryFromState(
          durable,
          state,
          updatedAtEpochMs: _nowEpochMs(),
        ).entryIdentity,
      );
      _discardUnsubmittedState(state);
      throw const GatewayTurnAdmissionRevoked();
    }
    Map<String, dynamic> result;
    try {
      final response = await client.send('prompt.submit', <String, dynamic>{
        'session_id': runtime.runtimeSessionId,
        'version': GatewayTurnRecoveryCapability.promptSubmitVersion,
        'client_turn_id': clientTurnId,
        'text': promptText,
        if (wireAttachments.isNotEmpty) 'attachments': wireAttachments,
      });
      result = _resultOrThrow('prompt.submit', response);
    } on JsonRpcError catch (error, stack) {
      final submitAction = _gatewayTurnCode(
        () => rust_turn.gatewayTurnSubmitErrorAction(
          isJsonRpc: true,
          ambiguous: _ambiguousJsonRpcFailure(error),
          isCoordinatorException: false,
          isIo: false,
          isTimeout: false,
          canReconcile: _gatewayTurnCanReconcile(
            identical(_client, client),
            client.isConnected,
          ),
        ),
        !_ambiguousJsonRpcFailure(error)
            ? 0
            : _gatewayTurnCanReconcile(
                identical(_client, client),
                client.isConnected,
              )
            ? 1
            : 2,
      );
      if (submitAction == 0) {
        await _detachRejectedSubmissionAttachments(
          client: client,
          runtime: runtime,
          attachments: attachments,
        );
        try {
          await journal.remove(
            _entryFromState(
              durable,
              state,
              updatedAtEpochMs: _nowEpochMs(),
            ).entryIdentity,
          );
        } catch (journalError, journalStack) {
          state = state.failReconcile(
            GatewayTurnRecoveryFailure.protocolViolation,
          );
          _remember(state);
          _poisonIfUnpersistedFailure(state);
          try {
            await _quarantineAndCloseExactSource(
              client,
              sourceOwnedAtDispatch: identical(_client, client),
              correlatedClientTurnId: state.clientTurnId,
            );
          } catch (_) {
            // Preserve the first journal failure after exact-source shutdown.
          }
          Error.throwWithStackTrace(journalError, journalStack);
        }
        _discardUnsubmittedState(state);
        Error.throwWithStackTrace(error, stack);
      }
      _announceUncertainSubmission(state);
      if (submitAction == 1) {
        return _reconcileSubmittedState(state, attachments);
      }
      rethrow;
    } on GatewayTurnCoordinatorException {
      // A malformed/missing acknowledgement is ambiguous. Resolve only from
      // server authority; this path never writes prompt.submit again.
      final submitAction = _gatewayTurnCode(
        () => rust_turn.gatewayTurnSubmitErrorAction(
          isJsonRpc: false,
          ambiguous: false,
          isCoordinatorException: true,
          isIo: false,
          isTimeout: false,
          canReconcile: _gatewayTurnCanReconcile(
            identical(_client, client),
            client.isConnected,
          ),
        ),
        _gatewayTurnCanReconcile(identical(_client, client), client.isConnected)
            ? 1
            : 2,
      );
      _announceUncertainSubmission(state);
      if (submitAction == 1) {
        return _reconcileSubmittedState(state, attachments);
      }
      rethrow;
    } catch (error, stack) {
      final submitAction = _gatewayTurnCode(
        () => rust_turn.gatewayTurnSubmitErrorAction(
          isJsonRpc: false,
          ambiguous: false,
          isCoordinatorException: false,
          isIo: error is IOException,
          isTimeout: error is TimeoutException,
          canReconcile: _gatewayTurnCanReconcile(
            identical(_client, client),
            client.isConnected,
          ),
        ),
        error is IOException || error is TimeoutException
            ? _gatewayTurnCanReconcile(
                    identical(_client, client),
                    client.isConnected,
                  )
                  ? 1
                  : 2
            : 3,
      );
      if (submitAction == 1 || submitAction == 2) {
        _announceUncertainSubmission(state);
        if (submitAction == 1) {
          return _reconcileSubmittedState(state, attachments);
        }
        rethrow;
      }
      state = state.failReconcile(GatewayTurnRecoveryFailure.protocolViolation);
      _remember(state);
      await _persistWireStateOrClose(state, client);
      Error.throwWithStackTrace(error, stack);
    }
    final ack = GatewayTurnAck.fromWire(result);
    final ackAction = _gatewayTurnCode(
      () => rust_turn.gatewayTurnAckAction(
        ackPresent: ack != null,
        ackIdEqual: ack?.clientTurnId == clientTurnId,
        canReconcile: _gatewayTurnCanReconcile(
          identical(_client, client),
          client.isConnected,
        ),
      ),
      ack == null
          ? (_gatewayTurnCanReconcile(
                  identical(_client, client),
                  client.isConnected,
                )
                ? 1
                : 2)
          : (ack.clientTurnId != clientTurnId ? 3 : 0),
    );
    if (ackAction == 1 || ackAction == 2) {
      _announceUncertainSubmission(state);
      if (ackAction == 1) {
        return _reconcileSubmittedState(state, attachments);
      }
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
    if (ackAction == 3) {
      state = state.failReconcile(GatewayTurnRecoveryFailure.protocolViolation);
      _remember(state);
      await _persistWireStateOrClose(state, client);
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
    state = state.applyAck(ack!);
    _remember(state);
    await _persistWireStateOrClose(state, client);
    _requireHealthy(state);
    if (_gatewayTurnActionIsReconcile(state)) {
      state = await _reconcile(state);
    }
    if (state.turnId != null) _consumeAttachments(attachments);
    return state;
  });

  /// `prompt.submit` may have reached the gateway but its acknowledgement is
  /// missing or ambiguous. The write-ahead is already durable and
  /// ack-uncertain (`markSubmissionStarted`), and neither an in-place
  /// reconcile that loses its socket nor the later transport-loss pass
  /// reports that unchanged state. Tell the submit observer now, before any
  /// reconcile or rethrow, so its caller learns this exact `client_turn_id`
  /// and can match recovery's verdict for it instead of treating the prompt
  /// as unsent.
  void _announceUncertainSubmission(GatewayTurnRecoveryState submitted) {
    final current = _states[submitted.clientTurnId];
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnShouldAnnounceUncertain(
        currentPresent: current != null,
        ackUncertain: current?.ackUncertain == true,
      ),
      current != null && current.ackUncertain,
    )) {
      return;
    }
    try {
      _observers[submitted.clientTurnId]?.call(current!);
    } catch (_) {
      // Durable state is authoritative; observer code cannot fail the turn.
    }
  }

  Future<GatewayTurnAttachmentReceipt> stageAttachment({
    required String clientAttachmentId,
    required String name,
    required String dataUrl,
    required int byteLength,
    required String mediaType,
    required GatewayTurnAttachmentKind kind,
  }) => _serialized(() async {
    _requireOperational();
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnStageInputOk(
        clientIdOk: _boundedIdentity(clientAttachmentId),
        nameOk: _boundedIdentity(name),
        byteLength: byteLength,
        mediaTypeOk: _validMediaType(mediaType),
        dataUrlPrefixOk: dataUrl.startsWith('data:'),
        dataUrlBase64MarkerOk: dataUrl.contains(';base64,'),
      ),
      _boundedIdentity(clientAttachmentId) &&
          _boundedIdentity(name) &&
          byteLength > 0 &&
          _validMediaType(mediaType) &&
          dataUrl.startsWith('data:') &&
          dataUrl.contains(';base64,'),
    )) {
      throw ArgumentError('Invalid recovery attachment.');
    }
    if (_client?.isConnected != true || _runtimeBinding == null) {
      await _openFreshTransport();
    }
    final client = _client!;
    final runtime = _runtimeBinding!;
    final capability = runtime.capability;
    if (!capability.attachmentsSupported) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.unsupportedCapability,
      );
    }
    final itemLimit = kind == GatewayTurnAttachmentKind.image
        ? capability.maxImageAttachmentBytes!
        : capability.maxFileAttachmentBytes!;
    final stagedBytes = _stagedAttachments.values.fold<int>(
      0,
      (total, receipt) => total + receipt.byteLength,
    );
    if (!_gatewayTurnBool(
      () =>
          rust_turn.gatewayTurnStageWithinLimits(
            byteLength: byteLength,
            itemLimit: itemLimit,
            stagedCount: _stagedAttachments.length,
            maxAttachments: capability.maxAttachments,
            stagedBytes: stagedBytes,
            maxRegistryBytes: capability.maxAttachmentRegistryBytes,
          ) ??
          (byteLength <= itemLimit &&
              _stagedAttachments.length < capability.maxAttachments! &&
              stagedBytes + byteLength <=
                  capability.maxAttachmentRegistryBytes!),
      byteLength <= itemLimit &&
          _stagedAttachments.length < capability.maxAttachments! &&
          stagedBytes + byteLength <= capability.maxAttachmentRegistryBytes!,
    )) {
      throw ArgumentError('Attachment exceeds negotiated recovery limits.');
    }

    final method =
        _gatewayTurnCode(
              () => rust_turn.gatewayTurnAttachmentMethodCode(
                kindCode: kind.index,
              ),
              kind.index,
            ) ==
            GatewayTurnAttachmentKind.image.index
        ? 'image.attach_bytes'
        : 'file.attach';
    final params = kind == GatewayTurnAttachmentKind.image
        ? <String, dynamic>{
            'session_id': runtime.runtimeSessionId,
            'content_base64': dataUrl,
            'filename': name,
          }
        : <String, dynamic>{
            'session_id': runtime.runtimeSessionId,
            'name': name,
            'path': '',
            'data_url': dataUrl,
          };
    try {
      final response = await client.send(method, params);
      final result = _resultOrThrow(method, response);
      final receipt = _attachmentReceiptFromWire(
        result,
        clientAttachmentId: clientAttachmentId,
        expectedByteLength: byteLength,
        kind: kind,
      );
      if (_gtc2Plan(
            () => rust_turn.gtc2AttachmentPlan(
              duplicate: _stagedAttachments.containsKey(receipt.attachmentId),
              consumed: false,
              stagedCount: _stagedAttachments.length,
            ),
            () => _stagedAttachments.containsKey(receipt.attachmentId) ? 1 : 0,
            3,
          ) ==
          1) {
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidResponse,
        );
      }
      _stagedAttachments[receipt.attachmentId] = receipt;
      return receipt;
    } catch (error) {
      if (error is IOException || error is TimeoutException) {
        // The transport-lost bookkeeping must never replace the original
        // upload failure the caller needs to classify: a journal error
        // inside _markTransportLost would mask an IOException as a
        // storage exception.
        try {
          await _markTransportLost(client);
        } catch (_) {
          // Best-effort; the original error below is the truth.
        }
      }
      rethrow;
    }
  });

  Future<void> detachAttachments(
    Iterable<GatewayTurnAttachmentReceipt> attachments,
  ) => _serialized(() async {
    _requireOperational();
    final client = _client;
    final runtime = _runtimeBinding;
    if (client == null || !client.isConnected || runtime == null) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.transportUnavailable,
      );
    }
    final snapshot = attachments.toList(growable: false);
    _validatedAttachments(snapshot, runtime);
    for (final receipt in snapshot) {
      final response = await client.send('attachment.detach', <String, dynamic>{
        'session_id': runtime.runtimeSessionId,
        'version': GatewayTurnRecoveryCapability.promptSubmitVersion,
        'attachment_id': receipt.attachmentId,
      });
      final result = _resultOrThrow('attachment.detach', response);
      if (!_gatewayTurnBool(
        () => rust_turn.gatewayTurnDetachResultOk(
          detachedTrue: result['detached'] == true,
          attachmentIdEqual: result['attachment_id'] == receipt.attachmentId,
        ),
        result['detached'] == true &&
            result['attachment_id'] == receipt.attachmentId,
      )) {
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidResponse,
        );
      }
      _stagedAttachments.remove(receipt.attachmentId);
    }
  });

  Future<List<GatewayTurnRecoveryState>> recoverPending({
    GatewayTurnStateCallback? onState,
  }) => _serialized(() async {
    _requireOperational();
    if (_gtc2Plan(
              () => rust_turn.gtc2RecoverPlan(
                hasPending: _states.isNotEmpty,
                closed: _closed,
                clientConnected: _client?.isConnected == true,
              ),
              () => _closed
                  ? 2
                  : _states.isNotEmpty || _client?.isConnected == true
                  ? 0
                  : 1,
              2,
            ) !=
            0 ||
        _client?.isConnected != true ||
        _runtimeBinding == null) {
      await _openFreshTransport(recoverJournal: false);
    }
    return _recoverJournal(onState: onState);
  });

  Future<GatewayTurnRecoveryState> interrupt(String clientTurnId) =>
      _serialized(() async {
        _requireOperational();
        final client = _client;
        final runtime = _runtimeBinding;
        final state = _states[clientTurnId];
        if (_gtc2Plan(
                  () => rust_turn.gtc2InterruptPlan(
                    found: state != null,
                    settled: state?.isTerminal == true,
                    closed: _closed,
                  ),
                  () => state == null
                      ? 2
                      : state.isTerminal
                      ? 1
                      : _closed
                      ? 2
                      : 0,
                  2,
                ) !=
                0 ||
            client == null ||
            !client.isConnected ||
            runtime == null ||
            state == null ||
            state.isFailClosed) {
          throw const GatewayTurnCoordinatorException(
            GatewayTurnCoordinatorFailure.transportUnavailable,
          );
        }
        final interruptIdKind = _gatewayTurnCode(
          () => rust_turn.gatewayTurnInterruptIdKind(
            turnIdPresent: state.turnId != null,
          ),
          state.turnId != null ? 0 : 1,
        );
        final params = <String, dynamic>{
          'session_id': runtime.runtimeSessionId,
          if (interruptIdKind == 0) 'turn_id': state.turnId,
          if (interruptIdKind == 1) 'client_turn_id': clientTurnId,
        };
        final uncertain = state.markDisconnected();
        _remember(uncertain);
        await _persistAndNotify(uncertain);
        _requireNotPoisoned();
        Map<String, dynamic> result;
        try {
          final response = await client.send('turn.interrupt', params);
          result = _resultOrThrow('turn.interrupt', response);
        } catch (_) {
          if (_gatewayTurnCanReconcile(
            identical(_client, client),
            client.isConnected,
          )) {
            return _reconcile(uncertain);
          }
          rethrow;
        }
        if (!_interruptResultOk(result, clientTurnId, state)) {
          if (_gatewayTurnCanReconcile(
            identical(_client, client),
            client.isConnected,
          )) {
            return _reconcile(uncertain);
          }
          throw const GatewayTurnCoordinatorException(
            GatewayTurnCoordinatorFailure.invalidResponse,
          );
        }
        return _reconcile(uncertain);
      });

  Future<void> close() => _serialized(() async {
    if (_closed) return;
    _closed = true;
    final client = _client;
    _client = null;
    _runtimeBinding = null;
    _invalidateStagedAttachments();
    client?.onConnectionChanged = null;
    client?.onStreamEvent = null;
    Object? firstError;
    StackTrace? firstStack;
    try {
      await _markAllDisconnectedBestEffort();
    } catch (error, stack) {
      firstError = error;
      firstStack = stack;
    } finally {
      try {
        client?.close();
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      } finally {
        _releaseAllMemory();
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  });

  Future<void> _openFreshTransport({bool recoverJournal = true}) async {
    _requireOperational();
    final previous = await journal.loadBinding(
      connectionId: connectionId,
      endpointDigest: endpointDigest,
      localSessionId: localSessionId,
    );
    _requireOperational();
    final generatedMobileSessionId = previous == null;
    final mobileSessionId = previous?.mobileSessionId ?? uuidFactory();
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnMobileUuidOk(
        generated: generatedMobileSessionId,
        selectedCheckOk: generatedMobileSessionId
            ? _canonicalV4Uuid(mobileSessionId)
            : _canonicalPersistedUuid(mobileSessionId),
      ),
      generatedMobileSessionId
          ? _canonicalV4Uuid(mobileSessionId)
          : _canonicalPersistedUuid(mobileSessionId),
    )) {
      throw StateError('The coordinator mobile UUID is invalid.');
    }
    final client = await freshSocketFactory();
    if (_usedSockets[client] == true) {
      throw StateError('The coordinator socket factory reused a transport.');
    }
    _usedSockets[client] = true;
    final inheritedStreamListener = client.onStreamEvent;
    client.onStreamEvent = (event) {
      final receivedAt = clock();
      inheritedStreamListener?.call(event);
      _observeSocketAction(
        client,
        () => _handleLiveEvent(client, event, receivedAt),
      );
    };
    final inheritedConnectionListener = client.onConnectionChanged;
    client.onConnectionChanged = (connected) {
      inheritedConnectionListener?.call(connected);
      if (!connected) {
        _observeSocketAction(client, () => _markTransportLost(client));
      }
    };
    try {
      _requireOperational();
      await client.connect();
      _requireOperational();
      final readyFrame = await client.waitForGatewayReady();
      final ready = GatewayTurnRecoveryCapability.fromGatewayReadyFrame(
        readyFrame,
      );
      _requireOperational();
      if (!_coordinatorCapabilitySupported(ready)) {
        if (!_readyFailureAllowsLegacy(ready.failure, readyFrame)) {
          throw const GatewayTurnCoordinatorException(
            GatewayTurnCoordinatorFailure.invalidResponse,
          );
        }
        final failure = await _unsupportedReadyFailure(previous);
        // The clean-absence label must never ride along with pending
        // durable turns: a stock gateway WITH pending turns is not a
        // calm "server just doesn't offer recovery" state. The invariant
        // is clean absence only.
        final cleanAbsence = _gatewayTurnBool(
          () => rust_turn.gatewayTurnCleanAbsence(
            failureCode: failure.index,
            lacksCleanly: _readyLacksRecoveryContractCleanly(
              ready.failure,
              readyFrame,
            ),
          ),
          failure == GatewayTurnCoordinatorFailure.unsupportedCapability &&
              _readyLacksRecoveryContractCleanly(ready.failure, readyFrame),
        );
        throw GatewayTurnCoordinatorException(
          failure,
          stockGateway: cleanAbsence,
        );
      }
      final openResponse = await client.send('session.open', <String, dynamic>{
        'mobile_session_id': mobileSessionId,
      });
      _requireOperational();
      final openResult = _resultOrThrow('session.open', openResponse);
      final binding = GatewaySessionBinding.fromWire(
        openResult,
        readyCapability: ready,
        expectedMobileSessionId: mobileSessionId,
        expectedStoredSessionId: previous?.storedSessionId,
        minimumBindingVersion: previous == null
            ? null
            : _gatewayTurnCode(
                () =>
                    rust_turn.gatewayTurnMinimumBindingVersion(
                      previousPresent: true,
                      previousVersion: previous.bindingVersion,
                    ) ??
                    previous.bindingVersion + 1,
                previous.bindingVersion + 1,
              ),
      );
      if (!_gatewayTurnBool(
        () => rust_turn.gatewayTurnBindingOk(
          bindingPresent: binding != null,
          capabilitySupported: binding == null
              ? false
              : _coordinatorCapabilitySupported(binding.capability),
        ),
        binding != null && _coordinatorCapabilitySupported(binding.capability),
      )) {
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidBinding,
        );
      }
      final durable = GatewayTurnJournalBinding(
        connectionId: connectionId,
        endpointDigest: endpointDigest,
        localSessionId: localSessionId,
        mobileSessionId: binding!.mobileSessionId,
        storedSessionId: binding.storedSessionId,
        bindingVersion: binding.bindingVersion,
        updatedAtEpochMs: _causalTimestamp(
          previous?.updatedAtEpochMs,
          _nowEpochMs(),
        ),
      );
      await journal.upsertBinding(durable);
      _requireOperational();
      // The binding version is authoritative even when this is a reconnect.
      // Notify after its journal write so consumers can safely reconcile
      // metadata against the current durable identity.
      onSessionBound?.call(localSessionId, durable.storedSessionId);
      _invalidateStagedAttachments();
      _transportGeneration += 1;
      _client = client;
      _runtimeBinding = binding;
      _durableBinding = durable;
      onRuntimeBound?.call(localSessionId, binding.runtimeSessionId);
      if (recoverJournal) await _recoverJournal();
    } catch (error, stack) {
      if (identical(_client, client)) {
        _client = null;
        _runtimeBinding = null;
      }
      client.onConnectionChanged = null;
      client.onStreamEvent = null;
      try {
        client.close();
      } catch (_) {
        // Preserve the open failure after guaranteed close was attempted.
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  /// Legacy transport is safe only when the capability decision precedes all
  /// v2 writes and the previous durable binding has no unresolved authority.
  Future<GatewayTurnCoordinatorFailure> _unsupportedReadyFailure(
    GatewayTurnJournalBinding? previous,
  ) async {
    if (previous == null) {
      return GatewayTurnCoordinatorFailure.unsupportedCapability;
    }
    final entries = await journal.loadForBinding(previous);
    final failureCode = _gatewayTurnCode(
      () => rust_turn.gatewayTurnUnsupportedReadyFailureCode(
        previousPresent: true,
        nonTerminalCount: entries.where((entry) => !entry.isTerminal).length,
        ackUncertainCount: entries.where((entry) => entry.ackUncertain).length,
        failureCount: entries.where((entry) => entry.failure != null).length,
      ),
      entries.any(
            (entry) =>
                !entry.isTerminal ||
                entry.ackUncertain ||
                entry.failure != null,
          )
          ? GatewayTurnCoordinatorFailure
                .unsupportedCapabilityWithPendingTurns
                .index
          : GatewayTurnCoordinatorFailure.unsupportedCapability.index,
    );
    return GatewayTurnCoordinatorFailure.values[failureCode];
  }

  Future<List<GatewayTurnRecoveryState>> _recoverJournal({
    GatewayTurnStateCallback? onState,
  }) async {
    final durable = _durableBinding!;
    final entries = await journal.loadForBinding(durable);
    final recovered = <GatewayTurnRecoveryState>[];
    for (final entry in entries) {
      _durableTimestampFloors[entry.clientTurnId] = entry.updatedAtEpochMs;
      if (_gatewayTurnBool(
        () => rust_turn.gatewayTurnRecoveryObserverRegistered(
          onStatePresent: onState != null,
          failurePresent: entry.failure != null,
          isTerminal: entry.isTerminal,
        ),
        onState != null && entry.failure == null && !entry.isTerminal,
      )) {
        _observers[entry.clientTurnId] = onState!;
      }
      var state = _states[entry.clientTurnId];
      if (state == null) {
        state = GatewayTurnRecoveryState.rehydrate(
          clientTurnId: entry.clientTurnId,
          turnId: entry.turnId,
          status: entry.status,
          lastSeq: entry.lastSeq,
          ackUncertain: entry.ackUncertain,
          eventPayloadBytes: entry.eventPayloadBytes,
          terminalEventRecorded: entry.terminalEventRecorded,
          terminalResult: entry.terminalResult,
          failure: entry.failure,
        );
        _states[entry.clientTurnId] = state;
        if (entry.turnId != null) {
          _clientTurnByTurnId[entry.turnId!] = entry.clientTurnId;
        }
        _notifyTurnActivity();
      }
      if (!_stateBytesWithinCapability(state, _runtimeBinding!.capability)) {
        state = state.failReconcile(
          GatewayTurnRecoveryFailure.protocolViolation,
        );
        _remember(state);
        await _persistWireStateOrClose(state, _client!);
      }
      if (state.isFailClosed) {
        _settleState(state);
      }
      _requireHealthy(state);
      if (state.requiredAction == GatewayTurnRecoveryAction.none) {
        recovered.add(state);
        if (onState != null) {
          try {
            onState(state);
          } catch (_) {
            // An already durable state remains authoritative.
          }
        }
        _settleIfDone(state);
        continue;
      }
      recovered.add(await _reconcile(state, durableCursor: entry));
    }
    return List<GatewayTurnRecoveryState>.unmodifiable(recovered);
  }

  Future<GatewayTurnRecoveryState> _reconcile(
    GatewayTurnRecoveryState state, {
    GatewayTurnJournalEntry? durableCursor,
  }) async {
    _requireNotPoisoned();
    final client = _client;
    final runtime = _runtimeBinding;
    if (client == null || !client.isConnected || runtime == null) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.transportUnavailable,
      );
    }
    var pinnedTurnId = state.turnId ?? durableCursor?.turnId;
    var cursor = durableCursor?.lastSeq ?? state.lastSeq;
    while (true) {
      final params = <String, dynamic>{
        'session_id': runtime.runtimeSessionId,
        'turn_id': ?pinnedTurnId,
        if (pinnedTurnId == null) 'client_turn_id': state.clientTurnId,
        'after_seq': cursor,
      };
      Map<String, dynamic> result;
      try {
        _requireNotPoisoned();
        final response = await client.send('turn.reconcile', params);
        result = _resultOrThrow('turn.reconcile', response);
      } on JsonRpcError catch (error) {
        final errorAction = _gatewayTurnCode(
          () => rust_turn.gatewayTurnReconcileErrorAction(
            isConnectionClosed: error.reason == 'connection_closed',
            isTimeoutMessage: error.message == 'Timeout',
            isTurnUnknown: error.reason == 'turn_unknown',
            isReplayPruned: error.reason == 'turn_replay_pruned',
          ),
          error.reason == 'connection_closed' || error.message == 'Timeout'
              ? 0
              : error.reason == 'turn_unknown'
              ? 1
              : error.reason == 'turn_replay_pruned'
              ? 2
              : 3,
        );
        if (errorAction == 0) {
          rethrow;
        }
        final failure = switch (errorAction) {
          1 => GatewayTurnRecoveryFailure.turnUnknown,
          2 => GatewayTurnRecoveryFailure.replayPruned,
          _ => GatewayTurnRecoveryFailure.protocolViolation,
        };
        state = state.failReconcile(failure);
        _remember(state);
        await _persistWireStateOrClose(state, client);
        throw GatewayTurnCoordinatorException(switch (failure) {
          GatewayTurnRecoveryFailure.turnUnknown =>
            GatewayTurnCoordinatorFailure.turnUnknown,
          GatewayTurnRecoveryFailure.replayPruned =>
            GatewayTurnCoordinatorFailure.replayPruned,
          _ => GatewayTurnCoordinatorFailure.invalidResponse,
        });
      } on GatewayTurnCoordinatorException {
        state = state.failReconcile(
          GatewayTurnRecoveryFailure.protocolViolation,
        );
        _remember(state);
        await _persistWireStateOrClose(state, client);
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidResponse,
        );
      }
      final pageBytes = utf8.encode(jsonEncode(result)).length;
      if (!_gatewayTurnBool(
        () => rust_turn.gatewayTurnReconcilePageBytesOk(
          pageBytes: pageBytes,
          maxPageBytes: runtime.capability.reconcileMaxPageBytes!,
        ),
        pageBytes <= runtime.capability.reconcileMaxPageBytes!,
      )) {
        state = state.failReconcile(
          GatewayTurnRecoveryFailure.protocolViolation,
        );
        _remember(state);
        await _persistWireStateOrClose(state, client);
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidResponse,
        );
      }
      final page = GatewayTurnReconcilePage.fromWire(
        result,
        expectedAfterSeq: cursor,
        expectedTurnId: pinnedTurnId,
        expectedClientTurnId: state.clientTurnId,
      );
      if (!_gatewayTurnBool(
        () =>
            rust_turn.gatewayTurnReconcilePageOk(
              pagePresent: page != null,
              eventCount: page?.events.length ?? 0,
              maxEvents: runtime.capability.reconcileMaxEvents,
              hasMore: page?.hasMore ?? false,
              nextAfterSeq: page?.nextAfterSeq ?? cursor,
              cursor: cursor,
            ) ??
            (page != null &&
                page.events.length <= runtime.capability.reconcileMaxEvents! &&
                !(page.hasMore && page.nextAfterSeq <= cursor)),
        page != null &&
            page.events.length <= runtime.capability.reconcileMaxEvents! &&
            !(page.hasMore && page.nextAfterSeq <= cursor),
      )) {
        state = state.failReconcile(
          GatewayTurnRecoveryFailure.protocolViolation,
        );
        _remember(state);
        await _persistWireStateOrClose(state, client);
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidResponse,
        );
      }
      state = _applyBoundedReconcilePage(state, page!, runtime.capability);
      _remember(state);
      if (state.isFailClosed) {
        await _persistWireStateOrClose(state, client);
        _requireHealthy(state);
      }
      if (_gatewayTurnBool(
        () => rust_turn.gatewayTurnReconcileShouldPersist(
          durableCursorPresent: durableCursor != null,
          lastSeq: state.lastSeq,
          durableLastSeq: durableCursor?.lastSeq ?? 0,
        ),
        durableCursor == null || state.lastSeq >= durableCursor.lastSeq,
      )) {
        await _persistWireStateOrClose(state, client);
        durableCursor = null;
      }
      if (!page.hasMore) return state;
      pinnedTurnId ??= page.turnId;
      cursor = page.nextAfterSeq;
    }
  }

  Future<void> _handleLiveEvent(
    WsClient source,
    StreamEvent event,
    DateTime receivedAt,
  ) async {
    final runtime = _runtimeBinding;
    if (!identical(_client, source) ||
        runtime == null ||
        event.sessionId != runtime.runtimeSessionId) {
      return;
    }
    var correlatedClientTurnId = _clientTurnIdForTurnId(
      event.envelope['turn_id'],
    );
    final parsed = GatewayTurnEvent.fromWire(event.envelope);
    final clientTurnId = parsed == null
        ? null
        : _clientTurnByTurnId[parsed.turnId] ??
              _clientTurnIdForTurnId(parsed.turnId);
    var state = clientTurnId == null ? null : _states[clientTurnId];
    final liveAction = _gatewayTurnCode(
      () => rust_turn.gatewayTurnLiveEventAction(
        sameClient: true,
        runtimePresent: true,
        sessionIdEqual: true,
        parsedPresent: parsed != null,
        typeAllowed: GatewayTurnEvent.allowedTypes.contains(event.type),
        clientTurnFound: clientTurnId != null,
        statePresent: state != null,
      ),
      parsed == null
          ? (GatewayTurnEvent.allowedTypes.contains(event.type) ? 1 : 0)
          : (clientTurnId == null || state == null ? 1 : 2),
    );
    if (liveAction == 0) {
      return;
    }
    if (liveAction == 1) {
      // A bounded settled tombstone can correlate a late frame, but terminal
      // history is never resurrected or converted into a durable failure.
      await _failActiveProtocol(
        source,
        correlatedClientTurnId: parsed == null
            ? correlatedClientTurnId
            : clientTurnId,
      );
      return;
    }
    correlatedClientTurnId = clientTurnId;
    try {
      final previousSeq = state!.lastSeq;
      state = _applyBoundedEvent(state, parsed!, runtime.capability);
      if (_gatewayTurnBool(
        () => rust_turn.gatewayTurnShouldObserveLiveMessage(
          lastSeq: state!.lastSeq,
          previousSeq: previousSeq,
          isFailClosed: state.isFailClosed,
          isMessageType: parsed.type.startsWith('message.'),
        ),
        state.lastSeq > previousSeq &&
            !state.isFailClosed &&
            parsed.type.startsWith('message.'),
      )) {
        state = state.observeLiveMessage(parsed.messageId, receivedAt);
      }
      _remember(state);
      await _persistAndNotify(state);
      _requireHealthy(state);
      if (_gatewayTurnActionIsReconcile(state)) {
        await _reconcile(state);
      }
    } catch (_) {
      try {
        await _quarantineAndCloseExactSource(
          source,
          correlatedClientTurnId: correlatedClientTurnId,
        );
      } finally {
        if (state != null) _settleIfDone(state);
      }
    }
  }

  Future<void> _failActiveProtocol(
    WsClient source, {
    String? correlatedClientTurnId,
  }) async {
    await _quarantineAndCloseExactSource(
      source,
      correlatedClientTurnId: correlatedClientTurnId,
    );
  }

  Future<void> _markTransportLost(WsClient source) async {
    if (_gtc2Plan(
              () => rust_turn.gtc2TransportLostPlan(
                sourceIdentical: identical(_client, source),
                hasPending: _states.isNotEmpty,
                closed: _closed,
              ),
              () =>
                  (identical(_client, source) ? 1 : 0) |
                  (identical(_client, source) && _states.isNotEmpty ? 2 : 0) |
                  (identical(_client, source) ? 4 : 0),
              7,
            ) &
            1 ==
        0) {
      return;
    }
    _client = null;
    _runtimeBinding = null;
    _invalidateStagedAttachments();
    source.onConnectionChanged = null;
    source.onStreamEvent = null;
    Object? firstError;
    StackTrace? firstStack;
    try {
      await _markAllDisconnectedBestEffort();
    } catch (error, stack) {
      firstError = error;
      firstStack = stack;
    } finally {
      try {
        source.close();
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
      // The transport is gone: the keep-alive signal must drop even when
      // no state changed (an already-uncertain turn would otherwise pin
      // the foreground service on a dead socket until resume).
      _notifyTurnActivity();
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  Future<void> _markAllDisconnectedBestEffort() async {
    Object? firstError;
    StackTrace? firstStack;
    for (final entry in _states.entries.toList(growable: false)) {
      final previous = entry.value;
      final state = previous.markDisconnected();
      final disconnectAction = _gatewayTurnCode(
        () => rust_turn.gatewayTurnDisconnectAction(
          isTerminal: previous.isTerminal,
          isFailClosed: previous.isFailClosed,
          ackUncertainChanged: state.ackUncertain != previous.ackUncertain,
          reconcilePendingChanged:
              state.reconcilePending != previous.reconcilePending,
        ),
        previous.isTerminal || previous.isFailClosed
            ? 0
            : state.ackUncertain == previous.ackUncertain &&
                  state.reconcilePending == previous.reconcilePending
            ? 1
            : 2,
      );
      if (disconnectAction == 0) {
        _settleState(previous);
        continue;
      }
      if (disconnectAction == 1) {
        continue;
      }
      _states[entry.key] = state;
      try {
        await _persistAndNotify(state);
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  Future<void> _quarantineAndCloseExactSource(
    WsClient source, {
    bool sourceOwnedAtDispatch = false,
    String? correlatedClientTurnId,
  }) async {
    final ownsSource = identical(_client, source);
    final quarantineStates = _gatewayTurnBool(
      () => rust_turn.gatewayTurnQuarantineStates(
        ownsSource: ownsSource,
        sourceOwnedAtDispatch: sourceOwnedAtDispatch,
        clientPresent: _client != null,
      ),
      ownsSource || sourceOwnedAtDispatch && _client == null,
    );
    if (ownsSource) {
      _client = null;
      _runtimeBinding = null;
      _invalidateStagedAttachments();
    }
    source.onConnectionChanged = null;
    source.onStreamEvent = null;
    Object? firstError;
    StackTrace? firstStack;
    try {
      if (quarantineStates) {
        final candidates = correlatedClientTurnId == null
            ? _states.entries.toList(growable: false)
            : <MapEntry<String, GatewayTurnRecoveryState>>[
                if (_states[correlatedClientTurnId] case final state?)
                  MapEntry<String, GatewayTurnRecoveryState>(
                    correlatedClientTurnId,
                    state,
                  ),
              ];
        for (final entry in candidates) {
          if (entry.value.isTerminal || entry.value.isFailClosed) continue;
          final failed = entry.value.failReconcile(
            GatewayTurnRecoveryFailure.protocolViolation,
          );
          _states[entry.key] = failed;
          try {
            await _persistAndNotify(failed);
          } catch (error, stack) {
            firstError ??= error;
            firstStack ??= stack;
          } finally {
            _settleState(failed);
          }
        }
        try {
          // Closing the shared source makes every non-target active turn
          // uncertain. They reconcile later; they are not quarantined merely
          // because another correlated turn violated protocol.
          await _markAllDisconnectedBestEffort();
        } catch (error, stack) {
          firstError ??= error;
          firstStack ??= stack;
        }
      }
    } finally {
      try {
        source.close();
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
      // The transport is gone: the keep-alive signal must drop even when
      // no state changed (an already-uncertain turn would otherwise pin
      // the foreground service on a dead socket until resume).
      _notifyTurnActivity();
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  void _observeSocketAction(WsClient source, Future<void> Function() action) {
    final run = _serialized(() async {
      try {
        await action();
      } catch (_) {
        try {
          if (_gatewayTurnCode(
                () => rust_turn.gatewayTurnSocketErrorAction(
                  sameClient: identical(_client, source),
                ),
                identical(_client, source) ? 0 : 1,
              ) ==
              0) {
            await _markTransportLost(source);
          } else {
            source.onConnectionChanged = null;
            source.onStreamEvent = null;
            source.close();
          }
        } catch (_) {
          source.onConnectionChanged = null;
          source.onStreamEvent = null;
          try {
            source.close();
          } catch (_) {
            // Callback failures have no caller; close was still attempted.
          }
        }
      }
    });
    unawaited(run.then<void>((_) {}, onError: (_, _) {}));
  }

  GatewayTurnRecoveryState _applyBoundedReconcilePage(
    GatewayTurnRecoveryState state,
    GatewayTurnReconcilePage page,
    GatewayTurnRecoveryCapability capability,
  ) {
    if (page.mode == GatewayTurnReconcileMode.snapshot) {
      final snapshot = page.snapshot;
      final maxTurnBytes = capability.maxTurnBytes!;
      bool snapshotOk;
      try {
        final textBytes = snapshot == null
            ? -1
            : utf8.encode(snapshot.assistant.text).length;
        final code = rust_gateway.gatewayBoundedSnapshotOk(
          hasSnapshot: snapshot != null,
          // Cap so an untrusted huge text cannot overflow the i32 crossing.
          textUtf8Len: textBytes <= maxTurnBytes
              ? textBytes
              : (maxTurnBytes + 1).clamp(0, 2147483647),
          maxTurnBytes: maxTurnBytes,
        );
        if (code != 0 && code != 1 && code != -1) {
          throw StateError('snapshot plan invalid');
        }
        snapshotOk = code == -1
            ? snapshot != null && textBytes <= maxTurnBytes
            : code == 1;
      } catch (_) {
        _noteRustGatewayBoundedFailure();
        snapshotOk =
            snapshot != null &&
            utf8.encode(snapshot.assistant.text).length <= maxTurnBytes;
      }
      if (!snapshotOk) {
        return state.failReconcile(
          GatewayTurnRecoveryFailure.protocolViolation,
        );
      }
      return state.applyReconcilePage(page);
    }
    final payloadBytesBySeq = <int, int>{};
    var probe = state;
    for (final event in page.events) {
      final payloadBytes = GatewayTurnRecoveryState.payloadBytesFor(event);
      payloadBytesBySeq[event.seq] = payloadBytes;
      probe = _applyBoundedEvent(probe, event, capability);
      if (probe.isFailClosed) return probe;
    }
    return state.applyReconcilePage(page, payloadBytesBySeq: payloadBytesBySeq);
  }

  GatewayTurnRecoveryState _applyBoundedEvent(
    GatewayTurnRecoveryState state,
    GatewayTurnEvent event,
    GatewayTurnRecoveryCapability capability,
  ) {
    final payloadBytes = GatewayTurnRecoveryState.payloadBytesFor(event);
    final maxEventBytes = capability.maxEventBytes!;
    final newlyAccepted = event.seq == state.lastSeq + 1;
    // An oversized event fails closed without being applied, as before.
    final next = payloadBytes > maxEventBytes
        ? null
        : state.applyEvent(
            event,
            payloadBytes: newlyAccepted ? payloadBytes : 0,
          );
    final probe = next ?? state;
    // The original only dereferenced the turn budget for a newly accepted,
    // not-yet-failed event; keep that exact failure surface.
    final budgetApplies = next != null && newlyAccepted && !probe.isFailClosed;
    int outcome;
    try {
      outcome = rust_gateway.gatewayBoundedEventOutcome(
        payloadBytes: payloadBytes,
        seq: event.seq,
        lastSeq: state.lastSeq,
        nextEventPayloadBytes: probe.eventPayloadBytes,
        nextTerminalEventRecorded: probe.terminalEventRecorded,
        nextFailClosed: probe.isFailClosed,
        maxEventBytes: maxEventBytes,
        maxTurnBytes: budgetApplies
            ? capability.maxTurnBytes!
            : capability.maxTurnBytes ?? 0,
        terminalEventReserveBytes: budgetApplies
            ? capability.terminalEventReserveBytes!
            : capability.terminalEventReserveBytes ?? 0,
      );
    } catch (_) {
      _noteRustGatewayBoundedFailure();
      outcome = _boundedEventOutcomeDart(
        payloadBytes: payloadBytes,
        newlyAccepted: newlyAccepted,
        next: probe,
        capability: capability,
      );
    }
    if (outcome == 0) {
      return state.failReconcile(GatewayTurnRecoveryFailure.protocolViolation);
    }
    return next!;
  }

  int _boundedEventOutcomeDart({
    required int payloadBytes,
    required bool newlyAccepted,
    required GatewayTurnRecoveryState next,
    required GatewayTurnRecoveryCapability capability,
  }) {
    if (payloadBytes > capability.maxEventBytes!) return 0;
    if (!newlyAccepted || next.isFailClosed) return 1;
    final maxTurnBytes = capability.maxTurnBytes!;
    final allowed = next.terminalEventRecorded
        ? maxTurnBytes
        : maxTurnBytes - capability.terminalEventReserveBytes!;
    return allowed < 0 || next.eventPayloadBytes > allowed ? 0 : 1;
  }

  bool _stateBytesWithinCapability(
    GatewayTurnRecoveryState state,
    GatewayTurnRecoveryCapability capability,
  ) {
    final maxTurnBytes = capability.maxTurnBytes!;
    final reserve = capability.terminalEventReserveBytes!;
    try {
      return rust_gateway.gatewayStateBytesWithinCapability(
        eventPayloadBytes: state.eventPayloadBytes,
        terminalEventRecorded: state.terminalEventRecorded,
        maxTurnBytes: maxTurnBytes,
        terminalEventReserveBytes: reserve,
      );
    } catch (_) {
      _noteRustGatewayBoundedFailure();
    }
    final allowed = state.terminalEventRecorded
        ? maxTurnBytes
        : maxTurnBytes - reserve;
    return allowed >= 0 && state.eventPayloadBytes <= allowed;
  }

  void _remember(GatewayTurnRecoveryState state) {
    final rememberPlan = _gtc2Plan(
      () => rust_turn.gtc2RememberPlan(
        known: _states.containsKey(state.clientTurnId),
        retentionFull: _settledTombstones.length > maxSettledTombstones,
        settled: state.isTerminal,
      ),
      () => _settledTombstones.length > maxSettledTombstones
          ? state.isTerminal
                ? 1
                : 2
          : 0,
      2,
    );
    // Retention cap: settled tombstones are evicted first. HEAD evicts in
    // _settleState; this only fires if the cap is already exceeded.
    if (rememberPlan != 0 && _settledTombstones.isNotEmpty) {
      _settledTombstones.remove(_settledTombstones.keys.first);
    }
    _settledTombstones.remove(state.clientTurnId);
    _states[state.clientTurnId] = state;
    if (state.turnId != null) {
      _clientTurnByTurnId[state.turnId!] = state.clientTurnId;
    }
    _notifyTurnActivity();
  }

  Future<void> _persistAndNotify(GatewayTurnRecoveryState state) async {
    final durable = _durableBinding;
    // Two-phase plan: phase 1 gates only on the durable binding, before
    // persisting. Observer presence must not be captured here — the
    // original looked the observer up after the persist await, so an
    // observer registered while persisting still gets notified (and one
    // removed while persisting does not).
    final gate = _gatewayTurnCodeLazy(() {
      final c = rust_turn.gtPersistNotifyPlan(
        durablePresent: durable != null,
        observerPresent: false,
      );
      if (c < 0 || c > 2) throw StateError('decline');
      return c;
    }, () => durable == null ? 0 : 2);
    if (gate == 0) {
      _poisonIfUnpersistedFailure(state);
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidBinding,
      );
    }
    await _persistDurableState(durable!, state);
    // Phase 2: re-evaluate observer presence after the await, in both the
    // Rust call and the lazy Dart fallback (never eagerly before persist).
    final plan = _gtc2Plan(
      () => rust_turn.gtc2SettlePlan(
        done: true,
        hasListener: _observers[state.clientTurnId] != null,
        alreadySettled: false,
        persisted: true,
      ),
      () => 1 | (_observers[state.clientTurnId] != null ? 2 : 0),
      7,
    );
    if (plan & 2 != 0) {
      try {
        _observers[state.clientTurnId]?.call(state);
      } catch (_) {
        // Durable state is authoritative; observer code cannot fail the turn.
      }
    }
    _settleIfDone(state);
  }

  Future<void> _persistDurableState(
    GatewayTurnJournalBinding durable,
    GatewayTurnRecoveryState state,
  ) async {
    try {
      final entry = _entryFromState(
        durable,
        state,
        updatedAtEpochMs: _causalTimestamp(
          _durableTimestampFloors[state.clientTurnId],
          _nowEpochMs(),
        ),
      );
      await journal.upsert(entry);
      _durableTimestampFloors[state.clientTurnId] = entry.updatedAtEpochMs;
    } catch (_) {
      _poisonIfUnpersistedFailure(state);
      rethrow;
    }
  }

  Future<void> _persistWireStateOrClose(
    GatewayTurnRecoveryState state,
    WsClient source,
  ) async {
    try {
      await _persistAndNotify(state);
    } catch (error, stack) {
      try {
        await _quarantineAndCloseExactSource(
          source,
          sourceOwnedAtDispatch: identical(_client, source),
          correlatedClientTurnId: state.clientTurnId,
        );
      } catch (_) {
        // Preserve the first journal failure after exact-source shutdown.
      } finally {
        _settleIfDone(state);
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  GatewayTurnJournalEntry _entryFromState(
    GatewayTurnJournalBinding durable,
    GatewayTurnRecoveryState state, {
    required int updatedAtEpochMs,
  }) => GatewayTurnJournalEntry(
    bindingIdentity: durable.bindingIdentity,
    clientTurnId: state.clientTurnId,
    turnId: state.turnId,
    status: state.status,
    lastSeq: state.lastSeq,
    eventPayloadBytes: state.eventPayloadBytes,
    terminalEventRecorded: state.terminalEventRecorded,
    terminalResult: state.terminalResult,
    ackUncertain: state.ackUncertain,
    failure: state.failure,
    updatedAtEpochMs: updatedAtEpochMs,
  );

  void _settleIfDone(GatewayTurnRecoveryState state) {
    bool settle;
    try {
      settle = rust_gateway.gatewaySettleDecision(
        isFailClosed: state.isFailClosed,
        isTerminal: state.isTerminal,
        requiredActionNone:
            state.requiredAction == GatewayTurnRecoveryAction.none,
      );
    } catch (_) {
      _noteRustGatewayBoundedFailure();
      settle =
          state.isFailClosed ||
          state.isTerminal &&
              state.requiredAction == GatewayTurnRecoveryAction.none;
    }
    if (settle) _settleState(state);
  }

  void _settleState(GatewayTurnRecoveryState state) {
    _states.remove(state.clientTurnId);
    final turnId = state.turnId;
    final cleanupMask = _gatewayTurnCodeLazy(
      () {
        final c = rust_turn.gtSettleCleanupMask(
          turnPresent: turnId != null,
          mappingMatchesGuarded:
              turnId != null &&
              _clientTurnByTurnId[turnId] == state.clientTurnId,
        );
        if (c < 0 || c > 1) throw StateError('decline');
        return c;
      },
      () => turnId != null && _clientTurnByTurnId[turnId] == state.clientTurnId
          ? 1
          : 0,
    );
    if (cleanupMask & 1 != 0) {
      _clientTurnByTurnId.remove(turnId);
    }
    _observers.remove(state.clientTurnId);
    _durableTimestampFloors.remove(state.clientTurnId);
    _settledTombstones.remove(state.clientTurnId);
    _settledTombstones[state.clientTurnId] = state.releasePayloads();
    try {
      final evict = rust_gateway.gatewayTombstoneEvictPlan(
        count: _settledTombstones.length,
        maxTombstones: maxSettledTombstones,
      );
      if (evict < -1 || evict > _settledTombstones.length) {
        throw StateError('evict plan invalid');
      }
      if (evict == -1) {
        // Decline is a design path: Dart original, no failure note.
        while (_settledTombstones.length > maxSettledTombstones) {
          _settledTombstones.remove(_settledTombstones.keys.first);
        }
      } else {
        for (var i = 0; i < evict; i++) {
          _settledTombstones.remove(_settledTombstones.keys.first);
        }
      }
    } catch (_) {
      _noteRustGatewayBoundedFailure();
      while (_settledTombstones.length > maxSettledTombstones) {
        _settledTombstones.remove(_settledTombstones.keys.first);
      }
    }
    _notifyTurnActivity();
    onTurnSettled?.call(state);
  }

  void _discardUnsubmittedState(GatewayTurnRecoveryState state) {
    _states.remove(state.clientTurnId);
    _observers.remove(state.clientTurnId);
    _durableTimestampFloors.remove(state.clientTurnId);
    final turnId = state.turnId;
    final cleanupMask = _gatewayTurnCodeLazy(
      () {
        final c = rust_turn.gtSettleCleanupMask(
          turnPresent: turnId != null,
          mappingMatchesGuarded:
              turnId != null &&
              _clientTurnByTurnId[turnId] == state.clientTurnId,
        );
        if (c < 0 || c > 1) throw StateError('decline');
        return c;
      },
      () => turnId != null && _clientTurnByTurnId[turnId] == state.clientTurnId
          ? 1
          : 0,
    );
    if (cleanupMask & 1 != 0) {
      _clientTurnByTurnId.remove(turnId);
    }
    _notifyTurnActivity();
  }

  void _releaseAllMemory() {
    final releaseMask = _gatewayTurnCodeLazy(() {
      final c = rust_turn.gtReleaseAllMask(statesNonempty: _states.isNotEmpty);
      if (c < 0 || c > 1) throw StateError('decline');
      return c;
    }, () => _states.isNotEmpty ? 1 : 0);
    _states.clear();
    _clientTurnByTurnId.clear();
    _observers.clear();
    _settledTombstones.clear();
    _durableTimestampFloors.clear();
    _invalidateStagedAttachments();
    if (releaseMask & 1 != 0) _notifyTurnActivity();
  }

  GatewayTurnRecoveryState? get _processPoisonedFailure =>
      journal.processPoisonedFailure(
        connectionId: connectionId,
        endpointDigest: endpointDigest,
        localSessionId: localSessionId,
      );

  bool get _isPoisoned => _processPoisonedFailure != null;

  void _poisonIfUnpersistedFailure(GatewayTurnRecoveryState state) {
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnShouldRecordPoison(
        isFailClosed: state.isFailClosed,
        alreadyPoisoned: _isPoisoned,
      ),
      state.isFailClosed && !_isPoisoned,
    )) {
      return;
    }
    journal.recordProcessPoison(
      connectionId: connectionId,
      endpointDigest: endpointDigest,
      localSessionId: localSessionId,
      failure: state,
    );
  }

  String? _clientTurnIdForTurnId(Object? rawTurnId) {
    try {
      final entries = _settledTombstones.entries.toList(growable: false);
      final hasActive =
          rawTurnId is String && _clientTurnByTurnId.containsKey(rawTurnId);
      var tombstoneIndex = -1;
      if (rawTurnId is String && !hasActive) {
        for (var i = 0; i < entries.length; i++) {
          if (entries[i].value.turnId == rawTurnId) {
            tombstoneIndex = i;
            break;
          }
        }
      }
      final plan = rust_gateway.gatewayClientTurnLookupPlan(
        rawIsString: rawTurnId is String,
        hasActive: hasActive,
        tombstoneMatchIndex: tombstoneIndex,
      );
      if (plan == 0) return null;
      if (plan == 1 && hasActive) return _clientTurnByTurnId[rawTurnId];
      if (plan >= 2 && plan - 2 == tombstoneIndex) {
        return entries[tombstoneIndex].key;
      }
      if (plan != -1) throw StateError('lookup plan invalid');
      // Decline: fall through to the Dart original without a failure note.
    } catch (_) {
      _noteRustGatewayBoundedFailure();
    }
    if (rawTurnId is! String) return null;
    final active = _clientTurnByTurnId[rawTurnId];
    if (active != null) return active;
    for (final entry in _settledTombstones.entries) {
      if (entry.value.turnId == rawTurnId) return entry.key;
    }
    return null;
  }

  int _nowEpochMs() {
    final value = clock().toUtc().millisecondsSinceEpoch;
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnEpochMsOk(value: value),
      value > 0,
    )) {
      throw StateError('Coordinator clock is invalid.');
    }
    return value;
  }

  List<Map<String, Object>> _validatedAttachments(
    Iterable<GatewayTurnAttachmentReceipt> attachments,
    GatewaySessionBinding runtime,
  ) {
    final snapshot = attachments.toList(growable: false);
    final capability = runtime.capability;
    if (snapshot.isEmpty) return const [];
    try {
      bool fitsI32(int? value) =>
          value == null || (value >= -2147483648 && value <= 2147483647);
      if (!fitsI32(capability.maxAttachments) ||
          !fitsI32(capability.maxImageAttachmentBytes) ||
          !fitsI32(capability.maxFileAttachmentBytes) ||
          !fitsI32(capability.maxAttachmentRegistryBytes) ||
          snapshot.any((receipt) => !fitsI32(receipt.byteLength))) {
        throw StateError('attachment plan out of range');
      }
      final seenIds = <String>{};
      bool duplicateOfEarlier(GatewayTurnAttachmentReceipt receipt) {
        // Dart's seen.add only runs when identical && generation match
        // (short-circuit), so an invalid earlier row never registers.
        if (!identical(_stagedAttachments[receipt.attachmentId], receipt) ||
            receipt._transportGeneration != _transportGeneration) {
          return false;
        }
        return !seenIds.add(receipt.attachmentId);
      }

      final code = rust_gateway.gatewayValidatedAttachmentsPlan(
        supported: capability.attachmentsSupported,
        hasMaxAttachments: capability.maxAttachments != null,
        maxAttachments: capability.maxAttachments ?? 0,
        hasMaxImageBytes: capability.maxImageAttachmentBytes != null,
        maxImageBytes: capability.maxImageAttachmentBytes ?? 0,
        hasMaxFileBytes: capability.maxFileAttachmentBytes != null,
        maxFileBytes: capability.maxFileAttachmentBytes ?? 0,
        hasMaxRegistryBytes: capability.maxAttachmentRegistryBytes != null,
        maxRegistryBytes: capability.maxAttachmentRegistryBytes ?? 0,
        rowIsImage: [
          for (final receipt in snapshot)
            receipt.kind == GatewayTurnAttachmentKind.image,
        ],
        rowByteLength: [for (final receipt in snapshot) receipt.byteLength],
        rowStagedIdentical: [
          for (final receipt in snapshot)
            identical(_stagedAttachments[receipt.attachmentId], receipt),
        ],
        rowGenerationMatches: [
          for (final receipt in snapshot)
            receipt._transportGeneration == _transportGeneration,
        ],
        rowDuplicate: [
          for (final receipt in snapshot) duplicateOfEarlier(receipt),
        ],
      );
      if (code >= 0 && code <= 3) {
        switch (code) {
          case 0:
            return List<Map<String, Object>>.unmodifiable(
              snapshot.map((receipt) => receipt.toWire()),
            );
          case 1:
            throw const GatewayTurnCoordinatorException(
              GatewayTurnCoordinatorFailure.unsupportedCapability,
            );
          case 3:
            throw ArgumentError(
              'Attachments exceed the negotiated aggregate limit.',
            );
          default:
            throw const GatewayTurnCoordinatorException(
              GatewayTurnCoordinatorFailure.invalidResponse,
            );
        }
      }
    } on GatewayTurnCoordinatorException {
      rethrow;
    } on ArgumentError {
      rethrow;
    } catch (_) {
      _noteRustGatewayBoundedFailure();
    }
    if (!capability.attachmentsSupported ||
        snapshot.length > capability.maxAttachments!) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.unsupportedCapability,
      );
    }
    final seen = <String>{};
    var totalBytes = 0;
    for (final receipt in snapshot) {
      final staged = _stagedAttachments[receipt.attachmentId];
      final itemLimit = receipt.kind == GatewayTurnAttachmentKind.image
          ? capability.maxImageAttachmentBytes!
          : capability.maxFileAttachmentBytes!;
      if (!identical(staged, receipt) ||
          receipt._transportGeneration != _transportGeneration ||
          !seen.add(receipt.attachmentId) ||
          receipt.byteLength > itemLimit) {
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidResponse,
        );
      }
      totalBytes += receipt.byteLength;
    }
    if (totalBytes > capability.maxAttachmentRegistryBytes!) {
      throw ArgumentError('Attachments exceed the negotiated aggregate limit.');
    }
    return List<Map<String, Object>>.unmodifiable(
      snapshot.map((receipt) => receipt.toWire()),
    );
  }

  GatewayTurnAttachmentReceipt _attachmentReceiptFromWire(
    Map<String, dynamic> result, {
    required String clientAttachmentId,
    required int expectedByteLength,
    required GatewayTurnAttachmentKind kind,
  }) {
    try {
      final attachmentId = result['attachment_id'];
      final digest = result['sha256'];
      final byteLength = result['byte_length'];
      final mediaType = result['media_type'];
      final plan = rust_gateway.gatewayAttachmentReceiptPlan(
        attachedTrue: result['attached'] == true,
        hasForbiddenKey: result.keys.any(
          const {'path', 'ref_path', 'ref_text'}.contains,
        ),
        attachmentIdIsString: attachmentId is String,
        attachmentIdOk:
            attachmentId is String && _boundedIdentityDart(attachmentId),
        digestIsString: digest is String,
        digestOk: digest is String && _lowerHexDigestDart(digest),
        byteLengthIsInt: byteLength is int,
        byteLengthMatches:
            byteLength is int && byteLength == expectedByteLength,
        mediaTypeIsString: mediaType is String,
        mediaTypeOk: mediaType is String && _validMediaTypeDart(mediaType),
      );
      if (plan == 0) {
        throw const GatewayTurnCoordinatorException(
          GatewayTurnCoordinatorFailure.invalidResponse,
        );
      }
      if (plan == 1) {
        return GatewayTurnAttachmentReceipt._(
          attachmentId: attachmentId as String,
          clientAttachmentId: clientAttachmentId,
          sha256: digest as String,
          byteLength: byteLength as int,
          mediaType: mediaType as String,
          kind: kind,
          transportGeneration: _transportGeneration,
        );
      }
      if (plan != -1) throw StateError('receipt plan invalid');
      // Decline: fall through to the Dart original without a failure note.
    } on GatewayTurnCoordinatorException {
      rethrow;
    } catch (_) {
      _noteRustGatewayBoundedFailure();
    }
    if (result['attached'] != true ||
        result.keys.any(const {'path', 'ref_path', 'ref_text'}.contains)) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
    final attachmentId = result['attachment_id'];
    final digest = result['sha256'];
    final byteLength = result['byte_length'];
    final mediaType = result['media_type'];
    if (attachmentId is! String ||
        !_boundedIdentity(attachmentId) ||
        digest is! String ||
        !_lowerHexDigest(digest) ||
        byteLength is! int ||
        byteLength != expectedByteLength ||
        mediaType is! String ||
        !_validMediaType(mediaType)) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
    return GatewayTurnAttachmentReceipt._(
      attachmentId: attachmentId,
      clientAttachmentId: clientAttachmentId,
      sha256: digest,
      byteLength: byteLength,
      mediaType: mediaType,
      kind: kind,
      transportGeneration: _transportGeneration,
    );
  }

  void _consumeAttachments(Iterable<GatewayTurnAttachmentReceipt> attachments) {
    for (final receipt in attachments) {
      if (_gtc2Plan(
            () => rust_turn.gtc2AttachmentPlan(
              duplicate: _stagedAttachments.containsKey(receipt.attachmentId),
              consumed: identical(
                _stagedAttachments[receipt.attachmentId],
                receipt,
              ),
              stagedCount: _stagedAttachments.length,
            ),
            () => identical(_stagedAttachments[receipt.attachmentId], receipt)
                ? _stagedAttachments.containsKey(receipt.attachmentId)
                      ? 3
                      : 2
                : _stagedAttachments.containsKey(receipt.attachmentId)
                ? 1
                : 0,
            3,
          ) >=
          2) {
        _stagedAttachments.remove(receipt.attachmentId);
      }
    }
  }

  Future<GatewayTurnRecoveryState> _reconcileSubmittedState(
    GatewayTurnRecoveryState state,
    Iterable<GatewayTurnAttachmentReceipt> attachments,
  ) async {
    final reconciled = await _reconcile(state);
    if (reconciled.turnId != null) _consumeAttachments(attachments);
    return reconciled;
  }

  Future<void> _detachRejectedSubmissionAttachments({
    required WsClient client,
    required GatewaySessionBinding runtime,
    required Iterable<GatewayTurnAttachmentReceipt> attachments,
  }) async {
    for (final receipt in attachments) {
      try {
        final response = await client
            .send('attachment.detach', <String, dynamic>{
              'session_id': runtime.runtimeSessionId,
              'version': GatewayTurnRecoveryCapability.promptSubmitVersion,
              'attachment_id': receipt.attachmentId,
            });
        final result = _resultOrThrow('attachment.detach', response);
        if (result['detached'] != true ||
            result['attachment_id'] != receipt.attachmentId) {
          throw const GatewayTurnCoordinatorException(
            GatewayTurnCoordinatorFailure.invalidResponse,
          );
        }
        _stagedAttachments.remove(receipt.attachmentId);
      } catch (_) {
        await _markTransportLost(client);
        return;
      }
    }
  }

  void _invalidateStagedAttachments() => _stagedAttachments.clear();

  Map<String, dynamic> _resultOrThrow(
    String method,
    Map<String, dynamic> response,
  ) {
    final error = response['error'];
    final resultAction = _gatewayTurnCode(
      () => rust_turn.gatewayTurnResultAction(
        errorPresent: error != null,
        errorIsMap: error is Map,
        resultIsMap: response['result'] is Map,
      ),
      error != null
          ? (error is Map ? 1 : 2)
          : (response['result'] is Map ? 0 : 2),
    );
    if (resultAction != 0) {
      if (resultAction == 1) {
        throw JsonRpcError.fromGateway(
          method,
          error,
          fallbackMessage: 'Gateway request failed.',
        );
      }
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
    final result = response['result'] as Map;
    return <String, dynamic>{
      for (final entry in result.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }

  void _requireHealthy(GatewayTurnRecoveryState state) {
    if (!_gatewayTurnBool(
      () => rust_turn.gatewayTurnHealthyOk(isFailClosed: state.isFailClosed),
      !state.isFailClosed,
    )) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
  }

  void _requireNotPoisoned() {
    if (_isPoisoned) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
  }

  void _requireOperational() {
    final action = _gatewayTurnCode(
      () => rust_turn.gatewayTurnOperationalAction(
        closed: _closed,
        poisoned: _isPoisoned,
      ),
      _closed ? 1 : (_isPoisoned ? 2 : 0),
    );
    if (action == 1) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.closed,
      );
    }
    if (action == 2) {
      throw const GatewayTurnCoordinatorException(
        GatewayTurnCoordinatorFailure.invalidResponse,
      );
    }
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final run = _tail.then((_) => action());
    _tail = run.then<void>((_) {}, onError: (_, _) {});
    return run;
  }
}

bool _interruptResultOk(
  Map<String, dynamic> result,
  String clientTurnId,
  GatewayTurnRecoveryState state,
) {
  try {
    final lastSeq = result['last_seq'];
    final code = rust_gateway.gatewayInterruptResultOk(
      automaticResubmitFalse: result['automatic_resubmit'] == false,
      clientMatches: result['client_turn_id'] == clientTurnId,
      hasTurnId: state.turnId != null,
      turnMatches: state.turnId != null && result['turn_id'] == state.turnId,
      statusKnown: GatewayRecoveryTurnStatus.fromWire(result['status']) != null,
      lastSeqIsInt: lastSeq is int,
      lastSeqNotBehind: lastSeq is int && lastSeq >= state.lastSeq,
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('interrupt plan invalid');
    return _interruptResultOkDart(result, clientTurnId, state);
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _interruptResultOkDart(result, clientTurnId, state);
}

bool _interruptResultOkDart(
  Map<String, dynamic> result,
  String clientTurnId,
  GatewayTurnRecoveryState state,
) =>
    result['automatic_resubmit'] == false &&
    result['client_turn_id'] == clientTurnId &&
    (state.turnId == null || result['turn_id'] == state.turnId) &&
    GatewayRecoveryTurnStatus.fromWire(result['status']) != null &&
    result['last_seq'] is int &&
    (result['last_seq'] as int) >= state.lastSeq;

bool _uuidHyphensOk(String value) =>
    value.length == 36 &&
    value.codeUnitAt(8) == 0x2d &&
    value.codeUnitAt(13) == 0x2d &&
    value.codeUnitAt(18) == 0x2d &&
    value.codeUnitAt(23) == 0x2d;

bool _uuidHexOk(String value) {
  if (value.length != 36) return false;
  for (var i = 0; i < 36; i++) {
    if (i == 8 || i == 13 || i == 18 || i == 23) continue;
    final unit = value.codeUnitAt(i);
    final digit = unit >= 0x30 && unit <= 0x39;
    final lowerHex = unit >= 0x61 && unit <= 0x66;
    if (!digit && !lowerHex) return false;
  }
  return true;
}

bool _uuidVariantOk(String value) =>
    value.length == 36 && const {'8', '9', 'a', 'b'}.contains(value[19]);

bool _canonicalV4Uuid(String value) {
  try {
    final code = rust_gateway.gatewayCanonicalV4Uuid(
      lenIs36: value.length == 36,
      hyphensOk: _uuidHyphensOk(value),
      hexOk: _uuidHexOk(value),
      versionIs4: value.length == 36 && value[14] == '4',
      variantOk: _uuidVariantOk(value),
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('uuid plan invalid');
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _canonicalV4UuidDart(value);
}

bool _canonicalV4UuidDart(String value) => RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
).hasMatch(value);

bool _canonicalPersistedUuid(String value) {
  try {
    final version = value.length == 36 ? value.codeUnitAt(14) : 0;
    final code = rust_gateway.gatewayCanonicalPersistedUuid(
      lenIs36: value.length == 36,
      hyphensOk: _uuidHyphensOk(value),
      hexOk: _uuidHexOk(value),
      version1To8: version >= 0x31 && version <= 0x38,
      variantOk: _uuidVariantOk(value),
      isNil: value == '00000000-0000-0000-0000-000000000000',
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('uuid plan invalid');
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _canonicalPersistedUuidDart(value);
}

bool _canonicalPersistedUuidDart(String value) =>
    value != '00000000-0000-0000-0000-000000000000' &&
    RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    ).hasMatch(value);

bool _ambiguousJsonRpcFailure(JsonRpcError error) {
  try {
    return rust_gateway.gatewayAmbiguousFailure(
      messageIsTimeout: error.message == 'Timeout',
      reasonInSet: const <String>{
        'connection_closed',
        'transport_closed',
        'transport_error',
        'websocket_error',
        'socket_error',
      }.contains(error.reason),
    );
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _ambiguousJsonRpcFailureDart(error);
}

bool _ambiguousJsonRpcFailureDart(JsonRpcError error) {
  if (error.message == 'Timeout') return true;
  return const <String>{
    'connection_closed',
    'transport_closed',
    'transport_error',
    'websocket_error',
    'socket_error',
  }.contains(error.reason);
}

/// Whether the gateway returned an authoritative rejection rather than an
/// ambiguous transport outcome. This never grants automatic resubmission; it
/// only lets the composer restore the user's local draft for an explicit edit.
bool gatewayTurnSubmissionWasDefinitelyRejected(Object error) =>
    _gatewayTurnBool(
      () => rust_turn.gatewayTurnDefinitelyRejected(
        isJsonRpc: error is JsonRpcError,
        ambiguous: error is JsonRpcError && _ambiguousJsonRpcFailure(error),
      ),
      error is JsonRpcError && !_ambiguousJsonRpcFailure(error),
    );

bool _coordinatorCapabilitySupported(GatewayTurnRecoveryCapability capability) {
  try {
    return rust_gateway.gatewayCapabilitySupported(
      supported: capability.supported,
      maxTurnBytes: capability.maxTurnBytes,
      terminalReserveBytes: capability.terminalEventReserveBytes,
    );
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _coordinatorCapabilitySupportedDart(capability);
}

bool _coordinatorCapabilitySupportedDart(
  GatewayTurnRecoveryCapability capability,
) {
  final maxTurnBytes = capability.maxTurnBytes;
  final terminalReserveBytes = capability.terminalEventReserveBytes;
  return capability.supported &&
      maxTurnBytes != null &&
      terminalReserveBytes != null &&
      terminalReserveBytes <= maxTurnBytes;
}

int _capabilityFailureCode(GatewayTurnCapabilityFailure failure) =>
    switch (failure) {
      GatewayTurnCapabilityFailure.none => 0,
      GatewayTurnCapabilityFailure.notGatewayReady => 1,
      GatewayTurnCapabilityFailure.missingProtocol => 2,
      GatewayTurnCapabilityFailure.unsupportedProtocol => 3,
      GatewayTurnCapabilityFailure.missingCapability => 4,
      GatewayTurnCapabilityFailure.unsupportedCapabilityVersion => 5,
      GatewayTurnCapabilityFailure.unsupportedCapability => 6,
      GatewayTurnCapabilityFailure.unsafeShadowCapability => 7,
      GatewayTurnCapabilityFailure.automaticResubmitNotDisabled => 8,
      GatewayTurnCapabilityFailure.invalidRetention => 9,
      GatewayTurnCapabilityFailure.invalidLimits => 10,
    };

bool _readyFailureAllowsLegacy(
  GatewayTurnCapabilityFailure failure,
  Map<String, dynamic> frame,
) {
  try {
    final params = frame['params'];
    final paramsReady =
        params is Map<String, dynamic> && params['type'] == 'gateway.ready';
    final payload = paramsReady ? params['payload'] : null;
    final payloadIsMap = payload is Map<String, dynamic>;
    final protocol = payloadIsMap ? payload['protocol'] : null;
    final protocolIsMap = protocol is Map<String, dynamic>;
    final capabilities = payloadIsMap ? payload['capabilities'] : null;
    final capabilitiesIsMap = capabilities is Map<String, dynamic>;
    final code = rust_gateway.gatewayReadyFailureAllowsLegacy(
      failureCode: _capabilityFailureCode(failure),
      paramsReady: paramsReady,
      payloadIsMap: payloadIsMap,
      hasProtocol: payloadIsMap && payload.containsKey('protocol'),
      protocolIsMap: protocolIsMap,
      protocolNameIsString: protocolIsMap && protocol['name'] is String,
      protocolMajorIsInt: protocolIsMap && protocol['major'] is int,
      hasCapabilities: payloadIsMap && payload.containsKey('capabilities'),
      capabilitiesIsMap: capabilitiesIsMap,
      capabilitiesHasTurnRecovery:
          capabilitiesIsMap && capabilities.containsKey('turn_recovery'),
      turnRecoveryIsMap:
          capabilitiesIsMap &&
          capabilities['turn_recovery'] is Map<String, dynamic>,
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('ready plan invalid');
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _readyFailureAllowsLegacyDart(failure, frame);
}

bool _readyFailureAllowsLegacyDart(
  GatewayTurnCapabilityFailure failure,
  Map<String, dynamic> frame,
) {
  final params = frame['params'];
  if (params is! Map<String, dynamic> || params['type'] != 'gateway.ready') {
    return false;
  }
  final payload = params['payload'];
  if (payload is! Map<String, dynamic>) return false;
  final protocol = payload['protocol'];
  switch (failure) {
    case GatewayTurnCapabilityFailure.missingProtocol:
      return !payload.containsKey('protocol');
    case GatewayTurnCapabilityFailure.unsupportedProtocol:
      return protocol is Map<String, dynamic> &&
          protocol['name'] is String &&
          protocol['major'] is int;
    case GatewayTurnCapabilityFailure.missingCapability:
      if (protocol is! Map<String, dynamic>) return false;
      if (!payload.containsKey('capabilities')) return true;
      final capabilities = payload['capabilities'];
      return capabilities is Map<String, dynamic> &&
          !capabilities.containsKey('turn_recovery');
    case GatewayTurnCapabilityFailure.unsupportedCapabilityVersion:
      final capabilities = payload['capabilities'];
      return protocol is Map<String, dynamic> &&
          capabilities is Map<String, dynamic> &&
          capabilities['turn_recovery'] is Map<String, dynamic>;
    case GatewayTurnCapabilityFailure.none:
    case GatewayTurnCapabilityFailure.notGatewayReady:
    case GatewayTurnCapabilityFailure.unsafeShadowCapability:
    case GatewayTurnCapabilityFailure.automaticResubmitNotDisabled:
    case GatewayTurnCapabilityFailure.invalidRetention:
    case GatewayTurnCapabilityFailure.invalidLimits:
    case GatewayTurnCapabilityFailure.unsupportedCapability:
      return false;
  }
}

/// Whether the gateway cleanly does not offer the durable recovery contract,
/// as opposed to offering a broken or mismatched one.
///
/// Stock Hermes greets with `{skin, change_events, replay_epoch}` — no
/// `protocol` key at all — and a v2 server that simply doesn't implement
/// turn recovery advertises a protocol with a capabilities map that lacks
/// the `turn_recovery` family. Both are honest "not offered" states the UI
/// can label calmly. A present-but-wrong protocol name/major or a malformed
/// recovery payload is a mismatch or a violation, not an absence, and must
/// keep the failure presentation.
bool _readyLacksRecoveryContractCleanly(
  GatewayTurnCapabilityFailure failure,
  Map<String, dynamic> frame,
) {
  try {
    final params = frame['params'];
    final paramsReady =
        params is Map<String, dynamic> && params['type'] == 'gateway.ready';
    final payload = paramsReady ? params['payload'] : null;
    final payloadIsMap = payload is Map<String, dynamic>;
    final capabilities = payloadIsMap ? payload['capabilities'] : null;
    final capabilitiesIsMap = capabilities is Map<String, dynamic>;
    final code = rust_gateway.gatewayReadyLacksRecoveryCleanly(
      failureCode: _capabilityFailureCode(failure),
      paramsReady: paramsReady,
      payloadIsMap: payloadIsMap,
      hasProtocol: payloadIsMap && payload.containsKey('protocol'),
      capabilitiesIsMap: capabilitiesIsMap,
      capabilitiesHasTurnRecovery:
          capabilitiesIsMap && capabilities.containsKey('turn_recovery'),
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('ready plan invalid');
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _readyLacksRecoveryContractCleanlyDart(failure, frame);
}

bool _readyLacksRecoveryContractCleanlyDart(
  GatewayTurnCapabilityFailure failure,
  Map<String, dynamic> frame,
) {
  if (failure != GatewayTurnCapabilityFailure.missingProtocol &&
      failure != GatewayTurnCapabilityFailure.missingCapability) {
    return false;
  }
  final params = frame['params'];
  if (params is! Map<String, dynamic> || params['type'] != 'gateway.ready') {
    return false;
  }
  final payload = params['payload'];
  if (payload is! Map<String, dynamic>) return false;
  if (!payload.containsKey('protocol')) return true;
  final capabilities = payload['capabilities'];
  return capabilities is Map<String, dynamic> &&
      !capabilities.containsKey('turn_recovery');
}

int _causalTimestamp(int? durablePrior, int current) => _gatewayTurnCode(
  () => rust_turn.gatewayTurnCausalTimestamp(
    durablePrior: durablePrior,
    current: current,
  ),
  durablePrior != null && durablePrior > current ? durablePrior : current,
);

bool _boundedIdentity(String value) {
  try {
    final code = rust_gateway.gatewayBoundedIdentity(
      nonempty: value.isNotEmpty,
      lenLe256: value.length <= 256,
      trimEq: value.trim() == value,
      noControl: !value.codeUnits.any(
        (unit) => unit < 32 || unit >= 127 && unit <= 159,
      ),
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('identity plan invalid');
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _boundedIdentityDart(value);
}

bool _boundedIdentityDart(String value) =>
    value.isNotEmpty &&
    value.length <= 256 &&
    value.trim() == value &&
    !value.codeUnits.any((unit) => unit < 32 || unit >= 127 && unit <= 159);

bool _lowerHexDigest(String value) {
  try {
    final code = rust_gateway.gatewayLowerHexDigest(
      lenIs64: value.length == 64,
      allLowerHex:
          value.length == 64 &&
          value.codeUnits.every(
            (unit) =>
                unit >= 0x30 && unit <= 0x39 || unit >= 0x61 && unit <= 0x66,
          ),
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('digest plan invalid');
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _lowerHexDigestDart(value);
}

bool _lowerHexDigestDart(String value) =>
    RegExp(r'^[0-9a-f]{64}$').hasMatch(value);

bool _validMediaType(String value) {
  try {
    final code = rust_gateway.gatewayValidMediaType(
      nonempty: value.isNotEmpty,
      lenLe256: value.length <= 256,
      trimEq: value.trim() == value,
      shapeOk: RegExp(
        r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$',
      ).hasMatch(value),
    );
    if (code == 0 || code == 1) return code == 1;
    if (code != -1) throw StateError('media plan invalid');
  } catch (_) {
    _noteRustGatewayBoundedFailure();
  }
  return _validMediaTypeDart(value);
}

bool _validMediaTypeDart(String value) =>
    value.isNotEmpty &&
    value.length <= 256 &&
    value.trim() == value &&
    RegExp(r'^[a-z0-9!#$&^_.+-]+/[a-z0-9!#$&^_.+-]+$').hasMatch(value);
