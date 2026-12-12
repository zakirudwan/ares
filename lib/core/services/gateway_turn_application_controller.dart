import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/connection.dart';
import 'desktop_gateway_client.dart';
import 'gateway_turn_coordinator.dart';
import 'gateway_turn_journal.dart';
import 'gateway_turn_recovery.dart';
import 'normal_gateway_application_session.dart';
import 'operational_activity_store.dart';
import 'connection_manager.dart';
import 'chat_presentation_state.dart';
import 'turn_notification_service.dart';
import 'connection_mutation_barrier.dart';
import 'server_profile_switcher.dart';
import '../../src/rust/api/gateway_turn_application.dart' as rust_gta;

final class _GtaPlanError extends StateError {
  _GtaPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _gtaBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    if (e is _GtaPlanError) rethrow;
    throw _GtaPlanError('gateway_turn_application plan failed: $e');
  }
}

/// Plain fence for cleanup paths that must never throw (settle/detach/
/// close-error handling): plan failure keeps the plain Dart decision.
bool _gtaBoolPlain(bool Function() call, bool plain) {
  try {
    return _gtaBool(call);
  } on _GtaPlanError {
    return plain;
  }
}

typedef GatewayTurnApplicationSessionFactory =
    GatewayTurnApplicationSession Function(SavedConnection connection);
typedef GatewayTurnJournalFactory = GatewayTurnJournal Function();

/// Answers `setup_beat` cards. The live recovery session implements it;
/// a session that does not leaves the card to the screen's other owners.
abstract interface class GatewaySetupBeatResponder {
  bool tryRespondToSetupBeat({
    required String sessionId,
    required String requestId,
    required Map<String, dynamic> result,
  });

  /// Whether this owner still holds [sessionId]'s setup card [requestId]
  /// open, so an answer that did not go out can be sent again.
  bool holdsSetupBeat({required String sessionId, required String requestId});

  /// Answers [sessionId]'s connection operation card (`connection.respond`).
  Future<bool> tryRespondToConnection({
    required String sessionId,
    required String opId,
    required Map<String, dynamic> result,
  });
}

/// Connection-scoped recovery surface retained by the application owner.
abstract interface class GatewayTurnApplicationSession {
  /// Routes interactive server requests for one mounted chat screen.
  ///
  /// The application session outlives individual routes, so listeners are
  /// keyed by local session id rather than replacing one connection-wide
  /// callback whenever the user opens another chat.
  Object setAsyncEventListener(
    String localSessionId,
    DesktopAsyncEventCallback listener,
  );

  /// Detaches only this owner's exact registration. Safe after [close], even
  /// while asynchronous cleanup is pending; it never acquires a new owner.
  void removeAsyncEventListener(String localSessionId, Object registration);

  /// Registers the mounted owner of one local session's terminal callbacks.
  Object setTurnSettledListener(
    String localSessionId,
    GatewayTurnSettledCallback listener,
  );

  /// Removes [registration] without disturbing a replacement route owner.
  void removeTurnSettledListener(String localSessionId, Object registration);

  /// Whether the exact approval is still unresolved on this session's socket.
  bool ownsApprovalRequest({
    required String sessionId,
    required String requestId,
  });

  /// Responds only when this recovery session owns the request.
  Future<bool> tryRespondToApproval({
    required String sessionId,
    required String choice,
    String? requestId,
  });

  Future<bool> tryRespondToClarify({
    required String requestId,
    required String answer,
    String? questionId,
  });

  Future<bool> tryRespondToSudo({
    required String requestId,
    required String password,
  });

  Future<bool> tryRespondToSecret({
    required String requestId,
    required String value,
  });

  Future<GatewayTurnAttachmentReceipt> stageAttachment({
    required String localSessionId,
    required String clientAttachmentId,
    required String name,
    required String dataUrl,
    required int byteLength,
    required String mediaType,
    required GatewayTurnAttachmentKind kind,
  });

  Future<void> detachAttachments({
    required String localSessionId,
    required Iterable<GatewayTurnAttachmentReceipt> attachments,
  });

  Future<GatewayTurnRecoveryState> submit({
    required String localSessionId,
    required String text,
    List<GatewayTurnAttachmentReceipt> attachments = const [],
    GatewayTurnStateCallback? onState,
  });

  Future<List<GatewayTurnRecoveryState>> recoverPending(
    String localSessionId, {
    GatewayTurnStateCallback? onState,
  });

  Future<GatewayTurnRecoveryState> interrupt({
    required String localSessionId,
    required String clientTurnId,
  });

  Future<void> close();

  /// Registers the mounted owner of one session's durable binding callbacks.
  Object setSessionBoundListener(
    String localSessionId,
    GatewayTurnSessionBoundCallback listener,
  );

  /// Removes [registration] without disturbing a replacement route owner.
  void removeSessionBoundListener(String localSessionId, Object registration);

  /// True while this session has an unresolved turn (in flight, recovering,
  /// or awaiting reconcile). The background keep-alive policy aggregates
  /// this across sessions to bound the foreground service to real work.
  bool get hasActiveTurn;

  /// Registers an observer notified when [hasActiveTurn] may have changed.
  Object addTurnActivityListener(void Function() listener);

  void removeTurnActivityListener(Object token);
}

/// Optional local admission guard for callers whose consent can be revoked
/// while connection setup or durable write-ahead is suspended. No wire changes.
abstract interface class GuardedGatewayTurnSubmission {
  Future<GatewayTurnRecoveryState> submitGuarded({
    required String localSessionId,
    required String text,
    required bool Function() maySubmit,
    GatewayTurnStateCallback? onState,
  });
}

Future<GatewayTurnRecoveryState> submitGuardedGatewayTurn(
  GatewayTurnApplicationSession session, {
  required String localSessionId,
  required String text,
  required bool Function() maySubmit,
  GatewayTurnStateCallback? onState,
}) {
  final isGuarded = session is GuardedGatewayTurnSubmission;
  final may = isGuarded && maySubmit();
  if (!_gtaBool(
    () => rust_gta.gtaGuardedAdmit(isGuarded: isGuarded, maySubmit: may),
  )) {
    return Future.error(const GatewayTurnAdmissionRevoked());
  }
  return (session as GuardedGatewayTurnSubmission).submitGuarded(
    localSessionId: localSessionId,
    text: text,
    maySubmit: maySubmit,
    onState: onState,
  );
}

/// Owns recovery registries above screen and Navigator lifetimes.
///
/// A screen may detach its callbacks when disposed, but this owner keeps the
/// coordinator, socket, and process-local recovery authority alive until the
/// whole application is disposed. A changed connection configuration receives
/// a distinct scope without retaining plaintext credentials in the key.
class GatewayTurnApplicationController {
  /// Legacy embedders without an injected root still get a process owner,
  /// never a socket whose lifetime is tied to a ChatScreen route.
  static final standalone = GatewayTurnApplicationController();
  final GatewayTurnApplicationSessionFactory _sessionFactory;
  final OperationalActivityStore _activityStore;
  final Map<String, GatewayTurnApplicationSession> _sessions = {};
  final Map<String, Object?> _sessionMutations = {};
  final Map<String, NormalGatewayApplicationSession> _normalSessions = {};
  final Map<String, String> _normalScopeBySlot = {};
  final Map<String, ChatPresentationRegistry> _presentations = {};
  final Map<String, String> _presentationScopeBySlot = {};

  static String _profileSlotKey(SavedConnection connection) =>
      connectionProfileScopeKey(connection.id, connection.gatewayProfile);

  static bool _slotMatchesConnection(String slotKey, String connectionId) {
    final equal = slotKey == connectionId;
    final hasPrefix = slotKey.startsWith(
      connectionProfileScopePrefix(connectionId),
    );
    return _gtaBool(
      () => rust_gta.gtaSlotMatches(equal: equal, hasPrefix: hasPrefix),
    );
  }

  /// Closes idle sibling-profile scopes (or any sibling scope when the server
  /// account itself changed) while preserving any single-login sibling profile
  /// that still has an active running turn.
  void _pruneSiblingProfileScopes(
    SavedConnection next,
    String nextSlot,
    String nextKey,
  ) {
    // Fence: evaluate every prune decision before mutating any registry,
    // so a plan throw cannot leave a half-pruned scope behind.
    final activeSiblingSlots = <String>{};
    final normalRemovals = <(String, String)>[];
    for (final entry in _normalScopeBySlot.entries.toList(growable: false)) {
      final slot = entry.key;
      final scopeKey = entry.value;
      if (_gtaBool(
        () => rust_gta.gtaPruneSkipForeign(
          matches: _slotMatchesConnection(slot, next.id),
        ),
      )) {
        continue;
      }
      if (_gtaBool(
        () => rust_gta.gtaPruneSkipCurrent(
          slotEqual: slot == nextSlot,
          scopeEqual: scopeKey == nextKey,
        ),
      )) {
        continue;
      }
      final existing = _normalSessions[scopeKey];
      final slotDiffers = slot != nextSlot;
      final supportsSwitching = supportsServerProfileSwitching(next);
      final hasExisting = existing != null;
      final hasCurrentAccount = existing?.hasCurrentAccount ?? false;
      final siblingActiveTurn = existing?.hasActiveTurn ?? false;
      final sameAccess =
          existing != null &&
          _sameServerAccessIgnoringProfile(existing.connection, next);
      final preserveRunningSibling = _gtaBool(
        () => rust_gta.gtaPreserveSibling(
          slotDiffers: slotDiffers,
          supportsSwitching: supportsSwitching,
          hasExisting: hasExisting,
          hasCurrentAccount: hasCurrentAccount,
          hasActiveTurn: siblingActiveTurn,
          sameServerAccess: sameAccess,
        ),
      );
      if (preserveRunningSibling) {
        activeSiblingSlots.add(slot);
        continue;
      }
      normalRemovals.add((slot, scopeKey));
    }
    final presentationRemovals = <(String, String)>[];
    for (final entry in _presentationScopeBySlot.entries.toList(
      growable: false,
    )) {
      final slot = entry.key;
      final scopeKey = entry.value;
      if (_gtaBool(
        () => rust_gta.gtaPruneSkipForeign(
          matches: _slotMatchesConnection(slot, next.id),
        ),
      )) {
        continue;
      }
      if (_gtaBool(
        () => rust_gta.gtaPruneSkipCurrent(
          slotEqual: slot == nextSlot,
          scopeEqual: scopeKey == nextKey,
        ),
      )) {
        continue;
      }
      if (_gtaBool(
        () => rust_gta.gtaPresentationSkipActive(
          isActiveSibling: activeSiblingSlots.contains(slot),
        ),
      )) {
        continue;
      }
      presentationRemovals.add((slot, scopeKey));
    }
    final removedSession = normalRemovals.any(
      (removal) => _normalSessions.containsKey(removal.$2),
    );
    final notifyRemoved = _gtaBool(
      () => rust_gta.gtaNotifyRemoved(removedSession: removedSession),
    );
    for (final (slot, scopeKey) in normalRemovals) {
      _normalScopeBySlot.remove(slot);
      final removed = _normalSessions.remove(scopeKey);
      if (removed != null) {
        unawaited(removed.close());
      }
    }
    for (final (slot, scopeKey) in presentationRemovals) {
      _presentationScopeBySlot.remove(slot);
      _presentations.remove(scopeKey)?.close();
    }
    if (notifyRemoved) {
      _notifyActivityListeners();
    }
  }

  static bool _sameServerAccessIgnoringProfile(
    SavedConnection a,
    SavedConnection b,
  ) {
    final idEqual = a.id == b.id;
    final singleLoginEqual = a.singleLogin == b.singleLogin;
    final hostEqual = a.host == b.host;
    final portEqual = a.port == b.port;
    final httpsEqual = a.useHttps == b.useHttps;
    final gatewayPrefixEqual = a.gatewayPrefix == b.gatewayPrefix;
    final dashboardPrefixEqual = a.dashboardPrefix == b.dashboardPrefix;
    final dashboardPortEqual = a.dashboardPort == b.dashboardPort;
    final dashboardProxiedEqual = a.dashboardProxied == b.dashboardProxied;
    final desktopUrlEqual = a.desktopGatewayUrl == b.desktopGatewayUrl;
    final dashboardUsernameEqual = a.dashboardUsername == b.dashboardUsername;
    final dashboardPasswordEqual = a.dashboardPassword == b.dashboardPassword;
    final apiKeyEqual = a.apiKey == b.apiKey;
    final deploymentTokenEqual = a.deploymentToken == b.deploymentToken;
    final clientCertificateEqual = a.clientCertificate == b.clientCertificate;
    return _gtaBool(
      () => rust_gta.gtaSameServerAccess(
        idEqual: idEqual,
        singleLoginEqual: singleLoginEqual,
        hostEqual: hostEqual,
        portEqual: portEqual,
        httpsEqual: httpsEqual,
        gatewayPrefixEqual: gatewayPrefixEqual,
        dashboardPrefixEqual: dashboardPrefixEqual,
        dashboardPortEqual: dashboardPortEqual,
        dashboardProxiedEqual: dashboardProxiedEqual,
        desktopUrlEqual: desktopUrlEqual,
        dashboardUsernameEqual: dashboardUsernameEqual,
        dashboardPasswordEqual: dashboardPasswordEqual,
        apiKeyEqual: apiKeyEqual,
        deploymentTokenEqual: deploymentTokenEqual,
        clientCertificateEqual: clientCertificateEqual,
      ),
    );
  }

  bool _background = false;
  bool _backgroundWorkEnabled = true;
  final Map<Object, void Function()> _activityListeners = {};
  final Set<GatewayTurnApplicationSession> _forwardedSessions = {};
  final Set<Object> _legacyTurns = {};
  bool _closed = false;
  ConversationNotificationTarget? Function(SavedConnection, String)?
  conversationTarget;

  GatewayTurnApplicationController({
    GatewayTurnApplicationSessionFactory? sessionFactory,
    GatewayTurnJournalFactory? journalFactory,
    OperationalActivityStore? activityStore,
  }) : _activityStore = activityStore ?? OperationalActivityStore(),
       _sessionFactory =
           sessionFactory ??
           ((connection) => _CoordinatorGatewayTurnApplicationSession(
             DesktopGatewayClient.fromConnection(connection),
             journal: journalFactory?.call(),
           ));

  GatewayTurnApplicationSession sessionFor(SavedConnection connection) {
    if (!_gtaBool(() => rust_gta.gtaRequireOpen(closed: _closed))) {
      throw StateError('Gateway turn application owner is closed.');
    }
    final key = _connectionScopeKey(connection);
    final hasMutation = _sessionMutations.containsKey(key);
    final mutationCurrent =
        hasMutation &&
        ConnectionMutationBarrier.isCurrent(
          connection.id,
          _sessionMutations[key],
        );
    if (_gtaBool(
      () => rust_gta.gtaMutationStale(
        hasMutation: hasMutation,
        isCurrent: mutationCurrent,
      ),
    )) {
      // Fence: evaluate hasPrevious before removing the previous session.
      final previous = _sessions[key];
      final hasPrevious = _gtaBool(
        () => rust_gta.gtaHasPrevious(hasPrevious: previous != null),
      );
      _sessions.remove(key);
      if (hasPrevious) {
        _forwardedSessions.remove(previous);
        unawaited(previous!.close());
      }
    }
    // Fence: evaluate forwarding plans before registering/creating the
    // session, so a plan throw cannot strand a session without forwarding.
    final existing = _sessions[key];
    final forward =
        _gtaBool(
          () => rust_gta.gtaForwardActivity(
            listenerCount: _activityListeners.length,
          ),
        ) &&
        !_gtaBool(
          () => rust_gta.gtaAlreadyForwarded(
            forwarded:
                existing != null && _forwardedSessions.contains(existing),
          ),
        );
    _sessionMutations[key] = ConnectionMutationBarrier.capture(connection.id);
    final session = _sessions.putIfAbsent(
      key,
      () => _sessionFactory(connection),
    );
    if (forward) {
      session.addTurnActivityListener(_notifyActivityListeners);
      _forwardedSessions.add(session);
    }
    return session;
  }

  ChatPresentationRegistry presentationFor(SavedConnection connection) {
    if (!_gtaBool(() => rust_gta.gtaRequireOpen(closed: _closed))) {
      throw StateError('Gateway turn application owner is closed.');
    }
    final key = _connectionScopeKey(connection);
    final slot = _profileSlotKey(connection);
    _pruneSiblingProfileScopes(connection, slot, key);
    _presentationScopeBySlot[slot] = key;
    return _presentations.putIfAbsent(
      key,
      () => ChatPresentationRegistry.forConnection(connection),
    );
  }

  /// Stock and recovery-v2 lifetimes are separate; existing v2 callers keep
  /// their contract while normal chats retain their socket above Navigator.
  NormalGatewayApplicationSession normalSessionFor(
    SavedConnection connection, {
    NormalGatewayPromptSubmit? submit,
    NormalGatewaySteer? steer,
    NormalGatewayResume? resume,
    NormalGatewayHistory? history,
    TurnNotificationService? notifications,
  }) {
    if (!_gtaBool(() => rust_gta.gtaRequireOpen(closed: _closed))) {
      throw StateError('Gateway turn application owner is closed.');
    }
    final key = _connectionScopeKey(connection);
    final slot = _profileSlotKey(connection);
    final old = _normalScopeBySlot[slot];
    final scopeDiffers = old != null && old != key;
    final lostCurrentAccount =
        old != null && _normalSessions[old]?.hasCurrentAccount == false;
    if (_gtaBool(
      () => rust_gta.gtaReplaceOldScope(
        hasOld: old != null,
        scopeDiffers: scopeDiffers,
        lostCurrentAccount: lostCurrentAccount,
      ),
    )) {
      // Fence: evaluate hasPrevious before removing the previous session.
      final previous = _normalSessions[old];
      final hasPrevious = _gtaBool(
        () => rust_gta.gtaHasPrevious(hasPrevious: previous != null),
      );
      _normalSessions.remove(old);
      if (hasPrevious) {
        unawaited(previous!.close());
      }
      _notifyActivityListeners();
    }
    _pruneSiblingProfileScopes(connection, slot, key);
    _normalScopeBySlot[slot] = key;
    return _normalSessions.putIfAbsent(key, () {
      final session = submit == null
          ? NormalGatewayApplicationSession.fromConnection(
              connection,
              scope: key,
              presentation: presentationFor(connection),
              activityStore: _activityStore,
              onActivityChanged: _notifyActivityListeners,
              conversationFor: (id) => conversationTarget?.call(connection, id),
            )
          : NormalGatewayApplicationSession(
              connection: connection,
              scope: key,
              presentation: presentationFor(connection),
              activityStore: _activityStore,
              submit: submit,
              steer: steer,
              resume:
                  resume ??
                  ({required localSessionId, required storedSessionId}) async {
                    throw StateError('Test gateway is disconnected.');
                  },
              history: history ?? (id) async => [],
              notifications: notifications,
              onActivityChanged: _notifyActivityListeners,
            );
      session.setLifecycle(
        background: _background,
        backgroundWorkEnabled: _backgroundWorkEnabled,
      );
      return session;
    });
  }

  Iterable<NormalGatewayChatActivity> get activeChatActivities =>
      _normalSessions.values.expand((session) => session.activeChatActivities);

  /// Uses exactly the owner's credential-inclusive configuration scope, but
  /// does not create sockets, recovery coordinators or normal chat owners.
  Future<List<OperationalActivityRecord>> readActivityRecords(
    SavedConnection connection, {
    Map<String, String> sessionRoots = const {},
  }) => _activityStore.load(
    _connectionScopeKey(connection),
    sessionRoots: sessionRoots,
  );

  void setLifecycle({required bool background, bool? backgroundWorkEnabled}) {
    // Fence: evaluate the plan before mutating any lifecycle state.
    final applyBackgroundWork = _gtaBool(
      () => rust_gta.gtaApplyBackgroundWork(
        provided: backgroundWorkEnabled != null,
      ),
    );
    _background = background;
    if (applyBackgroundWork) {
      _backgroundWorkEnabled = backgroundWorkEnabled!;
    }
    for (final session in _normalSessions.values) {
      session.setLifecycle(
        background: background,
        backgroundWorkEnabled: _backgroundWorkEnabled,
      );
    }
  }

  void revokeConnection(String connectionId) {
    // Fence: evaluate every match + the notify plan before mutating.
    final presentationRemovals = <String>[
      for (final slot in _presentationScopeBySlot.keys)
        if (_slotMatchesConnection(slot, connectionId)) slot,
    ];
    final normalRemovals = <String>[
      for (final slot in _normalScopeBySlot.keys)
        if (_slotMatchesConnection(slot, connectionId)) slot,
    ];
    final removedSession = normalRemovals.any(
      (slot) => _normalSessions.containsKey(_normalScopeBySlot[slot]),
    );
    final notifyRemoved = _gtaBool(
      () => rust_gta.gtaNotifyRemoved(removedSession: removedSession),
    );
    for (final slot in presentationRemovals) {
      _presentations.remove(_presentationScopeBySlot.remove(slot))?.close();
    }
    for (final slot in normalRemovals) {
      final scope = _normalScopeBySlot.remove(slot);
      final session = _normalSessions.remove(scope);
      if (session != null) {
        unawaited(session.close());
      }
    }
    if (notifyRemoved) {
      _notifyActivityListeners();
    }
  }

  void retainConnections(Set<String> connectionIds) {
    bool retained(String slot) {
      final matchesAny = connectionIds.any(
        (id) => _slotMatchesConnection(slot, id),
      );
      return _gtaBool(() => rust_gta.gtaSlotRetained(matchesAny: matchesAny));
    }

    // Fence: evaluate every retain decision + the notify plan first.
    final presentationRemovals = <String>[
      for (final slot in _presentationScopeBySlot.keys)
        if (!retained(slot)) slot,
    ];
    final normalRemovals = <String>[
      for (final slot in _normalScopeBySlot.keys)
        if (!retained(slot)) slot,
    ];
    final removedSession = normalRemovals.any(
      (slot) => _normalSessions.containsKey(_normalScopeBySlot[slot]),
    );
    final notifyRemoved = _gtaBool(
      () => rust_gta.gtaNotifyRemoved(removedSession: removedSession),
    );
    for (final slot in presentationRemovals) {
      _presentations.remove(_presentationScopeBySlot.remove(slot))?.close();
    }
    for (final slot in normalRemovals) {
      final scope = _normalScopeBySlot.remove(slot);
      final session = _normalSessions.remove(scope);
      if (session != null) {
        unawaited(session.close());
      }
    }
    if (notifyRemoved) {
      _notifyActivityListeners();
    }
  }

  /// True while any retained session has an unresolved turn OR a legacy
  /// (stock-gateway) send is in flight. The app-root keep-alive policy
  /// uses this to bound the foreground service to user-visible work
  /// instead of merely-live sockets.
  bool get hasActiveTurn {
    final recoveryActive = _sessions.values.any((s) => s.hasActiveTurn);
    final normalActive = _normalSessions.values.any((s) => s.hasActiveTurn);
    return _gtaBool(
      () => rust_gta.gtaHasActiveTurn(
        legacyCount: _legacyTurns.length,
        recoveryActive: recoveryActive,
        normalActive: normalActive,
      ),
    );
  }

  /// Registers a legacy (stock-gateway) send as an app-wide active turn.
  /// Stock gateways — and every stored chat on any gateway — submit
  /// through `_sendDesktopGatewayMessage` and never enter the recovery-v2
  /// coordinator, so without this slot the keep-alive would be a no-op on
  /// exactly the transport the app ships against. Returns an opaque token
  /// for [endLegacyTurn]; after [close] it returns an inert token.
  Object beginLegacyTurn() {
    final token = Object();
    if (!_gtaBool(() => rust_gta.gtaBeginLegacy(closed: _closed))) {
      return token;
    }
    _legacyTurns.add(token);
    _notifyActivityListeners();
    return token;
  }

  /// Releases a token from [beginLegacyTurn]. Unknown tokens and tokens
  /// ended twice are no-ops — a settle racing app shutdown must never
  /// throw from a `finally`.
  void endLegacyTurn(Object token) {
    // Plain fence: settle cleanup must never throw from a finally, so a
    // plan failure falls back to the plain removed decision, token still
    // released and listeners still notified.
    var notify = _legacyTurns.contains(token);
    try {
      notify = _gtaBool(() => rust_gta.gtaEndLegacyNotify(removed: notify));
    } on _GtaPlanError {
      // keep the plain decision
    }
    _legacyTurns.remove(token);
    if (!notify) return;
    _notifyActivityListeners();
  }

  /// Registers an app-level observer notified when [hasActiveTurn] may have
  /// changed, across every session — including sessions created later.
  Object addTurnActivityListener(void Function() listener) {
    if (!_gtaBool(() => rust_gta.gtaRequireOpen(closed: _closed))) {
      throw StateError('Gateway turn application owner is closed.');
    }
    final token = Object();
    _activityListeners[token] = listener;
    try {
      for (final session in _sessions.values) {
        _forwardActivityFrom(session);
      }
    } on _GtaPlanError {
      // Fence: do not leave a half-registered listener behind.
      _activityListeners.remove(token);
      rethrow;
    }
    return token;
  }

  void removeTurnActivityListener(Object token) {
    _activityListeners.remove(token);
  }

  /// Each session gets exactly one forwarding registration, ever; the
  /// session set makes repeat calls idempotent. The forwarder outlives
  /// app-level listener removal by design — it fires into an empty
  /// listener map, which is cheap — so re-adding a listener never
  /// double-registers a session.
  void _forwardActivityFrom(GatewayTurnApplicationSession session) {
    if (_gtaBool(
      () => rust_gta.gtaAlreadyForwarded(
        forwarded: _forwardedSessions.contains(session),
      ),
    )) {
      return;
    }
    session.addTurnActivityListener(_notifyActivityListeners);
    _forwardedSessions.add(session);
  }

  void _notifyActivityListeners() {
    for (final listener in _activityListeners.values.toList(growable: false)) {
      listener();
    }
  }

  int get retainedSessionCount => _sessions.length;

  Future<void> close() async {
    if (_gtaBool(() => rust_gta.gtaCloseNoop(closed: _closed))) {
      return;
    }
    // Fence: evaluate every plan before mutating, so a plan throw cannot
    // strand live sessions behind a closed flag.
    final hadTrackedTurns = hasActiveTurn;
    final closeNotify = _gtaBool(
      () => rust_gta.gtaCloseNotify(hadTrackedTurns: hadTrackedTurns),
    );
    _closed = true;
    for (final presentation in _presentations.values) {
      presentation.close();
    }
    _presentations.clear();
    _presentationScopeBySlot.clear();
    final sessions = _sessions.values.toList(growable: false);
    final normalSessions = _normalSessions.values.toList(growable: false);
    _normalSessions.clear();
    _normalScopeBySlot.clear();
    _legacyTurns.clear();
    _sessions.clear();
    _sessionMutations.clear();
    // Listeners must observe the true→false flip even when both a legacy
    // send and a retained recovery session were active at shutdown.
    if (closeNotify) {
      _notifyActivityListeners();
    }
    Object? firstError;
    StackTrace? firstStack;
    for (final session in normalSessions) {
      await session.close();
    }
    for (final session in sessions) {
      try {
        await session.close();
      } catch (error, stack) {
        // Plain fence: a plan throw here must not mask the close error or
        // stop closing the remaining sessions.
        var keepFirst = firstError == null;
        try {
          keepFirst = _gtaBool(
            () => rust_gta.gtaKeepFirstError(hasFirst: firstError != null),
          );
        } on _GtaPlanError {
          // keep the plain decision
        }
        if (keepFirst) {
          firstError = error;
          firstStack = stack;
        }
      }
    }
    // Plain fence: the first close error wins over a plan throw.
    var hasFirst = firstError != null;
    try {
      hasFirst = _gtaBool(
        () => rust_gta.gtaHasPrevious(hasPrevious: firstError != null),
      );
    } on _GtaPlanError {
      // keep the plain decision
    }
    if (hasFirst) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
  }
}

class _CoordinatorGatewayTurnApplicationSession
    implements
        GatewayTurnApplicationSession,
        GuardedGatewayTurnSubmission,
        GatewaySetupBeatResponder {
  final DesktopGatewayClient _client;
  final Map<String, _ApplicationAsyncEventRegistration> _asyncEventListeners =
      {};
  late final GatewayTurnCoordinatorRegistry _registry;
  bool _closed = false;

  _CoordinatorGatewayTurnApplicationSession(
    this._client, {
    GatewayTurnJournal? journal,
  }) {
    _registry = _client.enableTurnRecoveryCoordinator(journal: journal);
  }

  void _syncAsyncEventDispatcher() {
    if (_gtaBool(
      () => rust_gta.gtaDispatcherClear(
        listenerCount: _asyncEventListeners.length,
      ),
    )) {
      _client.setAsyncEventListener(null);
      return;
    }
    _client.setAsyncEventListener((localSessionId, event) {
      _asyncEventListeners[localSessionId]?.listener.call(
        localSessionId,
        event,
      );
    }, acceptsSession: _asyncEventListeners.containsKey);
  }

  void _requireOpen() {
    if (!_gtaBool(() => rust_gta.gtaRequireOpen(closed: _closed))) {
      throw StateError('Gateway turn application session is closed.');
    }
  }

  @override
  Object setAsyncEventListener(
    String localSessionId,
    DesktopAsyncEventCallback listener,
  ) {
    _requireOpen();
    final token = Object();
    final previous = _asyncEventListeners[localSessionId];
    _asyncEventListeners[localSessionId] = _ApplicationAsyncEventRegistration(
      token,
      listener,
    );
    try {
      _syncAsyncEventDispatcher();
    } on _GtaPlanError {
      // Fence: restore the previous registration, dispatcher untouched.
      if (previous == null) {
        _asyncEventListeners.remove(localSessionId);
      } else {
        _asyncEventListeners[localSessionId] = previous;
      }
      rethrow;
    }
    _client.replayServerRequestsForSession(localSessionId);
    return token;
  }

  @override
  void removeAsyncEventListener(String localSessionId, Object registration) {
    // close() synchronously clears this owner's registrations/dispatcher.
    // A retained route may detach later, including during registry shutdown.
    // Cleanup is not admission and must not touch a replacement's requests.
    if (_gtaBoolPlain(
      () => rust_gta.gtaRemoveIgnoredClosed(closed: _closed),
      _closed,
    )) {
      return;
    }
    final current = _asyncEventListeners[localSessionId];
    final hasCurrent = current != null;
    final identicalToken =
        current != null && identical(current.token, registration);
    if (!_gtaBoolPlain(
      () => rust_gta.gtaRemoveAsyncApplies(
        hasCurrent: hasCurrent,
        identicalToken: identicalToken,
      ),
      hasCurrent && identicalToken,
    )) {
      return;
    }
    _asyncEventListeners.remove(localSessionId);
    _client.rejectServerRequestsForSession(localSessionId);
    try {
      _syncAsyncEventDispatcher();
    } on _GtaPlanError {
      // Plain fence: the dispatcher closure reads the listener map at
      // event time, so the removed listener is already unreachable and
      // other sessions keep routing. Cleanup detach must not throw.
    }
  }

  @override
  Object setTurnSettledListener(
    String localSessionId,
    GatewayTurnSettledCallback listener,
  ) {
    _requireOpen();
    return _registry.setTurnSettledListener(localSessionId, listener);
  }

  @override
  bool get hasActiveTurn => _registry.hasActiveTurn;

  @override
  Object addTurnActivityListener(void Function() listener) {
    _requireOpen();
    return _registry.addTurnActivityListener(listener);
  }

  @override
  void removeTurnActivityListener(Object token) {
    _registry.removeTurnActivityListener(token);
  }

  @override
  void removeTurnSettledListener(String localSessionId, Object registration) {
    if (_gtaBoolPlain(
      () => rust_gta.gtaRemoveIgnoredClosed(closed: _closed),
      _closed,
    )) {
      return;
    }
    _registry.removeTurnSettledListener(localSessionId, registration);
  }

  @override
  bool ownsApprovalRequest({
    required String sessionId,
    required String requestId,
  }) {
    _requireOpen();
    return _client.ownsApprovalRequest(sessionId, requestId: requestId);
  }

  @override
  Future<bool> tryRespondToApproval({
    required String sessionId,
    required String choice,
    String? requestId,
  }) async {
    _requireOpen();
    final hasRequestId = requestId != null;
    final ownsRequest =
        requestId != null && _client.ownsServerRequest(requestId, 'approval');
    if (!_gtaBool(
      () => rust_gta.gtaApprovalProceeds(
        hasRequestId: hasRequestId,
        ownsRequest: ownsRequest,
      ),
    )) {
      return false;
    }
    await _client.respondToApproval(
      sessionId: sessionId,
      choice: choice,
      serverRequestId: requestId!,
    );
    return true;
  }

  @override
  Future<bool> tryRespondToClarify({
    required String requestId,
    required String answer,
    String? questionId,
  }) async {
    _requireOpen();
    final ownsRequest = _client.ownsServerRequest(requestId, 'clarify');
    if (!_gtaBool(() => rust_gta.gtaOwnedProceeds(ownsRequest: ownsRequest))) {
      return false;
    }
    await _client.respondToClarify(
      requestId: requestId,
      answer: answer,
      questionId: questionId,
    );
    return true;
  }

  @override
  Future<bool> tryRespondToConnection({
    required String sessionId,
    required String opId,
    required Map<String, dynamic> result,
  }) async {
    if (_gtaBool(() => rust_gta.gtaRespondRefusedClosed(closed: _closed))) {
      return false;
    }
    return _client.respondToConnection(
      sessionId: sessionId,
      opId: opId,
      result: result,
    );
  }

  @override
  bool tryRespondToSetupBeat({
    required String sessionId,
    required String requestId,
    required Map<String, dynamic> result,
  }) {
    if (_gtaBool(() => rust_gta.gtaRespondRefusedClosed(closed: _closed))) {
      return false;
    }
    return _client.respondToSetupBeat(
      sessionId: sessionId,
      requestId: requestId,
      result: result,
    );
  }

  @override
  bool holdsSetupBeat({required String sessionId, required String requestId}) {
    final clientHolds =
        !_closed &&
        _client.holdsSetupBeat(sessionId: sessionId, requestId: requestId);
    return _gtaBool(
      () =>
          rust_gta.gtaHoldsSetupBeat(closed: _closed, clientHolds: clientHolds),
    );
  }

  @override
  Future<bool> tryRespondToSudo({
    required String requestId,
    required String password,
  }) async {
    _requireOpen();
    final ownsRequest = _client.ownsServerRequest(requestId, 'sudo');
    if (!_gtaBool(() => rust_gta.gtaOwnedProceeds(ownsRequest: ownsRequest))) {
      return false;
    }
    await _client.respondToSudo(requestId: requestId, password: password);
    return true;
  }

  @override
  Future<bool> tryRespondToSecret({
    required String requestId,
    required String value,
  }) async {
    _requireOpen();
    final ownsRequest = _client.ownsServerRequest(requestId, 'secret');
    if (!_gtaBool(() => rust_gta.gtaOwnedProceeds(ownsRequest: ownsRequest))) {
      return false;
    }
    await _client.respondToSecret(requestId: requestId, value: value);
    return true;
  }

  @override
  Future<GatewayTurnAttachmentReceipt> stageAttachment({
    required String localSessionId,
    required String clientAttachmentId,
    required String name,
    required String dataUrl,
    required int byteLength,
    required String mediaType,
    required GatewayTurnAttachmentKind kind,
  }) {
    _requireOpen();
    return _registry.stageAttachment(
      localSessionId: localSessionId,
      clientAttachmentId: clientAttachmentId,
      name: name,
      dataUrl: dataUrl,
      byteLength: byteLength,
      mediaType: mediaType,
      kind: kind,
    );
  }

  @override
  Future<void> detachAttachments({
    required String localSessionId,
    required Iterable<GatewayTurnAttachmentReceipt> attachments,
  }) {
    _requireOpen();
    return _registry.detachAttachments(
      localSessionId: localSessionId,
      attachments: attachments,
    );
  }

  @override
  Future<GatewayTurnRecoveryState> submit({
    required String localSessionId,
    required String text,
    List<GatewayTurnAttachmentReceipt> attachments = const [],
    GatewayTurnStateCallback? onState,
  }) {
    _requireOpen();
    return _registry.submit(
      localSessionId: localSessionId,
      text: text,
      attachments: attachments,
      onState: onState,
    );
  }

  @override
  Future<GatewayTurnRecoveryState> submitGuarded({
    required String localSessionId,
    required String text,
    required bool Function() maySubmit,
    GatewayTurnStateCallback? onState,
  }) {
    _requireOpen();
    return _registry.submit(
      localSessionId: localSessionId,
      text: text,
      maySubmit: maySubmit,
      onState: onState,
    );
  }

  @override
  Future<List<GatewayTurnRecoveryState>> recoverPending(
    String localSessionId, {
    GatewayTurnStateCallback? onState,
  }) {
    _requireOpen();
    return _registry.recoverPending(localSessionId, onState: onState);
  }

  @override
  Future<GatewayTurnRecoveryState> interrupt({
    required String localSessionId,
    required String clientTurnId,
  }) {
    _requireOpen();
    return _registry.interrupt(
      localSessionId: localSessionId,
      clientTurnId: clientTurnId,
    );
  }

  @override
  Future<void> close() async {
    if (_gtaBool(() => rust_gta.gtaCloseNoop(closed: _closed))) {
      return;
    }
    _closed = true;
    _asyncEventListeners.clear();
    _client.setAsyncEventListener(null);
    try {
      await _registry.closeAll();
    } finally {
      _client.close();
    }
  }

  @override
  Object setSessionBoundListener(
    String localSessionId,
    GatewayTurnSessionBoundCallback listener,
  ) {
    _requireOpen();
    return _registry.setSessionBoundListener(localSessionId, listener);
  }

  @override
  void removeSessionBoundListener(String localSessionId, Object registration) {
    if (_gtaBoolPlain(
      () => rust_gta.gtaRemoveIgnoredClosed(closed: _closed),
      _closed,
    )) {
      return;
    }
    _registry.removeSessionBoundListener(localSessionId, registration);
  }
}

class _ApplicationAsyncEventRegistration {
  final Object token;
  final DesktopAsyncEventCallback listener;

  const _ApplicationAsyncEventRegistration(this.token, this.listener);
}

String _connectionScopeKey(SavedConnection connection) {
  final certificate = connection.clientCertificate;
  final hasCertificate = certificate != null;
  final hasDeploymentToken = connection.deploymentToken != null;
  final headersEmpty = connection.customHeaders.isEmpty;
  final legacyDigest = _gtaBool(
    () => rust_gta.gtaLegacyDigest(
      hasCertificate: hasCertificate,
      hasDeploymentToken: hasDeploymentToken,
      headersEmpty: headersEmpty,
    ),
  );
  final includeTokenHeaders = _gtaBool(
    () => rust_gta.gtaDigestIncludesTokenHeaders(
      hasDeploymentToken: hasDeploymentToken,
      headersNotEmpty: !headersEmpty,
    ),
  );
  final includeCertificate = _gtaBool(
    () => rust_gta.gtaScopeIncludesCertificate(hasCertificate: hasCertificate),
  );
  final credentialDigest = sha256
      .convert(
        utf8.encode(
          // Preserve existing non-mTLS receipt namespaces across this upgrade.
          legacyDigest
              ? '${connection.apiKey}\u0000${connection.dashboardPassword ?? ''}'
              : jsonEncode([
                  connection.apiKey,
                  connection.dashboardPassword,
                  certificate?.privateKeyPassword,
                  if (includeTokenHeaders) ...[
                    connection.deploymentToken,
                    {
                      for (final k
                          in connection.customHeaders.keys.toList()..sort())
                        k: connection.customHeaders[k],
                    },
                  ],
                ]),
        ),
      )
      .toString();
  return sha256
      .convert(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'id': connection.id,
            'host': connection.host,
            'port': connection.port,
            'https': connection.useHttps,
            'gateway_prefix': connection.gatewayPrefix,
            'profile': connection.gatewayProfile,
            'desktop_gateway_url': connection.desktopGatewayUrl,
            'dashboard_username': connection.dashboardUsername,
            'dashboard_prefix': connection.dashboardPrefix,
            'dashboard_port': connection.dashboardPort,
            'dashboard_proxied': connection.dashboardProxied,
            if (includeCertificate) 'client_certificate': certificate!.toJson(),
            'credential_digest': credentialDigest,
          }),
        ),
      )
      .toString();
}
