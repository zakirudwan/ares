import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';
import '../models/chat_message_time.dart';

import '../models/chat_timeline.dart';
import '../models/received_scope_outcome.dart';
import '../models/gateway_activity.dart';
import '../models/gateway_insight.dart';
import '../models/normal_gateway_persisted_turn.dart';
import '../models/slash_command.dart';
import '../l10n/service_strings.dart';
import '../utils/chat_conversation_projection.dart';
import '../utils/android_prompt_context.dart';
import '../utils/generated_media.dart';
import '../utils/message_content.dart';
import 'connection_manager.dart';
import 'composer_draft_store.dart';
import 'chat_history_window.dart';
import 'chat_kanban_dock.dart';
import 'chat_presentation_state.dart';
import 'desktop_gateway_client.dart';
import 'normal_gateway_pending_store.dart';
import 'prepared_image_store.dart';
import 'operational_activity_store.dart';
import 'notification_prefs.dart';
import 'turn_notification_service.dart';
import 'completion_cue_player.dart';
import 'notification_approval_authority.dart';
import 'server_profile_switcher.dart';
import 'connection_mutation_barrier.dart';
import '../../src/rust/api/session.dart' as rust_session;
import '../../src/rust/api/normal_gateway.dart' as rust_ng;
import '../../src/rust/frb_generated.dart' show RustLib;
import 'ws_client.dart';
import 'system_sleep_gate.dart';

bool _rustSessionInitStarted = false;

void _noteRustSessionFailure() {
  if (!_rustSessionInitStarted) {
    _rustSessionInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _ng2NativeFailed = false;
void _ng2NoteFailure(Object error) {
  if (_ng2NativeFailed) return;
  _ng2NativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _ng2NativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _ng2NativeFailed = false;
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _ng2Plan(Object Function() call, int Function() fallback, int max) {
  if (_ng2NativeFailed) return fallback();
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    return code >= 0 && code <= max ? code : fallback();
  } catch (e) {
    _ng2NoteFailure(e);
    return fallback();
  }
}

/// Normal gateway decisions live in Rust (`rust/src/api/normal_gateway.rs`);
/// any native failure falls back to the Dart original. The fallback is
/// lazy so it never runs when Rust answers, and it is the original
/// expression, never this wrapper.
bool _ngBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustSessionFailure();
    return fallback();
  }
}

int _ngCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustSessionFailure();
    return fallback();
  }
}

typedef NormalGatewayPromptSubmit =
    Future<void> Function({
      required String sessionId,
      required String text,
      required StreamCallback onEvent,
      required void Function() onSent,
    });
typedef NormalGatewayResume =
    Future<ResumedGatewaySession> Function({
      required String localSessionId,
      required String storedSessionId,
    });
typedef NormalGatewayHistory =
    Future<List<Map<String, dynamic>>> Function(String id);
typedef NormalGatewaySteer =
    Future<bool> Function({required String sessionId, required String text});

enum NormalGatewayTurnPhase {
  idle,
  preparing,
  submitting,
  running,
  reconciling,
  reconciledUnknown,
  completed,
  failed,
}

/// Plain metadata consumed by the application root, never a widget or callback.
class NormalGatewayChatActivity {
  final String connectionId;
  final String localSessionId;
  final String? storedSessionId;
  final String title;
  final String turnId;
  final String status;
  const NormalGatewayChatActivity({
    required this.connectionId,
    required this.localSessionId,
    required this.storedSessionId,
    required this.title,
    required this.turnId,
    required this.status,
  });
}

/// Exact admitted operation outcome and live public final, never a history row.
class NormalGatewayTurnTerminal {
  const NormalGatewayTurnTerminal({
    required this.turnId,
    required this.completed,
    required this.publicFinalText,
  });
  final String turnId;
  final bool? completed;
  final String? publicFinalText;
}

/// A gateway failure frame kept for the chat's failure card.
typedef NormalGatewayFailureFrame = ({
  int serial,
  bool detached,
  Map<String, dynamic> data,
});

/// Durable history and transient presentation are deliberately separate. Never
/// write displayRows into the history window: they have no durable row identity.
class NormalGatewayChatSnapshot {
  final String? turnId;
  final NormalGatewayTurnTerminal? terminal;
  final String? storedSessionId;
  final NormalGatewayTurnPhase phase;
  final bool wireEmitted;
  final bool steering;
  final int? rowFloor;
  final List<Map<String, dynamic>> displayRows;
  final List<Map<String, dynamic>> historyRows;

  /// Bounded raw canonical context for presentation, including receipt handoffs.
  /// Never latest/admission authority, receipt confirmation, or a paging cursor.
  final List<Map<String, dynamic>> historyPresentationRows;

  final List<GatewayToolActivity> tools;
  final List<GatewaySubagentActivity> subagents;
  final List<StreamEvent> pendingInput;
  final List<StreamEvent> inputUpdates;
  final List<StreamEvent> auxiliaryEvents;
  final GatewayTurnStatus? status;
  final String? error;

  /// Presentation revocation precedes durable permission to release admission.
  final String? responseFailure;
  final String? rejectedDraft;
  final DesktopConnectionState connectionState;
  final ChatTimeline timeline;
  final List<ReceivedScopeOutcome> receivedOutcomes;

  /// The gateway's last `error`/`turn.error` frame for this chat (message and
  /// failure surface), for the failure card. [serial] tells frames apart;
  /// [detached] is a frame that arrived with no turn active here (a turn
  /// that settled on the server after this client let go of it). Cleared
  /// when the next turn starts.
  final NormalGatewayFailureFrame? failureFrame;
  const NormalGatewayChatSnapshot({
    required this.turnId,
    this.terminal,
    required this.storedSessionId,
    required this.phase,
    required this.wireEmitted,
    this.steering = false,
    required this.rowFloor,
    required this.displayRows,
    required this.historyRows,
    this.historyPresentationRows = const [],
    required this.tools,
    required this.subagents,
    required this.pendingInput,
    required this.inputUpdates,
    required this.auxiliaryEvents,
    required this.status,
    required this.error,
    this.responseFailure,
    required this.rejectedDraft,
    required this.connectionState,
    this.timeline = const ChatTimeline(),
    this.receivedOutcomes = const [],
    this.failureFrame,
  });
  bool get hasActiveTurn => _ngBool(
    () => rust_ng.ngActiveTurn(phase: phase.index),
    () => const {
      NormalGatewayTurnPhase.preparing,
      NormalGatewayTurnPhase.submitting,
      NormalGatewayTurnPhase.running,
      NormalGatewayTurnPhase.reconciling,
    }.contains(phase),
  );
  bool get reconciling => _ngBool(
    () => rust_ng.ngReconciling(phase: phase.index),
    () => phase == NormalGatewayTurnPhase.reconciling,
  );
}

/// One stock client and independent history client per configuration scope.
/// Routes only subscribe; this object owns ingress, recovery and notifications.
class NormalGatewayApplicationSession {
  static const activityHeartbeatInterval = Duration(seconds: 30);
  static const activityRetryInterval = Duration(seconds: 30);
  final SavedConnection connection;
  final Map<String, String> _approvalOrigin;
  final Object? _accountMutation;
  final String scope;
  final DesktopGatewayClient? client;
  final ApiClient? _historyClient;
  final NormalGatewayPendingStore pendingStore;
  final OperationalActivityStore activityStore;
  final int Function() _activityNowEpochMs;
  final NormalGatewayPromptSubmit _submit;
  final NormalGatewaySteer? _steer;
  final bool _usesClientSubmit;
  final NormalGatewayResume _resume;
  final NormalGatewayHistory _history;
  final TurnNotificationService notifications;
  ConversationNotificationTarget? Function(String)? conversationFor;
  final void Function()? onActivityChanged;
  final ChatPresentationRegistry? presentation;
  final Map<String, NormalGatewayChatOwner> _aliases = {};
  final Map<String, NormalGatewayPendingMarker> _retiringMarkers = {};
  Timer? _retirementTimer;
  bool _retiring = false;
  int _retirementRetry = 0;
  late final Future<void> ready;
  bool _initialized = false;
  int _historyObservation = 0;
  int _childObservation = 0;
  int _presentationObservation = 0;
  bool _closed = false;
  bool _background = false;
  bool _backgroundWorkEnabled = true;
  Future<void>? _activityWrite;
  final Map<String, _PendingActivityWrite> _pendingActivity = {};
  DesktopConnectionState _connectionState = DesktopConnectionState.disconnected;

  NormalGatewayApplicationSession({
    required this.connection,
    required this.scope,
    DesktopGatewayClient? client,
    ApiClient? historyClient,
    NormalGatewayPendingStore? pendingStore,
    OperationalActivityStore? activityStore,
    int Function()? activityNowEpochMs,
    NormalGatewayPromptSubmit? submit,
    NormalGatewaySteer? steer,
    NormalGatewayResume? resume,
    NormalGatewayHistory? history,
    TurnNotificationService? notifications,
    this.onActivityChanged,
    this.presentation,
  }) : client = client,
       _approvalOrigin = NotificationApprovalAuthority.origin(connection),
       _accountMutation = ConnectionMutationBarrier.capture(connection.id),
       _historyClient = historyClient,
       pendingStore = pendingStore ?? NormalGatewayPendingStore(),
       activityStore = activityStore ?? OperationalActivityStore(),
       _activityNowEpochMs =
           activityNowEpochMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       notifications = notifications ?? TurnNotificationService.shared,
       _submit = submit ?? client!.submitPrompt,
       _steer = steer ?? client?.steerPrompt,
       _usesClientSubmit = submit == null,
       _resume = resume ?? client!.resumeSubmittedSession,
       _history =
           history ??
           ((id) => historyClient!.getMessages(id, limit: 50, latest: true)) {
    client?.setSessionBoundListener(
      (local, stored) {
        final owner = _aliases[local];
        if (owner != null) _bind(owner, stored);
      },
      onCreated: (local, stored) {
        final owner = _aliases[local];
        if (!_closed && owner != null && !owner.wireEmitted) {
          owner._createdEmptySessionId = stored;
        }
      },
    );
    client?.setSessionEventListener(receiveEvent);
    client?.setAsyncEventListener((local, event) {
      // Raw stream frames have a separate, single ingress. This path carries
      // only socket-owned requests (including transformed identities). Resume
      // state is reduced after its await/generation check, never via a stale
      // synthetic terminal side-channel.
      if (_interactive(event.type)) {
        receiveEvent(local, event);
      }
    }, acceptsSession: _aliases.containsKey);
    client?.setConnectionListener(connectionChanged);
    SystemSleepGate.instance.addListener(_onSystemSleep);
    ready = _restore();
    ready.ignore();
    unawaited(this.notifications.ensureInitialized());
  }

  factory NormalGatewayApplicationSession.fromConnection(
    SavedConnection connection, {
    required String scope,
    ChatPresentationRegistry? presentation,
    OperationalActivityStore? activityStore,
    void Function()? onActivityChanged,
    ConversationNotificationTarget? Function(String)? conversationFor,
  }) {
    return NormalGatewayApplicationSession(
      connection: connection,
      scope: scope,
      presentation: presentation,
      activityStore: activityStore,
      client: DesktopGatewayClient.fromConnection(connection),
      historyClient: ApiClient.forConnection(connection),
      onActivityChanged: onActivityChanged,
    )..conversationFor = conversationFor;
  }

  Iterable<NormalGatewayChatOwner> get chats => _aliases.values.toSet();
  bool get hasActiveTurn =>
      !_closed && chats.any((chat) => chat.snapshot.hasActiveTurn);
  Iterable<NormalGatewayChatActivity> get activeChatActivities => chats
      .where((chat) => chat.snapshot.hasActiveTurn && chat.turnId != null)
      .map(
        (chat) => NormalGatewayChatActivity(
          connectionId: connection.id,
          localSessionId: chat.localSessionId,
          storedSessionId: chat.storedSessionId,
          title: chat.title,
          turnId: chat.turnId!,
          status: chat.phase.name,
        ),
      );
  NormalGatewayChatOwner? findChat(String id) => _aliases[id];

  /// Whether the bound Desktop transport can serve slash-command RPCs. The
  /// catalogue call remains the authority: an older server build fails it and
  /// the composer silently keeps its plain text-send behaviour.
  bool get slashCommandsSupported => client?.slashCommandsSupported ?? false;

  /// Reads this profile's slash-command catalogue. [localSessionId] is only a
  /// hint for the session-scoped commands; the catalogue itself is per profile.
  Future<SlashCommandCatalog> fetchSlashCommands({String? localSessionId}) {
    final gateway = client;
    if (gateway == null) {
      throw StateError('This gateway does not support slash commands');
    }
    return gateway.fetchSlashCommands(sessionId: localSessionId);
  }

  /// Executes one command against [localSessionId]'s bound gateway session.
  Future<SlashCommandResult> runSlashCommand({
    required String localSessionId,
    required String command,
  }) {
    final gateway = client;
    if (gateway == null) {
      throw StateError('This gateway does not support slash commands');
    }
    return gateway.runSlashCommand(sessionId: localSessionId, command: command);
  }

  NormalGatewayChatOwner chatFor(
    String localSessionId, {
    String? storedSessionId,
    String? lineageRootId,
    required String title,
    String? workingDirectory,
  }) {
    if (_closed) {
      throw StateError('Normal gateway application session is closed.');
    }
    var owner =
        _aliases[localSessionId] ??
        _aliases[storedSessionId] ??
        NormalGatewayChatOwner._(this, localSessionId, title, workingDirectory);
    _aliases[localSessionId] = owner;
    owner.title = title;
    owner._lineageRootId = lineageRootId ?? owner._lineageRootId;
    if (storedSessionId != null) {
      owner = _bind(owner, storedSessionId, localAlias: localSessionId);
    }
    if (owner.storedSessionId != null) {
      client?.bindStoredSession(localSessionId, owner.storedSessionId!);
    }
    return owner;
  }

  NormalGatewayChatOwner _bind(
    NormalGatewayChatOwner owner,
    String stored, {
    String? localAlias,
  }) {
    owner = owner._root;
    if (_closed) return owner;
    final other = _aliases[stored];
    var coalescing = other != null && !identical(other, owner);
    bool? notify;
    try {
      final row = Map<String, dynamic>.from(
        jsonDecode(
              rust_session.sessionBindPlan(
                otherExists: other != null,
                otherIdentical: identical(other, owner),
                storedUnchanged: owner.storedSessionId == stored,
              ),
            )
            as Map,
      );
      coalescing = row['coalescing'] == true;
      notify = row['notify'] == true;
    } catch (_) {
      _noteRustSessionFailure();
    }
    if (coalescing) {
      owner = _coalesce(owner, other!, stored);
    }
    final changed = owner.storedSessionId != stored || !identical(other, owner);
    owner.storedSessionId = stored;
    _aliases[stored] = owner;
    unawaited(
      ComposerDraftStore.bind(
        connectionId: connection.id,
        profile: connection.gatewayProfile,
        localSessionId: owner.localSessionId,
        storedSessionId: stored,
      ),
    );
    // Restoration can race a route opened directly through the stored id. In
    // that case the retained owner's primary id is already canonical, but the
    // receipt's original local id still owns the pre-existing composer bucket.
    if (localAlias != null && localAlias != owner.localSessionId) {
      unawaited(
        ComposerDraftStore.bind(
          connectionId: connection.id,
          profile: connection.gatewayProfile,
          localSessionId: localAlias,
          storedSessionId: stored,
        ),
      );
    }
    client?.bindStoredSession(owner.localSessionId, stored);
    // A canonical route may have created this owner before receipt hydration.
    // Its immutable localSessionId is then canonical, not the receipt's alias.
    presentation?.bind(localAlias ?? owner.localSessionId, stored);
    // A notification route can attach to this same owner while its previous
    // ChatScreen remains mounted. An unchanged binding is not a state change,
    // and synchronous fan-out here would dirty that sibling during its build.
    if (notify ?? (changed && !coalescing)) owner._notify();
    return owner;
  }

  NormalGatewayChatOwner _coalesce(
    NormalGatewayChatOwner source,
    NormalGatewayChatOwner canonical,
    String stored,
  ) {
    // A published stored id can be opened before its original create reply.
    // Preserve the ongoing operation, never combine two turn generations.
    int winnerCode;
    try {
      winnerCode = rust_session.sessionCoalesceWinner(
        sourceWireEmitted: source.wireEmitted,
        sourceActive: source.snapshot.hasActiveTurn,
        canonicalWireEmitted: canonical.wireEmitted,
        canonicalActive: canonical.snapshot.hasActiveTurn,
      );
    } catch (_) {
      _noteRustSessionFailure();
      final sourceOnWire = source.wireEmitted && source.snapshot.hasActiveTurn;
      final canonicalOnWire =
          canonical.wireEmitted && canonical.snapshot.hasActiveTurn;
      winnerCode = sourceOnWire && canonicalOnWire
          ? 2
          : sourceOnWire || !canonical.snapshot.hasActiveTurn
          ? 0
          : 1;
    }
    if (winnerCode == 2) {
      throw StateError('Cannot combine independently emitted gateway turns.');
    }
    final winner = winnerCode == 0 ? source : canonical;
    final loser = identical(winner, source) ? canonical : source;
    // Merge presentation first: a rejected old prompt cannot borrow a newer
    // canonical composer's authority during its rejection callback.
    presentation?.bind(source.localSessionId, stored);
    final retiredListeners = loser._listeners.entries.toList(growable: false);
    winner._adoptSettledPresentation(loser);
    final rejection = loser._rejectForHandoff();
    winner._adoptPreWireHistory(loser, stored);
    winner._adoptChildObservers(loser);
    winner._lineageRootId ??= loser._lineageRootId;
    // Ownership transferred, not copied into a second retained body owner.
    // External immutable snapshots may still exist; these losing buffers no
    // longer own presentation and must not survive a later terminal close.
    loser._display.clear();
    loser._priorDisplay.clear();
    loser._timeline = loser._timeline.clear();
    loser._tools.clear();
    loser._subagents.clear();
    loser._observedSubagents.clear();
    loser._historyConfirmationRows = [];
    loser._historyPresentation.clear();
    loser._historyPresentationObservation = 0;
    try {
      final plan = rust_session.sessionSettledIdsPlan(
        loserJson: jsonEncode(loser._settledWireTurnIds.toList()),
        winnerJson: jsonEncode(winner._settledWireTurnIds.toList()),
      );
      if (plan == null) throw StateError('settled plan unavailable');
      winner._settledWireTurnIds
        ..clear()
        ..addAll((jsonDecode(plan) as List).cast<String>());
    } catch (_) {
      _noteRustSessionFailure();
      final settledIds = {
        ...loser._settledWireTurnIds,
        ...winner._settledWireTurnIds,
      };
      winner._settledWireTurnIds
        ..clear()
        ..addAll(settledIds);
      while (winner._settledWireTurnIds.length > 32) {
        winner._settledWireTurnIds.remove(winner._settledWireTurnIds.first);
      }
    }
    // Empty-create proof belongs to the original admission only. In
    // particular it cannot seed an already-active canonical unknown floor.
    if (!identical(winner, source) || canonical.turnId != null) {
      winner._createdEmptySessionId = null;
    }
    // One chat under two ids: its Kanban cards stay with the surviving owner.
    if (loser._kanban.isNotEmpty || loser._kanbanSessionIds.isNotEmpty) {
      winner._kanban.addAll(loser._kanban);
      for (final id in loser._kanbanSessionIds) {
        if (!winner._kanbanSessionIds.contains(id)) {
          winner._kanbanSessionIds.add(id);
        }
      }
      winner._kanbanRevision++;
      loser._kanban.clear();
      loser._kanbanSessionIds.clear();
    }
    winner._listeners.addAll(loser._listeners);
    loser._listeners.clear();
    loser._redirect = winner;
    if (SystemSleepGate.instance.reconcilePendingFor(loser)) {
      SystemSleepGate.instance.releaseReconcile(loser);
      winner._holdReconcileForPause();
    }
    for (final alias in _aliases.keys.toList()) {
      if (identical(_aliases[alias], loser)) _aliases[alias] = winner;
    }
    client?.bindStoredSession(loser._localSessionId, stored);
    // Publish the complete transition before any callback can reenter reserve
    // or chatFor. Only the retiring route sees its immutable pre-wire rejection;
    // every retained subscriber then observes the single winning operation.
    final generation = winner._generation;
    scheduleMicrotask(() {
      if (_closed) return;
      if (rejection != null && winner._current(generation)) {
        final revision = winner._notificationRevision;
        for (final entry in retiredListeners) {
          if (!winner._current(generation) ||
              winner._notificationRevision != revision) {
            return;
          }
          if (identical(winner._listeners[entry.key], entry.value)) {
            entry.value(rejection);
          }
        }
      }
      winner._root._notify();
    });
    return winner;
  }

  Future<void> _restore() async {
    var loaded = false;
    try {
      final markers = await pendingStore.load(scope);
      if (_closed) return;
      // Prefer an emitted receipt for display identity, but retain every
      // unresolved WAL. A failed retirement followed by a crash cannot prove
      // that its write-ahead receipt never reached the wire.
      try {
        final plan = rust_session.sessionRestoreOrderPlan(
          rowsJson: jsonEncode([
            for (final marker in markers)
              {
                'phase': marker.phase,
                'created_at': marker.createdAt,
                'key': marker.key,
              },
          ]),
        );
        if (plan == null) throw StateError('restore plan unavailable');
        final order = (jsonDecode(plan) as List).cast<int>();
        final sorted = [for (final i in order) markers[i]];
        markers
          ..clear()
          ..addAll(sorted);
      } catch (_) {
        _noteRustSessionFailure();
        markers.sort((a, b) {
          final emitted = (b.phase == 'emitted' ? 1 : 0).compareTo(
            a.phase == 'emitted' ? 1 : 0,
          );
          if (emitted != 0) return emitted;
          final created = b.createdAt.compareTo(a.createdAt);
          return created != 0 ? created : a.key.compareTo(b.key);
        });
      }
      for (final marker in markers) {
        final chat = chatFor(
          marker.localSessionId,
          storedSessionId: marker.storedSessionId,
          title: serviceStrings.rel_svc_misc_chat,
        );
        chat._restore(marker);
      }
      loaded = true;
    } finally {
      _initialized = loaded;
      if (!_closed) {
        for (final chat in chats) {
          chat._notify();
          chat.requestRecovery();
        }
      }
    }
  }

  void receiveEvent(String localSessionId, StreamEvent event) {
    if (_ngBool(
      () => rust_ng.ngReceiveAccepted(closed: _closed),
      () => !_closed,
    )) {
      _aliases[localSessionId]?._event(event);
    }
  }

  void connectionChanged(DesktopConnectionState state) {
    if (_closed) return;
    final changed = _connectionState != state;
    _connectionState = state;
    final connected = state == DesktopConnectionState.connected;
    if (connected) _retryRetirements();
    for (final chat in chats) {
      final mask = _ngCode(
        () => rust_ng.ngConnectionMask(
          state: state.index,
          changed: changed,
          wireEmitted: chat.wireEmitted,
          active: chat.snapshot.hasActiveTurn,
        ),
        () =>
            (connected ? 1 : 2) |
            (!connected && chat.wireEmitted && chat.snapshot.hasActiveTurn
                ? 4
                : 0) |
            (connected && changed ? 8 : 0),
      );
      if (mask & 2 != 0) {
        chat._pendingInput.clear(); // exact socket identity is no longer valid
        chat._parkAttention(); // ...but nothing was answered

        if (mask & 4 != 0) {
          chat.phase = NormalGatewayTurnPhase.reconciling;
        }
      }
      chat._notify();
      if (mask & 8 != 0) {
        chat._retry = 0;
        chat.requestRecovery();
      }
    }
  }

  void setLifecycle({required bool background, bool? backgroundWorkEnabled}) {
    final wasBackground = _background;
    final returning = wasBackground && !background;
    _background = background;
    if (backgroundWorkEnabled != null) {
      _backgroundWorkEnabled = backgroundWorkEnabled;
    }
    if (_ngBool(
      () => rust_ng.ngLifecycleRevalidate(
        wasBackground: wasBackground,
        background: background,
        sleeping: SystemSleepGate.instance.value,
      ),
      () => returning && !SystemSleepGate.instance.value,
    )) {
      // A legacy gateway never says a request was answered on another
      // device; ask which are still open (no answer is sent).
      unawaited(client?.revalidateServerRequests());
    }
    _applyRecoveryPolicy();
  }

  /// The computer slept or the session locked (the client closes its
  /// socket), or it is back: recovery resumes from history and the stored
  /// session ids, never by sending a prompt again.
  void _onSystemSleep() {
    final sleepCode = _ngCode(
      () => rust_ng.ngSleepCode(
        closed: _closed,
        sleeping: SystemSleepGate.instance.value,
      ),
      () => _closed ? -1 : (SystemSleepGate.instance.value ? 0 : 1),
    );
    if (sleepCode < 0) return;
    if (sleepCode == 0) {
      // The paused socket cannot see these turns end: keep-awake waits
      // until each has recovered its state after the pause.
      for (final chat in chats) {
        chat._holdReconcileForPause();
      }
    } else {
      unawaited(client?.revalidateServerRequests());
    }
    _applyRecoveryPolicy();
  }

  void _applyRecoveryPolicy() {
    client?.setReconnectAllowed(_canRecover);
    if (_canRecover) {
      _retryRetirements();
    } else {
      _retirementTimer?.cancel();
      _retirementTimer = null;
    }
    for (final chat in chats) {
      if (_canRecover) {
        chat.requestRecovery();
      } else {
        chat._retryTimer?.cancel();
        chat._retryTimer = null;
      }
    }
  }

  bool get _canRecover => _ngBool(
    () => rust_ng.ngCanRecover(
      closed: _closed,
      sleeping: SystemSleepGate.instance.value,
      background: _background,
      backgroundWork: _backgroundWorkEnabled,
    ),
    () =>
        !_closed &&
        !SystemSleepGate.instance.value &&
        (!_background || _backgroundWorkEnabled),
  );

  void _retirePreWireMarker(NormalGatewayPendingMarker marker) {
    _retiringMarkers[marker.key] = marker;
    _retryRetirements();
  }

  void _retryRetirements() {
    if (!_ngBool(
      () => rust_ng.ngRetryRetirements(
        canRecover: _canRecover,
        retiring: _retiring,
        markers: _retiringMarkers.length,
      ),
      () => _canRecover && !_retiring && _retiringMarkers.isNotEmpty,
    )) {
      return;
    }
    _retirementTimer?.cancel();
    _retirementTimer = null;
    unawaited(_drainRetirements());
  }

  Future<void> _drainRetirements() async {
    _retiring = true;
    try {
      for (final marker in _retiringMarkers.values.toList()) {
        if (_closed) return;
        try {
          await pendingStore.put(marker.withPhase('settled'));
          if (_closed) return;
          await pendingStore.remove(marker);
          _retiringMarkers.remove(marker.key);
        } catch (_) {
          // Keep cleanup ownership after failed writes and lost ACKs. Only
          // known unsent receipts enter this queue, never uncertain wire WALs.
        }
      }
    } finally {
      _retiring = false;
      final drainMask = _ngCode(
        () => rust_ng.ngDrainMask(
          canRecover: _canRecover,
          markers: _retiringMarkers.length,
        ),
        () =>
            (_retiringMarkers.isEmpty ? 1 : 0) |
            (_canRecover && _retiringMarkers.isNotEmpty ? 2 : 0),
      );
      if (drainMask & 1 != 0) _retirementRetry = 0;
      if (drainMask & 2 != 0) {
        final retryBefore = _retirementRetry++;
        final delay = _ngCode(
          () => rust_ng.ngDrainDelayMs(retryBefore: retryBefore),
          () => (500 * (1 << retryBefore.clamp(0, 6))).clamp(500, 30000),
        );
        _retirementTimer = Timer(
          Duration(milliseconds: delay),
          _retryRetirements,
        );
      }
    }
  }

  void _recordActivity(OperationalActivityRecord record) {
    if (_closed) return;
    _pendingActivity[record.key] = _PendingActivityWrite(record);
    // Retain repair ownership by turn, not by the chat's latest turn. Include
    // in-flight records too: their write may fail after this batch is accepted.
    // The store serializes both snapshots, so an old completion cannot win.
    _writeActivity(_pendingActivity.values.toList(growable: false));
  }

  void _retryActivity() {
    if (_closed) return;
    final now = _activityNowEpochMs();
    final retry = _pendingActivity.values
        .where((pending) {
          final notBefore = pending.retryNotBeforeEpochMs;
          return _ngBool(
            () => rust_ng.ngActivityDue(
              flights: pending.flights,
              hasNotBefore: notBefore != null,
              now: now,
              notBefore: notBefore ?? 0,
            ),
            () =>
                pending.flights == 0 && (notBefore == null || now >= notBefore),
          );
        })
        .toList(growable: false);
    if (retry.isEmpty) return;
    for (final pending in retry) {
      // Permit one immediate repair probe, then back off independently of
      // token delivery and failed-write completion. No timer or retry spin:
      // later real progress can probe again, and a new accepted observation
      // always carries older dirty turns along in its single physical write.
      pending.retryNotBeforeEpochMs =
          now + activityRetryInterval.inMilliseconds;
    }
    _writeActivity(retry);
  }

  void _writeActivity(List<_PendingActivityWrite> accepted) {
    for (final pending in accepted) {
      pending.flights++;
    }
    final records = accepted.map((pending) => pending.record).toList();
    // Single observations retain the put contract; multi-turn repairs share
    // a read/modify/write and failure reload instead of multiplying disk I/O.
    final flight = records.length == 1
        ? activityStore.put(records.single)
        : activityStore.putAll(records);
    final write = flight
        .then<void>(
          (_) {
            for (final pending in accepted) {
              if (identical(_pendingActivity[pending.record.key], pending)) {
                _pendingActivity.remove(pending.record.key);
              }
            }
          },
          onError: (Object _, StackTrace _) {
            // Optional presentation metadata must never change turn authority.
            // Keep the exact failed observation (including its original time).
          },
        )
        .whenComplete(() {
          for (final pending in accepted) {
            pending.flights--;
          }
        });
    _activityWrite = write;
    write.whenComplete(() {
      if (identical(_activityWrite, write)) _activityWrite = null;
    }).ignore();
  }

  bool ownsApprovalRequest({
    required String sessionId,
    required String requestId,
  }) {
    final chat = _aliases[sessionId];
    return chat != null &&
        (client?.ownsApprovalRequest(
              chat.localSessionId,
              requestId: requestId,
            ) ??
            false);
  }

  Future<bool> tryRespondToApproval({
    required String sessionId,
    required String requestId,
    required String choice,
  }) async {
    final chat = _aliases[sessionId];
    if (_closed ||
        chat == null ||
        !ownsApprovalRequest(sessionId: sessionId, requestId: requestId)) {
      return false;
    }
    final pending = chat._pendingInput[requestId];
    await client!.respondToApproval(
      sessionId: chat.localSessionId,
      choice: choice,
      serverRequestId: requestId,
    );
    if (!_closed && identical(chat._pendingInput[requestId], pending)) {
      chat._pendingInput.remove(requestId);
      chat._withdrawAttention(requestId);
      chat._notify();
    }
    return true;
  }

  /// Answers [sessionId]'s connection operation card; false when this owner
  /// does not hold that chat or its runtime session.
  Future<bool> tryRespondToConnection({
    required String sessionId,
    required String opId,
    required Map<String, dynamic> result,
  }) async {
    final chat = _aliases[sessionId];
    final gateway = client;
    if (_closed || chat == null || gateway == null) return false;
    return gateway.respondToConnection(
      sessionId: chat.localSessionId,
      opId: opId,
      result: result,
    );
  }

  /// Answers the `setup_beat` card [requestId] for [sessionId]; false when
  /// this owner does not hold it open.
  bool tryRespondToSetupBeat({
    required String sessionId,
    required String requestId,
    required Map<String, dynamic> result,
  }) {
    final chat = _aliases[sessionId];
    final gateway = client;
    if (_closed || chat == null || gateway == null) return false;
    final sent = gateway.respondToSetupBeat(
      sessionId: chat.localSessionId,
      requestId: requestId,
      result: result,
    );
    if (sent) forgetAnsweredInput(requestId);
    return sent;
  }

  /// Whether this owner still holds [sessionId]'s setup card [requestId]
  /// open, so an answer that did not go out can be sent again.
  bool holdsSetupBeat({required String sessionId, required String requestId}) {
    final chat = _aliases[sessionId];
    final gateway = client;
    if (_closed || chat == null || gateway == null) return false;
    return gateway.holdsSetupBeat(
      sessionId: chat.localSessionId,
      requestId: requestId,
    );
  }

  void forgetAnsweredInput(String requestId) {
    for (final chat in chats) {
      if (chat._pendingInput.remove(requestId) != null) {
        chat._withdrawAttention(requestId);
        chat._notify();
      }
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true; // synchronous fence before any resource cleanup
    SystemSleepGate.instance.removeListener(_onSystemSleep);
    prunePendingNotificationApprovals();
    _retirementTimer?.cancel();
    _retirementTimer = null;
    for (final chat in chats) {
      chat._close();
    }
    client?.close();
    _historyClient?.close();
    // Closing fences new metadata synchronously, then joins the last accepted
    // write. Its global queue also covers every earlier write from this owner.
    await _activityWrite;
    _pendingActivity.clear();
  }

  bool get isClosed => _closed;
  bool get hasCurrentAccount =>
      !_closed &&
      ConnectionMutationBarrier.isCurrent(connection.id, _accountMutation);
}

class _PendingActivityWrite {
  final OperationalActivityRecord record;
  int flights = 0;
  int? retryNotBeforeEpochMs;

  _PendingActivityWrite(this.record);
}

/// One attention notification a chat posted: what its cancellation needs.
typedef _PostedAttention = ({
  HermesNotificationKind kind,
  String sessionId,
  String eventId,
  String wire,
  Future<void> shown,
});

class NormalGatewayChatOwner {
  final NormalGatewayApplicationSession _session;
  NormalGatewayChatOwner? _redirect;
  NormalGatewayChatOwner get _root => _redirect?._root ?? this;
  final String _localSessionId;
  String get localSessionId => _root._localSessionId;
  String? _storedSessionId;
  String? get storedSessionId => _root._storedSessionId;
  set storedSessionId(String? value) => _root._storedSessionId = value;
  String _title;
  String get title => _root._title;
  set title(String value) => _root._title = value;
  final String? _workingDirectory;
  String? get workingDirectory => _root._workingDirectory;
  NormalGatewayTurnTerminal? _voiceTerminal;
  String? _voicePublicFinal;
  bool _voiceFinalKnown = false;
  bool _voiceCompletionSeen = false;
  String? _turnId;
  String? get turnId => _root._turnId;
  set turnId(String? value) => _root._turnId = value;
  NormalGatewayTurnPhase _phase = NormalGatewayTurnPhase.idle;
  NormalGatewayTurnPhase get phase => _root._phase;
  set phase(NormalGatewayTurnPhase value) => _root._phase = value;
  bool _wireEmitted = false;
  bool get wireEmitted => _root._wireEmitted;
  set wireEmitted(bool value) => _root._wireEmitted = value;
  StateError? _handoffRejection;
  String? _storedLineageRootId;
  String? get _lineageRootId => _root._storedLineageRootId;
  set _lineageRootId(String? value) => _root._storedLineageRootId = value;
  String? _wireTurnId;
  final Set<String> _settledWireTurnIds = {};
  bool _sawResponseActivity = false;
  bool _ownedSuccessfulCompletion = false;
  int? _floor;
  int _generation = 0;
  Object? _reservation;
  NormalGatewayPendingMarker? _marker;
  final Map<String, NormalGatewayPendingMarker> _additionalRestoredMarkers = {};
  final List<Map<String, dynamic>> _display = [];
  final List<Map<String, dynamic>> _priorDisplay = [];
  final List<_SettledGatewayPresentation> _settledPresentation = [];
  final List<ReceivedScopeOutcome> _receivedOutcomes = [];
  final Map<String, _ReceivedTurnPersistence> _persistedTurns = {};
  int? _receivedObservation;
  List<Map<String, dynamic>> _history = [];
  List<Map<String, dynamic>> _historyConfirmationRows = [];
  List<_HistoryPresentationRow> _historyPresentation = [];
  int _historyPresentationObservation = 0;
  bool _historyKnown = false;
  int _historyObservation = 0;
  String? _createdEmptySessionId;
  final List<GatewayToolActivity> _tools = [];

  /// Kanban cards this chat's own tool calls made or linked, kept for its
  /// dock: tool activities carry no arguments or results.
  final List<ChatKanbanSeed> _kanban = [];

  /// Session ids the gateway moved this chat to (`session.info`'s
  /// `stored_session_id` after context compression), oldest first: cards
  /// made after a compression carry the newer id.
  final List<String> _kanbanSessionIds = [];
  int _kanbanRevision = 0;
  final List<GatewaySubagentActivity> _subagents = [];
  final List<GatewaySubagentActivity> _activityChildren = [];
  bool _hasTurnSubagentPresentation = false;
  // Observer identity outlives parent presentation and its canonical hydration.
  final List<({GatewaySubagentActivity activity, int observation, int? anchor})>
  _observedSubagents = [];
  ChatTimeline _timeline = const ChatTimeline();
  final Map<String, StreamEvent> _pendingInput = {};

  /// Attention notifications posted for this chat, by local request id: taken
  /// down once the request is answered (here or on another device), withdrawn
  /// by the server, or settled with the turn.
  final Map<String, _PostedAttention> _postedAttention = {};

  /// Posted notifications whose socket dropped, by server (wire) request id.
  /// A lost connection answers nothing, so they stay up: a redelivery of the
  /// same server request adopts one, an authoritative resume without it or
  /// the turn's settlement takes it down.
  final Map<String, _PostedAttention> _parkedAttention = {};

  /// Server request ids already notified (oldest first). A reconnect replays a
  /// still-open request under a new local key; it must not alert again.
  final Set<String> _notifiedAttention = <String>{};
  final List<StreamEvent> _inputUpdates = [];
  final List<StreamEvent> _auxiliaryEvents = [];
  final Map<Object, void Function(NormalGatewayChatSnapshot)> _listeners = {};
  int _notificationRevision = 0;
  GatewayTurnStatus? _status;
  String? _error;
  String? _draftToRestore;
  bool _draftRestoreAllowed = false;
  ComposerDraftHandle? _draftHandle;
  Timer? _retryTimer;
  Timer? _baselineTimer;
  Completer<_GatewayHistoryObservation?>? _baselineRead;
  int _retry = 0;
  bool _recovering = false;

  bool _recoveryQueued = false;
  bool _settling = false;
  bool _submissionPending = false;
  Object? _steerFlight;
  ({bool? completed, String? error, int generation})? _terminalReceipt;
  OperationalActivityRecord? _lastActivityRecord;
  NormalGatewayChatOwner._(
    this._session,
    this._localSessionId,
    this._title,
    this._workingDirectory,
  );

  bool get _hasReceivedPresentation =>
      _ng2Plan(
        () => rust_ng.ng2HasReceivedPresentation(
          runsNonempty: _timeline.runs.isNotEmpty,
          toolsNonempty: _tools.isNotEmpty,
          subagentPresentation: _hasTurnSubagentPresentation,
          assistantContent: [..._priorDisplay, ..._display].any(
            (row) =>
                row['role'] == 'assistant' &&
                (row['content']?.toString().isNotEmpty ?? false),
          ),
        ),
        () =>
            _timeline.runs.isNotEmpty ||
                _tools.isNotEmpty ||
                _hasTurnSubagentPresentation ||
                [..._priorDisplay, ..._display].any(
                  (row) =>
                      row['role'] == 'assistant' &&
                      (row['content']?.toString().isNotEmpty ?? false),
                )
            ? 1
            : 0,
        1,
      ) ==
      1;

  /// The Kanban cards this chat sent to the board in turns this owner saw,
  /// oldest first.
  List<ChatKanbanSeed> get kanbanSeeds =>
      _redirect != null ? _root.kanbanSeeds : List.unmodifiable(_kanban);

  /// The session ids `session.info` moved this chat to, oldest first.
  List<String> get kanbanSessionIds => _redirect != null
      ? _root.kanbanSessionIds
      : List.unmodifiable(_kanbanSessionIds);

  /// Changes whenever [kanbanSeeds] or [kanbanSessionIds] does, so a route
  /// reads them only then.
  int get kanbanRevision =>
      _redirect != null ? _root.kanbanRevision : _kanbanRevision;

  /// Takes the stored session id a `session.info` names. True when it is
  /// new for this chat.
  bool _observeStoredSessionId(Map<String, dynamic> data) {
    final info = data['info'] is Map ? data['info'] as Map : data;
    final stored = info['stored_session_id'];
    final id = stored is String ? stored.trim() : '';
    final observeCode = _ngCode(
      () => rust_ng.ngObserveStored(
        isString: stored is String,
        trimEmpty: id.isEmpty,
        sameAsStored: id == storedSessionId,
        alreadyKnown: _kanbanSessionIds.contains(id),
        countBefore: _kanbanSessionIds.length,
      ),
      () =>
          stored is! String ||
              id.isEmpty ||
              id == storedSessionId ||
              _kanbanSessionIds.contains(id)
          ? 0
          : (_kanbanSessionIds.length + 1 > 16 ? 2 : 1),
    );
    if (observeCode == 0) return false;
    _kanbanSessionIds.add(id);
    if (observeCode == 2) _kanbanSessionIds.removeAt(0);
    _kanbanRevision++;
    return true;
  }

  NormalGatewayChatSnapshot get snapshot => _redirect != null
      ? _root.snapshot
      : NormalGatewayChatSnapshot(
          turnId: turnId,
          storedSessionId: storedSessionId,
          phase: phase,
          wireEmitted: wireEmitted,
          terminal: _voiceTerminal,
          steering: _steerFlight != null,
          rowFloor: _floor,
          displayRows:
              [
                    for (final settled in _settledPresentation) ...settled.rows,
                    ..._priorDisplay,
                    ..._display,
                  ]
                  .map((row) => Map<String, dynamic>.unmodifiable(row))
                  .toList(growable: false),
          historyRows: _history
              .map((row) => Map<String, dynamic>.unmodifiable(row))
              .toList(growable: false),
          historyPresentationRows: List.unmodifiable(
            _historyPresentation.map((entry) => entry.row),
          ),
          tools: List.unmodifiable([
            for (final settled in _settledPresentation) ...settled.tools,
            ..._tools,
          ]),
          subagents: List.unmodifiable(_subagents),
          pendingInput: List.unmodifiable(_pendingInput.values),
          inputUpdates: List.unmodifiable(_inputUpdates),
          auxiliaryEvents: List.unmodifiable(_auxiliaryEvents),
          status: _status,
          error: _error,
          responseFailure:
              _ngCode(
                        () => rust_ng.ngSnapshotMask(
                          completedTri: _terminalReceipt?.completed == null
                              ? -1
                              : (_terminalReceipt!.completed! ? 1 : 0),
                          phase: phase.index,
                          wireEmitted: wireEmitted,
                          draftAllowed: _draftRestoreAllowed,
                        ),
                        () =>
                            (_terminalReceipt?.completed == false ? 1 : 0) |
                            (phase == NormalGatewayTurnPhase.failed &&
                                    !wireEmitted &&
                                    _draftRestoreAllowed
                                ? 2
                                : 0),
                      ) &
                      1 !=
                  0
              ? _terminalReceipt!.error ??
                    serviceStrings.rel_svc_misc_gateway_turn_failed
              : null,
          rejectedDraft:
              _ngCode(
                        () => rust_ng.ngSnapshotMask(
                          completedTri: _terminalReceipt?.completed == null
                              ? -1
                              : (_terminalReceipt!.completed! ? 1 : 0),
                          phase: phase.index,
                          wireEmitted: wireEmitted,
                          draftAllowed: _draftRestoreAllowed,
                        ),
                        () =>
                            (_terminalReceipt?.completed == false ? 1 : 0) |
                            (phase == NormalGatewayTurnPhase.failed &&
                                    !wireEmitted &&
                                    _draftRestoreAllowed
                                ? 2
                                : 0),
                      ) &
                      2 !=
                  0
              ? _draftToRestore
              : null,
          connectionState: _session._connectionState,
          timeline: _timeline.precededBy(
            _settledPresentation.map((settled) => settled.timeline),
          ),
          receivedOutcomes: List.unmodifiable([
            for (final settled in _settledPresentation) ...settled.outcomes,
            ..._receivedOutcomes,
          ]),
          failureFrame: _failureFrame,
        );

  /// Every failure frame gets its own serial, across chats, so a screen never
  /// takes one for another it already showed.
  static int _failureSerials = 0;
  NormalGatewayFailureFrame? _failureFrame;

  void _keepFailureFrame(StreamEvent event, {required bool detached}) {
    _failureFrame = (
      serial: ++_failureSerials,
      detached: detached,
      data: Map<String, dynamic>.unmodifiable(event.data),
    );
  }

  void bindStoredSession(String storedSessionId) {
    if (this.storedSessionId != storedSessionId) {
      _session._bind(this, storedSessionId);
    }
  }

  Object subscribe(void Function(NormalGatewayChatSnapshot) listener) {
    if (_redirect != null) return _root.subscribe(listener);
    final token = Object();
    _listeners[token] = listener;
    listener(snapshot); // reattachment is immediate, not a later stream tick
    return token;
  }

  void unsubscribe(Object token) => _root._listeners.remove(token);

  /// The route retains revision authority. Any later edit, including an edit
  /// followed by clearing, permanently relinquishes this restoration receipt.
  void invalidateDraftRecovery() {
    if (_redirect != null) return _root.invalidateDraftRecovery();
    _draftRestoreAllowed = false;
    _draftToRestore = null;
  }

  /// Capture immediately BEFORE the physical offset-zero latest GET. Carry the
  /// same token through success, failure and any multi-page/callback awaits.
  NormalGatewayHistoryRead beginHistoryRead(String stored) =>
      _root._captureHistoryRead(stored, ++_session._historyObservation);

  /// Older paging owns a cursor, not a new latest observation. A newer accepted
  /// success invalidates this fence; merely issuing/failing a read does not.
  NormalGatewayHistoryRead historyReadFence(String stored) =>
      _root._captureHistoryRead(stored, _root._historyObservation);

  NormalGatewayHistoryRead _captureHistoryRead(
    String stored,
    int observation,
  ) => NormalGatewayHistoryRead._(
    this,
    localSessionId,
    storedSessionId,
    stored,
    _generation,
    observation,
  );

  /// Accept only a fresh latest batch, never a retained/older paging window.
  /// Reads during a turn cannot seed its admission baseline or replace it.
  /// Tokenless calls remain a TRUSTED external-observation compatibility seam:
  /// they assert freshness at ingress, not physical request-start freshness.
  /// Production physical readers must supply their pre-I/O [read].
  /// [confirmedRows], when supplied, is raw context fetched under that same
  /// fence (including [rows]), never an accumulated/older paging window. It
  /// confirms receipt coverage only; [rows] alone remains latest authority.
  bool observeHistory(
    List<Map<String, dynamic>> rows, {
    NormalGatewayHistoryRead? read,
    List<Map<String, dynamic>>? confirmedRows,
  }) {
    final entryGate = _ng2Plan(
      () => rust_ng.ng2HistoryRead(
        phase: 1,
        closed: _redirect == null && _session._closed,
        redirected: _redirect != null,
        localEqual: false,
        bindingEqual: false,
        storedMatches: false,
        generationEqual: false,
        superseded: false,
        active: _redirect == null && snapshot.hasActiveTurn,
      ),
      () => _redirect != null
          ? 0
          : _session._closed || snapshot.hasActiveTurn
          ? 1
          : 2,
      2,
    );
    if (entryGate == 0) {
      return _root.observeHistory(
        rows,
        read: read,
        confirmedRows: confirmedRows,
      );
    }
    if (entryGate == 1) return false;
    final captured =
        read ?? beginHistoryRead(storedSessionId ?? localSessionId);
    if (!identical(captured._owner, this) ||
        !_acceptHistory(
          _GatewayHistoryObservation(rows, captured),
          confirmedRows: confirmedRows,
        )) {
      return false;
    }
    _cleanCompletedEmptySubmission(rows);
    _notify();
    return captured.isCurrent;
  }

  Future<_GatewayHistoryObservation> _readLatestHistory(String stored) async {
    final read = beginHistoryRead(stored);
    final rows = await _session._history(stored);
    return _GatewayHistoryObservation(rows, read);
  }

  bool _acceptHistory(
    _GatewayHistoryObservation fresh, {
    List<Map<String, dynamic>>? confirmedRows,
  }) {
    if (!identical(fresh.read._owner, this) || !fresh.read.isCurrent) {
      return false;
    }
    _history = fresh.rows.map((row) => Map<String, dynamic>.from(row)).toList();
    // Optional context is the same fenced physical read's complete raw batch,
    // not a retained paging window or a new latest/admission observation.
    // Latest rows still win if the context repeats an address: a typed older
    // body must never override the latest row's explicit partial/failure veto.
    final latestById = {
      for (final row in _history)
        if (row['id'] is int) row['id']: row,
    };
    _historyConfirmationRows = (confirmedRows ?? fresh.rows)
        .map((row) => Map<String, dynamic>.from(latestById[row['id']] ?? row))
        .toList();
    _historyKnown = true;
    _historyObservation = fresh.observation;
    _retainHistoryPresentation(
      _historyConfirmationRows.map(
        (row) => _HistoryPresentationRow(row, fresh.observation),
      ),
      fresh.observation,
    );
    _reconcilePersistedTurns();
    _boundSettledPresentation();
    return true;
  }

  void _retainHistoryPresentation(
    Iterable<_HistoryPresentationRow> incoming,
    int observation,
  ) {
    final accepted = incoming.toList(growable: false);
    final anonymous = observation >= _historyPresentationObservation
        ? accepted
        : _historyPresentation;
    final byId = <int, _HistoryPresentationRow>{};
    for (final entry in [..._historyPresentation, ...accepted]) {
      final id = entry.row['id'];
      if (id is! int) continue;
      final previous = byId[id];
      // Alias winners need not own the most recent value of every retained row.
      if (previous == null || entry.observation >= previous.observation) {
        byId[id] = entry;
      }
    }
    final ids = byId.keys.toList()..sort();
    final merged = [
      for (final id in ids) byId[id]!,
      // Unaddressed legacy rows cannot be unioned safely across observations.
      for (final entry in anonymous)
        if (entry.row['id'] is! int) entry,
    ];
    // Match the bounded cold/context scan, not an unbounded transcript cache.
    const budget =
        ChatHistoryWindow.pageSize * ChatHistoryWindow.initialPageBudget;
    _historyPresentation = merged.length <= budget
        ? merged
        : merged.sublist(merged.length - budget);
    if (observation > _historyPresentationObservation) {
      _historyPresentationObservation = observation;
    }
  }

  /// An explicit receipt can require context beyond the latest raw page. The
  /// key is only a bounded-fetch hint, never permission to retire presentation.
  String? persistedTurnContextKey(List<Map<String, dynamic>> rows) {
    if (_redirect != null) return _root.persistedTurnContextKey(rows);
    final present = {
      for (final row in rows)
        if (row['id'] is int) row['id'],
    };
    final pending = [
      for (final entry in _persistedTurns.entries)
        if (entry.value.settled &&
            present.contains(entry.value.receipt.finalAssistantRowId) &&
            entry.value.receipt.rowIds.any((id) => !present.contains(id)))
          entry.key,
    ];
    return pending.isEmpty ? null : pending.join(':');
  }

  bool _capturePersistedTurn(Map<String, dynamic> data) {
    final id = turnId;
    if (id == null) return false;
    // A later invalid completion cannot retain an earlier claim for this turn.
    _persistedTurns.remove(id);
    if (!isSuccessfulResponseReceipt(data)) return false;
    final receipt = NormalGatewayPersistedTurn.fromWire(data['persisted_turn']);
    if (receipt == null ||
        _display.where((row) => row['role'] == 'user').length > 1) {
      return false;
    }
    final scopes = _display
        .map((row) => row['_normal_projection_id'])
        .whereType<String>()
        .toSet();
    if (scopes.isEmpty || scopes.length != _display.length) return false;
    _persistedTurns[id] = _ReceivedTurnPersistence(
      receipt: receipt,
      scopes: scopes,
      tools: _tools,
      afterObservation: _historyObservation,
    );
    return true;
  }

  void _reconcilePersistedTurns() {
    // Deliver the confirming read's replacement, not a truncated context or an
    // alias's newer row borrowing this owner's older confirmation.
    final presentedIds = {
      for (final entry in _historyPresentation)
        if (entry.row['id'] is int && entry.observation == _historyObservation)
          entry.row['id'],
    };
    final covered = _persistedTurns.entries
        .where(
          (entry) =>
              entry.value.settled &&
              _historyObservation > entry.value.afterObservation &&
              entry.value.receipt.isConfirmedBy(_historyConfirmationRows) &&
              // Bounding context must not retire half of a canonical turn.
              // Presence here protects replacement delivery, never proves it.
              entry.value.receipt.rowIds.every(presentedIds.contains),
        )
        .toList(growable: false);
    if (covered.isEmpty) return;
    final scopes = {for (final entry in covered) ...entry.value.scopes};
    final tools = Set<GatewayToolActivity>.identity();
    for (final entry in covered) {
      tools.addAll(entry.value.tools);
      _persistedTurns.remove(entry.key);
    }
    bool coveredRow(Map<String, dynamic> row) =>
        scopes.contains(row['_normal_projection_id']);
    ChatTimeline withoutCoveredScopes(ChatTimeline timeline) {
      if (!timeline.scopes.any(scopes.contains)) return timeline;
      final retained = timeline.scopes.where(
        (scope) => !scopes.contains(scope),
      );
      return retained.isEmpty
          ? timeline.clear()
          : timeline.retainScopes(retained);
    }

    // One synchronous presentation transition. No listener can see a saved
    // handoff with its old local prompt/reply or a fallback tool left behind.
    _display.removeWhere(coveredRow);
    _priorDisplay.removeWhere(coveredRow);
    _timeline = withoutCoveredScopes(_timeline);
    _tools.removeWhere(tools.contains);
    final outcomes = _uncoveredOutcomes(_receivedOutcomes, scopes);
    _receivedOutcomes
      ..clear()
      ..addAll(outcomes);
    for (var i = _settledPresentation.length - 1; i >= 0; i--) {
      final previous = _settledPresentation[i];
      if (!previous.rows.any(coveredRow) &&
          !previous.timeline.scopes.any(scopes.contains)) {
        continue;
      }
      final rows = previous.rows.where((row) => !coveredRow(row)).toList();
      final timeline = withoutCoveredScopes(previous.timeline);
      final retainedTools = previous.tools
          .where((tool) => !tools.contains(tool))
          .toList();
      if (rows.isEmpty && timeline.runs.isEmpty && retainedTools.isEmpty) {
        _settledPresentation.removeAt(i);
      } else {
        _settledPresentation[i] = _SettledGatewayPresentation(
          observation: previous.observation,
          rows: rows,
          tools: retainedTools,
          timeline: timeline,
          outcomes: _uncoveredOutcomes(previous.outcomes, scopes),
        );
      }
    }
  }

  /// The gateway accepted a rewind at saved row [from]: that turn and every
  /// later one are archived, as Desktop's `applyRewindOptimistic` drops
  /// everything after the source turn. The saved rows from [from] through
  /// [through] (the newest row the transcript had then) leave this owner's
  /// history, so a stale observation cannot hand them back to the chat, and
  /// the local presentation of this visit's earlier turns (rows, timeline,
  /// outcomes) goes with them. The running turn is kept. The next read
  /// reconciles: rows the server still lists return with it.
  void applyAcceptedRewind(int from, {int? through}) {
    if (_redirect != null) {
      return _root.applyAcceptedRewind(from, through: through);
    }
    bool archived(Map<String, dynamic> row) {
      final id = row['id'];
      return id is int && id >= from && (through == null || id <= through);
    }

    _history.removeWhere(archived);
    _historyConfirmationRows = [
      for (final row in _historyConfirmationRows)
        if (!archived(row)) row,
    ];
    _historyPresentation.removeWhere((entry) => archived(entry.row));
    final scopes = {
      for (final row in _priorDisplay) row['_normal_projection_id'],
      for (final settled in _settledPresentation)
        for (final row in settled.rows) row['_normal_projection_id'],
    }.whereType<String>().toSet();
    _priorDisplay.clear();
    _settledPresentation.clear();
    if (_timeline.scopes.any(scopes.contains)) {
      final retained = _timeline.scopes.where(
        (scope) => !scopes.contains(scope),
      );
      _timeline = retained.isEmpty
          ? _timeline.clear()
          : _timeline.retainScopes(retained);
    }
    final outcomes = _uncoveredOutcomes(_receivedOutcomes, scopes);
    _receivedOutcomes
      ..clear()
      ..addAll(outcomes);
    _notify();
  }

  List<ReceivedScopeOutcome> _uncoveredOutcomes(
    List<ReceivedScopeOutcome> outcomes,
    Set<String> covered,
  ) => [
    for (final fact in outcomes)
      if (_ngCode(
            () => rust_ng.ngOutcomeCode(
              scopeCount: fact.scopes.length,
              uncoveredCount: fact.scopes
                  .where((scope) => !covered.contains(scope))
                  .length,
            ),
            () {
              final uncovered = fact.scopes
                  .where((scope) => !covered.contains(scope))
                  .length;
              return uncovered <= 0
                  ? 0
                  : (uncovered >= fact.scopes.length ? 1 : 2);
            },
          ) !=
          0)
        if (!fact.scopes.any(covered.contains))
          fact
        else
          ReceivedScopeOutcome(
            id: fact.id,
            scopes: fact.scopes.where((scope) => !covered.contains(scope)),
            outcome: fact.outcome,
          ),
  ];

  void _adoptSettledPresentation(NormalGatewayChatOwner other) {
    _retainHistoryPresentation(
      other._historyPresentation,
      other._historyPresentationObservation,
    );
    _persistedTurns.addAll(other._persistedTurns);
    other._persistedTurns.clear();
    _settledPresentation.addAll(other._settledPresentation);
    if (other._hasReceivedPresentation) {
      final retainedRows = [
        ...other._priorDisplay,
        // A submitting loser has only an unsent current scaffold. Preparing
        // has not yet moved the previous received turn into priorDisplay.
        if (!other.snapshot.hasActiveTurn ||
            other.phase == NormalGatewayTurnPhase.preparing)
          ...other._display,
      ];
      _settledPresentation.add(
        _SettledGatewayPresentation(
          observation:
              other._receivedObservation ?? ++_session._presentationObservation,
          rows: retainedRows.map(Map<String, dynamic>.from).toList(),
          tools: List.of(other._tools),
          timeline: other._timeline,
          outcomes: List.of(other._receivedOutcomes),
        ),
      );
    }
    other._settledPresentation.clear();
    other._receivedOutcomes.clear();
    _settledPresentation.sort((a, b) => a.observation.compareTo(b.observation));
    _reconcilePersistedTurns();
    _boundSettledPresentation();
  }

  void _boundSettledPresentation() {
    // Prefer recent presentation within the same budgets as the live owner.
    // Eviction is not hydration and grants no history/admission authority.
    while (_settledPresentation.isNotEmpty) {
      final timelines = [
        for (final settled in _settledPresentation) settled.timeline,
        _timeline,
      ];
      final rows =
          _priorDisplay.length +
          _display.length +
          _settledPresentation.fold<int>(0, (sum, p) => sum + p.rows.length);
      final tools =
          _tools.length +
          _settledPresentation.fold<int>(0, (sum, p) => sum + p.tools.length);
      final runs = timelines.fold<int>(0, (sum, t) => sum + t.runs.length);
      final textUnits = timelines.fold<int>(
        0,
        (sum, t) => sum + t.runs.fold<int>(0, (sum, r) => sum + r.text.length),
      );
      final evicted = timelines.fold<int>(
        0,
        (sum, t) => sum + t.retainedToolIdentityCount,
      );
      final boundMask = _ngCode(
        () {
          final code = rust_ng.ngBoundSettledMask(
            rows: rows,
            tools: tools,
            runs: runs,
            textUnits: textUnits,
            evicted: evicted,
            maxRuns: ChatTimeline.maxRuns,
            maxText: ChatTimeline.maxTextCodeUnits,
            maxEvicted: ChatTimeline.maxEvictedTools,
          );
          if (code < 0) throw StateError('decline');
          return code;
        },
        () =>
            (rows > 256 ? 1 : 0) |
            (tools > 512 ? 2 : 0) |
            (runs > ChatTimeline.maxRuns ? 4 : 0) |
            (textUnits > ChatTimeline.maxTextCodeUnits ? 8 : 0) |
            (evicted > ChatTimeline.maxEvictedTools ? 16 : 0),
      );
      if (boundMask == 0) break;
      _settledPresentation.removeAt(0);
    }
    // Metadata shares retained anchors' lifetime, not an independent journal.
    final retained = <Object>{
      for (final row in [..._priorDisplay, ..._display])
        if (row['_normal_projection_id'] != null) row['_normal_projection_id']!,
      for (final run in _timeline.runs) run.scope,
    };
    final allRetained = <Object>{
      ...retained,
      for (final settled in _settledPresentation) ...[
        for (final row in settled.rows)
          if (row['_normal_projection_id'] != null)
            row['_normal_projection_id']!,
        for (final run in settled.timeline.runs) run.scope,
      ],
    };
    _persistedTurns.removeWhere(
      (_, claim) => !claim.scopes.any(allRetained.contains),
    );
    // Bound address/tool metadata as well as body anchors. Dropping an optional
    // claim leaves received output intact; it never grants reconciliation.
    var addressCount = _persistedTurns.values.fold<int>(
      0,
      (sum, claim) => sum + claim.receipt.rowIds.length,
    );
    while (addressCount > NormalGatewayPersistedTurn.maxRowIds) {
      final first = _persistedTurns.keys.first;
      addressCount -= _persistedTurns.remove(first)!.receipt.rowIds.length;
    }
    for (var i = _receivedOutcomes.length - 1; i >= 0; i--) {
      final fact = _receivedOutcomes[i];
      final scopes = fact.scopes.where(retained.contains).toSet();
      if (scopes.isEmpty) {
        _receivedOutcomes.removeAt(i);
      } else if (scopes.length != fact.scopes.length) {
        _receivedOutcomes[i] = ReceivedScopeOutcome(
          id: fact.id,
          scopes: scopes,
          outcome: fact.outcome,
        );
      }
    }
  }

  void _adoptPreWireHistory(NormalGatewayChatOwner other, String stored) {
    // A verified alias may have observed the conversation after allocation but
    // before the delayed create reply. Only an unused, newer latest observation
    // can replace admission context; a receipt's floor is already immutable.
    if (!_ngBool(
      () => rust_ng.ngAdoptPreWire(
        wireEmitted: wireEmitted,
        hasMarker: _marker != null,
        storedEqual: other.storedSessionId == stored,
        historyKnown: other._historyKnown,
        observationCmp: other._historyObservation.compareTo(
          _historyObservation,
        ),
      ),
      () =>
          !wireEmitted &&
          _marker == null &&
          other.storedSessionId == stored &&
          other._historyKnown &&
          other._historyObservation > _historyObservation,
    )) {
      return;
    }
    _history = other._history.map(Map<String, dynamic>.from).toList();
    _historyConfirmationRows = other._historyConfirmationRows
        .map(Map<String, dynamic>.from)
        .toList();
    _historyKnown = true;
    _historyObservation = other._historyObservation;
    _createdEmptySessionId = null;
    _reconcilePersistedTurns();
    _boundSettledPresentation();
  }

  void _adoptChildObservers(NormalGatewayChatOwner other) {
    // Observer identity is independent of parent admission/presentation. Do not
    // copy the losing parent's turn, timeline or tools along with its children.
    for (final child in other._observedSubagents) {
      _mergeObservedChild(
        child.activity,
        observation: child.observation,
        anchor: child.anchor,
      );
    }
    final visible = [..._subagents, ...other._subagents];
    _subagents.clear();
    for (final child in visible) {
      final index = _observedSubagents.indexWhere(
        (observed) => observed.activity.matchesTask(child),
      );
      if (index >= 0) _mergeVisibleChild(_observedSubagents[index].activity);
    }
  }

  GatewaySubagentActivity _mergeObservedChild(
    GatewaySubagentActivity update, {
    int? observation,
    int? anchor,
  }) {
    final received = observation ?? ++_session._childObservation;
    final index = _observedSubagents.indexWhere(
      (agent) => agent.activity.matchesTask(update),
    );
    final previous = index < 0 ? null : _observedSubagents.removeAt(index);
    final incomingAnchor =
        anchor ?? (update.childSessionId == null ? null : received);
    final incomingIsNewer =
        previous == null || received >= previous.observation;
    final mergeMask = _ngCode(
      () {
        final code = rust_ng.ngChildMergeMask(
          hasPrevious: previous != null,
          incomingNewer: incomingIsNewer,
          prevAnchorPresent: previous?.anchor != null,
          incomingAnchorPresent: incomingAnchor != null,
          incomingAnchorLess:
              incomingAnchor != null &&
              previous?.anchor != null &&
              incomingAnchor < previous!.anchor!,
          anchorsEqual:
              previous?.anchor != null &&
              incomingAnchor != null &&
              previous!.anchor == incomingAnchor,
        );
        if (code < 0) throw StateError('decline');
        return code;
      },
      () {
        final anchorIncoming =
            previous?.anchor == null ||
            (incomingAnchor != null &&
                previous?.anchor != null &&
                incomingAnchor < previous!.anchor!);
        return (previous != null && incomingIsNewer ? 1 : 0) |
            (previous != null && !incomingIsNewer ? 2 : 0) |
            (incomingIsNewer ? 4 : 0) |
            (anchorIncoming ? 8 : 0) |
            (anchorIncoming ||
                    (previous?.anchor != null &&
                        incomingAnchor != null &&
                        previous!.anchor == incomingAnchor)
                ? 16
                : 0);
      },
    );
    final firstAnchor = mergeMask & 8 != 0 ? incomingAnchor : previous!.anchor;
    final firstChild = mergeMask & 16 != 0
        ? update.childSessionId
        : previous!.activity.childSessionId;
    final merged = previous == null
        ? update
        : mergeMask & 1 != 0
        ? previous.activity.merge(update, firstChildSessionId: firstChild)
        : update.merge(previous.activity, firstChildSessionId: firstChild);
    _observedSubagents.add((
      activity: merged,
      observation: mergeMask & 4 != 0 ? received : previous!.observation,
      anchor: firstAnchor,
    ));
    // Bound by recent observation, not which alias happened to win admission.
    _observedSubagents.sort((a, b) => a.observation.compareTo(b.observation));
    if (_observedSubagents.length > 128) _observedSubagents.removeAt(0);
    return merged;
  }

  void _mergeVisibleChild(GatewaySubagentActivity update) {
    final index = _subagents.indexWhere((agent) => agent.matchesTask(update));
    if (index < 0) {
      _subagents.add(update);
    } else {
      _subagents[index] = update;
    }
    if (_subagents.length > 128) _subagents.removeAt(0);
  }

  void _notify({bool meaningfulActivity = false}) {
    final entryGate = _ng2Plan(
      () => rust_ng.ng2NotifyGate(
        phase: 0,
        closed: _session._closed,
        redirected: _redirect != null,
        current: false,
        revisionMatches: false,
        listenerSame: false,
      ),
      () => _session._closed || _redirect != null ? 0 : 1,
      2,
    );
    if (entryGate == 0) return;
    final generation = _generation;
    final revision = ++_notificationRevision;
    // Queue before notifying app-wide readers: a listener's read must join
    // this exact transition, not observe the previous persisted state.
    _recordActivity(meaningfulActivity: meaningfulActivity);
    final state = snapshot;
    for (final entry in _listeners.entries.toList(growable: false)) {
      final current = _current(generation);
      final revisionMatches = revision == _notificationRevision;
      final stepGate = _ng2Plan(
        () => rust_ng.ng2NotifyGate(
          phase: 1,
          closed: false,
          redirected: false,
          current: current,
          revisionMatches: revisionMatches,
          listenerSame:
              current &&
              revisionMatches &&
              identical(_listeners[entry.key], entry.value),
        ),
        () => !current || !revisionMatches
            ? 0
            : identical(_listeners[entry.key], entry.value)
            ? 2
            : 1,
        2,
      );
      if (stepGate == 0) return;
      if (stepGate == 2) entry.value(state);
    }
    final finalGate = _ng2Plan(
      () => rust_ng.ng2NotifyFinal(
        current: _current(generation),
        revisionMatches: revision == _notificationRevision,
      ),
      () => _current(generation) && revision == _notificationRevision ? 1 : 0,
      1,
    );
    if (finalGate == 1) {
      _session.onActivityChanged?.call();
    }
  }

  void _recordActivity({
    int? updatedAtEpochMs,
    String? restoredLocalId,
    bool meaningfulActivity = false,
  }) {
    final id = turnId;
    if (_session._closed || id == null) return;
    // Reservation/preparation is not submitted work. In particular, opening a
    // chat or cancelling preparation must not resurrect its preceding turn.
    final stateCode = _ng2Plan(
      () => rust_ng.ng2ActivityState(
        phase: phase.index,
        pendingInput: _pendingInput.isNotEmpty,
      ),
      () {
        final state = switch (phase) {
          NormalGatewayTurnPhase.idle ||
          NormalGatewayTurnPhase.preparing => null,
          NormalGatewayTurnPhase.submitting =>
            OperationalActivityState.submitted,
          NormalGatewayTurnPhase.running => OperationalActivityState.running,
          NormalGatewayTurnPhase.reconciling =>
            OperationalActivityState.reconciling,
          NormalGatewayTurnPhase.reconciledUnknown =>
            OperationalActivityState.unknown,
          NormalGatewayTurnPhase.completed =>
            OperationalActivityState.completed,
          NormalGatewayTurnPhase.failed => OperationalActivityState.failed,
        };
        if (state == null) return 0;
        final active = const {
          OperationalActivityState.submitted,
          OperationalActivityState.running,
          OperationalActivityState.reconciling,
        }.contains(state);
        final effective = active && _pendingInput.isNotEmpty
            ? OperationalActivityState.needsInput
            : state;
        return switch (effective) {
          OperationalActivityState.submitted => 1,
          OperationalActivityState.running => 2,
          OperationalActivityState.needsInput => 3,
          OperationalActivityState.reconciling => 4,
          OperationalActivityState.unknown => 5,
          OperationalActivityState.completed => 6,
          OperationalActivityState.failed => 7,
        };
      },
      7,
    );
    if (stateCode == 0) return;
    final effectiveState = switch (stateCode) {
      1 => OperationalActivityState.submitted,
      2 => OperationalActivityState.running,
      3 => OperationalActivityState.needsInput,
      4 => OperationalActivityState.reconciling,
      5 => OperationalActivityState.unknown,
      6 => OperationalActivityState.completed,
      _ => OperationalActivityState.failed,
    };
    final active =
        stateCode == 1 || stateCode == 2 || stateCode == 4 || stateCode == 3;
    final previous = _lastActivityRecord;
    final local =
        restoredLocalId ??
        (previous?.turnId == id ? previous!.localSessionId : localSessionId);
    final unchanged =
        _ng2Plan(
          () => rust_ng.ng2ActivityUnchanged(
            hasPrevious: previous != null,
            turnEqual: previous != null && previous.turnId == id,
            localEqual: previous != null && previous.localSessionId == local,
            storedEqual:
                previous != null && previous.storedSessionId == storedSessionId,
            lineageEqual:
                previous != null && previous.lineageRootId == _lineageRootId,
            stateEqual: previous != null && previous.state == effectiveState,
          ),
          () =>
              previous != null &&
                  previous.turnId == id &&
                  previous.localSessionId == local &&
                  previous.storedSessionId == storedSessionId &&
                  previous.lineageRootId == _lineageRootId &&
                  previous.state == effectiveState
              ? 1
              : 0,
          1,
        ) ==
        1;
    final now = _session._activityNowEpochMs();
    final heartbeatMask = _ng2Plan(
      () => rust_ng.ng2ActivityHeartbeat(
        unchanged: unchanged,
        active: active,
        meaningful: meaningfulActivity,
        elapsedMs: unchanged ? now - previous!.updatedAtEpochMs : 0,
        intervalMs: NormalGatewayApplicationSession
            .activityHeartbeatInterval
            .inMilliseconds,
      ),
      () {
        final heartbeat =
            unchanged &&
            active &&
            meaningfulActivity &&
            now - previous!.updatedAtEpochMs >=
                NormalGatewayApplicationSession
                    .activityHeartbeatInterval
                    .inMilliseconds;
        final early = unchanged && !heartbeat;
        return (heartbeat ? 1 : 0) |
            (early ? 2 : 0) |
            (early && meaningfulActivity ? 4 : 0);
      },
      7,
    );
    final heartbeat = heartbeatMask & 1 != 0;
    if (heartbeatMask & 2 != 0) {
      if (heartbeatMask & 4 != 0) _session._retryActivity();
      return;
    }
    final updatedPick = _ng2Plan(
      () => rust_ng.ng2ActivityUpdatedPick(
        hasExplicit: updatedAtEpochMs != null,
        unchanged: unchanged,
        heartbeat: heartbeat,
      ),
      () => updatedAtEpochMs != null
          ? 0
          : unchanged && !heartbeat
          ? 1
          : 2,
      2,
    );
    final record = OperationalActivityRecord(
      scope: _session.scope,
      localSessionId: local,
      storedSessionId: storedSessionId,
      lineageRootId: _lineageRootId,
      turnId: id,
      state: effectiveState,
      updatedAtEpochMs: switch (updatedPick) {
        0 => updatedAtEpochMs!,
        1 => previous!.updatedAtEpochMs,
        _ => now,
      },
    );
    _lastActivityRecord = record;
    // Activity is an optional index, never a prerequisite for submitting,
    // settling or recovering real work. New unchanged progress observations
    // are heartbeat-bounded; dirty retries have a separate bounded cooldown.
    _session._recordActivity(record);
  }

  bool _current(int generation) => _ngBool(
    () => rust_ng.ngCurrent(
      closed: _session._closed,
      redirected: _redirect != null,
      generationEqual: generation == _generation,
    ),
    () => !_session._closed && _redirect == null && generation == _generation,
  );

  bool _submissionCurrent(int generation) {
    if (_handoffRejection != null) throw _handoffRejection!;
    return _current(generation);
  }

  /// Synchronous admission across duplicate routes and both durable/local ids.
  Object? reserve() {
    if (_redirect != null) return _root.reserve();
    if (_ngBool(
      () => rust_ng.ngReserveRefused(
        closed: _session._closed,
        initialized: _session._initialized,
        active: snapshot.hasActiveTurn,
        steerFlight: _steerFlight != null,
      ),
      () =>
          _session._closed ||
          !_session._initialized ||
          snapshot.hasActiveTurn ||
          _steerFlight != null,
    )) {
      return null;
    }
    _generation++;
    turnId = const Uuid().v4();
    _voiceTerminal = null;
    _voicePublicFinal = null;
    _voiceFinalKnown = false;
    _voiceCompletionSeen = false;
    _reservation = Object();
    phase = NormalGatewayTurnPhase.preparing;
    wireEmitted = false;
    _wireTurnId = null;
    _sawResponseActivity = false;
    _ownedSuccessfulCompletion = false;
    _activityChildren.clear();
    _error = null;
    _status = null;
    // A new turn supersedes the last one's failure.
    _failureFrame = null;
    _notify();
    return _reservation;
  }

  void cancelPreparation(Object reservation) {
    if (_redirect != null) return _root.cancelPreparation(reservation);
    if (_ngBool(
      () => rust_ng.ngCancelRefused(
        identical: identical(_reservation, reservation),
        phase: phase.index,
      ),
      () =>
          !identical(_reservation, reservation) ||
          phase != NormalGatewayTurnPhase.preparing,
    )) {
      return;
    }
    _reservation = null;
    phase = NormalGatewayTurnPhase.idle;
    _notify();
  }

  bool get canSteer => _redirect != null
      ? _root.canSteer
      : _ngBool(
          () => rust_ng.ngCanSteer(
            hasAccount: _session.hasCurrentAccount,
            phase: phase.index,
            wireEmitted: wireEmitted,
            settling: _settling,
            terminalGeneration: _terminalReceipt == null
                ? 0
                : (_terminalReceipt!.generation == _generation ? 1 : 2),
            steerFlight: _steerFlight != null,
          ),
          () =>
              _session.hasCurrentAccount &&
              phase == NormalGatewayTurnPhase.running &&
              wireEmitted &&
              !_settling &&
              _terminalReceipt?.generation != _generation &&
              _steerFlight == null,
        );

  /// Slash commands are a transport capability, not a turn capability: an
  /// in-flight turn keeps the same plain-text steer contract from #191.
  bool get slashCommandsSupported => _session.slashCommandsSupported;

  Future<SlashCommandCatalog> fetchSlashCommands() {
    return _session.fetchSlashCommands(localSessionId: localSessionId);
  }

  Future<SlashCommandResult> runSlashCommand(String command) {
    return _session.runSlashCommand(
      localSessionId: localSessionId,
      command: command,
    );
  }

  /// One steering flight per app-owned chat, including duplicate routes and
  /// local/stored aliases. This is guidance for the existing turn, not a new
  /// prompt reservation, completion receipt or permission to resend.
  Future<bool> steer(String text) async {
    final guidance = text.trim();
    final entryGate = _ng2Plan(
      () => rust_ng.ng2SteerEntry(
        redirected: _redirect != null,
        canSteer: _redirect == null && canSteer,
        guidanceEmpty: _redirect == null && guidance.isEmpty,
        sendNull:
            _redirect == null &&
            canSteer &&
            guidance.isNotEmpty &&
            _session._steer == null,
      ),
      () => _redirect != null
          ? 0
          : !canSteer || guidance.isEmpty
          ? 1
          : _session._steer == null
          ? 2
          : 3,
      3,
    );
    if (entryGate == 0) return _root.steer(text);
    if (entryGate == 1) return false;
    final send = _session._steer;
    if (entryGate == 2) {
      throw StateError('This gateway does not support steering');
    }
    final generation = _generation;
    final flight = _steerFlight = Object();
    _notify();
    try {
      final preGate = _ng2Plan(
        () => rust_ng.ng2SteerConfirm(
          phase: 0,
          current: _current(generation),
          active: snapshot.hasActiveTurn,
          accepted: false,
          settling: false,
          terminalGeneration: false,
        ),
        () => !_current(generation) || !snapshot.hasActiveTurn ? 0 : 1,
        1,
      );
      if (preGate == 0) return false;
      final accepted = await send!(sessionId: localSessionId, text: guidance);
      final acceptedGate = _ng2Plan(
        () => rust_ng.ng2SteerConfirm(
          phase: 1,
          current: false,
          active: false,
          accepted: accepted,
          settling: false,
          terminalGeneration: false,
        ),
        () => !accepted ? 0 : 1,
        1,
      );
      if (acceptedGate == 0) return false;
      final confirmGate = _ng2Plan(
        () => rust_ng.ng2SteerConfirm(
          phase: 2,
          current: _current(generation),
          active: snapshot.hasActiveTurn,
          accepted: false,
          settling: _settling,
          terminalGeneration: _terminalReceipt?.generation == generation,
        ),
        () =>
            !_current(generation) ||
                !snapshot.hasActiveTurn ||
                _settling ||
                _terminalReceipt?.generation == generation
            ? 0
            : 1,
        1,
      );
      if (confirmGate == 0) {
        // The server queued it, but this ended/replaced run can no longer
        // confirm a live handoff. Keep the caller's draft; never claim a
        // rejection or automatically resend an already accepted instruction.
        // A terminal stays decisive if settlement persistence must retry.
        throw StateError('The run ended before steering could be confirmed.');
      }
      // Confirmed guidance advances this turn's response scope: the
      // pre-steer completion receipt no longer proves the current scope.
      // A later matching completion can re-establish it.
      _ownedSuccessfulCompletion = false;
      // Place guidance before the live response, but do not make it a new
      // prompt boundary. A reused preview can later remove that response's
      // placeholder; ingress still finds the assistant across this row.
      final assistant = _display.lastIndexWhere(
        (row) => row['role'] == 'assistant',
      );
      final insertIndex = _ng2Plan(
        () => rust_ng.ng2SteerInsert(
          assistantIndex: assistant,
          len: _display.length,
        ),
        () => assistant < 0 ? _display.length : assistant,
        _display.length,
      );
      _display.insert(insertIndex, {
        'role': 'user',
        'display_kind': 'steer',
        'content': guidance,
        ChatMessageTime.observedAtKey: DateTime.now().millisecondsSinceEpoch,
        ChatMessageTime.sourceKey: 'sent',
        '_normal_projection_id': const Uuid().v4(),
      });
      return true;
    } finally {
      if (identical(_steerFlight, flight)) {
        _steerFlight = null;
        _notify();
      }
    }
  }

  /// An interrupt ack is not a terminal receipt. Keep the marker active until
  /// the terminal event or an authoritative resume/history reconciliation.
  Future<bool> interrupt() async {
    final gate = _ng2Plan(
      () => rust_ng.ng2InterruptGate(
        redirected: _redirect != null,
        active: _redirect == null && snapshot.hasActiveTurn,
        wireEmitted: _redirect == null && wireEmitted,
        hasClient:
            _redirect == null &&
            snapshot.hasActiveTurn &&
            wireEmitted &&
            _session.client != null,
      ),
      () => _redirect != null
          ? 0
          : !snapshot.hasActiveTurn || !wireEmitted
          ? 1
          : 2,
      2,
    );
    if (gate == 0) return _root.interrupt();
    if (gate == 1) return false;
    return await _session.client?.interruptPrompt(sessionId: localSessionId) ??
        false;
  }

  /// The boundary at which a prepared submission leaves the route. Nothing
  /// below captures screen state; even a route disposed during write-ahead
  /// cannot drop callbacks, clear activity or close the client.
  Future<void> submitPrepared({
    required Object reservation,
    PreparedImageAttempt? imageAttempt,
    required String text,
    required String localContent,
    NormalGatewayPromptSubmit? submit,
    String? knownStoredSessionId,
    String? rawDraftText,
    bool canRestoreDraft = false,
    ComposerDraftHandle? draftHandle,
    bool Function()? maySubmit,
    Future<bool> Function()? beforeSend,
    void Function()? onAccepted,
    Map<String, Object?> promptParams = const {},
  }) async {
    if (_redirect != null) {
      return _root.submitPrepared(
        reservation: reservation,
        imageAttempt: imageAttempt,
        text: text,
        localContent: localContent,
        submit: submit,
        knownStoredSessionId: knownStoredSessionId,
        rawDraftText: rawDraftText,
        canRestoreDraft: canRestoreDraft,
        draftHandle: draftHandle,
        maySubmit: maySubmit,
        beforeSend: beforeSend,
        onAccepted: onAccepted,
        promptParams: promptParams,
      );
    }
    if (!identical(_reservation, reservation) ||
        phase != NormalGatewayTurnPhase.preparing) {
      throw StateError('Submission reservation is no longer owned.');
    }
    _reservation = null;
    final generation = _generation;
    _draftToRestore = rawDraftText;
    _draftRestoreAllowed = canRestoreDraft;
    _draftHandle = draftHandle;
    phase = NormalGatewayTurnPhase.submitting;
    // A newer turn's baseline cannot retroactively correlate an older,
    // genuinely received unknown-floor reply retained in the same projection.
    final protectUnknownPresentation =
        _floor == null && _hasReceivedPresentation;
    _priorDisplay.addAll(_display);
    if (_priorDisplay.length > 256) {
      _priorDisplay.removeRange(0, _priorDisplay.length - 256);
    }
    _display.clear();
    _tools.clear();
    _subagents.clear();
    _pendingInput.clear();
    _withdrawAttention();
    _display.add({
      'role': 'user',
      'content': localContent,
      AndroidPromptContext.localUserTextKey: true,
      '_normal_projection_id': const Uuid().v4(),
    });
    _display.add({
      'role': 'assistant',
      'content': '',
      '_normal_projection_id': const Uuid().v4(),
      '_gateway_pending_response': true,
    });
    _receivedObservation = null;
    _boundSettledPresentation();
    _notify();
    try {
      if (beforeSend != null && !await beforeSend()) {
        throw StateError('Notification admission revoked');
      }
      if (!_submissionCurrent(generation) || maySubmit?.call() == false) {
        throw StateError('Prompt admission revoked');
      }
      if (storedSessionId == null && knownStoredSessionId != null) {
        _session._bind(this, knownStoredSessionId);
      }
      if (storedSessionId == null) {
        await _session.client!.ensureSession(
          localSessionId,
          workingDirectory: workingDirectory,
        );
        if (!_submissionCurrent(generation)) return;
        if (maySubmit?.call() == false) {
          throw StateError('Voice admission revoked');
        }
        final stored = _session.client!.storedSessionKeyFor(localSessionId);
        if (stored == null) {
          throw StateError('No durable session binding before submit.');
        }
        _session._bind(this, stored);
      }
      if (!_submissionCurrent(generation)) return;
      if (maySubmit?.call() == false) {
        throw StateError('Voice admission revoked');
      }
      // Allocation-time emptiness is consumed once, unless a newer verified
      // alias observation has superseded it. Resume/unknown/404 are never empty.
      final createdEmpty = _createdEmptySessionId == storedSessionId;
      _createdEmptySessionId = null;
      if (!_historyKnown && !createdEmpty) {
        final stored = storedSessionId!;
        final baseline = await _readAdmissionBaseline(stored);
        if (beforeSend != null && !await beforeSend()) {
          throw StateError('Notification admission revoked');
        }
        if (!_submissionCurrent(generation)) return;
        if (maySubmit?.call() == false) {
          throw StateError('Voice admission revoked');
        }
        if (stored == storedSessionId && baseline != null) {
          _acceptHistory(baseline);
        }
      }
      _floor = protectUnknownPresentation
          ? null
          : _historyKnown
          ? _numericFloor(_history)
          : createdEmpty
          ? 0
          : null;
      _historyKnown = false;
      if (!_submissionCurrent(generation)) return;
      if (maySubmit?.call() == false) {
        throw StateError('Voice admission revoked');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      _marker = NormalGatewayPendingMarker(
        scope: _session.scope,
        localSessionId: localSessionId,
        storedSessionId: storedSessionId!,
        turnId: turnId!,
        rowFloor: _floor,
        phase: 'write_ahead',
        createdAt: now,
        updatedAt: now,
      );
      await _session.pendingStore.put(_marker!);
      if (beforeSend != null && !await beforeSend()) {
        throw StateError('Notification admission revoked');
      }
      if (!_submissionCurrent(generation)) return;
      if (maySubmit?.call() == false) {
        throw StateError('Voice admission revoked');
      }
      _submissionPending = true;
      final NormalGatewayPromptSubmit submitPrompt =
          submit ??
          (!_session._usesClientSubmit || _session.client == null
              ? _session._submit
              : ({
                  required String sessionId,
                  required String text,
                  required StreamCallback onEvent,
                  required void Function() onSent,
                }) => _session.client!.submitPrompt(
                  sessionId: sessionId,
                  submissionId: imageAttempt?.id,
                  beforeLegacy: imageAttempt?.beforeLegacy,
                  onReceipt: imageAttempt?.receipt,
                  extraParams: promptParams,
                  text: text,
                  onEvent: onEvent,
                  onSent: onSent,
                  onAccepted: () {
                    if (_current(generation)) onAccepted?.call();
                  },
                  beforeSend: beforeSend,
                  maySend: () =>
                      _current(generation) &&
                      (imageAttempt == null ||
                          (_session.hasCurrentAccount &&
                              storedSessionId != null &&
                              PreparedImageTarget(
                                    _session.connection,
                                    storedSessionId!,
                                    PreparedImageTransport.classicRefs,
                                  ).key ==
                                  imageAttempt.entry.target.key)) &&
                      snapshot.hasActiveTurn &&
                      maySubmit?.call() != false,
                ));
      await submitPrompt(
        sessionId: localSessionId,
        text: text,
        // Production ingress is the global observer; the seam feeds exactly
        // the same reducer, rather than bypassing the owner in widget tests.
        onEvent: submit == null
            ? (_) {}
            : (event) {
                if (_current(generation)) _event(event);
              },
        onSent: () {
          if (!_current(generation) || !snapshot.hasActiveTurn) return;
          wireEmitted = true;
          for (final row in _display.where((row) => row['role'] == 'user')) {
            ChatMessageTime.observe(row, source: ChatMessageTimeSource.sent);
          }
          invalidateDraftRecovery();
          phase = NormalGatewayTurnPhase.running;
          _marker = _marker!.withPhase('emitted');
          // The write-ahead receipt already covers this crash window. Failure
          // to update its phase must not convert a sent prompt to a rejection.
          unawaited(
            _session.pendingStore.put(_marker!).catchError((Object _) {}),
          );
          _notify();
        },
      );
      if (_current(generation)) _submissionPending = false;
      final finishCode = _ngCode(
        () => rust_ng.ngSubmitFinishCode(
          current: _current(generation),
          active: snapshot.hasActiveTurn,
          settling: _settling,
        ),
        () => _current(generation) && snapshot.hasActiveTurn && !_settling
            ? 1
            : 0,
      );
      if (finishCode != 1) return;
      // A completed RPC future is NOT terminal evidence (including test seams).
      phase = NormalGatewayTurnPhase.reconciling;
      _notify();
      requestRecovery();
    } catch (error) {
      final catchCode = _ngCode(
        () {
          final code = rust_ng.ngSubmitCatchCode(
            handoffPresent: _handoffRejection != null,
            current: _current(generation),
            active: snapshot.hasActiveTurn,
            settling: _settling,
            wireEmitted: wireEmitted,
            streamTerminalError:
                error is JsonRpcError && error.reason == 'stream_terminal',
          );
          if (code < 0) throw StateError('decline');
          return code;
        },
        () => _handoffRejection != null
            ? 0
            : (!_current(generation) || !snapshot.hasActiveTurn || _settling)
            ? 1
            : wireEmitted
            ? (error is JsonRpcError && error.reason == 'stream_terminal'
                  ? 3
                  : 2)
            : 4,
      );
      if (catchCode == 0) throw _handoffRejection!;
      if (_current(generation)) _submissionPending = false;
      if (catchCode == 1) return;
      if (catchCode == 2 || catchCode == 3) {
        phase = NormalGatewayTurnPhase.reconciling;
        if (catchCode == 2) _error = error.toString();
        _notify();
        requestRecovery();
        return;
      }
      await _settle(false, error.toString(), generation: generation);
      rethrow;
    }
  }

  Future<_GatewayHistoryObservation?> _readAdmissionBaseline(
    String stored,
  ) async {
    final read = Completer<_GatewayHistoryObservation?>();
    _baselineRead = read;
    _baselineTimer = Timer(
      const Duration(seconds: 2),
      () => read.complete(null),
    );
    // A late response may finish after timeout, wire emission or close. It
    // resolves only this read, never mutates the owner's baseline/history.
    unawaited(
      _readLatestHistory(stored).then(
        (rows) {
          if (!read.isCompleted) read.complete(rows);
        },
        onError: (Object _, StackTrace _) {
          if (!read.isCompleted) read.complete(null);
        },
      ),
    );
    try {
      return await read.future;
    } finally {
      _baselineTimer?.cancel();
      _baselineTimer = null;
      _baselineRead = null;
    }
  }

  void _restore(NormalGatewayPendingMarker marker) {
    final restoreCode = _ngCode(
      () => rust_ng.ngRestoreCode(
        hasMarker: _marker != null,
        sameKey: _marker?.key == marker.key,
      ),
      () => _marker == null ? 0 : (_marker!.key == marker.key ? 1 : 2),
    );
    if (restoreCode != 0) {
      if (restoreCode == 2) {
        _additionalRestoredMarkers[marker.key] = marker;
        _floor = null; // ambiguous receipts have no single known boundary
      }
      return;
    }
    _generation++;
    turnId = marker.turnId;
    _floor = marker.rowFloor;
    _marker = marker;
    // Even write_ahead may have emitted before process death. Never resend.
    wireEmitted = true;
    phase = NormalGatewayTurnPhase.reconciling;
    _recordActivity(
      updatedAtEpochMs: marker.updatedAt,
      restoredLocalId: marker.localSessionId,
    );
  }

  void _event(StreamEvent event) {
    // Event routing gate plan (Rust `ng_event_gate_code`): 0 drop
    // closed, 1 auxiliary, 2 interactive, 3 subagent, 4 detached
    // failure, 5 drop main gate, 6 continue to the body. Flags
    // behind earlier branches are guarded false, mirroring the
    // original short-circuits.
    final eventClosed = _session._closed;
    final plan = eventClosed
        ? const <String, dynamic>{}
        : _eventPlan(event.type);
    final eventAuxiliary = plan['auxiliary'] == true;
    final eventInteractive = plan['interactive'] == true;
    final eventSubagent = plan['subagent'] == true;
    final eventFailure = plan['failure'] == true;
    final eventRouted = eventAuxiliary || eventInteractive || eventSubagent;
    final eventActive = !eventClosed && !eventRouted && snapshot.hasActiveTurn;
    final eventPreparing =
        eventActive && phase == NormalGatewayTurnPhase.preparing;
    final eventWire = eventActive && !eventPreparing && wireEmitted;
    final eventSettling =
        eventActive && !eventPreparing && eventWire && _settling;
    final eventReceipt =
        eventActive &&
        !eventPreparing &&
        eventWire &&
        !eventSettling &&
        _terminalReceipt != null;
    final eventGate = _ngCode(
      () {
        final code = rust_ng.ngEventGateCode(
          closed: eventClosed,
          auxiliary: eventAuxiliary,
          interactive: eventInteractive,
          subagent: eventSubagent,
          failureFrame: eventFailure,
          active: eventActive,
          preparing: eventPreparing,
          wireEmitted: eventWire,
          settling: eventSettling,
          terminalReceiptPresent: eventReceipt,
        );
        if (code < 0 || code > 6) throw StateError('decline');
        return code;
      },
      () => eventClosed
          ? 0
          : eventAuxiliary
          ? 1
          : eventInteractive
          ? 2
          : eventSubagent
          ? 3
          : eventFailure && !eventActive
          ? 4
          : !eventActive ||
                eventPreparing ||
                !eventWire ||
                eventSettling ||
                eventReceipt
          ? 5
          : 6,
    );
    if (eventGate == 0) return;
    // Context compression moved the chat to a continuation session: its
    // Kanban dock must count cards stamped with the new id as well. Told at
    // once, because an idle chat's session.info goes no further below.
    if (event.type == 'session.info' && _observeStoredSessionId(event.data)) {
      _notify();
    }
    // manage_catalog install cards: the chat screen draws and answers them.
    if (eventGate == 1) {
      _auxiliaryEvents.add(event);
      if (_auxiliaryEvents.length > 20) _auxiliaryEvents.removeAt(0);
      _notifyAuxiliary(event);
      _notify();
      return;
    }
    if (eventGate == 2) {
      final id =
          event.data['server_request_id']?.toString() ??
          event.data['request_id']?.toString() ??
          event.data['id']?.toString();
      // Interactive mask (Rust `ng_event_interactive_mask`):
      // bit0 input update, bit1 clarify empty, bit2 clarify
      // replace, bit3 clarify notify+return, bit4 cancel park,
      // bit5 cancel withdraw, bit6 pending store. The pure
      // remaining/previous reads happen before the mask; flags
      // behind the clarify return are guarded false.
      final interactiveInputUpdate = plan['input_update'] == true;
      final interactiveClarify = plan['clarify_remaining'] == true;
      final rawRemaining = interactiveClarify ? event.data['remaining'] : null;
      final remaining = rawRemaining is List
          ? rawRemaining.map((value) => value.toString()).toSet()
          : <String>{};
      final previous = interactiveClarify ? _pendingInput[id] : null;
      final questions = previous?.data['questions'];
      final interactiveRemainingEmpty = interactiveClarify && remaining.isEmpty;
      final interactivePrevious =
          interactiveClarify && remaining.isNotEmpty && previous != null;
      final interactiveCancel =
          !interactiveClarify && plan['cancel_expire'] == true;
      final interactiveMask = _ngCode(
        () {
          final code = rust_ng.ngEventInteractiveMask(
            inputUpdate: interactiveInputUpdate,
            clarifyRemaining: interactiveClarify,
            remainingEmpty: interactiveRemainingEmpty,
            previousPresent: interactivePrevious,
            questionsList: interactivePrevious && questions is List,
            cancelExpire: interactiveCancel,
            settledFalse: interactiveCancel && event.data['settled'] == false,
            idPresent: !interactiveClarify && !interactiveCancel && id != null,
          );
          if (code < 0 || code > 127) throw StateError('decline');
          return code;
        },
        () =>
            (interactiveInputUpdate ? 1 : 0) |
            (interactiveClarify && remaining.isEmpty ? 2 : 0) |
            (interactiveClarify &&
                    remaining.isNotEmpty &&
                    previous != null &&
                    questions is List
                ? 4
                : 0) |
            (interactiveClarify ? 8 : 0) |
            (interactiveCancel && event.data['settled'] == false ? 16 : 0) |
            (interactiveCancel && event.data['settled'] != false ? 32 : 0) |
            (!interactiveClarify && !interactiveCancel && id != null ? 64 : 0),
      );
      if (interactiveMask & 1 != 0) {
        _inputUpdates.add(event);
        if (_inputUpdates.length > 64) _inputUpdates.removeAt(0);
      }
      if (interactiveMask & 2 != 0) {
        _pendingInput.remove(id);
        _withdrawAttention(id);
      } else if (interactiveMask & 4 != 0) {
        _pendingInput[id!] = StreamEvent(
          type: previous!.type,
          data: {
            ...previous.data,
            'questions': (questions as List)
                .where(
                  (question) =>
                      question is Map &&
                      remaining.contains(question['qid']?.toString()),
                )
                .toList(),
          },
          sessionId: previous.sessionId,
        );
      }
      if (interactiveMask & 8 != 0) {
        _notify();
        return;
      }
      if (interactiveMask & 16 != 0) {
        _pendingInput.remove(id);
        // Only this client's copy went (its socket closed): the server may
        // still wait, so the notification stays up for a redelivery.
        _parkAttention(id);
      } else if (interactiveMask & 32 != 0) {
        _pendingInput.remove(id);
        _withdrawAttention(id);
      } else if (interactiveMask & 64 != 0) {
        _pendingInput[id!] = event;
        if (_pendingInput.length > 64) {
          _pendingInput.remove(_pendingInput.keys.first);
        }
        _notifyAttention(event, id);
      }
      _notify();
      return;
    }
    if (eventGate == 3) {
      // Child observers can settle after the parent turn. Updating them must
      // neither reopen/resubmit the parent nor require its active wire receipt.
      final update = GatewaySubagentActivity.fromGatewayEvent(
        event.type,
        event.data,
      );
      // Subagent mask (Rust `ng_event_subagent_mask`): bit0
      // presentation, bit1 add child, bit2 replace child, bit3
      // status subagent, bit4 status null, bit5 meaningful
      // notify. Judged after the merges, which neither read the
      // presentation flag nor the status; the active-after flag
      // predicts the child list after the add/replace exactly.
      GatewaySubagentActivity? merged;
      var activityIndex = -1;
      var subagentPresentation = false;
      var subagentCurrent = false;
      if (update != null) {
        subagentPresentation = snapshot.hasActiveTurn && wireEmitted;
        final known = _observedSubagents.any(
          (child) => child.activity.matchesTask(update),
        );
        activityIndex = _activityChildren.indexWhere(
          (child) => child.matchesTask(update),
        );
        subagentCurrent =
            snapshot.hasActiveTurn &&
            wireEmitted &&
            (event.turnId == null || event.turnId == _wireTurnId) &&
            (activityIndex >= 0 || event.type == 'subagent.start' && !known);
        merged = _mergeObservedChild(update);
        _mergeVisibleChild(merged);
      }
      final subagentMergedComplete = update != null && merged!.isComplete;
      final subagentStatusGate =
          subagentCurrent &&
          (!subagentMergedComplete || _status?.kind == 'subagent');
      final subagentActiveAfter =
          subagentStatusGate &&
          (!merged!.isComplete ||
              _activityChildren.asMap().entries.any(
                (entry) =>
                    entry.key != activityIndex && !entry.value.isComplete,
              ));
      final subagentMask = _ngCode(
        () {
          final code = rust_ng.ngEventSubagentMask(
            updatePresent: update != null,
            presentation: update != null && subagentPresentation,
            current: update != null && subagentCurrent,
            activityIndexNegative: subagentCurrent && activityIndex < 0,
            mergedComplete: subagentMergedComplete,
            statusKindSubagent:
                subagentCurrent &&
                subagentMergedComplete &&
                _status?.kind == 'subagent',
            activeAfter: subagentActiveAfter,
          );
          if (code < 0 || code > 63) throw StateError('decline');
          return code;
        },
        () =>
            (update != null && subagentPresentation ? 1 : 0) |
            (subagentCurrent && activityIndex < 0 ? 2 : 0) |
            (subagentCurrent && activityIndex >= 0 ? 4 : 0) |
            (subagentStatusGate && subagentActiveAfter ? 8 : 0) |
            (subagentStatusGate && !subagentActiveAfter ? 16 : 0) |
            (update != null ? 32 : 0),
      );
      if (subagentMask & 1 != 0) {
        _hasTurnSubagentPresentation = true;
      }
      if (merged != null) {
        if (subagentMask & 2 != 0) {
          _activityChildren.add(merged);
        } else if (subagentMask & 4 != 0) {
          _activityChildren[activityIndex] = merged;
        }
        if (subagentMask & 24 != 0) {
          final active = _activityChildren
              .where((task) => !task.isComplete)
              .lastOrNull;
          _status = subagentMask & 16 != 0
              ? null
              : GatewayTurnStatus(kind: 'subagent', text: active!.goal);
        }
      }
      _notify(meaningfulActivity: subagentMask & 32 != 0);
      return;
    }
    final failureFrame = eventFailure;
    if (eventGate == 4) {
      // No turn is live here: a turn that settled on the server after this
      // client let go of it (detached) failed. The chat's failure card
      // still has to say so (and offer Retry / Switch to).
      _keepFailureFrame(event, detached: true);
      _notify();
      return;
    }
    if (eventGate == 5) return;
    final wireTurn = event.turnId;
    final terminal = plan['terminal'] == true;
    // Wire ownership mask (Rust `ng_event_wire_mask`): bit0 adopt
    // the wire id, bit1 keep the failure frame, bit2 owns the
    // response, bit3 ambiguous completion, bit4 drop. A terminal
    // cannot establish ownership: it may be A's delayed bookend
    // arriving after B's onSent, before B has emitted activity.
    final wirePresent = wireTurn != null;
    final wireSettled = wirePresent && _settledWireTurnIds.contains(wireTurn);
    final wireIdPresent = _wireTurnId != null;
    final wireIdEqual = wirePresent && wireIdPresent && _wireTurnId == wireTurn;
    final wireComplete = event.type == 'message.complete';
    final wireSaw = !wirePresent && _sawResponseActivity;
    final wireMask = _ngCode(
      () {
        final code = rust_ng.ngEventWireMask(
          wireTurnPresent: wirePresent,
          settledContains: wireSettled,
          wireIdPresent: wireIdPresent,
          wireIdEqual: wireIdEqual,
          terminal: terminal,
          failureFrame: failureFrame,
          messageComplete: wireComplete,
          sawResponseActivity: wireSaw,
        );
        if (code < 0 || code > 31) throw StateError('decline');
        return code;
      },
      () {
        if (wireSettled || (wirePresent && wireIdPresent && !wireIdEqual)) {
          return 16;
        }
        final adopt = wirePresent && !wireIdPresent && !terminal;
        final owns = wirePresent ? (wireIdEqual || adopt) : wireSaw;
        return (adopt ? 1 : 0) |
            (failureFrame ? 2 : 0) |
            (owns ? 4 : 0) |
            (wireComplete && !owns ? 8 : 0);
      },
    );
    if (wireMask & 16 != 0) return;
    if (wireMask & 1 != 0) _wireTurnId ??= wireTurn;
    // The live turn's failure, for the card once the turn has settled as
    // failed (a later success never shows it).
    if (wireMask & 2 != 0) _keepFailureFrame(event, detached: false);
    final ownsResponse = wireMask & 4 != 0;
    if (wireMask & 8 != 0) {
      // An ambiguous trailing completion may trigger reconciliation, but must
      // not write A's text or timeline into B before B establishes activity.
      requestRecovery();
      return;
    }
    // Body mask (Rust `ng_event_body_mask`): bit0 revoke, bit1
    // reconciling back to running, bit2 assistant scaffold, bit3
    // received observation. The reasoning parse is pure, so it is
    // computed before the mask; the object itself stays in Dart.
    final bodyPlan = plan['body'] == true;
    final bodyResume = plan['reconciling_resume'] == true;
    final bodyObservation = plan['observation'] == true;
    final bodyHasAssistant = _display.any((row) => row['role'] == 'assistant');
    final reasoning = GatewayReasoningUpdate.fromGatewayEvent(
      event.type,
      event.data,
    );
    final bodyPhase = phase.index;
    final bodyMask = _ngCode(
      () {
        final code = rust_ng.ngEventBodyMask(
          terminal: terminal,
          body: bodyPlan,
          phase: bodyPhase,
          reconcilingResume: bodyResume,
          hasAssistantRow: bodyHasAssistant,
          reasoningPresent: reasoning != null,
          observation: bodyObservation,
        );
        if (code < 0 || code > 15) throw StateError('decline');
        return code;
      },
      () =>
          (!terminal && bodyPlan ? 1 : 0) |
          (bodyPhase == 4 && bodyResume ? 2 : 0) |
          (!bodyHasAssistant && bodyPlan ? 4 : 0) |
          (reasoning != null || bodyObservation ? 8 : 0),
    );
    if (bodyMask & 1 != 0) {
      // New body activity after a completion is not covered by that earlier
      // persistence proof. A subsequent valid completion may establish a new
      // exact scope claim; lifecycle/status-only updates do not revoke it.
      _persistedTurns.remove(turnId);
      _voiceFinalKnown = false;
      _voicePublicFinal = null;
      _sawResponseActivity = true;
      _ownedSuccessfulCompletion = false;
    }
    if (bodyMask & 2 != 0) {
      phase = NormalGatewayTurnPhase.running;
    }
    // A restored running turn can receive guidance before assistant activity.
    // A user-only projection must not prevent its response scaffold.
    if (bodyMask & 4 != 0) {
      _display.add({
        'role': 'assistant',
        'content': '',
        '_normal_projection_id': const Uuid().v4(),
        '_gateway_pending_response': true,
      });
    }
    if (bodyMask & 8 != 0) {
      _receivedObservation ??= ++_session._presentationObservation;
    }
    final assistantIndex = _display.lastIndexWhere(
      (row) => row['role'] == 'assistant',
    );
    final assistant = assistantIndex < 0 ? null : _display[assistantIndex];
    // Body dispatch (Rust `ng_event_body_dispatch_code`): 0
    // reasoning, 1 start, 2 delta, 3 interim, 4 complete, 5
    // tool, 6 status. Type equality/prefix stays Dart.
    final dispatchTypeCode = switch (event.type) {
      'message.start' => 1,
      'message.delta' => 2,
      'message.interim' => 3,
      'message.complete' => 4,
      _ => event.type.startsWith('tool.') ? 5 : 0,
    };
    final dispatch = _ngCode(
      () {
        final code = rust_ng.ngEventBodyDispatchCode(
          reasoningPresent: reasoning != null,
          assistantPresent: assistant != null,
          typeCode: dispatchTypeCode,
        );
        if (code < 0 || code > 6) throw StateError('decline');
        return code;
      },
      () => reasoning != null && assistant != null
          ? 0
          : event.type == 'message.start' && assistant != null
          ? 1
          : event.type == 'message.delta' && assistant != null
          ? 2
          : event.type == 'message.interim' && assistant != null
          ? 3
          : event.type == 'message.complete' && assistant != null
          ? 4
          : event.type.startsWith('tool.')
          ? 5
          : 6,
    );
    // Dispatch 0..4 guarantee the assistant row; the dummy
    // only keeps the type non-null for tool/status branches.
    final assistantRow = assistant ?? const <String, dynamic>{};
    if (dispatch == 0) {
      final reasoningUpdate = reasoning!;
      _status = const GatewayTurnStatus(kind: 'reasoning', text: '');
      _timeline = _timeline.reasoning(
        assistantRow['_normal_projection_id']!,
        reasoningUpdate,
      );
      assistantRow['_gateway_reasoning'] = reasoningUpdate.applyTo(
        assistantRow['_gateway_reasoning']?.toString() ?? '',
      );
      assistantRow['_gateway_reasoning_verbose'] = reasoningUpdate.verbose;
      assistantRow['_gateway_reasoning_replaces'] =
          assistantRow['_gateway_reasoning_replaces'] == true ||
          reasoningUpdate.mode == GatewayReasoningEventMode.replace;
    } else if (dispatch == 1) {
      _status = null;
      ChatMessageTime.observe(
        assistantRow,
        source: ChatMessageTimeSource.received,
        serverTimestamp: event.data['timestamp'],
      );
      assistantRow.remove('_gateway_interim_boundary');
    } else if (dispatch == 2) {
      final token = event.data['text']?.toString() ?? '';
      if (token.isNotEmpty) {
        ChatMessageTime.observe(
          assistantRow,
          source: ChatMessageTimeSource.received,
          serverTimestamp: event.data['timestamp'],
        );
      }
      assistantRow['content'] = '${assistantRow['content'] ?? ''}$token';
      // Raw response scope: only streaming observations may feed the
      // completion receipt gate. Completion payload writes update 'content'
      // for presentation but never this key, so a rejected foreign payload
      // cannot manufacture the next completion's evidence.
      assistantRow['_raw_response_scope'] =
          '${assistantRow['_raw_response_scope'] ?? ''}$token';
      _timeline = _timeline.appendText(
        assistantRow['_normal_projection_id']!,
        token,
      );
      _status = null;
    } else if (dispatch == 3) {
      _status = null;
      if (event.data['text']?.toString().isNotEmpty == true) {
        ChatMessageTime.observe(
          assistantRow,
          source: ChatMessageTimeSource.received,
          serverTimestamp: event.data['timestamp'],
        );
      }
      final transition = GatewayInterimTransition.resolve(
        currentText: assistantRow['content']?.toString() ?? '',
        interimText: event.data['text']?.toString() ?? '',
        alreadyStreamed: event.data['already_streamed'] == true,
      );
      assistantRow['content'] = transition.sealedText;
      assistantRow['_raw_response_scope'] = transition.sealedText;
      _timeline = _timeline.textSnapshot(
        assistantRow['_normal_projection_id']!,
        transition.sealedText,
      );
      if (transition.startsNewMessage) {
        assistantRow['_gateway_interim'] = true;
        assistantRow['_gateway_pending_response'] = false;
        _display.add({
          'role': 'assistant',
          'content': '',
          '_normal_projection_id': const Uuid().v4(),
          '_gateway_pending_response': true,
          '_gateway_interim_boundary': true,
        });
      }
    } else if (dispatch == 4) {
      _status = null;
      final text =
          event.data['rendered']?.toString() ??
          event.data['text']?.toString() ??
          '';
      final target = _completionAssistantMessage(
        event.data,
        event.data['text']?.toString() ?? text,
      );
      if (target != null) {
        // Evidence comes from the raw response scope this completion actually
        // selected: the helper may seal and reuse an earlier same-turn
        // preview and remove an empty pending boundary, so the LAST row can
        // be the wrong scope. The raw-scope key is written only by streaming
        // observations (deltas and interim seals), never by completion
        // payloads, so a rejected foreign payload that overwrote 'content'
        // cannot manufacture this or a later completion's evidence. Snapshot
        // BEFORE the payload overwrites presentation; an empty selected
        // scope carries no authority.
        final observedStream = target['_raw_response_scope']?.toString() ?? '';
        ChatMessageTime.observe(
          target,
          source: ChatMessageTimeSource.received,
          serverTimestamp: event.data['timestamp'],
        );
        if (text.isNotEmpty) {
          target['content'] = text;
          _timeline = _timeline.textSnapshot(
            target['_normal_projection_id']!,
            text,
            preservePosition:
                event.data['response_previewed'] == true ||
                event.data['response_reused'] == true ||
                event.data['response_transformed'] == true,
          );
        }
        target['_gateway_pending_response'] = false;
        // Generation-scoped receipt for recovery: stock resume reports idle,
        // never a terminal status, so an owned successful completion is the
        // wire-side evidence that this turn finished. Reset in reserve() and
        // revoked by later body activity or confirmed steering. With neither
        // wire identity nor a complete persisted receipt, an ID-less completion
        // only counts when its payload carries the exact, non-empty text this
        // turn already streamed — a consistency check, not an identity proof:
        // absent/empty payloads and foreign text are refused, while an
        // identical-text replay from another generation remains
        // indistinguishable in-band (documented residual ambiguity).
        // Wire-ID-matched completions are exempt: the server vouched for the
        // turn identity. With a complete persisted_turn, stock's trimming of
        // streaming-only leading/trailing whitespace is also safe: the receipt
        // addresses this scope's committed user/final rows and entire tool-round
        // suffix, while the trimmed text still has to select this observed
        // stream. An unrelated delayed receipt cannot settle another body.
        // Byte equality remains the fallback for legacy completions without
        // either stronger identity.
        // The gate compares the payload's streamed representation — 'text';
        // 'rendered' is display formatting of the same content and only
        // stands in when 'text' is absent.
        final capturedPersistedTurn = _capturePersistedTurn(event.data);
        final completionText =
            event.data['text']?.toString() ??
            event.data['rendered']?.toString() ??
            '';
        // This is the admitted operation's live completion, not a history row.
        // Preserve explicit empty/hidden public delivery instead of borrowing
        // an older same-text assistant from a retained presentation.
        final public = <String, dynamic>{
          ...event.data,
          'role': 'assistant',
          'content': text,
        };
        // Completion mask (Rust `ng_event_completion_mask`):
        // bit0 proven, bit1 owned, bit2 voice known, bit3 voice
        // text, bit4 chat-response-complete. Flags behind the
        // proven chain are guarded false; the capture above
        // does not read the row's complete flag, so applying
        // bit4 after it is unobservable.
        final completionWire = wireTurn != null;
        final completionExact =
            !completionWire &&
            completionText.isNotEmpty &&
            completionText == observedStream;
        final completionCaptured =
            !completionWire && !completionExact && capturedPersistedTurn;
        final completionReceipt =
            ownsResponse && isSuccessfulResponseReceipt(event.data);
        final completionMask = _ngCode(
          () {
            final code = rust_ng.ngEventCompletionMask(
              wireTurnPresent: completionWire,
              completionNonempty: completionText.isNotEmpty,
              textEqualObserved: completionExact,
              capturedPersisted: completionCaptured,
              trimEqualObserved:
                  completionCaptured &&
                  completionText.isNotEmpty &&
                  completionText.trim() == observedStream.trim(),
              ownsResponse: ownsResponse,
              receiptSuccess: completionReceipt,
              publicDelivery:
                  completionReceipt && isPublicDeliveryMessage(public),
            );
            if (code < 0 || code > 31) throw StateError('decline');
            return code;
          },
          () {
            final proven =
                wireTurn != null ||
                (completionText.isNotEmpty &&
                    completionText == observedStream) ||
                (capturedPersistedTurn &&
                    completionText.isNotEmpty &&
                    completionText.trim() == observedStream.trim());
            return 4 |
                (proven ? 1 : 0) |
                (proven && completionReceipt ? 2 : 0) |
                (completionReceipt && isPublicDeliveryMessage(public) ? 8 : 0) |
                (completionReceipt ? 16 : 0);
          },
        );
        target['_chat_response_complete'] = completionMask & 16 != 0;
        _ownedSuccessfulCompletion = completionMask & 2 != 0;
        _voiceFinalKnown = completionMask & 4 != 0;
        _voiceCompletionSeen = completionMask & 4 != 0;
        _voicePublicFinal = completionMask & 8 != 0
            ? stripToolResultText(publicDeliveryText(public)).trim()
            : null;
      }
    } else if (dispatch == 5) {
      // Tool mask (Rust `ng_event_tool_mask`): bit0 kanban add,
      // bit1 kanban trim, bit2 add, bit3 merge, bit4 status,
      // bit5 alias, bit6 timeline, bit7 cap. The merged
      // activity, the timeline after the tool run and the exact
      // tool count after add/merge + timeline removal are pure
      // predictions computed before any side effect; Dart then
      // applies the bits in the original order.
      final toolComplete = event.type == 'tool.complete';
      final cards = toolComplete
          ? chatKanbanSeedsFromToolCall(
              name: event.data['name']?.toString() ?? '',
              args: event.data['args'],
              result: event.data['result'],
            )
          : const <ChatKanbanSeed>[];
      final toolUpdate = GatewayToolActivity.fromGatewayEvent(
        event.type,
        event.data,
        observedAt: DateTime.now(),
      );
      final toolExcluded =
          toolUpdate != null && _timeline.excludesTool(toolUpdate);
      final toolApplied = toolUpdate != null && !toolExcluded;
      final toolIndex = toolApplied
          ? toolActivityUpdateIndex(_tools, toolUpdate, event.type)
          : -1;
      final toolActivity = !toolApplied
          ? null
          : toolIndex < 0
          ? toolUpdate
          : _tools[toolIndex].merge(toolUpdate);
      final toolTimelineAfter = toolApplied && assistant != null
          ? _timeline.tool(assistant['_normal_projection_id']!, toolActivity!)
          : null;
      final toolRemoved = toolTimelineAfter == null
          ? 0
          : [..._tools, if (toolIndex < 0) toolUpdate!]
                .where(
                  (tool) =>
                      tool.identity == toolActivity!.identity &&
                      !toolTimelineAfter.runs.any(
                        (run) => run.activity?.identity == tool.identity,
                      ),
                )
                .length;
      final toolLengthAfter = !toolApplied
          ? 0
          : _tools.length + (toolIndex < 0 ? 1 : 0) - toolRemoved;
      final toolMask = _ngCode(
        () {
          final code = rust_ng.ngEventToolMask(
            toolComplete: toolComplete,
            kanbanCardsNonempty: cards.isNotEmpty,
            kanbanOverCap:
                cards.isNotEmpty && _kanban.length + cards.length > 64,
            updatePresent: toolUpdate != null,
            updateExcluded: toolExcluded,
            indexNegative: toolApplied && toolIndex < 0,
            activityTerminal: toolApplied && toolActivity!.isTerminal,
            statusKindTool:
                toolApplied &&
                toolActivity!.isTerminal &&
                _status?.kind == 'tool',
            toolIdPresent: toolApplied && toolActivity!.toolId != null,
            assistantPresent: toolApplied && assistant != null,
            toolsLengthAfter: toolLengthAfter,
          );
          if (code < 0 || code > 255) throw StateError('decline');
          return code;
        },
        () =>
            (cards.isNotEmpty ? 1 : 0) |
            (cards.isNotEmpty && _kanban.length + cards.length > 64 ? 2 : 0) |
            (toolApplied && toolIndex < 0 ? 4 : 0) |
            (toolApplied && toolIndex >= 0 ? 8 : 0) |
            (toolApplied &&
                    (!toolActivity!.isTerminal || _status?.kind == 'tool')
                ? 16
                : 0) |
            (toolApplied && toolActivity!.toolId != null ? 32 : 0) |
            (toolApplied && assistant != null ? 64 : 0) |
            (toolApplied && toolLengthAfter > 512 ? 128 : 0),
      );
      if (toolMask & 1 != 0) {
        _kanban.addAll(cards);
        _kanbanRevision++;
        if (toolMask & 2 != 0) {
          _kanban.removeRange(0, _kanban.length - 64);
        }
      }
      if (toolActivity != null) {
        if (toolMask & 4 != 0) {
          _tools.add(toolUpdate!);
        } else if (toolMask & 8 != 0) {
          _tools[toolIndex] = toolActivity;
        }
        if (toolMask & 16 != 0) {
          _status = GatewayTurnStatus.forRunningTool(_tools);
        }
        final toolId = toolActivity.toolId;
        if (toolMask & 32 != 0) {
          _session.presentation
              ?.chatFor(storedSessionId ?? localSessionId)
              .aliasTool(toolActivity.identity, 'tool:$toolId');
        }
        if (toolMask & 64 != 0) {
          _timeline = toolTimelineAfter!;
          _tools.removeWhere(
            (tool) =>
                tool.identity == toolActivity.identity &&
                !_timeline.runs.any(
                  (run) => run.activity?.identity == tool.identity,
                ),
          );
        }
        if (toolMask & 128 != 0) _tools.removeAt(0);
      }
    } else {
      _status =
          GatewayTurnStatus.fromGatewayEvent(event.type, event.data) ?? _status;
    }
    // Bound transient memory, but never turn a truncated projection into
    // canonical history. The server remains the only transcript authority.
    // Bound count (Rust `ng_event_bound_count`): mode 0 rows
    // over 256, mode 1 value code units over 262144.
    final displayExcess = _ngCode(() {
      final code = rust_ng.ngEventBoundCount(mode: 0, length: _display.length);
      if (code < 0 || code > _display.length) throw StateError('decline');
      return code;
    }, () => _display.length > 256 ? _display.length - 256 : 0);
    if (displayExcess > 0) _display.removeRange(1, 1 + displayExcess);
    for (final row in _display) {
      for (final key in ['content', '_gateway_reasoning']) {
        final value = row[key];
        if (value is String) {
          final valueExcess = _ngCode(() {
            final code = rust_ng.ngEventBoundCount(
              mode: 1,
              length: value.length,
            );
            if (code < 0 || code > value.length) {
              throw StateError('decline');
            }
            return code;
          }, () => value.length > 262144 ? value.length - 262144 : 0);
          if (valueExcess > 0) row[key] = value.substring(valueExcess);
        }
      }
    }
    _timeline = _timeline.retainScopes(
      [
        ..._priorDisplay,
        ..._display,
      ].map((row) => row['_normal_projection_id']).whereType<String>(),
    );
    final failure = _failure(event.data);
    _tools.removeWhere(_timeline.excludesTool);
    _boundSettledPresentation();
    // Terminal tail mask (Rust `ng_event_terminal_mask`): bit0
    // settle failed, bit1 settle completed, bit2 mark the row
    // response-complete, bit3 request recovery, bit4 meaningful
    // notify. Stock message.complete precedes running=false
    // (prompt_turn.py), and stock does not promise turn.end.
    // Neither an ID-less trailing bookend nor a message
    // completion proves the admitted lifecycle is settled.
    // Resume/history are the authority; never infer ownership
    // from arrival.
    final tailEqual = wirePresent && wireTurn == _wireTurnId;
    final tailMarkers =
        wirePresent && tailEqual && _additionalRestoredMarkers.isEmpty;
    final tailLifecycle = const {'turn.end', 'turn.error'}.contains(event.type);
    final tailError = event.type == 'turn.error';
    final tailOwned = wirePresent && tailEqual && tailMarkers && tailLifecycle;
    final tailSuccess =
        tailOwned &&
        !tailError &&
        failure == null &&
        isSuccessfulResponseReceipt(event.data);
    final tailAssistant = tailSuccess && assistant != null;
    final tailComplete =
        tailAssistant && assistant['_chat_response_complete'] != false;
    final tailInterim = tailComplete && assistant['_gateway_interim'] == true;
    final tailMeaningful =
        event.type.startsWith('message.') ||
        event.type.startsWith('tool.') ||
        reasoning != null;
    final tailMask = _ngCode(
      () {
        final code = rust_ng.ngEventTerminalMask(
          wireTurnPresent: wirePresent,
          wireIdEqual: tailEqual,
          markersEmpty: tailMarkers,
          lifecycleTerminal: tailLifecycle,
          turnError: tailError,
          failurePresent: failure != null,
          terminal: terminal,
          successReceipt: tailSuccess,
          assistantPresent: tailAssistant,
          assistantCompleteNotFalse: tailComplete,
          assistantInterim: tailInterim,
          meaningful: tailMeaningful,
        );
        if (code < 0 || code > 31) throw StateError('decline');
        return code;
      },
      () =>
          (tailOwned && (tailError || failure != null)
              ? 1
              : tailOwned
              ? 2 |
                    (tailSuccess &&
                            tailAssistant &&
                            tailComplete &&
                            !tailInterim
                        ? 4
                        : 0)
              : terminal
              ? 8
              : 0) |
          (tailMeaningful ? 16 : 0),
    );
    if (tailMask & 4 != 0) {
      assistant!['_chat_response_complete'] = true;
    }
    if (tailMask & 1 != 0) {
      unawaited(
        _settle(
          false,
          failure ??
              event.data['message']?.toString() ??
              serviceStrings.rel_svc_misc_gateway_turn_failed,
        ),
      );
    } else if (tailMask & 2 != 0) {
      unawaited(_settle(true, null));
    } else if (tailMask & 8 != 0) {
      requestRecovery();
    }
    _notify(meaningfulActivity: tailMask & 16 != 0);
  }

  Map<String, dynamic>? _completionAssistantMessage(
    Map<String, dynamic> data,
    String rawCompleteText,
  ) {
    final pendingIndex = _display.lastIndexWhere(
      (message) => message['role'] == 'assistant',
    );
    // Target gate (Rust `ng_completion_target_gate_code`): 0
    // null, 1 pending row, 2 scan. Flags guarded in the
    // original short-circuit order; row text stays Dart.
    final pendingRow = pendingIndex < 0 ? null : _display[pendingIndex];
    final gatePendingResponse =
        pendingRow != null && pendingRow['_gateway_pending_response'] == true;
    final gateContentNonempty =
        gatePendingResponse &&
        (pendingRow['content']?.toString() ?? '').isNotEmpty;
    final gateInterimBoundary =
        gatePendingResponse &&
        !gateContentNonempty &&
        pendingRow['_gateway_interim_boundary'] == true;
    final gateOpen =
        gatePendingResponse && !gateContentNonempty && gateInterimBoundary;
    final gatePreviewed = gateOpen && data['response_previewed'] == true;
    final gateTransformed = gateOpen && data['response_transformed'] == true;
    final gateReused = gateOpen && data['response_reused'] == true;
    final gateFlagged = gatePreviewed || gateTransformed || gateReused;
    final gateCode = _ngCode(
      () {
        final code = rust_ng.ngCompletionTargetGateCode(
          pendingIndexNegative: pendingIndex < 0,
          pendingResponseTrue: gatePendingResponse,
          contentNonempty: gateContentNonempty,
          interimBoundaryTrue: gateInterimBoundary,
          responsePreviewed: gatePreviewed,
          responseTransformed: gateTransformed,
          responseReused: gateReused,
          rawTextEmpty: gateFlagged && rawCompleteText.isEmpty,
        );
        if (code < 0 || code > 2) throw StateError('decline');
        return code;
      },
      () => pendingIndex < 0
          ? 0
          : pendingRow!['_gateway_pending_response'] != true ||
                (pendingRow['content']?.toString() ?? '').isNotEmpty ||
                pendingRow['_gateway_interim_boundary'] != true
          ? 1
          : data['response_previewed'] != true &&
                data['response_transformed'] != true &&
                data['response_reused'] != true
          ? 1
          : rawCompleteText.isEmpty
          ? 1
          : 2,
    );
    if (gateCode == 0) return null;
    final pending = pendingRow!;
    // Flags describe the final response, but do not identify which interim
    // it settles. Only an exact raw-text match may consume a sealed interim.
    if (gateCode == 1) return pending;

    // A completion settles a matching preview from this turn, not the empty
    // bubble prepared for a continuation or distinct interim commentary.
    for (var index = pendingIndex - 1; index >= 0; index--) {
      final candidate = _display[index];
      // Candidate code (Rust `ng_completion_candidate_code`):
      // 0 break, 1 continue, 2 match. Role/kind/content
      // equality stays Dart, flags guarded in order.
      final candidateUser = candidate['role'] == 'user';
      final candidateBreak =
          candidateUser && candidate['display_kind'] != 'steer';
      final candidateAssistant =
          !candidateBreak && candidate['role'] == 'assistant';
      final candidateInterim =
          candidateAssistant && candidate['_gateway_interim'] == true;
      final candidateCode = _ngCode(
        () {
          final code = rust_ng.ngCompletionCandidateCode(
            roleUser: candidateUser,
            displayKindSteer:
                candidateUser && candidate['display_kind'] == 'steer',
            roleAssistant: candidateAssistant,
            interimTrue: candidateInterim,
            contentEqual:
                candidateInterim && candidate['content'] == rawCompleteText,
          );
          if (code < 0 || code > 2) throw StateError('decline');
          return code;
        },
        () =>
            candidate['role'] == 'user' && candidate['display_kind'] != 'steer'
            ? 0
            : candidate['role'] != 'assistant' ||
                  candidate['_gateway_interim'] != true ||
                  candidate['content'] != rawCompleteText
            ? 1
            : 2,
      );
      if (candidateCode == 0) break;
      if (candidateCode == 1) continue;
      final pendingReasoning = pending['_gateway_reasoning']?.toString() ?? '';
      if (pendingReasoning.isNotEmpty) {
        final currentReasoning =
            candidate['_gateway_reasoning']?.toString() ?? '';
        candidate['_gateway_reasoning'] = GatewayReasoningUpdate(
          text: pendingReasoning,
          mode: pending['_gateway_reasoning_replaces'] == true
              ? GatewayReasoningEventMode.replace
              : GatewayReasoningEventMode.append,
          verbose: pending['_gateway_reasoning_verbose'] == true,
        ).applyTo(currentReasoning);
        candidate['_gateway_reasoning_verbose'] =
            pending['_gateway_reasoning_verbose'] == true;
      }
      _timeline = _timeline.reassignScope(
        pending['_normal_projection_id']!,
        candidate['_normal_projection_id']!,
        replaceReasoning: pending['_gateway_reasoning_replaces'] == true,
      );
      _display.removeAt(pendingIndex);
      candidate.remove('_gateway_interim');
      return candidate;
    }
    return pending;
  }

  /// The pause started with this turn running: hold keep-awake's reconcile
  /// until recovery has read the turn's state again (or it settles).
  void _holdReconcileForPause() {
    // Hold code (Rust `ng_hold_reconcile_code`): 0 return, 1
    // hold. Flags guarded in the original short-circuit order.
    final holdRedirect = _redirect != null;
    final holdActive = !holdRedirect && snapshot.hasActiveTurn;
    final holdWire = holdActive && wireEmitted;
    final holdTerminal = holdActive && !wireEmitted && _terminalReceipt != null;
    final holdCode = _ngCode(
      () {
        final code = rust_ng.ngHoldReconcileCode(
          redirectPresent: holdRedirect,
          active: holdActive,
          wireEmitted: holdWire,
          terminalReceiptPresent: holdTerminal,
          settling: holdActive && (holdWire || holdTerminal) && _settling,
        );
        if (code < 0 || code > 1) throw StateError('decline');
        return code;
      },
      () =>
          _redirect != null ||
              !snapshot.hasActiveTurn ||
              (!wireEmitted && _terminalReceipt == null) ||
              _settling
          ? 0
          : 1,
    );
    if (holdCode == 0) return;
    SystemSleepGate.instance.holdReconcile(this);
  }

  void requestRecovery() {
    final redirect = _redirect != null;
    final active = !redirect && snapshot.hasActiveTurn;
    final gate = _ngCode(
      () {
        final code = rust_ng.ngRecoveryGateCode(
          redirectPresent: redirect,
          active: active,
          wireEmitted: !redirect && wireEmitted,
          terminalReceiptPresent: !redirect && _terminalReceipt != null,
          settling: !redirect && _settling,
          canRecover:
              active && (wireEmitted || _terminalReceipt != null) && !_settling
              ? _session._canRecover
              : false,
        );
        if (code < 0) throw StateError('decline');
        return code;
      },
      () => _redirect != null
          ? 0
          : !snapshot.hasActiveTurn ||
                (!wireEmitted && _terminalReceipt == null)
          ? 1
          : _settling || !_session._canRecover
          ? 2
          : 3,
    );
    if (gate == 0) return _root.requestRecovery();
    if (gate == 1) {
      // Nothing left to recover: the turn is over (or never reached the
      // wire), so it holds no reconcile either.
      SystemSleepGate.instance.releaseReconcile(this);
      return;
    }
    if (gate == 2) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _recoveryQueued = true;
    if (!_recovering) unawaited(_recover());
  }

  /// Recovery guard plan (Rust `ng_recover_guard_code`): 0 proceed,
  /// 1 return quietly, 2 queue a fresh recovery. Stage 0 is after
  /// resume, stage 1 after the history read.
  int _recoverGuard(int stage, int generation, bool submissionWasPending) {
    final current = _current(generation);
    final active = snapshot.hasActiveTurn;
    final settling = _settling;
    final terminal = _terminalReceipt != null;
    return _ngCode(
      () {
        final code = rust_ng.ngRecoverGuardCode(
          stage: stage,
          current: current,
          active: active,
          settling: settling,
          terminalReceiptPresent: terminal,
          canRecover: current && active && !settling && !terminal
              ? _session._canRecover
              : false,
          submissionWasPending: stage == 0 && submissionWasPending,
          submissionPending: stage == 0 && _submissionPending,
        );
        if (code < 0) throw StateError('decline');
        return code;
      },
      () => !current || !active || settling
          ? 1
          : terminal
          ? 2
          : !_session._canRecover
          ? 1
          : stage == 0 && (submissionWasPending || _submissionPending)
          ? 1
          : 0,
    );
  }

  Future<void> _recover() async {
    if (_recovering || !_session._canRecover) return;
    _recovering = true;
    _recoveryQueued = false;
    final generation = _generation;
    // Set once this attempt has read the turn's state from the gateway (or
    // settled it): after a pause, that is the reconcile keep-awake waits for.
    var observed = false;

    try {
      final terminal = _terminalReceipt;
      if (terminal != null && terminal.generation == generation) {
        await _settle(
          terminal.completed,
          terminal.error,
          generation: generation,
        );
        observed = true;
        return;
      }
      final stored = storedSessionId;
      if (stored == null) {
        observed = true; // nothing more will be learned about this turn
        return; // no safe recovery without a durable identity
      }
      // Recovery may attach while the submit wait is pending, but that read
      // cannot become settlement authority merely by arriving after the ACK.
      // Generation plus this immutable observation boundary identify its epoch.
      final submissionWasPending = _submissionPending;
      final parkedAttention = {..._parkedAttention.keys};
      final resumed = await (_session.client == null
          ? _session._resume(
              localSessionId: localSessionId,
              storedSessionId: stored,
            )
          : _session.client!.resumeSubmittedSession(
              localSessionId: localSessionId,
              storedSessionId: stored,
              acceptsResult: () =>
                  _current(generation) &&
                  snapshot.hasActiveTurn &&
                  _terminalReceipt == null &&
                  !submissionWasPending &&
                  !_submissionPending,
            ));
      _reconcileParkedAttention(parkedAttention, resumed.openRequests);
      observed = true;
      final guard0 = _recoverGuard(0, generation, submissionWasPending);
      if (guard0 != 0) {
        // An owned terminal received during this read outranks the older
        // recovery observation, including after a rejected tombstone write.
        if (guard0 == 2) _recoveryQueued = true;
        return;
      }
      // The submit completion queues a fresh recovery. Never inspect retained
      // errors, idle status or history from a pre-wait observation, even if its
      // response is delivered after this submission's wait has finished.
      final status = (resumed.inflight?['status'] ?? resumed.status)
          ?.toString()
          .toLowerCase();
      final running =
          resumed.running == true ||
          const {'running', 'queued', 'pending', 'streaming'}.contains(status);
      final inactive =
          resumed.running == false ||
          const {'completed', 'complete', 'done', 'idle'}.contains(status);
      final failure = _failure({
        ...?resumed.inflight,
        'status': resumed.inflight?['status'] ?? resumed.status,
      });
      final prefetchCode = _ngCode(
        () {
          final code = rust_ng.ngRecoverPrefetchCode(
            runningCode: resumed.running == null
                ? 0
                : (resumed.running! ? 1 : -1),
            statusCode:
                const {
                  'running',
                  'queued',
                  'pending',
                  'streaming',
                }.contains(status)
                ? 1
                : status == 'idle'
                ? 2
                : const {'completed', 'complete', 'done'}.contains(status)
                ? 3
                : 0,
            failurePresent: failure != null,
            markersEmpty: _additionalRestoredMarkers.isEmpty,
          );
          if (code < 0) throw StateError('decline');
          return code;
        },
        () => running || failure == null
            ? 0
            : (_additionalRestoredMarkers.isEmpty ? 1 : 2),
      );
      if (prefetchCode != 0) {
        await _settle(
          prefetchCode == 1 ? false : null,
          prefetchCode == 1 ? failure : null,
          generation: generation,
        );
        return;
      }
      final fresh = await _readLatestHistory(stored);
      final guard1 = _recoverGuard(1, generation, false);
      if (guard1 != 0) {
        if (guard1 == 2) _recoveryQueued = true;
        return;
      }
      if (!_acceptHistory(fresh)) return;
      // Idle alone proves only that work ended: stock may retain partial prose
      // after interruption. An outcome needs an explicit terminal status or an
      // owned successful completion receipt from this turn's wire.
      final completed = const {
        'completed',
        'complete',
        'done',
      }.contains(status);
      // Stock resume never reports a terminal status; the owned successful
      // receipt settles through the same durable fresh-response-row authority
      // the resumed-completed path already uses.
      final settledByReceipt = completed || _ownedSuccessfulCompletion;
      final outcome = _ngCode(
        () {
          final code = rust_ng.ngRecoverOutcomeMask(
            running: running,
            inactive: inactive,
            completedStatus: completed,
            ownedCompletion: _ownedSuccessfulCompletion,
            markersNonempty: _additionalRestoredMarkers.isNotEmpty,
            floorPresent: _floor != null,
            hasResponseRow:
                !(inactive &&
                    !running &&
                    _additionalRestoredMarkers.isNotEmpty) &&
                settledByReceipt &&
                !running &&
                _floor != null &&
                fresh.rows.any((row) => _responseRow(row, _floor!)),
          );
          if (code < 0) throw StateError('decline');
          return code;
        },
        () =>
            (running ? 1 : 0) |
            (inactive && !running && _additionalRestoredMarkers.isNotEmpty
                ? 2
                : settledByReceipt &&
                      !running &&
                      _floor != null &&
                      fresh.rows.any((row) => _responseRow(row, _floor!))
                ? 4
                : inactive &&
                      !running &&
                      (!settledByReceipt ||
                          (_ownedSuccessfulCompletion &&
                              !completed &&
                              _floor == null))
                ? 8
                : 0),
      );
      if (outcome & 1 != 0) phase = NormalGatewayTurnPhase.running;
      if (outcome & 2 != 0) {
        // Authoritative idle releases all restored uncertainties, but cannot
        // assign one recovered turn's successful outcome to every receipt.
        await _settle(null, null, generation: generation);
      } else if (outcome & 4 != 0) {
        await _settle(true, null, generation: generation);
      } else if (outcome & 8 != 0) {
        // Release admission without resubmitting or inventing success/failure.
        // No row/count heuristic is needed to know the server is now idle.
        // An owned receipt without the durable response-row floor cannot
        // establish success either: later history reads never repair an
        // unknown floor, so release as unknown instead of leaving the turn
        // busy indefinitely. A completed resume status with an unknown floor
        // stays retained — its reply may belong to an older turn.
        await _settle(null, null, generation: generation);
      } else {
        _notify(meaningfulActivity: running);
      }
    } catch (_) {
      // A failed resume/history read is unknown, never an empty completion.
    } finally {
      _recovering = false;
      // Guarded locals: a retired owner never reads the snapshot or
      // the recover gate, exactly like the original branches.
      final finallyRedirect = _redirect != null;
      final finallyActive = !finallyRedirect && snapshot.hasActiveTurn;
      final finallyWire = !finallyRedirect && wireEmitted;
      final finallyTerminal = !finallyRedirect && _terminalReceipt != null;
      final finallySettling = !finallyRedirect && _settling;
      final finallyMask = _ngCode(
        () {
          final code = rust_ng.ngRecoverFinallyMask(
            redirectPresent: finallyRedirect,
            closed: _session._closed,
            queued: _recoveryQueued,
            canRecover:
                !finallyRedirect &&
                    ((!_session._closed && _recoveryQueued) ||
                        (finallyActive &&
                            (finallyWire || finallyTerminal) &&
                            !finallySettling))
                ? _session._canRecover
                : false,
            active: finallyActive,
            wireEmitted: finallyWire,
            terminalReceiptPresent: finallyTerminal,
            settling: finallySettling,
            observed: observed,
            sleepGateValue: SystemSleepGate.instance.value,
          );
          if (code < 0) throw StateError('decline');
          return code;
        },
        () =>
            (observed && !SystemSleepGate.instance.value ? 8 : 0) |
            (_redirect != null
                ? 1
                : !_session._closed && _recoveryQueued && _session._canRecover
                ? 2
                : snapshot.hasActiveTurn &&
                      (wireEmitted || _terminalReceipt != null) &&
                      !_settling &&
                      _session._canRecover
                ? 4
                : 0),
      );
      if (finallyMask & 8 != 0) {
        SystemSleepGate.instance.releaseReconcile(this);
      }
      // Old flight A must hand off to a queued generation B, even when A was
      // invalidated by terminal settlement while its read was held.
      if (finallyMask & 1 != 0) {
        // A retired owner's held read cannot start another recovery timer or
        // mutate the shared winner after it unwinds.
        _recoveryQueued = false;
      } else if (finallyMask & 2 != 0) {
        requestRecovery();
      } else if (finallyMask & 4 != 0) {
        final retryBefore = _retry++;
        final delayMs = _ngCode(() {
          final code = rust_ng.ngRecoverRetryDelayMs(retryCount: retryBefore);
          if (code < 0) throw StateError('decline');
          return code;
        }, () => (500 * (1 << retryBefore.clamp(0, 6))).clamp(500, 30000));
        _retryTimer = Timer(Duration(milliseconds: delayMs), requestRecovery);
      }
    }
  }

  Future<void> _settle(
    bool? completed,
    String? error, {
    int? generation,
  }) async {
    final owned = generation ?? _generation;
    // Settle entry mask (Rust `ng_settle_entry_mask`): 0 return,
    // bit0 proceed, bit1 derive the public final, bit2 failure
    // prep. Flags behind the entry chain are guarded false.
    final settleCurrent = _current(owned);
    final settleSettling = settleCurrent && _settling;
    final settleActive =
        settleCurrent && !settleSettling && snapshot.hasActiveTurn;
    final completedTri = completed == null ? -1 : (completed ? 1 : 0);
    final settleDerive =
        settleActive &&
        !_voiceFinalKnown &&
        !_voiceCompletionSeen &&
        completed == true;
    final settleWire = settleDerive && wireEmitted;
    final settleAssistant = settleWire
        ? _display.lastWhere(
            (row) => row['role'] == 'assistant',
            orElse: () => <String, dynamic>{},
          )
        : null;
    final settleAssistantComplete =
        settleAssistant?['_chat_response_complete'] == true;
    final settleAssistantInterim =
        settleAssistantComplete && settleAssistant!['_gateway_interim'] == true;
    final settleAssistantPublic =
        settleAssistantComplete &&
        !settleAssistantInterim &&
        isPublicDeliveryMessage(settleAssistant!);
    final settleEntryMask = _ngCode(
      () {
        final code = rust_ng.ngSettleEntryMask(
          current: settleCurrent,
          settling: settleSettling,
          active: settleActive,
          completedTri: completedTri,
          voiceFinalKnown: _voiceFinalKnown,
          voiceCompletionSeen: _voiceCompletionSeen,
          wireEmitted: settleWire,
          assistantComplete: settleAssistantComplete,
          assistantInterim: settleAssistantInterim,
          assistantPublic: settleAssistantPublic,
        );
        if (code < 0 || code > 7) throw StateError('decline');
        return code;
      },
      () => !settleCurrent || settleSettling || !settleActive
          ? 0
          : 1 |
                (settleWire &&
                        settleAssistantComplete &&
                        !settleAssistantInterim &&
                        settleAssistantPublic
                    ? 2
                    : 0) |
                (completed == false ? 4 : 0),
    );
    if (settleEntryMask == 0) return;
    final settledTurnId = turnId;
    String? publicFinal = _voicePublicFinal;
    if (settleEntryMask & 2 != 0) {
      publicFinal = stripToolResultText(
        publicDeliveryText(settleAssistant!),
      ).trim();
    }
    final settledWireEmitted = wireEmitted;
    final settledSessionId = storedSessionId ?? localSessionId;
    final settledTitle = title;
    _terminalReceipt = (completed: completed, error: error, generation: owned);
    _settling = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    final marker = _marker;
    try {
      if (settleEntryMask & 4 != 0) {
        _persistedTurns.remove(settledTurnId);
        // The owned failure already disproves these responses. Do not wait for
        // tombstone I/O to hide them, or let a retry revive their final markers.
        for (final row in _display) {
          row['_chat_response_complete'] = false;
        }
        _notify();
        if (!_current(owned)) return;
      }
      for (final receipt in [?marker, ..._additionalRestoredMarkers.values]) {
        await _session.pendingStore.put(receipt.withPhase('settled'));
        if (!_current(owned)) return;
        // A durable tombstone prevents restart from resurrecting this turn if
        // the optional physical removal fails.
        await _session.pendingStore.remove(receipt).catchError((Object _) {});
        if (!_current(owned)) return;
      }
      if (completed == false &&
          !wireEmitted &&
          _listeners.isEmpty &&
          _draftRestoreAllowed &&
          _draftToRestore != null) {
        bool canRestore() =>
            _current(owned) &&
            _draftRestoreAllowed &&
            _listeners.isEmpty &&
            _session.presentation?.isClosed != true;
        final handle = _draftHandle;
        await (handle != null
            ? _restoreDraft(handle, _draftToRestore!, canRestore)
            : ComposerDraftStore.save(
                connectionId: _session.connection.id,
                profile: _session.connection.gatewayProfile,
                sessionId: localSessionId,
                text: _draftToRestore!,
                isCurrent: canRestore,
              ));
        if (!_current(owned)) return;
      }
      // Settle late mask (Rust `ng_settle_late_mask`), computed
      // after the tombstone and draft awaits: bit0 voice
      // terminal, bit1 settled wire id, bit2 clear display, bit3
      // received outcome, bit4 forget settled requests, bit5
      // claim as settled, bit6 refresh history, bit7 cue, bit8
      // background notification, bit9 conversation reply first.
      // Live wire and the settled snapshot stay separate flags.
      final lateWire = wireEmitted;
      final lateClaim =
          completed != false && _persistedTurns[settledTurnId] != null;
      final lateFloor = _floor != null;
      final lateResponseRow =
          lateWire &&
          lateFloor &&
          _history.any((row) => _responseRow(row, _floor!));
      final lateBackground = _session._background;
      final lateKind = completed == true
          ? HermesNotificationKind.turnDone
          : HermesNotificationKind.turnError;
      final lateNotify =
          settledWireEmitted &&
          completed != null &&
          lateBackground &&
          settledTurnId != null;
      final lateKindEnabled = lateNotify && notificationKindEnabled(lateKind);
      final latePublic =
          lateNotify &&
          lateKindEnabled &&
          completed == true &&
          publicFinal != null &&
          publicFinal.isNotEmpty;
      final lateAccount = latePublic && _session.hasCurrentAccount;
      final settleLateMask = _ngCode(
        () {
          final code = rust_ng.ngSettleLateMask(
            completedTri: completedTri,
            settledTurnIdPresent: settledTurnId != null,
            turnIdPresent: turnId != null,
            wireIdPresent: _wireTurnId != null,
            wireEmitted: lateWire,
            displayNonempty: _display.isNotEmpty,
            claimPresent: lateClaim,
            floorPresent: lateFloor,
            hasResponseRow: lateResponseRow,
            settledWireEmitted: settledWireEmitted,
            background: lateBackground,
            kindEnabled: lateKindEnabled,
            publicFinalNonempty: latePublic,
            hasCurrentAccount: lateAccount,
          );
          if (code < 0 || code > 1023) throw StateError('decline');
          return code;
        },
        () =>
            (settledTurnId != null ? 1 : 0) |
            (_wireTurnId != null ? 2 : 0) |
            (!lateWire ? 4 : 0) |
            (lateWire && turnId != null && _display.isNotEmpty ? 8 : 0) |
            (lateWire ? 16 : 0) |
            (lateClaim ? 32 : 0) |
            (lateWire && !(lateFloor && lateResponseRow) ? 64 : 0) |
            (settledWireEmitted && completed == true && !lateBackground
                ? 128
                : 0) |
            (lateNotify && lateKindEnabled ? 256 : 0) |
            (latePublic && lateAccount ? 512 : 0),
      );
      if (settleLateMask & 1 != 0) {
        _voiceTerminal = NormalGatewayTurnTerminal(
          turnId: settledTurnId!,
          completed: completed,
          publicFinalText: completed == true ? publicFinal : null,
        );
      }
      phase = completed == null
          ? NormalGatewayTurnPhase.reconciledUnknown
          : completed
          ? NormalGatewayTurnPhase.completed
          : NormalGatewayTurnPhase.failed;
      if (settleLateMask & 2 != 0) {
        _settledWireTurnIds.add(_wireTurnId!);
        if (_settledWireTurnIds.length > 32) {
          _settledWireTurnIds.remove(_settledWireTurnIds.first);
        }
      }
      if (settleLateMask & 4 != 0) {
        _display.clear();
        _timeline = _timeline.retainScopes(
          _priorDisplay
              .map((row) => row['_normal_projection_id'])
              .whereType<String>(),
        );
      }
      // Successful lifecycle settlement cannot establish an HTTP row match.
      if (settleLateMask & 8 != 0) {
        _receivedOutcomes.add(
          ReceivedScopeOutcome(
            id: turnId!,
            scopes: _display
                .map((row) => row['_normal_projection_id'])
                .whereType<String>(),
            outcome: completed == null
                ? ReceivedLifecycleOutcome.unknown
                : completed
                ? ReceivedLifecycleOutcome.completed
                : ReceivedLifecycleOutcome.failed,
          ),
        );
      }
      _cleanCompletedEmptySubmission(_history);
      _boundSettledPresentation();
      _error = error;
      _status = completed == null
          ? GatewayTurnStatus(
              kind: 'reconciled_unknown',
              text: serviceStrings.rel_svc_misc_gateway_idle_unconfirmed,
            )
          : null;
      _pendingInput.clear();
      _withdrawAttention();
      if (settleLateMask & 16 != 0) {
        _session.client?.forgetSettledServerRequestsForSession(localSessionId);
      }
      for (final row in _display) {
        row['_gateway_pending_response'] = false;
        if (completed == false) row['_chat_response_complete'] = false;
      }
      if (settleLateMask & 32 != 0) {
        final claim = _persistedTurns[settledTurnId];
        if (claim != null) {
          _persistedTurns[settledTurnId!] = claim.asSettled();
        }
      }
      _reconcilePersistedTurns();
      _boundSettledPresentation();
      _marker = null;
      _additionalRestoredMarkers.clear();
      _terminalReceipt = null;
      _settling = false;
      _notify();
      // Avoid a redundant physical read when recovery already accepted a
      // post-admission page. This is a fetch decision only, never retirement or
      // proof of correspondence between any saved row and a received scope.
      if (settleLateMask & 64 != 0) {
        unawaited(_refreshSettledHistory(owned));
      }
      if (settleLateMask & 128 != 0) {
        // The in-app cue; a completion notification covers the background.
        CompletionCuePlayer.instance.turnFinished(
          '${_session.connection.id}|$settledSessionId',
        );
      }
      if (settleLateMask & 256 != 0) {
        final kind = lateKind;
        {
          // A car conversation is posted only when the root supplied a producer
          // for this current account AND its native owner accepts it.
          // Otherwise (no producer, non-Android, owner absent or rejecting)
          // the existing generic terminal alert is preserved exactly.
          final conversation = settleLateMask & 512 != 0
              ? _session.conversationFor?.call(settledSessionId)
              : null;
          if (conversation == null ||
              !await _session.notifications.showConversationReply(
                origin: _session.connection,
                title: settledTitle,
                body: publicFinal!,
                turnId: settledTurnId!,
                sessionId: settledSessionId,
                connectionId: _session.connection.id,
                conversation: conversation,
              )) {
            await _session.notifications.showKind(
              origin: _session.connection,
              kind: kind,
              title: completed!
                  ? serviceStrings.hermes_response_ready
                  : serviceStrings.rel_svc_misc_hermes_turn_failed,
              body: settledTitle,
              eventId: settledTurnId!,
              sessionId: settledSessionId,
              connectionId: _session.connection.id,
              payload: jsonEncode({
                'sessionId': settledSessionId,
                'connectionId': _session.connection.id,
                'turnId': settledTurnId,
                'profile': normalizeServerProfile(
                  _session.connection.gatewayProfile,
                ),
                'profileScoped': true,
                ..._session._approvalOrigin,
              }),
            );
          }
        }
      }
    } catch (_) {
      // Settle exit mask stage 0 (Rust `ng_settle_exit_mask`).
      final catchCurrent = _current(owned);
      final catchMask = _ngCode(() {
        final code = rust_ng.ngSettleExitMask(
          stage: 0,
          current: catchCurrent,
          active: catchCurrent && snapshot.hasActiveTurn,
          recovering: false,
        );
        if (code < 0 || code > 15) throw StateError('decline');
        return code;
      }, () => catchCurrent && snapshot.hasActiveTurn ? 1 : 0);
      if (catchMask & 1 != 0) {
        phase = NormalGatewayTurnPhase.reconciling;
        _notify();
      }
    } finally {
      // Settle exit mask stage 1: bit1 clear settling, bit2
      // request recovery, bit3 release reconcile (independent
      // of current).
      final exitCurrent = _current(owned);
      final exitActive = snapshot.hasActiveTurn;
      final exitMask = _ngCode(
        () {
          final code = rust_ng.ngSettleExitMask(
            stage: 1,
            current: exitCurrent,
            active: exitActive,
            recovering: exitCurrent && exitActive && _recovering,
          );
          if (code < 0 || code > 15) throw StateError('decline');
          return code;
        },
        () =>
            (exitCurrent ? 2 : 0) |
            (exitCurrent && exitActive && !_recovering ? 4 : 0) |
            (!exitActive ? 8 : 0),
      );
      if (exitMask & 2 != 0) _settling = false;
      // The recovery flight owns its retry/backoff. Requeueing from inside
      // it would spin on a permanently rejected tombstone write.
      if (exitMask & 4 != 0) requestRecovery();
      // Settled, and its end already published: nothing about this turn is
      // left for keep-awake to wait on.
      if (exitMask & 8 != 0) {
        SystemSleepGate.instance.releaseReconcile(this);
      }
    }
  }

  void _notifyAuxiliary(StreamEvent event) {
    final background = _session._background;
    final notification = background && event.type == 'notification.show'
        ? GatewayNotification.fromEventData(event.data)
        : null;
    final notice = background
        ? GatewayNotice.fromGatewayEvent(event.type, event.data)
        : null;
    final kindCode = _ng2Plan(
      () => rust_ng.ng2AuxNotifyKind(
        background: background,
        isNotificationType: background && event.type == 'notification.show',
        hasNotification: notification != null,
        creditsPrefix:
            notification != null && notification.key.startsWith('credits.'),
        hasNotice: background && notice != null,
        noticeBackground:
            notice != null && notice.kind == GatewayNoticeKind.background,
      ),
      () => !background
          ? 0
          : notification != null
          ? (notification.key.startsWith('credits.') ? 1 : 2)
          : notice != null
          ? (notice.kind == GatewayNoticeKind.background ? 3 : 2)
          : 0,
      3,
    );
    if (kindCode == 0) return;
    final kind = switch (kindCode) {
      1 => HermesNotificationKind.credits,
      3 => HermesNotificationKind.backgroundDone,
      _ => HermesNotificationKind.plugin,
    };
    unawaited(
      _session.notifications
          .showKind(
            origin: _session.connection,
            kind: kind,
            title: 'Hermes — $title',
            body: notification?.text ?? notice!.text,
            eventId: notification?.key ?? notice!.identity,
            sessionId: storedSessionId ?? localSessionId,
            connectionId: _session.connection.id,
            payload: jsonEncode({
              'sessionId': storedSessionId ?? localSessionId,
              'connectionId': _session.connection.id,
              'profile': normalizeServerProfile(
                _session.connection.gatewayProfile,
              ),
              'profileScoped': true,
              ..._session._approvalOrigin,
            }),
          )
          .catchError((Object _) => false),
    );
  }

  void _notifyAttention(StreamEvent event, String requestId) {
    final wire = event.data['wire_request_id']?.toString() ?? requestId;
    final parked = _parkedAttention.remove(wire);
    final background = _session._background;
    final alreadyNotified =
        parked == null && background && _notifiedAttention.contains(wire);
    final entryGate = _ng2Plan(
      () => rust_ng.ng2AttentionEntry(
        parkedPresent: parked != null,
        background: parked == null && background,
        alreadyNotified: alreadyNotified,
        lengthAfterAdd: parked == null && background && !alreadyNotified
            ? _notifiedAttention.length + 1
            : _notifiedAttention.length,
      ),
      () => parked != null
          ? 0
          : !background
          ? 1
          : alreadyNotified
          ? 2
          : _notifiedAttention.length + 1 > 256
          ? 4
          : 3,
      4,
    );
    if (entryGate == 0) {
      // The same server request, redelivered after a reconnect under a new
      // local key: its notification is still up. Repost it in place, without
      // a sound, so its buttons answer the live key.
      _postAttention(event, requestId, wire, identity: parked!.eventId);
      return;
    }
    if (entryGate == 1 || entryGate == 2) return;
    _notifiedAttention.add(wire);
    if (entryGate == 4) {
      _notifiedAttention.remove(_notifiedAttention.first);
    }
    _postAttention(event, requestId, wire);
  }

  /// Posts (or, given the [identity] of one already up, silently updates)
  /// the notification of [requestId].
  void _postAttention(
    StreamEvent event,
    String requestId,
    String wire, {
    String? identity,
  }) {
    final kindMask = _ng2Plan(
      () => rust_ng.ng2AttentionKind(
        isApproval: event.type == 'approval.request',
        hasIdentity: identity != null,
      ),
      () =>
          (event.type == 'approval.request' ? 1 : 0) |
          (identity != null ? 6 : 0),
      7,
    );
    final eventId = kindMask & 4 != 0 ? identity! : requestId;
    final approval = kindMask & 1 != 0;
    final kind = approval
        ? HermesNotificationKind.approval
        : HermesNotificationKind.input;
    final sessionId = storedSessionId ?? localSessionId;
    final shown = _session.notifications
        .showKind(
          origin: _session.connection,
          kind: kind,
          title: approval
              ? serviceStrings.rel_svc_misc_approval_needed_title(title)
              : serviceStrings.rel_svc_misc_input_needed_title(title),
          // Sensitive request text and secrets never enter a notification.
          body: approval
              ? serviceStrings.release_chat_notification_review_action
              : serviceStrings.release_chat_notification_respond,
          // Kept across a reconnect's new local key: one notification per
          // request. Same identity the chat route uses for its own post.
          eventId: eventId,
          sessionId: sessionId,
          connectionId: _session.connection.id,
          actions: approval
              ? [
                  TurnNotificationAction(
                    id: 'approve',
                    label: serviceStrings.approve,
                  ),
                  TurnNotificationAction(
                    id: 'reject',
                    label: serviceStrings.deny,
                  ),
                ]
              : const [],
          payload: jsonEncode({
            'sessionId': sessionId,
            'connectionId': _session.connection.id,
            'requestId': requestId,
            'profile': normalizeServerProfile(
              _session.connection.gatewayProfile,
            ),
            'profileScoped': true,
            ..._session._approvalOrigin,
          }),
          onlyAlertOnce: kindMask & 2 != 0,
        )
        .then<void>((_) {}, onError: (Object _) {});
    _postedAttention[requestId] = (
      kind: kind,
      sessionId: sessionId,
      eventId: eventId,
      wire: wire,
      shown: shown,
    );
  }

  /// Keeps the notification of [requestId] (or of every request of this
  /// chat) up while its socket is gone: nothing answered it.
  void _parkAttention([String? requestId]) {
    final ids = requestId == null
        ? _postedAttention.keys.toList()
        : [requestId];
    for (final id in ids) {
      final posted = _postedAttention.remove(id);
      if (posted != null) _parkedAttention[posted.wire] = posted;
    }
  }

  /// Takes down the attention notification of [requestId], or of every
  /// request of this chat (parked ones too). Runs after a still-pending post
  /// so it cannot be overtaken by it.
  void _withdrawAttention([String? requestId]) {
    final ids = requestId == null
        ? _postedAttention.keys.toList()
        : [requestId];
    for (final id in ids) {
      final posted = _postedAttention.remove(id);
      if (posted != null) _cancelAttention(posted);
    }
    if (requestId == null) {
      for (final posted in _parkedAttention.values.toList()) {
        _cancelAttention(posted);
      }
      _parkedAttention.clear();
    }
  }

  /// After a resume that started once [parked] were parked: the server's
  /// `open_requests` is authoritative for them, so those it no longer lists
  /// were answered (perhaps on another device) or withdrawn meanwhile.
  void _reconcileParkedAttention(Set<String> parked, List<dynamic> open) {
    if (parked.isEmpty) return;
    final listed = {
      for (final raw in open)
        if (raw is Map && raw['id'] is String) raw['id'] as String,
    };
    for (final wire in parked) {
      if (listed.contains(wire)) continue;
      final posted = _parkedAttention.remove(wire);
      if (posted != null) _cancelAttention(posted);
    }
  }

  void _cancelAttention(_PostedAttention posted) {
    unawaited(
      posted.shown
          .then(
            (_) => _session.notifications.cancelKind(
              kind: posted.kind,
              eventId: posted.eventId,
              sessionId: posted.sessionId,
              connectionId: _session.connection.id,
              profile: _session.connection.gatewayProfile,
            ),
          )
          .catchError((Object _) {}),
    );
  }

  Future<void> _refreshSettledHistory(int generation) async {
    final stored = storedSessionId;
    if (stored == null) return;
    try {
      final fresh = await _readLatestHistory(stored);
      final current = _current(generation);
      final active = snapshot.hasActiveTurn;
      final accepted = current && !active && _acceptHistory(fresh);
      final gate = _ng2Plan(
        () => rust_ng.ng2RefreshSettledGate(
          hasStored: true,
          current: current,
          active: active,
          accepted: accepted,
        ),
        () => !current || active || !accepted ? 0 : 1,
        1,
      );
      if (gate == 0) return;
      _cleanCompletedEmptySubmission(fresh.rows);
      _notify();
    } catch (_) {
      /* keep the received final response */
    }
  }

  bool _cleanCompletedEmptySubmission(List<Map<String, dynamic>> fresh) {
    // Optional local prompt/empty-assistant scaffolds are not received output.
    // Never erase materialized scopes, imported scopes or child observers here.
    if (phase != NormalGatewayTurnPhase.completed ||
        !_canCleanEmptySubmission(fresh)) {
      return false;
    }
    _display.clear();
    _priorDisplay.clear();
    return true;
  }

  bool _canCleanEmptySubmission(List<Map<String, dynamic>> fresh) {
    // A stale page cannot clean even empty scaffolds. The floor is a read
    // eligibility guard here, never correlation for materialized receipts.
    final rows = [..._priorDisplay, ..._display];
    final floorBlocked =
        _floor != null && !fresh.any((row) => _responseRow(row, _floor!));
    final hasPresentation =
        _timeline.runs.isNotEmpty ||
        _tools.isNotEmpty ||
        _hasTurnSubagentPresentation;
    final entryGate = _ng2Plan(
      () => rust_ng.ng2CleanEmptyGate(
        phase: 0,
        completed: phase == NormalGatewayTurnPhase.completed,
        floorBlocked: floorBlocked,
        hasPresentation: hasPresentation,
        rowsLen: rows.length,
        pairOk: false,
        freshOk: false,
      ),
      () =>
          phase == NormalGatewayTurnPhase.completed &&
              !floorBlocked &&
              !hasPresentation &&
              rows.isNotEmpty &&
              !rows.length.isOdd
          ? 1
          : 0,
      1,
    );
    if (entryGate == 0) return false;
    for (var i = 0; i < rows.length; i += 2) {
      final pairOk =
          rows[i]['role'] == 'user' &&
          rows[i + 1]['role'] == 'assistant' &&
          !(rows[i + 1]['content']?.toString().isNotEmpty ?? false) &&
          !(rows[i + 1]['_gateway_reasoning']?.toString().isNotEmpty ?? false);
      final pairGate = _ng2Plan(
        () => rust_ng.ng2CleanEmptyGate(
          phase: 1,
          completed: false,
          floorBlocked: false,
          hasPresentation: false,
          rowsLen: 0,
          pairOk: pairOk,
          freshOk: false,
        ),
        () =>
            rows[i]['role'] != 'user' ||
                rows[i + 1]['role'] != 'assistant' ||
                (rows[i + 1]['content']?.toString().isNotEmpty ?? false) ||
                (rows[i + 1]['_gateway_reasoning']?.toString().isNotEmpty ??
                    false)
            ? 0
            : 1,
        1,
      );
      if (pairGate == 0) return false;
    }
    final user = fresh.lastIndexWhere((row) => row['role'] == 'user');
    final freshOk =
        user >= 0 && fresh.skip(user + 1).any(_displayableResponseRow);
    final tailGate = _ng2Plan(
      () => rust_ng.ng2CleanEmptyGate(
        phase: 2,
        completed: false,
        floorBlocked: false,
        hasPresentation: false,
        rowsLen: 0,
        pairOk: false,
        freshOk: freshOk,
      ),
      () => freshOk ? 1 : 0,
      1,
    );
    return tailGate == 1;
  }

  NormalGatewayChatSnapshot? _rejectForHandoff() {
    final active = snapshot.hasActiveTurn;
    final handoffMask = _ng2Plan(
      () => rust_ng.ng2HandoffMask(
        active: active,
        listenersEmpty: active && _listeners.isEmpty,
        draftAllowed: active && _draftRestoreAllowed,
        hasDraft: active && _draftToRestore != null,
        hasHandle:
            active &&
            _listeners.isEmpty &&
            _draftRestoreAllowed &&
            _draftToRestore != null &&
            _draftHandle != null,
        hasMarker: active && _marker != null,
      ),
      () => !active
          ? 0
          : 1 |
                (_listeners.isEmpty &&
                        _draftRestoreAllowed &&
                        _draftToRestore != null &&
                        _draftHandle != null
                    ? 2
                    : 0) |
                (_marker != null ? 4 : 0),
      7,
    );
    if (handoffMask & 1 == 0) return null;
    assert(!wireEmitted);
    _handoffRejection = StateError(
      serviceStrings.rel_svc_misc_stored_identity_turn_conflict,
    );
    _generation++; // fences held ensure/history/write-ahead and submit starts
    _reservation = null;
    _retryTimer?.cancel();
    _baselineTimer?.cancel();
    final baseline = _baselineRead;
    if (baseline != null && !baseline.isCompleted) baseline.complete(null);
    phase = NormalGatewayTurnPhase.failed;
    _error = _handoffRejection.toString();
    _display.clear();

    if (handoffMask & 2 != 0) {
      unawaited(
        _restoreDraft(
          _draftHandle!,
          _draftToRestore!,
          () => !_session._closed && _draftRestoreAllowed,
        ),
      );
    }
    final marker = _marker;
    if (handoffMask & 4 != 0) {
      _session._retirePreWireMarker(marker!);
    }
    return snapshot;
  }

  void _close() {
    SystemSleepGate.instance.releaseReconcile(this);
    _generation++;
    _retryTimer?.cancel();
    _baselineTimer?.cancel();
    final baseline = _baselineRead;
    if (baseline != null && !baseline.isCompleted) baseline.complete(null);
    _listeners.clear();
    _pendingInput.clear();
    _display.clear();
    _priorDisplay.clear();
    _settledPresentation.clear();
    _receivedOutcomes.clear();
    _persistedTurns.clear();
    _historyConfirmationRows = [];
    _historyPresentation.clear();
    _historyPresentationObservation = 0;
    _timeline = _timeline.clear();
    _tools.clear();
    _subagents.clear();
    _observedSubagents.clear();
    _inputUpdates.clear();
    _auxiliaryEvents.clear();
    _hasTurnSubagentPresentation = false;
  }

  Future<void> _restoreDraft(
    ComposerDraftHandle handle,
    String text,
    bool Function() isCurrent,
  ) =>
      _session.presentation?.restoreRejectedDraft(
        handle: handle,
        text: text,
        isCurrent: isCurrent,
      ) ??
      handle.save(text, isCurrent: isCurrent);
}

/// Session/account-scoped physical read authority. A redirect is NOT permission
/// to lend a losing owner's in-flight read to the winner. Admission and close
/// invalidate synchronously; only accepted success advances freshness.
class NormalGatewayHistoryRead {
  const NormalGatewayHistoryRead._(
    this._owner,
    this._local,
    this._binding,
    this._stored,
    this._generation,
    this._observation,
  );
  final NormalGatewayChatOwner _owner;
  final String _local;
  final String? _binding;
  final String _stored;
  final int _generation;
  final int _observation;

  int get _readMask => _ng2Plan(
    () => rust_ng.ng2HistoryRead(
      phase: 0,
      closed: _owner._session._closed,
      redirected: _owner._redirect != null,
      localEqual: _owner.localSessionId == _local,
      bindingEqual: _owner.storedSessionId == _binding,
      storedMatches: (_binding ?? _local) == _stored,
      generationEqual: _owner._generation == _generation,
      superseded: _observation < _owner._historyObservation,
      active: false,
    ),
    () {
      final attached =
          !_owner._session._closed &&
          _owner._redirect == null &&
          _owner.localSessionId == _local &&
          _owner.storedSessionId == _binding &&
          (_binding ?? _local) == _stored;
      final superseded = _observation < _owner._historyObservation;
      return (attached ? 1 : 0) |
          (superseded ? 2 : 0) |
          (attached && _owner._generation == _generation && !superseded
              ? 4
              : 0);
    },
    7,
  );

  bool get isAttached => _readMask & 1 != 0;

  bool get isSuperseded => _readMask & 2 != 0;

  bool get isCurrent => _readMask & 4 != 0;
}

class _GatewayHistoryObservation {
  const _GatewayHistoryObservation(this.rows, this.read);
  final List<Map<String, dynamic>> rows;
  final NormalGatewayHistoryRead read;
  int get observation => read._observation;
}

/// Per-row read order survives alias transfer without lending latest authority.
class _HistoryPresentationRow {
  _HistoryPresentationRow(Map<String, dynamic> row, this.observation)
    : row = Map<String, dynamic>.unmodifiable({
        for (final entry in row.entries)
          entry.key: _immutableHistoryPresentationValue(entry.value),
      });

  final Map<String, dynamic> row;
  final int observation;
}

Object? _immutableHistoryPresentationValue(Object? value) {
  if (value is Map<String, dynamic>) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries)
        entry.key: _immutableHistoryPresentationValue(entry.value),
    });
  }
  if (value is List) {
    return List<dynamic>.unmodifiable(
      value.map(_immutableHistoryPresentationValue),
    );
  }
  return value;
}

/// Received historical output, not a second admission or canonical transcript.
/// Observation order belongs to receipts, never a guessed HTTP interval.
class _SettledGatewayPresentation {
  const _SettledGatewayPresentation({
    required this.observation,
    required this.rows,
    required this.tools,
    required this.timeline,
    required this.outcomes,
  });
  final int observation;
  final List<Map<String, dynamic>> rows;
  final List<GatewayToolActivity> tools;
  final ChatTimeline timeline;
  final List<ReceivedScopeOutcome> outcomes;
}

/// Immutable received anchors owned by one positive persistence receipt. The
/// lifecycle settlement bit grants presentation cleanup only, never admission.
class _ReceivedTurnPersistence {
  _ReceivedTurnPersistence({
    required this.receipt,
    required Set<String> scopes,
    required List<GatewayToolActivity> tools,
    required this.afterObservation,
    this.settled = false,
  }) : scopes = Set<String>.unmodifiable(scopes),
       tools = List<GatewayToolActivity>.unmodifiable(tools);

  final NormalGatewayPersistedTurn receipt;
  final Set<String> scopes;
  final List<GatewayToolActivity> tools;
  final int afterObservation;
  final bool settled;

  _ReceivedTurnPersistence asSettled() => _ReceivedTurnPersistence(
    receipt: receipt,
    scopes: scopes,
    tools: tools,
    afterObservation: afterObservation,
    settled: true,
  );
}

Map<String, dynamic> _eventPlan(String type) {
  try {
    return Map<String, dynamic>.from(
      jsonDecode(rust_session.sessionEventPlan(kind: type)) as Map,
    );
  } catch (_) {
    _noteRustSessionFailure();
  }
  return _eventPlanDart(type);
}

Map<String, dynamic> _eventPlanDart(String type) {
  final interactive = _interactiveDart(type);
  return {
    'auxiliary': const {
      'notification.show',
      'notification.clear',
      'background.complete',
      'btw.complete',
      'review.summary',
      'connection.request',
      'connection.update',
    }.contains(type),
    'interactive': interactive,
    'input_update': interactive && !type.endsWith('.request'),
    'clarify_remaining': type == 'clarify.remaining',
    'cancel_expire': type == 'request.cancel' || type.endsWith('.expire'),
    'subagent': type.startsWith('subagent.'),
    'failure': const {'error', 'turn.error'}.contains(type),
    'terminal': const {
      'message.complete',
      'turn.end',
      'turn.error',
      'error',
    }.contains(type),
    'body':
        type.startsWith('message.') ||
        type.startsWith('tool.') ||
        type.startsWith('reasoning.'),
    'reconciling_resume': type == 'message.delta' || type.startsWith('tool.'),
    'observation':
        type.startsWith('tool.') ||
        const {
          'message.delta',
          'message.interim',
          'message.complete',
        }.contains(type),
  };
}

bool _interactive(String type) {
  try {
    return rust_session.sessionInteractive(kind: type);
  } catch (_) {
    _noteRustSessionFailure();
  }
  return _interactiveDart(type);
}

bool _interactiveDart(String type) => const {
  'approval.request',
  'setup_beat.request',
  'clarify.request',
  'clarify.remaining',
  'sudo.request',
  'secret.request',
  'sudo.expire',
  'secret.expire',
  'request.cancel',
}.contains(type);

int? _numericFloor(List<Map<String, dynamic>> rows) {
  try {
    final floor = rust_session.sessionNumericFloor(rowsJson: jsonEncode(rows));
    if (floor != null) return floor < 0 ? null : floor;
  } catch (_) {
    _noteRustSessionFailure();
  }
  return _numericFloorDart(rows);
}

int? _numericFloorDart(List<Map<String, dynamic>> rows) {
  var floor = 0;
  for (final row in rows) {
    final id = row['id'];
    final value = id is int ? id : int.tryParse(id?.toString() ?? '');
    if (value == null || value < 0) return null;
    if (value > floor) floor = value;
  }
  return floor;
}

// A fresh displayable response, never proof of a successful terminal outcome.
bool _responseRow(Map<String, dynamic> row, int floor) {
  try {
    final ok = rust_session.sessionResponseRow(
      rowJson: jsonEncode(row),
      floor: floor,
    );
    if (ok != null) return ok;
  } catch (_) {
    _noteRustSessionFailure();
  }
  return _responseRowDart(row, floor);
}

bool _responseRowDart(Map<String, dynamic> row, int floor) {
  final id = int.tryParse(row['id']?.toString() ?? '');
  return id != null && id > floor && _displayableResponseRow(row);
}

bool _displayableResponseRow(Map<String, dynamic> row) {
  try {
    final ok = rust_session.sessionDisplayableResponseRow(
      rowJson: jsonEncode(row),
    );
    if (ok != null) return ok;
  } catch (_) {
    _noteRustSessionFailure();
  }
  return _displayableResponseRowDart(row);
}

bool _displayableResponseRowDart(Map<String, dynamic> row) {
  final role = row['role'];
  return (role == 'assistant' || role == 'agent') &&
      (row['tool_calls'] == null ||
          row['tool_calls'] is List && (row['tool_calls'] as List).isEmpty) &&
      row['tool_call_id'] == null &&
      row['_gateway_interim'] != true &&
      row['interim'] != true &&
      row['is_interim'] != true &&
      row['finish_reason'] != 'tool_calls' &&
      (row['content']?.toString().trim().isNotEmpty ?? false);
}

String? _failure(Map<String, dynamic> state) {
  try {
    final decision = rust_session.sessionFailure(stateJson: jsonEncode(state));
    if (decision != null) {
      if (decision.isEmpty) return null;
      if (decision.startsWith('error:')) return decision.substring(6);
      final rest = decision.substring(7);
      final split = rest.indexOf(':');
      final status = rest.substring(0, split);
      final present = rest[split + 1] == '1';
      final message = rest.substring(split + 3);
      return present
          ? message
          : serviceStrings.rel_svc_misc_gateway_turn_status(status);
    }
  } catch (_) {
    _noteRustSessionFailure();
  }
  return _failureDart(state);
}

String? _failureDart(Map<String, dynamic> state) {
  final status = state['status']?.toString().toLowerCase();
  final error = state['error']?.toString().trim() ?? '';
  if (error.isNotEmpty) return error;
  if (const {
    'error',
    'failed',
    'interrupted',
    'cancelled',
    'canceled',
  }.contains(status)) {
    return state['message']?.toString() ??
        serviceStrings.rel_svc_misc_gateway_turn_status(status ?? '');
  }
  return null;
}
