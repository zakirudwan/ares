// One signed-in gateway for NextGen: its REST client and one authenticated
// `/api/ws` JSON-RPC connection kept alive with a fresh single-use ticket per
// attempt, exponential backoff, and terminal states for an expired sign-in or
// a Host/Origin guard rejection.
import 'dart:async';
import '../../core/services/tailnet_runtime.dart';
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
import '../nextgen_l10n.dart';
import 'nextgen_projects.dart';
import '../../core/services/system_sleep_gate.dart';

// Rust-only decisions (jalur cepat): live Hermes Agent v1.0.2 harness
// proved Rust answers with the fallback counter empty, so this cluster
// has no Dart fallback; a native failure throws instead of degrading.
bool _ngwBool(bool Function() call) => call();

int _ngwCode(Object Function() call) {
  final v = call();
  return v is int ? v : (v as dynamic).toInt() as int;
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

  /// Finished assistant prose asks the reader to respond (display-only
  /// attention; never posts a notification by itself).
  bool get asksUser;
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

/// Cap for a single prompt field (command, description, path,
/// host, env var, prompt, site, origin, question): an oversize
/// field declines the request outright, never truncates -- a
/// truncated command/path is a different approval than the one
/// the server asked about.
const ngPromptFieldCapRunes = 8192;

enum _NgField { missing, valid, invalid }

_NgField _ngField(Map<String, dynamic> params, String key) {
  final value = params[key];
  // Absent and explicit null are both simply missing: one missing
  // field beside a valid sibling still parses.
  if (value == null) return _NgField.missing;
  // Wrong type declines: stringifying a number/map into a command
  // or path would show the user something the server never said.
  if (value is! String) return _NgField.invalid;
  if (value.length > ngPromptFieldCapRunes * 2 ||
      value.runes.length > ngPromptFieldCapRunes) {
    return _NgField.invalid;
  }
  return value.trim().isEmpty ? _NgField.missing : _NgField.valid;
}

/// Tier 3 (integrate17): a choices list is judgeable only when
/// every entry is a bounded string. A non-string or oversize entry
/// was silently dropped by the parser, which could empty the
/// offered set and fall back to the default choices -- widening
/// what the user can grant beyond what the server offered. The
/// scan cap (64) matches the other list caps: decline outright,
/// never walk an unbounded list. Unknown string choices still
/// parse (forward compatibility; the parser filters them).
bool _ngChoicesParseable(Object? value) {
  if (value == null) return true;
  if (value is! List || value.length > 64) return false;
  final seen = <String>{};
  for (final entry in value) {
    // A blank choice is a pick the user cannot judge; decline it
    // like a wrong type instead of offering an empty button.
    // Tier 6 (integrate20): duplicates (after trim) are two
    // indistinguishable picks; decline like duplicate option ids.
    if (entry is! String ||
        entry.trim().isEmpty ||
        entry.length > 1024 ||
        !seen.add(entry.trim())) {
      return false;
    }
  }
  return true;
}

/// A present-but-non-bool multi_select would be read as false,
/// silently changing how many answers the user may pick.
bool _ngFlagParseable(Object? value) => value == null || value is bool;

/// Single source of truth for whether a server request can be
/// parsed into a prompt the user can actually judge. Both the
/// gateway decline gate ([NextGenGateway.acceptServerRequest]) and
/// `NgInputRequest.parse` consult this predicate, so the two can
/// never drift: a request accepted at the socket always parses,
/// and a blind/malformed one is declined (-32601) instead of
/// hanging in openRequests.
///
/// Tier 1 (blind decline): approval needs its target -- path for
/// access, host for network, command/description/tool_name for a
/// command; secret needs env_var or prompt; vault.save_login
/// needs site or origin. Tier 2 (never decline here): sudo (the
/// fixed fallback body always says what is being asked),
/// vault.code and vault.unlock_prompt (generic sign-in prompts).
bool ngServerRequestParseable({
  required String method,
  required String id,
  required Map<String, dynamic> params,
}) {
  // Tier 4 (integrate18): the request id itself must be judgeable
  // for every method -- blank or overlong ids decline instead of
  // being answered under an identity nobody can correlate.
  if (id.trim().isEmpty || id.length > 1024) return false;
  // Tier 2 (integrate14): a malformed session_id can never route to
  // its chat, whatever the method. Absent/null/finite number accept
  // (the number stringifies as before); a map/list/bool, a blank
  // string, an overlong string, or (tier 4) a non-finite number
  // declines instead of being stringified into a session identity
  // nobody sent.
  final sessionId = params['session_id'];
  if (sessionId is num && !sessionId.isFinite) return false;
  if (sessionId != null &&
      sessionId is! num &&
      (sessionId is! String ||
          sessionId.trim().isEmpty ||
          sessionId.length > 1024)) {
    return false;
  }
  bool anyValid(List<String> keys) {
    var valid = false;
    for (final key in keys) {
      switch (_ngField(params, key)) {
        case _NgField.invalid:
          return false;
        case _NgField.valid:
          valid = true;
        case _NgField.missing:
          break;
      }
    }
    return valid;
  }

  switch (method) {
    case 'approval':
      // Tier 2: present-but-malformed choice/flag/access fields
      // decline. A non-list choices or a non-bool flag would
      // otherwise be silently read as "not offered / not denied",
      // widening what the user can grant beyond what was sent.
      if (!_ngChoicesParseable(params['choices'])) return false;
      // Tier 8 (integrate22): a non-exact variant of a known
      // approval choice (' Always ', 'SESSION') declines outright,
      // like the tier-7 kind variants. The parser exact-matches
      // known choices, so a variant was filtered as unknown; when
      // no exact choice remained it fell back to the default set,
      // widening the grant (session/always) beyond what the
      // server offered. Unknown non-variant strings still parse
      // (forward compatibility).
      final rawChoices = params['choices'];
      if (rawChoices is List) {
        const knownChoices = {'once', 'session', 'always', 'deny'};
        for (final entry in rawChoices) {
          if (entry is String &&
              !knownChoices.contains(entry) &&
              knownChoices.contains(entry.trim().toLowerCase())) {
            return false;
          }
        }
      }
      for (final flag in const [
        'smart_denied',
        'allow_permanent',
        'allow_session',
      ]) {
        final value = params[flag];
        if (value != null && value is! bool) return false;
      }
      final access = params['access'];
      if (access != null && access != 'read' && access != 'read_write') {
        return false;
      }
      final kind = params['kind'];
      if (kind != null && kind is! String) return false;
      if (kind is String && kind.length > ngPromptFieldCapRunes) {
        return false;
      }
      // Tier 7 revise (integrate21): a non-exact kind variant
      // (' Access ', 'NETWORK') declines outright. The parser
      // exact-matches 'access'/'network', so normalizing here
      // would accept a grant the card then renders as a plain
      // command -- the user would approve a folder/network grant
      // under a command prompt. Declining is the safer side:
      // a server meaning access/network sends the exact kind.
      if (kind is String && kind != 'access' && kind != 'network') {
        final normalized = kind.trim().toLowerCase();
        if (normalized == 'access' || normalized == 'network') {
          return false;
        }
      }
      return switch (kind) {
        'access' =>
          _ngField(params, 'path') == _NgField.valid &&
              _ngField(params, 'description') != _NgField.invalid &&
              _ngField(params, 'reason') != _NgField.invalid,
        'network' =>
          _ngField(params, 'host') == _NgField.valid &&
              _ngField(params, 'description') != _NgField.invalid &&
              _ngField(params, 'reason') != _NgField.invalid,
        // reason is the classic description fallback: a valid one
        // beside the command (or alone) is a judgeable prompt, a
        // malformed one declines like any prompt field.
        _ => anyValid(['command', 'description', 'tool_name', 'reason']),
      };
    case 'secret':
      return anyValid(['env_var', 'prompt']);
    case 'vault.save_login':
      return anyValid(['site', 'origin']);
    case 'sudo':
      // Bare sudo still parses (fallback body); only a malformed
      // or oversize command/prompt field declines.
      return _ngField(params, 'command') != _NgField.invalid &&
          _ngField(params, 'prompt') != _NgField.invalid;
    case 'vault.code':
      // Bare still parses (generic prompt); a malformed site/hint
      // declines instead of being stringified into the label.
      return _ngField(params, 'site') != _NgField.invalid &&
          _ngField(params, 'hint') != _NgField.invalid;
    case 'vault.unlock_prompt':
      return _ngField(params, 'display_name') != _NgField.invalid &&
          _ngField(params, 'backend') != _NgField.invalid;
    case 'clarify':
      if (_ngField(params, 'question') == _NgField.invalid) return false;
      if (!_ngChoicesParseable(params['choices']) ||
          !_ngFlagParseable(params['multi_select'])) {
        return false;
      }
      final raw = params['questions'];
      // Present-but-non-list questions decline instead of being
      // ignored in favour of the single-question fallback.
      if (raw != null && raw is! List) return false;
      if (raw is List) {
        // Cap before scan: an unbounded questions list is declined
        // outright, never walked entry by entry.
        if (raw.length > 64) return false;
        var anyQid = false;
        final seenQids = <String>{};
        for (final q in raw) {
          // Tier 4: in a non-empty questions list every entry must
          // be a Map carrying a qid; a skipped entry would silently
          // drop a question the server asked.
          if (q is! Map || q['qid'] == null) return false;
          anyQid = true;
          // Duplicate qids make answers ambiguous: decline.
          if (q['qid'] is String &&
              !seenQids.add((q['qid'] as String).trim())) {
            return false;
          }
          final qid = q['qid'];
          if (qid is! String || qid.trim().isEmpty || qid.length > 256) {
            return false;
          }
          // A qid entry with a missing/blank/malformed question is
          // a blind prompt, not a parseable one.
          if (_ngField({'question': q['question']}, 'question') !=
              _NgField.valid) {
            return false;
          }
          if (!_ngChoicesParseable(q['choices']) ||
              !_ngFlagParseable(q['multi_select'])) {
            return false;
          }
        }
        if (anyQid) return true;
      }
      return _ngField(params, 'question') == _NgField.valid;
    case 'setup_beat':
      if (!const {
        'name',
        'theme',
        'layout',
        'connectors',
        'plugins',
        'tour',
        'build',
      }.contains(params['beat'])) {
        return false;
      }
      // Question cap: wrong-type/oversize declines, missing keeps
      // the card's fallback title.
      if (_ngField(params, 'question') == _NgField.invalid) return false;
      // Tier 5 (integrate19): a present tool_call_id must be a
      // bounded non-blank string; the parser stringified anything
      // else into the call identity the answer is routed by.
      final toolCallId = params['tool_call_id'];
      if (toolCallId != null &&
          (toolCallId is! String ||
              toolCallId.trim().isEmpty ||
              toolCallId.length > 1024)) {
        return false;
      }
      // Scan cap: card lists over 64 entries decline outright,
      // never walked entry by entry.
      final card = params['card'];
      if (card != null && card is! Map) return false;
      if (card is Map) {
        for (final key in const ['options', 'plugins']) {
          final list = card[key];
          if (list != null && (list is! List || list.length > 64)) {
            return false;
          }
        }
        // Tier 4: option entries are judgeable picks only as Maps
        // with a bounded non-blank String id (duplicates make the
        // answer ambiguous) and, when present, a bounded non-blank
        // String label. The parser silently skipped/dropped the
        // rest, narrowing the offered set without telling anyone.
        final options = card['options'];
        if (options is List) {
          final seenOptionIds = <String>{};
          final seenOptionLabels = <String>{};
          for (final entry in options) {
            if (entry is! Map) return false;
            final optionId = entry['id'];
            if (optionId is! String ||
                optionId.trim().isEmpty ||
                optionId.length > 1024 ||
                !seenOptionIds.add(optionId.trim())) {
              return false;
            }
            final label = entry['label'];
            if (label != null &&
                (label is! String ||
                    label.trim().isEmpty ||
                    label.length > 1024)) {
              return false;
            }
            // Tier 5: duplicate effective labels (label ?? id) make
            // two picks indistinguishable on the card.
            if (!seenOptionLabels.add(
              ((label as String?) ?? optionId).trim(),
            )) {
              return false;
            }
          }
        }
        // Tier 4: plugin names are choices like any other list --
        // every entry a bounded non-blank string, never dropped.
        if (!_ngChoicesParseable(card['plugins'])) return false;
        // `suggested` is polymorphic in the card contract: the name
        // beat sends a String (the suggested name), the connectors
        // beat a List of slugs. Either shape is bounded; anything
        // else declines instead of being dropped silently.
        final suggested = card['suggested'];
        // Tier 6: suggested shape is per-beat -- String only on
        // the name beat, List only on connectors; present on any
        // other beat it was silently dropped by the parser.
        if (suggested != null &&
            ((params['beat'] == 'name') != (suggested is String) ||
                (params['beat'] == 'connectors') != (suggested is List))) {
          return false;
        }
        if (suggested is String) {
          // A blank suggested name still parses: it is a hint the
          // user may ignore, not a pick they must judge.
          if (suggested.length > 1024) return false;
        } else if (suggested != null && !_ngChoicesParseable(suggested)) {
          // Tier 4: suggested slugs are choices; non-string/blank/
          // oversize entries decline instead of being dropped.
          return false;
        }
      }
      return true;
    case 'client.tool':
      final args = params['args'];
      // Present-but-malformed args decline: a non-Map args must
      // not silently become {} (tool runs with empty args), and a
      // wrong-typed _timeout_ms must not reach the broker cast.
      if (args != null && args is! Map) return false;
      if (args is Map) {
        if (args.length > 64) return false;
        final timeout = args['_timeout_ms'];
        // A non-finite timeout reaches Duration via toInt/clamp in
        // the broker; decline it here like a wrong type.
        if (timeout != null && (timeout is! num || !timeout.isFinite)) {
          return false;
        }
        // Tier 4: any top-level numeric arg must be finite; a
        // NaN/infinity coordinate or count is not a tool call the
        // user can judge. Nested values stay the broker's domain.
        for (final value in args.values) {
          if (value is num && !value.isFinite) return false;
        }
      }
      // The tool name is what the user approves: it must be
      // present and non-blank, not merely not-malformed.
      return params['toolset'] == 'phone' &&
          _ngField(params, 'tool') == _NgField.valid;
    default:
      return false;
  }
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

  /// Stored ids of chats blocked on an approval, question or secret, or
  /// whose finished assistant prose asks the reader to respond.
  Set<String> get needsYou => {
    for (final r in openRequests.values)
      if (r.sessionId != null) _storedByRuntime[r.sessionId!] ?? r.sessionId!,
    // A dropped socket is no answer: the server may still wait on these,
    // so the chat stays waiting until redelivery/cancel/authoritative read
    // settles the request (same rule as awaitsAnswer/notifications).
    for (final sid in _dropped.values)
      if (_storedByRuntime[sid] != null) _storedByRuntime[sid]!,
    for (final chat in _trackedChats)
      if (chat.asksUser && (chat.storedId?.isNotEmpty ?? false)) chat.storedId!,
  };

  /// A tracked chat's [NgTrackedChat.asksUser] may have flipped (turn end):
  /// rebuild attention consumers. Display-only; posts no notification.
  void noteNeedsYouChanged() {
    if (!_disposed) notifyListeners();
  }

  bool _needsYouNotifyScheduled = false;

  /// Register/unregister run from a chat's constructor/dispose, which can
  /// land inside a build or unmount; gateway listeners are
  /// ListenableBuilders, so a synchronous notify there marks them dirty
  /// mid-build. Only notify when the set actually changed, one microtask
  /// later (coalesced), never synchronously.
  void _noteNeedsYouChangedDeferred(Set<String> before) {
    if (_disposed || _needsYouNotifyScheduled) return;
    final after = needsYou;
    if (after.length == before.length && after.containsAll(before)) return;
    _needsYouNotifyScheduled = true;
    scheduleMicrotask(() {
      _needsYouNotifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  /// Requests a dropped socket took with it, by id → live session id. A
  /// dropped connection is no answer: the server may still wait on each, so
  /// its notification stays up until a redelivery confirms it, or a
  /// `request.cancel` or an authoritative read settles it.
  final Map<String, String> _dropped = {};

  /// The socket is gone: its requests can no longer be answered on it.
  void _forgetSocket() {
    _ws = null;
    _rememberDropped();
    openRequests.clear();
    // Keep runtime->stored mapping only for dropped requests so needsYou
    // and openRequestIdsFor still resolve them to their stored chat.
    final droppedSessions = _dropped.values.toSet();
    _storedByRuntime.removeWhere(
      (runtime, _) => !droppedSessions.contains(runtime),
    );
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
    final evict = _ngwCode(() {
      final c = rust_ngw.ngwDroppedEvict(count: _dropped.length);
      return c;
    });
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
    final code = _ngwCode(() {
      final c = rust_ngw.ngwNotifiedCode(
        already: already,
        countAfter: notifiedRequestIds.length,
      );
      return c;
    });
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
    final before = needsYou;
    _trackedChats.add(chat);
    noteChatActivityChanged();
    _noteNeedsYouChangedDeferred(before);
  }

  void unregisterChat(NgTrackedChat chat) {
    final before = needsYou;
    _trackedChats.remove(chat);
    if (identical(_parkedActiveChat, chat)) _parkedActiveChat = null;
    _parkedChats.removeWhere((_, value) => identical(value, chat));
    noteChatActivityChanged();
    _noteNeedsYouChangedDeferred(before);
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
      return c;
    });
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
      return c;
    });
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
      return c;
    });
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
          return c;
        });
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
    final route = _ngwCode(() {
      final c = rust_ngw.ngwSocketEventRoute(
        typeCode: switch (event.type) {
          'request.cancel' => 0,
          'clarify.request' => 1,
          _ => 2,
        },
      );
      return c;
    });
    if (route == 0) {
      // Cancel id chain: id, request_id, prompt_id, no trim; the first
      // non-null field wins even when its text is empty.
      final index = _ngwCode(() {
        final c = rust_ngw.ngwIdPrecedence(
          first: event.data['id'] != null,
          second: event.data['request_id'] != null,
          third: event.data['prompt_id'] != null,
        );
        return c;
      });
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
    final index = _ngwCode(() {
      final c = rust_ngw.ngwIdPrecedence(
        first: p['prompt_id'] != null,
        second: p['request_id'] != null,
        third: p['id'] != null,
      );
      return c;
    });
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
    )) {
      return false;
    }
    // Parse-null gate, same as acceptServerRequest: a malformed
    // canonical clarify must not enter openRequests and hang there.
    // Returning false sends nothing -- another viewer may still answer.
    if (!_isParseable(
      GatewayServerRequest.synthetic(
        id: id,
        method: 'clarify',
        params: Map<String, dynamic>.from(p),
        respond: (_) => true,
      ),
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
    // Tier 6: mirror ws_client canonical answer -- only a String
    // or finite num the user actually picked is sent; a Map/List/
    // bool must not stringify into a fabricated answer.
    final answer = switch (result['answer']) {
      String s => s,
      num n when n.isFinite => n.toString(),
      _ => '',
    };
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
    if (_ngwCode(() => rust_ngw.ngwRetryAction(running: _running)) == 0) {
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
    )) {
      throw _Retry(ngL.ng_the_gateway_returned_no_websocket_ticket);
    }
    return ticket;
  }

  Future<void> _loop() async {
    while (_ngwBool(
      () => rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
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
        );
        String? ticket;
        if (useSubprotocolTicket) {
          try {
            ticket = await _mintTicket();
          } on DashboardHttpException catch (e) {
            if (_ngwBool(
              () => rust_ngw.ngwMintExceptionTerminal(status: e.statusCode),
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
                tlsClientFactory: TailnetRuntime.factoryForConnection(
                  connection,
                ),
              )
            : WsClient(
                dashboard.baseUrl,
                ticket: ticket,
                profile: profile,
                clientCertificate: connection.clientCertificate,
                customHeaders: connection.customHeaders,
                tlsClientFactory: TailnetRuntime.factoryForConnection(
                  connection,
                ),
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
        );
        if (held) _attempt = 0;
        await _backoffWait(ngL.ng_connection_lost);
      } on _Retry catch (e) {
        client?.close();
        if (!_ngwBool(
          () =>
              rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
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
    return _ngwBool(() => rust_ngw.ngwShortTruncate(length: clean.length))
        ? '${clean.substring(0, 160)}…'
        : clean;
  }

  Future<void> _backoffWait(String reason) async {
    if (!_ngwBool(
      () => rust_ngw.ngwLoopContinue(running: _running, disposed: _disposed),
    )) {
      return;
    }
    final seconds = _ngwCode(
      () => rust_ngw.ngwBackoffSeconds(attempt: _attempt),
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

  /// Additive prerequisite for the dormant server_plugins leaf
  /// (upstream v5.5.2 callGuarded shape): refuses to send when
  /// [maySend] is already false, and re-checks after the call so a
  /// superseded owner never acts on the reply. NOTE: unlike
  /// upstream's WsClient.sendGuarded this is not yet atomic with
  /// wire dispatch across a resume handshake -- see the wiring
  /// gate in server_plugins.dart before wiring install/enable.
  Future<Map<String, dynamic>> callGuarded(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
    bool Function()? maySend,
  }) async {
    if (maySend != null && !maySend()) {
      throw StateError('stale_server_plugin_owner');
    }
    final result = await call(method, params, timeout: timeout);
    if (maySend != null && !maySend()) {
      throw StateError('stale_server_plugin_owner');
    }
    return result;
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
    )) {
      return false;
    }
    // Parse-null decline: a known method whose payload cannot be
    // parsed into a prompt the user can judge must be declined here
    // (returning false makes the socket send -32601), never accepted
    // and then silently dropped by the chat layer -- that left the
    // server waiting forever. Tier-1 blind approvals/secrets/logins
    // decline; sudo and vault.code/unlock keep their generic-prompt
    // behaviour. Params are never logged (sudo/secret/vault ride
    // this path).
    if (!_isParseable(request)) return false;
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

  /// Delegates to [ngServerRequestParseable], the single source
  /// of truth shared with NgInputRequest.parse.
  static bool _isParseable(GatewayServerRequest request) =>
      ngServerRequestParseable(
        method: request.method,
        id: request.id,
        params: request.params,
      );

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
