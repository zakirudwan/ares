// One signed-in gateway for NextGen: its REST client and one authenticated
// `/api/ws` JSON-RPC connection kept alive with a fresh single-use ticket per
// attempt, exponential backoff, and terminal states for an expired sign-in or
// a Host/Origin guard rejection.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/connection_manager.dart';
import '../../core/services/dashboard_api_client.dart';
import '../../core/services/desktop_gateway_client.dart';
import '../../core/services/hermes_sign_in.dart';
import '../../core/services/notification_prefs.dart';
import '../../core/services/remote_files_client.dart';
import '../../core/services/remote_workspace.dart';
import '../../core/services/chat_presentation_state.dart';
import '../../core/services/connection_mutation_barrier.dart';
import '../../core/services/gateway_wake_word.dart';
import '../../core/services/gpt_live_conversation.dart';
import '../../core/services/voice_live_mode.dart';
import '../../core/services/ws_client.dart';
import '../../src/rust/api/nextgen_gateway.dart' as rust_ngw;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../nextgen_l10n.dart';
import 'nextgen_projects.dart';
import '../../core/services/system_sleep_gate.dart';
import '../../core/utils/rust_fallback_counter.dart';

bool _ngwNativeFailed = false;
void _ngwNoteFailure(Object error) {
  if (_ngwNativeFailed) return;
  _ngwNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _ngwNativeFailed = false;
        RustFallbackCounter.record(
          RustFallbackModule.nextgenGateway,
          RustFallbackReason.latchOff,
        );
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) {
          _ngwNativeFailed = false;
          RustFallbackCounter.record(
            RustFallbackModule.nextgenGateway,
            RustFallbackReason.latchOff,
          );
        } else {
          RustFallbackCounter.record(
            RustFallbackModule.nextgenGateway,
            RustFallbackReason.initFailed,
          );
        }
      });
}

bool _ngwBool(bool Function() call, bool Function() fallback) {
  if (_ngwNativeFailed) {
    RustFallbackCounter.record(
      RustFallbackModule.nextgenGateway,
      RustFallbackReason.latchOn,
    );
    return fallback();
  }
  try {
    return call();
  } catch (e) {
    RustFallbackCounter.record(
      RustFallbackModule.nextgenGateway,
      RustFallbackReason.boolThrow,
    );
    _ngwNoteFailure(e);
    return fallback();
  }
}

int _ngwCode(Object Function() call, int Function() fallback) {
  if (_ngwNativeFailed) {
    RustFallbackCounter.record(
      RustFallbackModule.nextgenGateway,
      RustFallbackReason.latchOn,
    );
    return fallback();
  }
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    RustFallbackCounter.record(
      RustFallbackModule.nextgenGateway,
      RustFallbackReason.codeThrow,
    );
    _ngwNoteFailure(e);
    return fallback();
  }
}

enum NgConnectionPhase {
  idle,
  connecting,
  connected,
  reconnecting,
  sessionExpired,
  failed,
}

@immutable
class NgConnectionState {
  final NgConnectionPhase phase;
  final int attempt;
  final DateTime? retryAt;
  final String? reason;
  const NgConnectionState(
    this.phase, {
    this.attempt = 0,
    this.retryAt,
    this.reason,
  });

  bool get isConnected => phase == NgConnectionPhase.connected;

  String get label => switch (phase) {
    NgConnectionPhase.idle => ngL.ng_offline,
    NgConnectionPhase.connecting => ngL.ng_connecting,
    NgConnectionPhase.connected => ngL.ng_connected,
    NgConnectionPhase.reconnecting => ngL.ng_reconnecting,
    NgConnectionPhase.sessionExpired => ngL.ng_signed_out,
    NgConnectionPhase.failed => ngL.ng_connection_failed,
  };
}

/// Minimal lifecycle contract for live NextGen chat controllers owned or
/// parked by a [NextGenGateway], avoiding a circular import with
/// `chat_controller.dart`.
abstract interface class NgTrackedChat {
  String? get storedId;
  String get draftKey;
  bool get running;
  bool get hasOpenRequest;
  void dispose();
}

/// A server→client request (approval, clarify, sudo, secret…) routed to the
/// chat whose runtime session it names.
class NgServerRequest {
  final GatewayServerRequest raw;
  final String? sessionId;
  NgServerRequest(this.raw) : sessionId = raw.params['session_id']?.toString();

  String get id => raw.id;
  String get method => raw.method;
  Map<String, dynamic> get params => raw.params;
}

class NextGenGateway extends ChangeNotifier {
  NextGenGateway(this.connection, {DashboardClient? dashboard})
    : url = GatewayUrl.parse(
        connection.singleLoginUrl ??
            DesktopGatewayClient.normalizedGatewayBaseUrl(connection),
      ),
      dashboard = dashboard ?? DashboardClient.fromConnection(connection) {
    // NextGen reads chats from the dashboard for every connection, so stored
    // ids always match the ones its `/api/ws` socket resumes.
    api = DashboardApiClient.withDashboard(this.dashboard, profile: profile);
    _draftAccount = ConnectionMutationBarrier.capture(connection.id);
    writes = DashboardSessionWrites(this.dashboard, profile: profile);
    workspace = RemoteWorkspaceOwner(
      connectionId: connection.id,
      expectedBaseUrl: DesktopGatewayClient.normalizedGatewayBaseUrl(
        connection,
      ),
      profile: profile,
      dashboard: this.dashboard,
      connect: connected,
      ownsSocket: (ws) => !_disposed && identical(ws, _ws) && ws.isConnected,
    );
    SystemSleepGate.instance.addListener(_onSystemSleep);
  }

  /// The socket was stopped because the computer slept or the session
  /// locked; it restarts when [SystemSleepGate] clears. Open chats resume
  /// through [reconnected]; nothing is sent again.
  bool _pausedForSleep = false;

  void _onSystemSleep() {
    if (_disposed) return;
    if (SystemSleepGate.instance.value) {
      if (!_running) return;
      stop();
      _pausedForSleep = true;
      return;
    }
    if (!_pausedForSleep) return;
    _pausedForSleep = false;
    _attempt = 0;
    start();
  }

  late final RemoteWorkspaceOwner workspace;
  late final draftPresentation = ChatPresentationRegistry.forConnection(
    connection,
  );
  late final Object? _draftAccount;
  bool get draftAccountCurrent =>
      !_disposed &&
      ConnectionMutationBarrier.isCurrent(connection.id, _draftAccount);

  /// Browsers and attachment cards close their own clients, never the live gateway.
  RemoteFilesClient createFilesClient({
    String? sessionId,
    int? maxDownloadBytes,
  }) => RemoteFilesClient.fromConnection(
    connection,
    sessionId: sessionId,
    maxDownloadBytes: maxDownloadBytes,
  );

  NgProjects? _projects;
  GatewayWakeWordController? _wakeWord;
  VoiceLiveModeController? _voiceLiveMode;

  NgProjects projects(SharedPreferences preferences) =>
      _projects ??= NgProjects(this, preferences);

  /// Gateway-backed wake-word controller scoped to this connection/profile.
  GatewayWakeWordController get wakeWord =>
      _wakeWord ??= GatewayWakeWordController(
        transport: GatewayWakeTransport.fromNextGen(this),
      );

  @visibleForTesting
  set debugWakeWord(GatewayWakeWordController? controller) {
    _wakeWord?.dispose();
    _wakeWord = controller;
  }

  /// Gateway-backed GPT-Live / Chained mode controller for this profile.
  VoiceLiveModeController get voiceLiveMode =>
      _voiceLiveMode ??= VoiceLiveModeController.fromNextGen(this);

  @visibleForTesting
  set debugVoiceLiveMode(VoiceLiveModeController? controller) {
    _voiceLiveMode?.dispose();
    _voiceLiveMode = controller;
  }

  GptLiveTransport createGptLiveTransport() =>
      GptLiveGatewayTransport.fromDashboard(dashboard, profile: profile);

  final SavedConnection connection;
  final GatewayUrl url;
  final DashboardClient dashboard;

  /// Session/history REST surface (dashboard-backed for single sign-in).
  /// Assignable so tests can serve history pages.
  late DashboardApiClient api;
  late final DashboardSessionWrites writes;

  String? get profile {
    final p = connection.gatewayProfile?.trim();
    return p == null || p.isEmpty ? null : p;
  }

  NgConnectionState _state = const NgConnectionState(NgConnectionPhase.idle);
  NgConnectionState get state => _state;

  WsClient? _ws;
  WsClient? get socket => _ws;
  Map<String, dynamic>? readyFrame;
  bool get sessionAuthority =>
      WsClient.readyFrameHasSessionAuthority(readyFrame);

  final _events = StreamController<StreamEvent>.broadcast();
  final _requests = StreamController<NgServerRequest>.broadcast();
  final _reconnected = StreamController<void>.broadcast();
  final _withdrawn = StreamController<String>.broadcast();

  /// Every server event on the current socket.
  Stream<StreamEvent> get events => _events.stream;

  /// Server→client requests on the current socket.
  Stream<NgServerRequest> get serverRequests => _requests.stream;

  /// Fires after each successful (re)connection, so open chats can resume.
  Stream<void> get reconnected => _reconnected.stream;

  /// Requests not yet answered, by id, so a chat opened later still sees them.
  final Map<String, NgServerRequest> openRequests = {};

  /// Live session id → stored session id, for every chat opened on this
  /// socket, so the sidebar can tell which stored chats are waiting on you.
  final Map<String, String> _storedByRuntime = {};

  void bindRuntime(String runtimeId, String storedId) {
    if (_storedByRuntime[runtimeId] == storedId) return;
    _storedByRuntime[runtimeId] = storedId;
    if (!_disposed) notifyListeners();
  }

  /// The stored session behind live session [runtimeId], when known.
  String? storedIdFor(String runtimeId) => _storedByRuntime[runtimeId];

  /// Stored ids of chats blocked on an approval, question or secret.
  Set<String> get needsYou => {
    for (final r in openRequests.values)
      if (r.sessionId != null) _storedByRuntime[r.sessionId!] ?? r.sessionId!,
  };

  /// Requests a dropped socket took with it, by id → live session id. A
  /// dropped connection is no answer: the server may still wait on each, so
  /// its notification stays up until a redelivery confirms it, or a
  /// `request.cancel` or an authoritative read settles it.
  final Map<String, String> _dropped = {};
  static const _maxDropped = 64;

  /// The socket is gone: its requests can no longer be answered on it.
  void _forgetSocket() {
    _ws = null;
    _rememberDropped();
    openRequests.clear();
    _storedByRuntime.clear();
  }

  /// Drops the socket as a lost connection does (tests only).
  @visibleForTesting
  void debugDropSocket() {
    _forgetSocket();
    if (!_disposed) notifyListeners();
  }

  void _rememberDropped() {
    for (final entry in openRequests.entries) {
      final sid = entry.value.sessionId;
      if (sid != null) _dropped[entry.key] = sid;
    }
    final evict = _ngwCode(
      () {
        final c = rust_ngw.ngwDroppedEvict(count: _dropped.length);
        if (c < 0 || c > _dropped.length) throw StateError('decline');
        return c;
      },
      () =>
          _dropped.length - _maxDropped > 0 ? _dropped.length - _maxDropped : 0,
    );
    for (var i = 0; i < evict; i++) {
      _dropped.remove(_dropped.keys.first);
    }
  }

  /// Whether [id] may still be waiting for an answer: open on this socket,
  /// or open on a dropped one and not settled since.
  bool awaitsAnswer(String id) =>
      openRequests.containsKey(id) || _dropped.containsKey(id);

  /// Live chat controllers bound to this gateway (active or parked).
  final Set<NgTrackedChat> _trackedChats = {};
  final LinkedHashMap<String, NgTrackedChat> _parkedChats = LinkedHashMap();
  NgTrackedChat? _parkedActiveChat;
  final List<VoidCallback> _activityListeners = [];

  /// True while [NextGenHome] retains this gateway in the background after the
  /// user switched to another server profile with active work still running.
  bool retainedInBackground = false;

  /// Callback installed by [NextGenHome] while this gateway is parked so a
  /// retained chat finishing out of view still triggers background alerts and
  /// settlement bookkeeping without a mounted [NgMainPage].
  void Function(NgTrackedChat chat)? onParkedTurnFinished;

  /// Deduplication state shared between the mounted [NgMainPage] and a parked
  /// background watcher so switching profiles never duplicates or strands
  /// notifications.
  final Map<
    String,
    ({
      HermesNotificationKind kind,
      String? sessionId,
      String connectionId,
      String? profile,
    })
  >
  postedNotificationRequests = {};
  final LinkedHashSet<String> notifiedRequestIds = LinkedHashSet();
  static const maxNotifiedRequestIds = 256;
  final Set<String> postedReplySessionIds = {};

  bool rememberNotifiedRequest(String id) {
    final already = notifiedRequestIds.contains(id);
    if (!already) notifiedRequestIds.add(id);
    final code = _ngwCode(
      () {
        final c = rust_ngw.ngwNotifiedCode(
          already: already,
          countAfter: notifiedRequestIds.length,
        );
        if (c < 0 || c > 2) throw StateError('decline');
        return c;
      },
      () => already
          ? 0
          : notifiedRequestIds.length > maxNotifiedRequestIds
          ? 2
          : 1,
    );
    if (code == 0) return false;
    if (code == 2) {
      while (notifiedRequestIds.length > maxNotifiedRequestIds) {
        notifiedRequestIds.remove(notifiedRequestIds.first);
      }
    }
    return true;
  }

  Iterable<NgTrackedChat> get trackedChats => List.of(_trackedChats);

  bool get isDisposed => _disposed;

  bool get hasRunningChat => _trackedChats.any((c) => c.running);

  bool get hasOpenWork =>
      hasRunningChat ||
      openRequests.isNotEmpty ||
      _trackedChats.any((c) => c.hasOpenRequest);

  void addActivityListener(VoidCallback listener) =>
      _activityListeners.add(listener);

  void removeActivityListener(VoidCallback listener) =>
      _activityListeners.remove(listener);

  void registerChat(NgTrackedChat chat) {
    if (_disposed) return;
    _trackedChats.add(chat);
    noteChatActivityChanged();
  }

  void unregisterChat(NgTrackedChat chat) {
    _trackedChats.remove(chat);
    if (identical(_parkedActiveChat, chat)) _parkedActiveChat = null;
    _parkedChats.removeWhere((_, value) => identical(value, chat));
    noteChatActivityChanged();
  }

  void noteChatActivityChanged() {
    if (_disposed) return;
    for (final listener in List.of(_activityListeners)) {
      listener();
    }
  }

  /// Transfers live chat controllers from an unmounting [NgMainPage] so a
  /// retained background gateway keeps receiving wire events and approvals.
  void parkChats({
    NgTrackedChat? active,
    required Map<String, NgTrackedChat> cached,
  }) {
    if (_disposed) return;
    _parkedActiveChat = active;
    _parkedChats
      ..clear()
      ..addAll(cached);
    final activeId = active?.storedId;
    if (active != null && activeId != null && activeId.isNotEmpty) {
      _parkedChats[activeId] = active;
    }
  }

  /// Hands back parked chat controllers when [NgMainPage] remounts on this
  /// retained gateway.
  ({NgTrackedChat? active, Map<String, NgTrackedChat> cached})
  takeParkedChats() {
    final active = _parkedActiveChat;
    final cached = Map<String, NgTrackedChat>.of(_parkedChats);
    _parkedActiveChat = null;
    _parkedChats.clear();
    return (active: active, cached: cached);
  }

  /// Marks [id] answered (or cancelled) and tells listeners.
  void resolveRequest(String id) {
    final open = openRequests.remove(id) != null;
    final dropped = _dropped.remove(id) != null;
    final mask = _ngwCode(() {
      final c = rust_ngw.ngwResolveMask(
        open: open,
        dropped: dropped,
        disposed: _disposed,
      );
      if (c < 0 || c > 3) throw StateError('decline');
      return c;
    }, () => !open && !dropped ? 0 : (open && !_disposed ? 3 : 1));
    if (mask == 0) return;
    if (mask & 1 != 0 && !_withdrawn.isClosed) _withdrawn.add(id);
    if (mask & 2 != 0) {
      notifyListeners();
      noteChatActivityChanged();
    }
  }

  /// Ids of requests answered, withdrawn by the server, or found settled by
  /// an authoritative read: a chat showing one takes its card down.
  Stream<String> get withdrawnRequests => _withdrawn.stream;

  /// Ids of the cached requests (open, or taken by a dropped socket) that
  /// belong to any of [sessionIds] (runtime or stored ids). Capture this
  /// before an authoritative read so a request that arrives while the read is
  /// in flight is never mistaken for settled.
  Set<String> openRequestIdsFor(Iterable<String?> sessionIds) {
    final ids = sessionIds.whereType<String>().toSet();
    if (ids.isEmpty) return const {};
    return {
      for (final entry in openRequests.entries)
        if (_belongsTo(entry.value.sessionId, ids)) entry.key,
      for (final entry in _dropped.entries)
        if (_belongsTo(entry.value, ids)) entry.key,
    };
  }

  bool _belongsTo(String? sid, Set<String> sessionIds) {
    final runtimeIn = sid != null && sessionIds.contains(sid);
    return _ngwBool(
      () => rust_ngw.ngwBelongs(
        hasSid: sid != null,
        runtimeIn: runtimeIn,
        storedIn:
            sid != null &&
            !runtimeIn &&
            sessionIds.contains(_storedByRuntime[sid]),
      ),
      () =>
          sid != null &&
          (sessionIds.contains(sid) ||
              sessionIds.contains(_storedByRuntime[sid])),
    );
  }

  /// Applies the server's authoritative `open_requests` for one session (a
  /// `session.resume` or `session.events.since` reply): every request in
  /// [known] (cached when the read started) that the server no longer lists
  /// was settled — answered on another device, timed out or withdrawn — and
  /// is dropped; the listed ones are (re)delivered. A reply without the list
  /// ([open] not a List) says nothing and changes nothing. Never answers
  /// anything.
  ///
  /// [listsPrompts] is false for a canonical `session.events.since` reply:
  /// its list holds the owner's server requests only, never the questions
  /// and approvals it publishes as events (those come back in a
  /// `session.resume` snapshot's `prompts`). A prompt missing from it is
  /// still open, and is left alone; its own `*.settled` event takes it down.
  void reconcileOpenRequests(
    Object? open, {
    required Set<String> known,
    bool listsPrompts = true,
  }) {
    final list = open is List ? open : null;
    final code = _ngwCode(() {
      final c = rust_ngw.ngwReconcileCode(
        isList: list != null,
        nonEmpty: list != null && list.isNotEmpty,
      );
      if (c < 0 || c > 2) throw StateError('decline');
      return c;
    }, () => open is! List ? 0 : (open.isNotEmpty ? 2 : 1));
    if (code == 0) return;
    final socket = this.socket;
    _dropUnlisted(open, {
      for (final id in known)
        if (listsPrompts || socket == null || !socket.holdsCanonicalPrompt(id))
          id,
    });
    if (code == 2) socket?.deliverOpenRequests(list!);
  }

  void _dropUnlisted(Object? open, Set<String> known) {
    final list = open is List ? open : null;
    final code = _ngwCode(() {
      final c = rust_ngw.ngwReconcileCode(
        isList: list != null,
        nonEmpty: list != null && list.isNotEmpty,
      );
      if (c < 0 || c > 2) throw StateError('decline');
      return c;
    }, () => open is! List ? 0 : (open.isNotEmpty ? 2 : 1));
    if (code == 0) return;
    final listed = {
      for (final raw in list!)
        if (raw is Map && raw['id'] is String) raw['id'] as String,
    };
    for (final id in known) {
      if (!listed.contains(id)) resolveRequest(id);
    }
  }

  /// Re-reads which cached requests the server still has open and drops the
  /// rest. Needed for the legacy sidecar gateway only: when another client
  /// answers, it settles the request without telling the other viewers
  /// (`tui_gateway/server_requests.py` sends `request.cancel` only for a
  /// timeout or withdrawal). A session-authority gateway always withdraws a
  /// settled request with `request.cancel reason: resolved` to every attached
  /// viewer, and its `session.events.since` moves this connection's replay
  /// cursor, so it is not probed. A failed read leaves the cache as it is.
  Future<void> revalidateOpenRequests({Set<String>? sessions}) async {
    if (_disposed || sessionAuthority) return;
    final bySession = <String, Set<String>>{};
    void add(String id, String? sid) {
      if (sid == null || (sessions != null && !sessions.contains(sid))) return;
      bySession.putIfAbsent(sid, () => <String>{}).add(id);
    }

    for (final entry in openRequests.entries) {
      add(entry.key, entry.value.sessionId);
    }
    for (final entry in _dropped.entries) {
      add(entry.key, entry.value);
    }
    await Future.wait([
      for (final entry in bySession.entries)
        _revalidateSession(entry.key, entry.value),
    ]);
  }

  /// Larger than any event seq, so the read carries `open_requests` and no
  /// replayed events.
  static const _probeLastSeen = 9007199254740991;

  Future<void> _revalidateSession(String sessionId, Set<String> known) async {
    final inFlight = _probing[sessionId];
    if (inFlight != null) return inFlight;
    final probe = () async {
      try {
        final reply = await call('session.events.since', {
          'session_id': sessionId,
          'last_seen': _probeLastSeen,
        }, timeout: const Duration(seconds: 10));
        if (_disposed) return;
        final open = reply['open_requests'];
        _dropUnlisted(open, known);
        final list = open is List ? open : null;
        final code = _ngwCode(() {
          final c = rust_ngw.ngwReconcileCode(
            isList: list != null,
            nonEmpty: list != null && list.isNotEmpty,
          );
          if (c < 0 || c > 2) throw StateError('decline');
          return c;
        }, () => open is! List ? 0 : (open.isNotEmpty ? 2 : 1));
        if (code != 0) {
          // A dropped socket's request the server still waits on is
          // answerable again on this one.
          final restore = [
            for (final raw in list!)
              if (raw is Map && _dropped.containsKey(raw['id'])) raw,
          ];
          if (restore.isNotEmpty) socket?.deliverOpenRequests(restore);
        }
      } catch (_) {
        // Unknown: keep what the socket delivered.
      }
    }();
    _probing[sessionId] = probe;
    try {
      await probe;
    } finally {
      if (identical(_probing[sessionId], probe)) _probing.remove(sessionId);
    }
  }

  final Map<String, Future<void>> _probing = {};
  final Map<String, Timer> _activityProbes = {};

  /// Every server event on the socket, before chats see it. A withdrawal is
  /// applied here for every session — not only the one whose chat is open —
  /// so the needs-you highlight and notifications follow it. On the legacy
  /// gateway, activity in a session parked on a request (the agent carried
  /// on: someone answered elsewhere) re-reads that session's open requests.
  void _onSocketEvent(StreamEvent event) {
    final route = _ngwCode(
      () {
        final c = rust_ngw.ngwSocketEventRoute(
          typeCode: switch (event.type) {
            'request.cancel' => 0,
            'clarify.request' => 1,
            _ => 2,
          },
        );
        if (c < 0 || c > 2) throw StateError('decline');
        return c;
      },
      () => event.type == 'request.cancel'
          ? 0
          : event.type == 'clarify.request'
          ? 1
          : 2,
    );
    if (route == 0) {
      // Cancel id chain: id, request_id, prompt_id, no trim; the first
      // non-null field wins even when its text is empty.
      final index = _ngwCode(
        () {
          final c = rust_ngw.ngwIdPrecedence(
            first: event.data['id'] != null,
            second: event.data['request_id'] != null,
            third: event.data['prompt_id'] != null,
          );
          if (c < -1 || c > 2) throw StateError('decline');
          return c;
        },
        () => event.data['id'] != null
            ? 0
            : event.data['request_id'] != null
            ? 1
            : event.data['prompt_id'] != null
            ? 2
            : -1,
      );
      final id = switch (index) {
        0 => event.data['id']!.toString(),
        1 => event.data['request_id']!.toString(),
        2 => event.data['prompt_id']!.toString(),
        _ => null,
      };
      if (id != null && id.isNotEmpty) resolveRequest(id);
    } else if (route == 1) {
      // A session-authority gateway publishes one `clarify.request` event per
      // question (prompt_id, execution_generation, question, choices,
      // multi_select) when the submitter didn't declare `clarify_batch`.
      // Surface it through the same request path the JSON-RPC shape uses.
      _surfaceCanonicalClarify(event);
      if (!_events.isClosed) _events.add(event);
      return;
    } else {
      _scheduleActivityProbe(event.sessionId);
    }
    if (!_events.isClosed) _events.add(event);
  }

  /// Builds and delivers a [NgServerRequest] for a canonical `clarify.request`
  /// event; false when the event carries no usable identity.
  bool _surfaceCanonicalClarify(StreamEvent event) {
    final p = event.data;
    // Clarify id chain: prompt_id, request_id, id, trimmed; the first
    // non-null field wins even when it trims to empty.
    final index = _ngwCode(
      () {
        final c = rust_ngw.ngwIdPrecedence(
          first: p['prompt_id'] != null,
          second: p['request_id'] != null,
          third: p['id'] != null,
        );
        if (c < -1 || c > 2) throw StateError('decline');
        return c;
      },
      () => p['prompt_id'] != null
          ? 0
          : p['request_id'] != null
          ? 1
          : p['id'] != null
          ? 2
          : -1,
    );
    final id = switch (index) {
      0 => p['prompt_id']!.toString().trim(),
      1 => p['request_id']!.toString().trim(),
      2 => p['id']!.toString().trim(),
      _ => '',
    };
    if (!_ngwBool(
      () => rust_ngw.ngwClarifySurface(
        disposed: _disposed,
        idEmpty: id.isEmpty,
        open: openRequests.containsKey(id),
        dropped: _dropped.containsKey(id),
        eventsClosed: _events.isClosed,
      ),
      () =>
          !_disposed &&
          id.isNotEmpty &&
          !openRequests.containsKey(id) &&
          !_dropped.containsKey(id) &&
          !_events.isClosed,
    )) {
      return false;
    }
    final request = GatewayServerRequest.synthetic(
      id: id,
      method: 'clarify',
      params: Map<String, dynamic>.from(p),
      respond: (result) => _respondCanonicalClarify(id, result),
    );
    final wrapped = NgServerRequest(request);
    openRequests[id] = wrapped;
    if (!_requests.isClosed) _requests.add(wrapped);
    if (!_disposed) notifyListeners();
    return true;
  }

  /// Sends a canonical clarify answer through the socket. The legacy peer-request
  /// path responds via a JSON-RPC server response; a canonical event is answered
  /// via the `clarify.respond` RPC (one prompt per event, flat question shape).
  bool _respondCanonicalClarify(String id, Map<String, dynamic> result) {
    final socket = _ws;
    if (socket == null || !socket.isConnected) return false;
    final answer = result['answer']?.toString() ?? '';
    unawaited(
      socket
          .respondToClarify(requestId: id, answer: answer)
          .then<void>((_) {}, onError: (_, _) {}),
    );
    return true;
  }

  void _scheduleActivityProbe(String? sessionId) {
    if (!_ngwBool(
      () => rust_ngw.ngwProbeSchedule(
        hasSession: sessionId != null,
        disposed: _disposed,
        authority: sessionAuthority,
        probing: sessionId != null && _activityProbes.containsKey(sessionId),
        relevant:
            sessionId != null &&
            !_disposed &&
            !sessionAuthority &&
            !_activityProbes.containsKey(sessionId) &&
            (openRequests.values.any((r) => r.sessionId == sessionId) ||
                _dropped.containsValue(sessionId)),
      ),
      () =>
          sessionId != null &&
          !_disposed &&
          !sessionAuthority &&
          !_activityProbes.containsKey(sessionId) &&
          (openRequests.values.any((r) => r.sessionId == sessionId) ||
              _dropped.containsValue(sessionId)),
    )) {
      return;
    }
    _activityProbes[sessionId!] = Timer(const Duration(seconds: 1), () {
      _activityProbes.remove(sessionId);
      unawaited(revalidateOpenRequests(sessions: {sessionId}));
    });
  }

  bool _running = false;
  bool _disposed = false;
  int _attempt = 0;
  int _ticketRejections = 0;
  Completer<void>? _wake;
  final _connectionWaits = <Completer<WsClient>>{};
  DateTime? _connectedAt;

  static const _backoff = [1, 2, 4, 8, 16, 30];
  static const answerableMethods = {
    'approval',
    'setup_beat',
    'clarify',
    'sudo',
    'secret',
    'vault.unlock_prompt',
    'vault.code',
    'vault.save_login',
    // Client-executed tools (phone use): answered by PhoneToolRequestBroker
    // through the owning chat; only sent to clients that declared them.
    'client.tool',
  };

  void _set(NgConnectionState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  /// Starts keeping the socket alive. Safe to call repeatedly. While the
  /// computer sleeps or the session is locked it waits for the wake.
  void start() {
    final action = _ngwCode(
      () => rust_ngw.ngwStartAction(
        running: _running,
        disposed: _disposed,
        recovery: _localRuntimeRecovery,
        sleeping: SystemSleepGate.instance.value,
      ),
      () => (_running || _disposed || _localRuntimeRecovery)
          ? 0
          : (SystemSleepGate.instance.value ? 1 : 2),
    );
    if (action == 0) return;
    if (action == 1) {
      _pausedForSleep = true;
      return;
    }
    _running = true;
    unawaited(_loop());
  }

  /// Set by the app root for the on-device account. A user Retry must first
  /// verify (and if needed restart) the local runtime: redialing the dead
  /// loopback port of a runtime Android stopped/froze can never recover.
  void Function()? onLocalRuntimeRetry;

  /// User-initiated Retry (connection banner). Remote accounts, and local
  /// ones without a recovery owner, keep plain transport [retry].
  void requestRetry() {
    final hook = onLocalRuntimeRetry;
    if (_ngwCode(
          () => rust_ngw.ngwRequestRetryAction(
            disposed: _disposed,
            isLocal: connection.isLocalDevice,
            hasHook: hook != null,
          ),
          () =>
              (!_disposed && connection.isLocalDevice && hook != null) ? 0 : 1,
        ) ==
        0) {
      hook!();
      return;
    }
    retry();
  }

  bool _localRuntimeRecovery = false;

  /// True while the app root is restarting the on-device runtime for this
  /// gateway; the socket loop is parked and does not redial.
  bool get localRuntimeRecovering => _localRuntimeRecovery;

  /// Parks the socket loop while the local runtime is (re)started, showing
  /// [status]. Waiters fail exactly as on a dropped connection; nothing that
  /// was in flight is resent.
  void beginLocalRuntimeRecovery(String status) {
    if (!_ngwBool(
      () => rust_ngw.ngwBeginRecovery(
        disposed: _disposed,
        isLocal: connection.isLocalDevice,
      ),
      () => !_disposed && connection.isLocalDevice,
    )) {
      return;
    }
    _localRuntimeRecovery = true;
    stop();
    _set(NgConnectionState(NgConnectionPhase.connecting, reason: status));
  }

  /// Ends [beginLocalRuntimeRecovery]: reconnects to the same verified
  /// endpoint, or shows [failure] with Retry available.
  void endLocalRuntimeRecovery({String? failure}) {
    final action = _ngwCode(
      () => rust_ngw.ngwEndRecoveryAction(
        active: _localRuntimeRecovery,
        disposed: _disposed,
        hasFailure: failure != null,
      ),
      () =>
          (!_localRuntimeRecovery || _disposed) ? 0 : (failure != null ? 1 : 2),
    );
    if (action == 0) return;
    _localRuntimeRecovery = false;
    if (action == 1) {
      _fail(failure!);
      return;
    }
    _attempt = 0;
    _ticketRejections = 0;
    start();
  }

  /// Skips the current backoff wait, or restarts after a failure.
  void retry() {
    if (_ngwCode(
          () => rust_ngw.ngwRetryAction(running: _running),
          () => _running ? 1 : 0,
        ) ==
        0) {
      _attempt = 0;
      _ticketRejections = 0;
      start();
      return;
    }
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  Future<String?> _mintTicket() async {
    final res = await dashboard.apiRequest(
      'POST',
      'auth/ws-ticket',
      body: const {},
    );
    final mintCode = _ngwCode(
      () => rust_ngw.ngwMintStatusCode(status: res.statusCode),
      () => res.statusCode == 401
          ? 0
          : res.statusCode == 429
          ? 1
          : res.statusCode == 200
          ? 2
          : 3,
    );
    if (mintCode == 0) {
      _set(const NgConnectionState(NgConnectionPhase.sessionExpired));
      _running = false;
      return null;
    }
    if (mintCode == 1) {
      throw _Retry(ngL.ng_rate_limited_by_gateway);
    }
    if (mintCode == 3) {
      throw _Retry(
        ngL.ng_couldn_t_open_the_chat_connection(dashboardErrorMessage(res)),
      );
    }
    final data = jsonDecode(res.body);
    final ticket = data is Map ? data['ticket'] : null;
    if (!_ngwBool(
      () => rust_ngw.ngwTicketAccept(
        isString: ticket is String,
        nonEmpty: ticket is String && ticket.isNotEmpty,
      ),
      () => ticket is String && ticket.isNotEmpty,
    )) {
      throw _Retry(ngL.ng_the_gateway_returned_no_websocket_ticket);
    }
    return ticket;
  }

  Future<void> _loop() async {
    while (_ngwBool(
      () => rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
      () => _running && !_disposed,
    )) {
      _attempt++;
      _set(NgConnectionState(NgConnectionPhase.connecting, attempt: _attempt));
      WsClient? client;
      try {
        // A remote deployment-token connection authenticates the upgrade with
        // `?token=` exactly as Hermes Desktop does; loopback gateways cannot
        // mint `POST /api/auth/ws-ticket` tickets. Native local-device Hermes
        // uses its mobile ASGI wrapper to mint single-use subprotocol tickets
        // over `POST /api/auth/ws-ticket` (no query-string token).
        final deploymentToken = dashboard.deploymentToken;
        final useSubprotocolTicket = _ngwBool(
          () => rust_ngw.ngwUseSubprotocol(
            hasToken: deploymentToken != null,
            isLocal: connection.isLocalDevice,
          ),
          () => deploymentToken == null || connection.isLocalDevice,
        );
        String? ticket;
        if (useSubprotocolTicket) {
          try {
            ticket = await _mintTicket();
          } on DashboardHttpException catch (e) {
            if (_ngwBool(
              () => rust_ngw.ngwMintExceptionTerminal(status: e.statusCode),
              () => e.statusCode == 401,
            )) {
              _set(const NgConnectionState(NgConnectionPhase.sessionExpired));
              _running = false;
              return;
            }
            rethrow;
          }
          if (ticket == null) return;
        }
        if (!_ngwBool(
          () =>
              rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
          () => _running && !_disposed,
        )) {
          return;
        }
        client = !useSubprotocolTicket
            ? WsClient(
                dashboard.baseUrl,
                token: deploymentToken,
                profile: profile,
                clientCertificate: connection.clientCertificate,
                customHeaders: connection.customHeaders,
              )
            : WsClient(
                dashboard.baseUrl,
                ticket: ticket,
                profile: profile,
                clientCertificate: connection.clientCertificate,
                customHeaders: connection.customHeaders,
                ticketInSubprotocol: true,
              );
        final closed = Completer<void>();
        client.onStreamEvent = _onSocketEvent;
        client.onServerRequest = acceptServerRequest;
        client.onConnectionClosed = () {
          if (!closed.isCompleted) closed.complete();
        };
        await client.connect();
        final ready = await client.waitForGatewayReady();
        if (!_ngwBool(
          () =>
              rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
          () => _running && !_disposed,
        )) {
          client.close();
          return;
        }
        readyFrame = ready;
        _ws = client;
        _connectedAt = DateTime.now();
        _ticketRejections = 0;
        _set(const NgConnectionState(NgConnectionPhase.connected));
        if (!_reconnected.isClosed) _reconnected.add(null);
        // Requests the last socket took with it: ask which are still open.
        if (_dropped.isNotEmpty) {
          unawaited(revalidateOpenRequests(sessions: {..._dropped.values}));
        }
        await closed.future;
        _forgetSocket();
        if (!_ngwBool(
          () =>
              rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
          () => _running && !_disposed,
        )) {
          return;
        }
        final heldMs = _connectedAt == null
            ? 0
            : DateTime.now().difference(_connectedAt!).inMilliseconds;
        final held = _ngwBool(
          () => rust_ngw.ngwHeldReset(
            hasConnected: _connectedAt != null,
            heldMs: heldMs,
          ),
          () => _connectedAt != null && heldMs > 30000,
        );
        if (held) _attempt = 0;
        await _backoffWait(ngL.ng_connection_lost);
      } on _Retry catch (e) {
        client?.close();
        if (!_ngwBool(
          () =>
              rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
          () => _running && !_disposed,
        )) {
          return;
        }
        await _backoffWait(e.message);
      } catch (e) {
        client?.close();
        _ws = null;
        if (!_ngwBool(
          () =>
              rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
          () => _running && !_disposed,
        )) {
          return;
        }
        final message = e.toString();
        final status = RegExp(
          r"(?:status code:? |HTTP |')(\d{3})",
        ).firstMatch(message)?.group(1);
        final statusCode = status == null ? -1 : int.parse(status);
        final has4403 = message.contains('4403');
        final has4401 = message.contains('4401');
        final plan = _ngwCode(
          () => rust_ngw.ngwErrorPlan(
            status: statusCode,
            has4403: has4403,
            has4401: has4401,
            rejections: _ticketRejections,
          ),
          () {
            if (statusCode == 404) return 10;
            var delta = 0;
            if (statusCode == 403 || has4403) {
              delta++;
              if (_ticketRejections + delta > 2) return 20 + delta;
            }
            if (has4401) {
              delta++;
              if (_ticketRejections + delta > 2) return 30 + delta;
            }
            return delta;
          },
        );
        _ticketRejections += plan % 10;
        if (plan >= 10 && plan < 20) {
          _fail(ngL.ng_this_dashboard_has_no_chat_endpoint_2);
          return;
        }
        if (plan >= 20 && plan < 30) {
          _fail(ngL.ng_the_gateway_refused_the_chat_connection_2);
          return;
        }
        if (plan >= 30) {
          _set(const NgConnectionState(NgConnectionPhase.sessionExpired));
          _running = false;
          return;
        }
        await _backoffWait(_short(message));
      }
    }
  }

  void _fail(String reason) {
    _running = false;
    _set(NgConnectionState(NgConnectionPhase.failed, reason: reason));
  }

  static String _short(String message) {
    final clean = message
        .replaceFirst('Exception: ', '')
        .replaceFirst(RegExp(r'^JsonRpcError\([^)]*\): '), '');
    return _ngwBool(
          () => rust_ngw.ngwShortTruncate(length: clean.length),
          () => clean.length > 160,
        )
        ? '${clean.substring(0, 160)}…'
        : clean;
  }

  Future<void> _backoffWait(String reason) async {
    if (!_ngwBool(
      () => rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
      () => _running && !_disposed,
    )) {
      return;
    }
    final seconds = _ngwCode(
      () => rust_ngw.ngwBackoffSeconds(attempt: _attempt),
      () => _backoff[(_attempt - 1).clamp(0, _backoff.length - 1)],
    );
    final retryAt = DateTime.now().add(Duration(seconds: seconds));
    _set(
      NgConnectionState(
        NgConnectionPhase.reconnecting,
        attempt: _attempt,
        retryAt: retryAt,
        reason: reason,
      ),
    );
    final wake = _wake = Completer<void>();
    final timer = Timer(Duration(seconds: seconds), () {
      if (!wake.isCompleted) wake.complete();
    });
    try {
      await wake.future;
    } finally {
      timer.cancel();
    }
  }

  /// Sends one JSON-RPC call on the live socket and returns its `result`.
  Future<Map<String, dynamic>> call(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final ws = _ws;
    if (ws == null || !ws.isConnected) {
      throw StateError(ngL.ng_release_gateway_not_connected);
    }
    final response = await ws.send(method, params, timeout: timeout);
    final error = response['error'];
    if (error != null) {
      throw JsonRpcError.fromGateway(
        method,
        error is Map ? error : const {},
        fallbackMessage: ngL.ng_the_gateway_refused(method),
      );
    }
    final result = response['result'];
    return result is Map<String, dynamic>
        ? result
        : result is Map
        ? Map<String, dynamic>.from(result)
        : <String, dynamic>{};
  }

  /// Waits until connected (or gives up after [timeout]).
  Future<WsClient> connected({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final ws = _ws;
    if (ws != null && ws.isConnected) return ws;
    start();
    retry();
    if (_disposed) {
      throw StateError(ngL.ng_the_gateway_connection_dropped_try_again);
    }
    final done = Completer<WsClient>();
    _connectionWaits.add(done);
    void check() {
      final current = _ws;
      if (current != null && current.isConnected && !done.isCompleted) {
        done.complete(current);
      } else if (_ngwBool(
            () => rust_ngw.ngwPhaseTerminal(phaseCode: _state.phase.index),
            () =>
                _state.phase == NgConnectionPhase.sessionExpired ||
                _state.phase == NgConnectionPhase.failed,
          ) &&
          !done.isCompleted) {
        done.completeError(StateError(_state.reason ?? _state.label));
      }
    }

    addListener(check);
    check();
    try {
      return await done.future.timeout(timeout);
    } on TimeoutException {
      throw StateError(_state.reason ?? ngL.ng_release_gateway_unreachable);
    } finally {
      _connectionWaits.remove(done);
      removeListener(check);
    }
  }

  void forgetRequest(String id) => resolveRequest(id);

  /// Takes a request the socket delivered (live or replayed); false when this
  /// client cannot answer its method.
  @visibleForTesting
  bool acceptServerRequest(GatewayServerRequest request) {
    if (!_ngwBool(
      () => rust_ngw.ngwAnswerable(
        methodCode: switch (request.method) {
          'approval' => 0,
          'setup_beat' => 1,
          'clarify' => 2,
          'sudo' => 3,
          'secret' => 4,
          'vault.unlock_prompt' => 5,
          'vault.code' => 6,
          'vault.save_login' => 7,
          'client.tool' => 8,
          _ => -1,
        },
      ),
      () => answerableMethods.contains(request.method),
    )) {
      return false;
    }
    final wrapped = NgServerRequest(request);
    _dropped.remove(request.id); // still open: redelivered on this socket
    openRequests[request.id] = wrapped;
    if (!_requests.isClosed) _requests.add(wrapped);
    if (!_disposed) {
      notifyListeners();
      noteChatActivityChanged();
    }
    return true;
  }

  /// Feeds a server event as if it arrived on the socket.
  @visibleForTesting
  void debugEmit(StreamEvent event) => _onSocketEvent(event);

  /// Feeds a server request as if it arrived on the socket.
  @visibleForTesting
  void debugRequest(GatewayServerRequest request) {
    final wrapped = NgServerRequest(request);
    _dropped.remove(request.id);
    openRequests[request.id] = wrapped;
    _requests.add(wrapped);
    notifyListeners();
    noteChatActivityChanged();
  }

  void stop() {
    // An explicit stop also cancels a wake-up restart.
    _pausedForSleep = false;
    _running = false;
    for (final pending in _connectionWaits.toList()) {
      if (!pending.isCompleted) {
        pending.completeError(
          StateError(ngL.ng_the_gateway_connection_dropped_try_again),
        );
      }
    }
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
    _ws?.close();
    _ws = null;
    _set(const NgConnectionState(NgConnectionPhase.idle));
  }

  @override
  void dispose() {
    retainedInBackground = false;
    _activityListeners.clear();
    final parked = <NgTrackedChat>{?_parkedActiveChat, ..._parkedChats.values};
    _parkedActiveChat = null;
    _parkedChats.clear();
    for (final chat in parked) {
      chat.dispose();
    }
    _trackedChats.clear();
    _wakeWord?.dispose();
    _wakeWord = null;
    _voiceLiveMode?.dispose();
    _voiceLiveMode = null;
    SystemSleepGate.instance.removeListener(_onSystemSleep);
    // Retained host shells are closed through the dashboard; keep it open
    // until those close requests settle.
    final releasing = workspace.close();
    draftPresentation.close();
    _projects?.close();
    stop();
    _disposed = true;
    for (final timer in _activityProbes.values) {
      timer.cancel();
    }
    _activityProbes.clear();
    _events.close();
    _requests.close();
    _reconnected.close();
    _withdrawn.close();
    if (releasing == null) {
      api.close();
      dashboard.close();
    } else {
      unawaited(
        releasing.whenComplete(() {
          api.close();
          dashboard.close();
        }),
      );
    }
    super.dispose();
  }
}

class _Retry implements Exception {
  final String message;
  const _Retry(this.message);
}
