// WebSocket client for the Hermes gateway JSON-RPC API (/api/ws).
// Supports both request-response calls AND server-pushed streaming events.
//
// Wire protocol: newline-delimited JSON-RPC 2.0, same as the TUI gateway.
// After submitting a prompt, the server pushes stream events and finally
// a JSON-RPC response with the same id.
import 'dart:async';

import 'preview_peer.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../src/rust/api/ws.dart' as rust_ws;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/client_certificate.dart';
import '../models/slash_command.dart';
import 'canonical_wire.dart';
import 'gateway_headers.dart';
import 'hermes_sign_in.dart';
import 'phone_use_platform.dart';
import 'tls_client_factory.dart';
import '../utils/rust_fallback_counter.dart';
import '../history/canonical_rewind.dart';
import '../history/rewind_submit.dart'
    show isRejectedDeepTruncatePayload, stripRejectedDeepTruncate;

bool _rustWsInitStarted = false;

/// Ws decisions live in Rust (`rust/src/api/ws.rs`); any native failure
/// falls back to the Dart original. The fallback is lazy so it never runs
/// when Rust answers, and it is the original expression, never this wrapper.
bool _wsBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustFallbackCounter.record(
      RustFallbackModule.ws,
      RustFallbackReason.boolThrow,
    );
    _noteRustWsFailure();
    return fallback();
  }
}

int _wsCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustFallbackCounter.record(
      RustFallbackModule.ws,
      RustFallbackReason.codeThrow,
    );
    _noteRustWsFailure();
    return fallback();
  }
}

void _noteRustWsFailure() {
  if (!_rustWsInitStarted) {
    _rustWsInitStarted = true;
    RustLib.init().catchError((_) {
      RustFallbackCounter.record(
        RustFallbackModule.ws,
        RustFallbackReason.initFailed,
      );
    });
  }
}

bool _ws2NativeFailed = false;
void _ws2NoteFailure(Object error) {
  if (_ws2NativeFailed) return;
  _ws2NativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _ws2NativeFailed = false;
        RustFallbackCounter.record(
          RustFallbackModule.ws,
          RustFallbackReason.latchOff,
        );
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) {
          _ws2NativeFailed = false;
          RustFallbackCounter.record(
            RustFallbackModule.ws,
            RustFallbackReason.latchOff,
          );
        } else {
          RustFallbackCounter.record(
            RustFallbackModule.ws,
            RustFallbackReason.initFailed,
          );
        }
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure runs the verbatim Dart fallback lazily.
int _ws2Plan(Object Function() call, int Function() fallback, int max) {
  if (_ws2NativeFailed) {
    RustFallbackCounter.record(
      RustFallbackModule.ws,
      RustFallbackReason.latchOn,
    );
    return fallback();
  }
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    if (code < 0 || code > max) {
      if (code == -1) {
        RustFallbackCounter.record(
          RustFallbackModule.ws,
          RustFallbackReason.declineNeg,
        );
      } else {
        RustFallbackCounter.record(
          RustFallbackModule.ws,
          RustFallbackReason.outOfRange,
        );
      }
      return fallback();
    }
    return code;
  } catch (e) {
    RustFallbackCounter.record(
      RustFallbackModule.ws,
      RustFallbackReason.nativeThrow,
    );
    _ws2NoteFailure(e);
    return fallback();
  }
}

Object? _deepFreezeJson(Object? value) {
  if (value is Map) {
    final copy = <String, dynamic>{};
    for (final entry in value.entries) {
      if (entry.key is! String) continue;
      copy[entry.key as String] = _deepFreezeJson(entry.value);
    }
    return Map<String, dynamic>.unmodifiable(copy);
  }
  if (value is List) {
    return List<dynamic>.unmodifiable(value.map(_deepFreezeJson));
  }
  return value;
}

Map<String, dynamic> _deepFreezeJsonMap(Map<String, dynamic> value) {
  return _deepFreezeJson(value)! as Map<String, dynamic>;
}

Object? _canonicalJsonValue(Object? value) {
  if (value is Map) {
    final keys = value.keys.whereType<String>().toList()..sort();
    return <String, dynamic>{
      for (final key in keys) key: _canonicalJsonValue(value[key]),
    };
  }
  if (value is List) return value.map(_canonicalJsonValue).toList();
  return value;
}

String _canonicalJson(Object? value) {
  try {
    final canonical = rust_ws.wsCanonicalJson(valueJson: jsonEncode(value));
    if (canonical != null) return canonical;
  } catch (_) {
    _noteRustWsFailure();
  }
  return jsonEncode(_canonicalJsonValue(value));
}

/// A JSON-RPC error response from the gateway.
class JsonRpcError implements Exception {
  final String method;
  final String message;
  final int? code;
  final String? reason;
  final Map<String, dynamic> data;

  JsonRpcError(
    this.method,
    this.message, {
    this.code,
    this.reason,
    Map<String, dynamic>? data,
  }) : data = _deepFreezeJsonMap(data ?? const <String, dynamic>{});

  factory JsonRpcError.fromGateway(
    String method,
    Map<dynamic, dynamic> error, {
    required String fallbackMessage,
  }) {
    final rawData = error['data'];
    final data = rawData is Map
        ? <String, dynamic>{
            for (final entry in rawData.entries)
              if (entry.key is String) entry.key as String: entry.value,
          }
        : const <String, dynamic>{};
    return JsonRpcError(
      method,
      error['message'] is String ? error['message'] as String : fallbackMessage,
      code: error['code'] is int ? error['code'] as int : null,
      reason: data['reason'] is String ? data['reason'] as String : null,
      data: data,
    );
  }

  /// Server guidance only. Callers must never automatically resubmit a turn.
  bool get safeToResubmit => data['safe_to_resubmit'] == true;

  @override
  String toString() => 'JsonRpcError($method): $message';
}

JsonRpcError _gatewayResponseError(
  String method,
  Object? error, {
  required String fallbackMessage,
}) {
  if (error is Map) {
    return JsonRpcError.fromGateway(
      method,
      error,
      fallbackMessage: fallbackMessage,
    );
  }
  return JsonRpcError(method, fallbackMessage);
}

/// Returns true when a legacy gateway rejects `submission_id` as an
/// unsupported parameter on `prompt.submit`, so the caller can retry once
/// without it.
bool isRejectedSubmissionIdError(JsonRpcError error) {
  try {
    return rust_ws.wsRejectedSubmissionId(
      code: error.code,
      message: error.message,
    );
  } catch (_) {
    _noteRustWsFailure();
  }
  return _isRejectedSubmissionIdErrorDart(error);
}

bool _isRejectedSubmissionIdErrorDart(JsonRpcError error) {
  // Defensive branch for fork/legacy gateways that refuse the parameter with
  // 4094. Stock pre-0.23 gateways answer 4000 with the field path (below);
  // 0.23+ answers 4001 without naming the field and is satisfied by the id.
  // Any such refusal means no turn started, so the one-shot retry is safe.
  if (error.code == 4094) return true;
  if (error.code != 4000 && error.code != -32602) return false;
  final lower = error.message.toLowerCase();
  return lower.contains('submission_id') &&
      (lower.contains('extra') ||
          lower.contains('not permitted') ||
          lower.contains('unexpected') ||
          lower.contains('unknown'));
}

/// Event types streamed from the gateway during a prompt submission.
class StreamEvent {
  final String type; // 'tool_call', 'tool_result', 'assistant', 'session', etc.
  final Map<String, dynamic> data;
  final bool isComplete; // true when the assistant message is done
  final String? sessionId;
  final String? turnId;
  final int? seq;
  final String? messageId;
  final Map<String, dynamic> envelope;

  StreamEvent({
    required this.type,
    required Map<String, dynamic> data,
    this.isComplete = false,
    this.sessionId,
    this.turnId,
    this.seq,
    this.messageId,
    Map<String, dynamic>? envelope,
  }) : data = _deepFreezeJsonMap(data),
       envelope = _deepFreezeJsonMap(envelope ?? const <String, dynamic>{});
}

/// Gateway-side file reference returned by `file.attach`.
class RemoteFileAttachment {
  final String name;
  final String path;
  final String refText;
  final bool uploaded;
  final bool? atlasIntakeAccepted;
  final String? atlasIntakeStatus;
  final String? atlasRelativePath;

  const RemoteFileAttachment({
    required this.name,
    required this.path,
    required this.refText,
    required this.uploaded,
    this.atlasIntakeAccepted,
    this.atlasIntakeStatus,
    this.atlasRelativePath,
  });
}

/// Both identities minted by the stock Hermes `session.create` contract.
///
/// The runtime id addresses calls on the current socket. The stored id is the
/// durable identity required by `session.resume` after that socket disconnects.
class CreatedGatewaySession {
  final String runtimeSessionId;
  final String storedSessionId;
  final bool hasEmptyHistory;

  const CreatedGatewaySession({
    required this.runtimeSessionId,
    required this.storedSessionId,
    this.hasEmptyHistory = false,
  });
}

/// Runtime binding and recovery state returned by `session.resume`.
///
/// Stock Hermes includes retained in-flight failure details here so a client
/// that missed the terminal event while disconnected can stop recovery and
/// surface the failure instead of polling history forever.
class ResumedGatewaySession {
  final String runtimeSessionId;
  final bool? running;
  final String? status;
  final Map<String, dynamic>? inflight;
  final List<dynamic> openRequests;

  /// Canonical session authority only (absent on legacy gateways): the
  /// session's current execution claim, which Stop and Steer must name.
  final int? executionGeneration;

  /// Canonical only: the snapshot's position in this session's own event
  /// stream (its SessionEvents epoch, not the `gateway.ready` epoch).
  final String? replayEpoch;
  final int? lastSequence;

  /// Canonical only: admissions not yet settled, as the owner lists them.
  final List<Map<String, dynamic>> pending;

  const ResumedGatewaySession({
    required this.runtimeSessionId,
    this.running,
    this.status,
    this.inflight,
    this.openRequests = const [],
    this.executionGeneration,
    this.replayEpoch,
    this.lastSequence,
    this.pending = const [],
  });
}

typedef StreamCallback = void Function(StreamEvent event);
typedef ConnectionCallback = void Function(bool connected);
typedef GatewayReadyCallback = void Function(Map<String, dynamic> frame);
typedef ServerRequestCallback = bool Function(GatewayServerRequest request);

/// A JSON-RPC request initiated by the Hermes gateway.
///
/// Unlike an `event` notification, this frame carries a string request ID and
/// must be answered with a JSON-RPC response carrying that same ID. The first
/// [respond] or [fail] call wins so a replayed card cannot answer twice.
class GatewayServerRequest {
  final String id;
  final String method;
  final Map<String, dynamic> params;
  final bool replayed;
  final bool Function(Map<String, dynamic> result) _respond;
  final bool Function(int code, String message) _fail;
  bool _settled = false;

  GatewayServerRequest._({
    required this.id,
    required this.method,
    required this.params,
    required this.replayed,
    required this._respond,
    required this._fail,
  });

  /// A request surfaced from a canonical `clarify.request` event instead of a
  /// JSON-RPC server request: [respond] receives the answer and must dispatch
  /// it through the gateway (e.g. a `clarify.respond` RPC); returning false
  /// means the answer could not be sent.
  factory GatewayServerRequest.synthetic({
    required String id,
    required String method,
    Map<String, dynamic> params = const {},
    required bool Function(Map<String, dynamic> result) respond,
  }) => GatewayServerRequest._(
    id: id,
    method: method,
    params: params,
    replayed: false,
    respond: respond,
    fail: (_, _) => true,
  );

  /// A request whose answers go to [respond]; for tests of the UI layers.
  @visibleForTesting
  factory GatewayServerRequest.forTesting({
    required String id,
    required String method,
    Map<String, dynamic> params = const {},
    bool Function(Map<String, dynamic> result)? respond,
  }) => GatewayServerRequest._(
    id: id,
    method: method,
    params: params,
    replayed: false,
    respond: respond ?? (_) => true,
    fail: (_, _) => true,
  );

  bool respond(Map<String, dynamic> result) {
    final innerOk = !_settled && _respond(result);
    final mask = _ws2Plan(
      () => rust_ws.ws2DeliverEntry(
        phase: 0,
        settled: _settled,
        innerOk: innerOk,
        isPrompt: false,
        isPreview: false,
      ),
      () => _settled ? 0 : (innerOk ? 3 : 1),
      3,
    );
    if (mask & 2 == 0) return false;
    _settled = true;
    return true;
  }

  bool fail(int code, String message) {
    final innerOk = !_settled && _fail(code, message);
    final mask = _ws2Plan(
      () => rust_ws.ws2DeliverEntry(
        phase: 0,
        settled: _settled,
        innerOk: innerOk,
        isPrompt: false,
        isPreview: false,
      ),
      () => _settled ? 0 : (innerOk ? 3 : 1),
      3,
    );
    if (mask & 2 == 0) return false;
    _settled = true;
    return true;
  }
}

/// dart:io WebSocket.connect opens a GET through customClient.openUrl. Never
/// forward its credential-bearing protocol/header set on an HTTP redirect.
final class _UpgradeClient implements HttpClient {
  _UpgradeClient(this.inner);
  final HttpClient inner;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      (await inner.openUrl(method, url))..followRedirects = false;
  @override
  void close({bool force = false}) => inner.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not an upgrade operation');
}

/// A live binding observed on this exact socket, never a persisted locator.
final class WorkspaceRuntime {
  WorkspaceRuntime._(this.runtimeId, this.profile, this.cwd, this.backend);

  /// A binding for a fake socket in tests; a real one is only ever made by
  /// the socket that received the resume receipt.
  @visibleForTesting
  WorkspaceRuntime.forTest(
    this.runtimeId, {
    this.profile,
    this.cwd,
    this.backend,
  });
  final String runtimeId;
  final String? profile;
  final String? cwd;
  final String? backend;
}

/// WebSocket client for the Hermes JSON-RPC gateway.
class WsClient {
  final previewPeers = PreviewPeers();
  int get socketEpoch => _connectionGeneration;
  final _workspaceBindings = <String, WorkspaceRuntime>{};
  final _workspaceObservers = <void Function()>{};

  /// Invalidation only; observers never receive another profile's payload.
  void Function() observeWorkspaceBindings(void Function() changed) {
    _workspaceObservers.add(changed);
    return () => _workspaceObservers.remove(changed);
  }

  void _notifyWorkspaceBindings() {
    for (final changed in List.of(_workspaceObservers)) {
      try {
        changed();
      } catch (_) {
        /* Optional observers do not own RPC progress. */
      }
    }
  }

  // Retain per-socket fences even after close/rebinding: a delayed older
  // acknowledgement cannot resurrect authority cleared by the newer one.
  final _workspaceReceipt = <String, int>{};
  WorkspaceRuntime? workspaceBinding(String storedId) =>
      _workspaceBindings[storedId];

  /// Replace only the cwd of a binding this socket already holds, after a
  /// confirmed workspace mutate for that same stored session. A missing
  /// binding is left missing: this never invents authority.
  void adoptConfirmedWorkspaceCwd(String storedId, String cwd) {
    final old = _workspaceBindings[storedId];
    if (!_wsBool(
      () => rust_ws.wsAdoptCwd(hasOld: old != null, cwdEqual: old?.cwd == cwd),
      () => old != null && old.cwd != cwd,
    )) {
      return;
    }
    _workspaceBindings[storedId] = WorkspaceRuntime._(
      old!.runtimeId,
      old.profile,
      cwd,
      old.backend,
    );
    _notifyWorkspaceBindings();
  }

  final String baseUrl;
  final String? _token;
  final String? _ticket;
  final String? _profile;
  WebSocketChannel? _channel;

  /// Test seam: dials the gateway socket in place of the platform
  /// WebSocket, so a test can put an in-memory gateway under the real
  /// transport. Null (always, outside tests) dials the platform socket.
  @visibleForTesting
  static WebSocketChannel Function(Uri uri)? debugDial;
  bool _connected = false;
  int _nextId = 1;
  int _connectionGeneration = 0;
  int _nextConnectionClosedListenerToken = 1;

  /// Pending requests: id -> (completer, timer).
  final Map<int, _Pending> _pending = {};

  /// Active stream subscriptions: id -> callback.
  final Map<int, List<StreamCallback>> _streams = {};

  /// Gateway events are emitted independently of a JSON-RPC request ID. Keep
  /// per-session listeners so one active session cannot consume another one's
  /// streamed response.
  final Map<String, List<StreamCallback>> _sessionStreams = {};

  /// An invalidation only: never pass an event's contents across profile
  /// boundaries on a multiplexed socket. Consumers read the scoped snapshot.
  void Function() observeQueueChanges(String session, void Function() changed) {
    final listeners = _sessionStreams.putIfAbsent(session, () => []);
    void notify(StreamEvent event) {
      if (_wsBool(
        () => rust_ws.wsQueueNotify(
          typeIsSessionInfo: event.type == 'session.info',
          pendingIsList: event.data['pending'] is List,
        ),
        () => event.type == 'session.info' && event.data['pending'] is List,
      )) {
        changed();
      }
    }

    listeners.add(notify);
    final close = _addConnectionClosedListener(changed);
    return () {
      _removeConnectionClosedListener(close);
      listeners.remove(notify);
      if (listeners.isEmpty && identical(listeners, _sessionStreams[session])) {
        _sessionStreams.remove(session);
      }
    };
  }

  /// Canonical session authority: the newest execution generation this
  /// socket admitted per runtime session (resume/create snapshot, submit
  /// receipt, or an event's stamp). Stop and Steer name it; it is never
  /// guessed or advanced to a claim the socket has not seen.
  final Map<String, int> _executionGenerations = {};

  /// The guard every request on a session-authority socket goes through
  /// ([send]): revisions, open prompts and unanswered edits of this socket.
  /// A new connection starts with none.
  late CanonicalWire _canonical = _newCanonicalWire();
  CanonicalWire _newCanonicalWire() =>
      CanonicalWire(generationFor: (id) => _executionGenerations[id]);

  /// The CAS revision this socket was last told for each session on the
  /// canonical session authority: a fenced mutation (rewind) presents it.
  final CanonicalSessionRevisions _sessionRevisions =
      CanonicalSessionRevisions();
  final Map<int, _ConnectionClosedListener> _connectionClosedListeners = {};
  Completer<Map<String, dynamic>>? _gatewayReadyCompleter;
  Map<String, dynamic>? _gatewayReadyFrame;
  String? _gatewayReadyCanonical;
  JsonRpcError? _gatewayReadyFailure;
  bool _serverRequestsAdvertised = false;
  bool _activityAccepted = false;
  bool get acceptsWindowActivity => _connected && _activityAccepted;

  /// Global stream listener (receives all untargeted events).
  StreamCallback? onStreamEvent;
  ServerRequestCallback? onServerRequest;

  /// Extra observers of every pushed event, beside the one [onStreamEvent]
  /// slot its owner (the chat) holds. App-level events such as
  /// `display.install.log` carry no session, so no session listener sees them.
  final List<StreamCallback> _eventTaps = [];

  /// Observes every pushed event until the returned function is called.
  void Function() watchEvents(StreamCallback listener) {
    _eventTaps.add(listener);
    return () => _eventTaps.remove(listener);
  }

  /// Handlers for one server→client request method, asked before
  /// [onServerRequest]: a screen that started an operation answers the
  /// prompt that operation raises (e.g. `display.install.sudo`).
  final Map<String, List<ServerRequestCallback>> _requestHandlers = {};

  /// Answers [method] requests until the returned function is called. The
  /// handler returns true once it has taken the request.
  void Function() handleServerRequests(
    String method,
    ServerRequestCallback handler,
  ) {
    _requestHandlers.putIfAbsent(method, () => []).add(handler);
    if (_connected) _advertiseServerRequestSupport();
    return () {
      final handlers = _requestHandlers[method];
      handlers?.remove(handler);
      if (handlers != null && handlers.isEmpty) _requestHandlers.remove(method);
    };
  }

  ConnectionCallback? onConnectionChanged;
  void Function()? onConnectionClosed;
  GatewayReadyCallback? onGatewayReady;

  factory WsClient(
    String baseUrl, {
    String? token,
    String? ticket,
    String? profile,
    ClientCertificateConfig? clientCertificate,
    Map<String, String> customHeaders = const <String, String>{},
    TlsClientFactory tlsClientFactory = const TlsClientFactory(),
    Duration heartbeatInterval = defaultHeartbeatInterval,
    Duration heartbeatDeadline = defaultHeartbeatDeadline,
    bool ticketInSubprotocol = false,
  }) {
    return WsClient._(
      baseUrl,
      token,
      ticket,
      profile,
      clientCertificate,
      normalizeRemoteHeaders(customHeaders),
      tlsClientFactory,
      heartbeatInterval,
      heartbeatDeadline,
      ticketInSubprotocol,
    );
  }

  WsClient._(
    this.baseUrl,
    this._token,
    this._ticket,
    this._profile,
    this._clientCertificate,
    this._customHeaders,
    this._tlsClientFactory,
    this.heartbeatInterval,
    this.heartbeatDeadline,
    this.ticketInSubprotocol,
  );

  /// Send the single-use ticket as the `hermes-gateway-ticket.<ticket>`
  /// subprotocol (as Hermes Desktop does) so it never lands in URLs or proxy
  /// logs. Gateways accept it there or as `?ticket=`.
  final bool ticketInSubprotocol;

  static const gatewayProtocol = 'hermes-gateway-v1';
  static const ticketProtocolPrefix = 'hermes-gateway-ticket.';

  final ClientCertificateConfig? _clientCertificate;
  final Map<String, String> _customHeaders;
  final TlsClientFactory _tlsClientFactory;

  /// Keepalive cadence mirroring the desktop client
  /// (`apps/shared/src/json-rpc-channel.ts` DEFAULT_HEARTBEAT_*): a
  /// `gateway.ping` every 15s, dead-socket verdict after 45s of silence.
  static const defaultHeartbeatInterval = Duration(seconds: 15);
  static const defaultHeartbeatDeadline = Duration(seconds: 45);

  final Duration heartbeatInterval;
  final Duration heartbeatDeadline;
  Timer? _heartbeatTimer;
  int _heartbeatSeq = 0;
  int _lastLivenessMs = 0;

  /// Connect to the WebSocket gateway.
  Future<void> connect() async {
    final connectGate = _wsCode(
      () => rust_ws.wsConnectGate(
        connected: _connected,
        hasChannel: _channel != null,
      ),
      () => _connected ? 1 : (_channel != null ? 2 : 0),
    );
    if (connectGate == 1) return;
    if (connectGate == 2) {
      throw StateError('A WebSocket connection is already in progress');
    }
    final generation = ++_connectionGeneration;
    _gatewayReadyFrame = null;
    _gatewayReadyCanonical = null;
    _gatewayReadyFailure = null;
    _serverRequestsAdvertised = false;
    _activityAccepted = false;
    final readyCompleter = Completer<Map<String, dynamic>>();
    _gatewayReadyCompleter = readyCompleter;
    // A transport can close before a caller starts waiting for gateway.ready.
    // Observe that error future immediately; the waiter still receives it.
    readyCompleter.future.ignore();
    final ticket = _ticket?.trim() ?? '';
    final useProtocol = _wsBool(
      () => rust_ws.wsUseTicketProtocol(
        ticketInSubprotocol: ticketInSubprotocol,
        ticketNonempty: ticket.isNotEmpty,
      ),
      () => ticketInSubprotocol && ticket.isNotEmpty,
    );
    final wsUrl = useProtocol
        ? '${baseUrl.replaceFirst('http://', 'ws://').replaceFirst('https://', 'wss://')}/api/ws'
        : buildWebSocketUrl(baseUrl, token: _token, ticket: _ticket);
    final accessHeaders = HermesSignInVault.instance.accessHeadersFor(
      Uri.parse(wsUrl),
    );
    final upgradeHeaders = <String, String>{
      ..._customHeaders,
      ...accessHeaders,
    };
    // Every upgrade goes through the factory. Besides tickets, mTLS, headers,
    // and trust anchors, this preserves an injected embedded-tailnet dialer on
    // otherwise ordinary WebSocket connections.
    final customClient = _UpgradeClient(
      _tlsClientFactory.createHttpClient(_clientCertificate),
    );
    final dial = debugDial;
    final WebSocketChannel channel = dial != null
        ? dial(Uri.parse(wsUrl))
        : IOWebSocketChannel.connect(
            Uri.parse(wsUrl),
            customClient: customClient,
            headers: upgradeHeaders.isEmpty ? null : upgradeHeaders,
            protocols: useProtocol
                ? [gatewayProtocol, '$ticketProtocolPrefix$ticket']
                : null,
          );
    _channel = channel;
    channel.stream.listen(
      (message) => _handleMessage(message, generation),
      onError: (_) => _handleClosedConnection(generation),
      onDone: () {
        _handleClosedConnection(generation);
      },
    );
    try {
      await channel.ready.timeout(const Duration(seconds: 15));
      if (generation != _connectionGeneration || _channel != channel) {
        throw JsonRpcError(
          'connect',
          'Connection closed during WebSocket setup',
          reason: 'connection_closed',
        );
      }
      _connected = true;
      _startHeartbeat(generation);
      try {
        onConnectionChanged?.call(true);
      } catch (_) {
        // Transport observers cannot turn a live socket into setup failure.
      }
    } catch (_) {
      _handleClosedConnection(generation);
      try {
        await channel.sink.close();
      } catch (_) {
        // Preserve the original setup failure after closing this exact socket.
      }
      rethrow;
    } finally {
      // The upgraded socket has detached from this HTTP client.
      customClient.close();
    }
  }

  void _handleClosedConnection(int generation) {
    final closedMask = _ws2Plan(
      () => rust_ws.ws2ClosedMask(
        generationCurrent: generation == _connectionGeneration,
        wasConnected:
            generation == _connectionGeneration &&
            (_connected || _channel != null),
        readyIncomplete:
            generation == _connectionGeneration &&
            _gatewayReadyCompleter != null &&
            !_gatewayReadyCompleter!.isCompleted,
      ),
      () => generation != _connectionGeneration
          ? 0
          : 1 |
                (_gatewayReadyCompleter != null &&
                        !_gatewayReadyCompleter!.isCompleted
                    ? 2
                    : 0) |
                ((_connected || _channel != null) ? 4 : 0),
      7,
    );
    if (closedMask & 1 == 0) return;
    // Invalidate this socket before any completion or observer can enqueue
    // more work. Buffered callbacks from it now fail the generation guard.
    _connectionGeneration = generation + 1;
    _stopHeartbeat();
    _connected = false;
    _channel = null;
    _workspaceBindings.clear();
    _notifyWorkspaceBindings();
    previewPeers.clear();
    _workspaceReceipt.clear();
    // Reject all pending request-response calls.
    for (var entry in _pending.values) {
      entry.timer?.cancel();
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(
          JsonRpcError(
            entry.method,
            'Desktop gateway connection closed',
            reason: 'connection_closed',
          ),
        );
      }
    }
    _pending.clear();
    final closeError =
        _gatewayReadyFailure ??
        JsonRpcError(
          'gateway.ready',
          'Connection closed before gateway.ready',
          reason: 'connection_closed',
        );
    _gatewayReadyFailure = closeError;
    _gatewayReadyFrame = null;
    _gatewayReadyCanonical = null;
    final ready = _gatewayReadyCompleter;
    if (closedMask & 2 != 0) {
      ready!.completeError(closeError);
    }
    _gatewayReadyCompleter = null;
    final listenersToNotify = _connectionClosedListeners.entries
        .where((entry) => entry.value.generation == generation)
        .map((entry) => entry.value.callback)
        .toList(growable: false);
    _connectionClosedListeners.removeWhere(
      (_, listener) => listener.generation == generation,
    );
    _streams.clear();
    _sessionStreams.clear();
    _executionGenerations.clear();
    _canonical = _newCanonicalWire();
    _sessionRevisions.clear();
    for (final listener in listenersToNotify) {
      try {
        listener();
      } catch (_) {
        // One watcher cannot prevent the remaining close cleanup.
      }
    }
    if (closedMask & 4 != 0) {
      try {
        onConnectionClosed?.call();
      } catch (_) {
        // Cleanup observers cannot keep a rejected socket logically active.
      }
      try {
        onConnectionChanged?.call(false);
      } catch (_) {
        // Observer failures cannot keep a rejected socket logically active.
      }
    }
  }

  int _addConnectionClosedListener(void Function() callback) {
    final token = _nextConnectionClosedListenerToken++;
    _connectionClosedListeners[token] = _ConnectionClosedListener(
      _connectionGeneration,
      callback,
    );
    return token;
  }

  void _removeConnectionClosedListener(int token) {
    _connectionClosedListeners.remove(token);
  }

  /// Keepalive loop mirroring the desktop `JsonRpcChannel.startHeartbeat`.
  /// Every [heartbeatInterval] sends a `gateway.ping` (answered cheaply on
  /// the gateway's WS reader thread, even while every agent is mid-turn);
  /// if nothing has been received for [heartbeatDeadline] the socket is
  /// declared half-open and torn down, which starts the owner's reconnect
  /// instead of leaving later RPCs parked on a dead pipe.
  void _startHeartbeat(int generation) {
    _stopHeartbeat();
    if (_wsCode(
          () => rust_ws.wsHeartbeatPlan(
            intervalMs: heartbeatInterval.inMilliseconds,
            deadlineMs: heartbeatDeadline.inMilliseconds,
            generationCurrent: true,
            connected: true,
            silenceMs: 0,
          ),
          () =>
              heartbeatInterval.inMilliseconds <= 0 ||
                  heartbeatDeadline.inMilliseconds <= 0
              ? 0
              : 3,
        ) ==
        0) {
      return;
    }
    _lastLivenessMs = DateTime.now().millisecondsSinceEpoch;
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      final silenceMs = DateTime.now().millisecondsSinceEpoch - _lastLivenessMs;
      final heartbeatPlan = _wsCode(
        () => rust_ws.wsHeartbeatPlan(
          intervalMs: heartbeatInterval.inMilliseconds,
          deadlineMs: heartbeatDeadline.inMilliseconds,
          generationCurrent: generation == _connectionGeneration,
          connected: _connected,
          silenceMs: silenceMs,
        ),
        () => generation != _connectionGeneration || !_connected
            ? 1
            : silenceMs >= heartbeatDeadline.inMilliseconds
            ? 2
            : 3,
      );
      if (heartbeatPlan == 1) return;
      if (heartbeatPlan == 2) {
        // Half-open socket (phone slept, NAT dropped the mapping, proxy
        // died): close it so the close path rejects pending calls and the
        // owner can reconnect on a fresh ticket. 4000 = private close
        // code (the channel rejects 1001).
        _channel?.sink.close(4000, 'heartbeat timeout');
        _handleClosedConnection(generation);
        return;
      }
      _heartbeatSeq++;
      try {
        _channel?.sink.add(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': 'heartbeat-$_heartbeatSeq',
            'method': 'gateway.ping',
            'params': <String, dynamic>{},
          }),
        );
      } catch (_) {
        _channel?.sink.close(4000, 'heartbeat send failed');
        _handleClosedConnection(generation);
      }
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  /// Produces the gateway `/api/ws` URL. Secured Desktop gateways use a
  /// single-use ticket; insecure legacy gateways still use a session token.
  static String buildWebSocketUrl(
    String baseUrl, {
    String? token,
    String? ticket,
  }) {
    final socketBase = baseUrl
        .replaceFirst('http://', 'ws://')
        .replaceFirst('https://', 'wss://');
    final uri = Uri.parse('$socketBase/api/ws');
    final credentialPick = _wsCode(
      () => rust_ws.wsCredentialPick(
        ticketNonempty: ticket?.trim().isNotEmpty == true,
        tokenNonempty: token?.trim().isNotEmpty == true,
      ),
      () => ticket?.trim().isNotEmpty == true
          ? 1
          : token?.trim().isNotEmpty == true
          ? 2
          : 0,
    );
    final credential = credentialPick == 1
        ? {'ticket': ticket!.trim()}
        : credentialPick == 2
        ? {'token': token!.trim()}
        : const <String, String>{};
    return uri.replace(queryParameters: credential).toString();
  }

  /// Adds the connection's Hermes profile to a JSON-RPC params map.
  ///
  /// A machine-level `hermes dashboard` / `hermes serve` hosts every profile
  /// on the machine and scopes each RPC by `params['profile']`
  /// (`_profile_db` / `_profile_scoped` on the server; `session.create` and
  /// `session.resume` store it on the session so later turns re-bind to that
  /// profile's home). The socket URL carries no profile. Hermes Desktop sends
  /// the field on every scoped request, so this does the same. A blank
  /// profile sends nothing and the server keeps its own default; a caller that
  /// already set `profile` wins.
  static Map<String, dynamic> withProfile(
    Map<String, dynamic> params,
    String? profile,
  ) {
    final name = profile?.trim() ?? '';
    if (!_wsBool(
      () => rust_ws.wsWithProfile(
        profileNonempty: name.isNotEmpty,
        paramsHasProfile: params.containsKey('profile'),
      ),
      () => name.isNotEmpty && !params.containsKey('profile'),
    )) {
      return params;
    }
    return <String, dynamic>{...params, 'profile': name};
  }

  /// Handle inbound messages.
  void _handleMessage(dynamic msg, int generation) {
    if (generation != _connectionGeneration) return;
    // Any inbound frame proves the socket is alive ('any-inbound' liveness,
    // matching the desktop channel): streaming events keep the heartbeat
    // deadline reset even if the pong for one ping raced past it.
    _lastLivenessMs = DateTime.now().millisecondsSinceEpoch;
    Map<String, dynamic> data;
    if (msg is String) {
      try {
        data = jsonDecode(msg) as Map<String, dynamic>;
      } catch (_) {
        // A malformed frame is the gateway's problem, not ours: drop it and
        // keep the socket. Everything below is internal dispatch — a throw
        // there is a bug in this client and must surface, not be swallowed
        // here as a "parse error".
        return;
      }
    } else if (msg is Map<String, dynamic>) {
      data = msg;
    } else {
      return;
    }

    final id = data['id'];
    final method = data['method'] as String?;
    final params = data['params'];

    // JSON-RPC is peer-to-peer. Hermes uses string IDs (`srq-...`) for
    // server→client requests so they cannot collide with our integer IDs.
    // Route these before the normal response path; treating them as an
    // unknown response silently drops clarify/approval/secret prompts.
    final route = _wsCode(
      () => rust_ws.wsInboundRoute(
        idKind: id == null ? 0 : (id is String ? 1 : 2),
        methodIsEvent: method == 'event',
        methodPresent: method != null,
        paramsIsMap: params is Map<String, dynamic>,
        paramsTypeIsGatewayReady:
            params is Map<String, dynamic> && params['type'] == 'gateway.ready',
        hasPending: id != null && _pending.containsKey(id),
      ),
      () => id is String && method != null && method != 'event'
          ? 1
          : method == 'event' && id == null && params is Map<String, dynamic>
          ? (params['type'] == 'gateway.ready' ? 2 : 3)
          : id != null && _pending.containsKey(id)
          ? 4
          : 0,
    );
    if (route == 1) {
      _deliverServerRequest(
        id as String,
        method!,
        params is Map<String, dynamic> ? params : const {},
      );
      return;
    }

    // Server-pushed events have the JSON-RPC method `event` and carry their
    // actual type/session/payload inside params.
    if (route == 2 || route == 3) {
      final eventParams = params as Map<String, dynamic>;
      if (route == 2) {
        _handleGatewayReady(data, generation);
        _advertiseServerRequestSupport();
        return;
      }
      final event = parseGatewayEvent(eventParams);
      if (event != null) _dispatchEvent(event);
      return;
    }

    // Response to a request (has id, may have method for streaming completion)
    if (route == 4) {
      final pending = _pending[id]!;
      _pending.remove(id);
      pending.timer?.cancel();
      final responsePlan = _wsCode(
        () => rust_ws.wsResponsePlan(
          methodIsNull: method == null,
          paramsIsNull: params == null,
        ),
        () => method == null || params == null ? 1 : 2,
      );
      if (responsePlan == 1) {
        _streams.remove(id);
      }
      _noteSessionFences(pending, data);
      pending.completer.complete(data);
      // Internal request state is terminal before observers see the final
      // stream event. Observer failures cannot retain a pending request.
      if (responsePlan == 2) {
        _dispatchStreamEvent(
          id as int,
          method!,
          params is Map<String, dynamic> ? params : {},
        );
      }
      return;
    }
  }

  void _advertiseServerRequestSupport() {
    // Never claim support unless this socket can actually route the requests.
    // A recovery socket without a handler would otherwise make the gateway
    // send prompts that this client immediately rejects with -32601.
    if (!_wsBool(
      () => rust_ws.wsAdvertiseGate(
        alreadyAdvertised: _serverRequestsAdvertised,
        hasListener: onServerRequest != null,
        handlersEmpty: _requestHandlers.isEmpty,
      ),
      () =>
          !_serverRequestsAdvertised &&
          (onServerRequest != null || _requestHandlers.isNotEmpty),
    )) {
      return;
    }
    _serverRequestsAdvertised = true;
    // This method is connection-scoped, not profile-scoped. Older gateways
    // answer -32601; deliberately ignore that response so they keep working.
    final generation = _connectionGeneration;
    unawaited(
      send('client.capabilities', const {
        'server_requests': true,
      }, includeProfile: false).then<void>((reply) {
        final replyPlan = _wsCode(
          () => rust_ws.wsCapabilityReply(
            generationCurrent: _connectionGeneration == generation,
            activityIsTrue: switch (reply['result']) {
              {'client_activity': true} => true,
              _ => false,
            },
            toolsetsIsTrue: switch (reply['result']) {
              {'client_toolsets': true} => true,
              _ => false,
            },
          ),
          () => _connectionGeneration != generation
              ? 0
              : (switch (reply['result']) {
                      {'client_activity': true} => 1,
                      _ => 0,
                    } |
                    switch (reply['result']) {
                      {'client_toolsets': true} => 2,
                      _ => 0,
                    }),
        );
        if (_connectionGeneration == generation) {
          _activityAccepted = replyPlan & 1 != 0;
          if (replyPlan & 2 != 0) {
            unawaited(_declareClientToolsets(generation));
          }
        }
      }, onError: (_, _) {}),
    );
  }

  /// Phone use: tell a backend that supports client-executed toolsets that this
  /// connection runs the `phone` tools (only on a supported mobile device with
  /// Phone use switched on). Its own call, so an older backend that refuses the
  /// key keeps the server_requests advertisement above.
  Future<void> _declareClientToolsets(int generation) async {
    final declare = await PhoneUsePlatform.instance.shouldDeclare().catchError(
      (_) => false,
    );
    if (!_wsBool(
      () => rust_ws.wsDeclareGate(
        declare: declare,
        generationCurrent: _connectionGeneration == generation,
      ),
      () => declare && _connectionGeneration == generation,
    )) {
      return;
    }
    await send('client.capabilities', const {
      'client_toolsets': ['phone'],
    }, includeProfile: false).then<void>((_) {}, onError: (_, _) {});
  }

  /// Whether a view took the request.
  bool _deliverServerRequest(
    String id,
    String method,
    Map<String, dynamic> params, {
    bool replayed = false,
  }) {
    // A canonical approval or question is not a request frame: the owner
    // published it as an event and takes its answer as `approval.respond` /
    // `clarify.respond`. It cannot be failed either: other viewers may still
    // answer it.
    final prompt = sessionAuthority && _canonical.holdsPrompt(id);
    final entryMask = _ws2Plan(
      () => rust_ws.ws2DeliverEntry(
        phase: 1,
        settled: false,
        innerOk: false,
        isPrompt: prompt,
        isPreview: method == 'preview.read' || method == 'preview.act',
      ),
      () =>
          (prompt ? 1 : 0) |
          (method == 'preview.read' || method == 'preview.act' ? 2 : 4),
      7,
    );
    final request = GatewayServerRequest._(
      id: id,
      method: method,
      params: Map<String, dynamic>.from(params),
      replayed: replayed,
      respond: entryMask & 1 != 0
          ? (result) => _answerCanonicalPrompt(id, method, result)
          : (result) => _sendServerResponse(id, result: result),
      fail: entryMask & 1 != 0
          ? (_, _) => true
          : (code, message) => _sendServerResponse(
              id,
              error: {'code': code, 'message': message},
            ),
    );
    if (entryMask & 2 != 0) {
      Map<String, dynamic>? answer;
      var threw = false;
      try {
        answer = previewPeers.answer(method, params, replayed: replayed);
      } catch (_) {
        threw = true;
      }
      final outcome = _ws2Plan(
        () => rust_ws.ws2PreviewOutcome(
          threw: threw,
          hasAnswer: !threw && answer != null,
        ),
        () => threw
            ? 2
            : answer != null
            ? 0
            : 1,
        2,
      );
      if (outcome == 2) {
        request.fail(-32603, 'Preview unavailable');
      } else {
        // HEAD scope: respond/fail ran inside the try, so a throw from
        // either is caught and answered with -32603; the -32603 fail
        // itself (outcome 2, HEAD's catch body) propagates if it throws.
        try {
          if (outcome == 0) {
            request.respond(answer!);
          } else {
            request.fail(-32601, 'No shared preview for this operation');
          }
        } catch (_) {
          request.fail(-32603, 'Preview unavailable');
        }
      }
      return true;
    }
    var handlerTook = false;
    for (final handler in List.of(_requestHandlers[method] ?? const [])) {
      try {
        if (handler(request)) {
          handlerTook = true;
          break;
        }
      } catch (_) {
        // A scoped handler that throws leaves the request to the next one.
      }
    }
    final listener = onServerRequest;
    var listenerTook = false;
    var listenerThrew = false;
    if (!handlerTook && listener != null) {
      try {
        listenerTook = listener(request);
      } catch (_) {
        listenerThrew = true;
      }
    }
    final fallback = _ws2Plan(
      () => rust_ws.ws2DeliverFallback(
        handlerTook: handlerTook,
        listenerPresent: listener != null,
        listenerTook: listener != null && listenerTook,
        listenerThrew: listener != null && listenerThrew,
      ),
      () => handlerTook
          ? 0
          : listener == null
          ? 1
          : listenerThrew
          ? 3
          : listenerTook
          ? 2
          : 1,
      3,
    );
    if (fallback == 0 || fallback == 2) return true;
    if (fallback == 3) {
      request.fail(-32603, 'server request handler crashed: $method');
      return false;
    }
    request.fail(-32601, 'no handler for server request: $method');
    return false;
  }

  /// Answers a canonical prompt a view was handed as a server request. The
  /// view's result is the legacy response body (`{choice}`, `{answer}` or a
  /// one-question `{answers}`); [send] turns it into the owner's contract.
  bool _answerCanonicalPrompt(
    String id,
    String kind,
    Map<String, dynamic> result,
  ) {
    if (!_connected || _channel == null) return false;
    final Map<String, dynamic> params;
    if (kind == 'approval') {
      final choice = result['choice'];
      final pick = _ws2Plan(
        () => rust_ws.ws2CanonicalAnswer(
          isApproval: true,
          choiceOk: choice is String && choice.isNotEmpty,
          hasAnswer: false,
          answersIsMap: false,
          answersHasId: false,
          answersEmpty: false,
        ),
        () => choice is String && choice.isNotEmpty ? 1 : 0,
        3,
      );
      params = {
        'prompt_id': id,
        'choice': pick == 1 ? choice as String : 'deny',
      };
    } else {
      final answers = result['answers'];
      final pick = _ws2Plan(
        () => rust_ws.ws2CanonicalAnswer(
          isApproval: false,
          choiceOk: false,
          hasAnswer: result['answer'] != null,
          answersIsMap: answers is Map,
          answersHasId:
              result['answer'] == null && answers is Map && answers[id] != null,
          answersEmpty:
              result['answer'] == null && answers is Map && answers.isEmpty,
        ),
        () => result['answer'] != null
            ? 1
            : answers is Map && answers[id] != null
            ? 2
            : answers is Map && answers.isNotEmpty
            ? 3
            : 0,
        3,
      );
      final answer = switch (pick) {
        1 => result['answer'],
        2 => (answers as Map)[id],
        3 => (answers as Map).values.first,
        _ => null,
      };
      params = {'prompt_id': id, 'answer': answer?.toString() ?? ''};
    }
    unawaited(
      send(
        kind == 'approval' ? 'approval.respond' : 'clarify.respond',
        params,
      ).then<void>((_) {}, onError: (_, _) {}),
    );
    return true;
  }

  /// Re-deliver unanswered requests returned by `session.resume` or event
  /// replay after the caller has restored its runtime-to-local session map.
  void deliverOpenRequests(Iterable<dynamic> snapshots) {
    for (final raw in snapshots) {
      final entry = raw is Map ? Map<String, dynamic>.from(raw) : null;
      final id = entry?['id'];
      final method = entry?['method'];
      final rawParams = entry?['params'];
      final rowMask = _ws2Plan(
        () => rust_ws.ws2OpenRequestRow(
          isMap: raw is Map,
          idIsString: raw is Map && id is String,
          methodIsString: raw is Map && method is String,
          paramsIsMap:
              raw is Map &&
              id is String &&
              method is String &&
              rawParams is Map,
        ),
        () => raw is! Map || id is! String || method is! String
            ? 0
            : 1 | (rawParams is Map ? 2 : 0),
        3,
      );
      if (rowMask & 1 == 0) continue;
      _deliverServerRequest(
        id as String,
        method as String,
        rowMask & 2 != 0
            ? Map<String, dynamic>.from(rawParams as Map)
            : const {},
        replayed: true,
      );
    }
  }

  bool _sendServerResponse(
    String id, {
    Map<String, dynamic>? result,
    Map<String, dynamic>? error,
  }) {
    final channel = _channel;
    if (channel == null || channel.closeCode != null) return false;
    channel.sink.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        if (error != null) 'error': error else 'result': result ?? const {},
      }),
    );
    return true;
  }

  void _handleGatewayReady(Map<String, dynamic> data, int generation) {
    if (generation != _connectionGeneration) return;
    final frame = _deepFreezeJsonMap(data);
    final canonical = _canonicalJson(frame);
    final pinned = _gatewayReadyCanonical;
    final readyPin = _wsCode(
      () => rust_ws.wsReadyPin(
        generationCurrent: true,
        pinnedIsNull: pinned == null,
        canonicalEqual: pinned == canonical,
      ),
      () => pinned == null ? 1 : (pinned == canonical ? 2 : 3),
    );
    if (readyPin == 1) {
      _gatewayReadyCanonical = canonical;
      _gatewayReadyFrame = frame;
      final ready = _gatewayReadyCompleter;
      if (ready != null && !ready.isCompleted) ready.complete(frame);
      try {
        onGatewayReady?.call(frame);
      } catch (_) {
        // Capability observers cannot change the pinned socket authority.
      }
      return;
    }
    if (readyPin == 2) return;

    _gatewayReadyFailure = JsonRpcError(
      'gateway.ready',
      'Gateway ready frame changed on the active connection',
      reason: 'gateway_ready_drift',
    );
    final channel = _channel;
    _handleClosedConnection(generation);
    channel?.sink.close();
  }

  static String? _envelopeId(Object? value) {
    final valid = _wsCode(
      () {
        final code = rust_ws.wsEnvelopeIdCode(
          isString: value is String,
          length: value is String ? value.length : 0,
          trimEqual: value is String && value.trim() == value,
          hasControl:
              value is String &&
              value.codeUnits.any(
                (unit) => unit < 32 || unit >= 127 && unit <= 159,
              ),
        );
        if (code < 0) throw StateError('decline');
        return code;
      },
      () =>
          value is String &&
              value.isNotEmpty &&
              value.length <= 256 &&
              value.trim() == value &&
              !value.codeUnits.any(
                (unit) => unit < 32 || unit >= 127 && unit <= 159,
              )
          ? 1
          : 0,
    );
    return valid == 1 ? value as String : null;
  }

  /// Dispatch a server-pushed event to registered listeners.
  static StreamEvent? parseGatewayEvent(Map<String, dynamic> params) {
    final rawType = params['type'];
    if (rawType is! String || rawType.isEmpty) return null;
    final payload = params['payload'];
    final data = payload is Map<String, dynamic>
        ? Map<String, dynamic>.from(payload)
        : <String, dynamic>{};
    final sessionId =
        _envelopeId(params['session_id']) ?? _envelopeId(params['sid']);
    if (sessionId != null && sessionId.isNotEmpty) {
      data['session_id'] = sessionId;
    }
    final rawSeq = params['seq'];
    final turnId = _envelopeId(params['turn_id']);
    final messageId = _envelopeId(params['message_id']);
    return StreamEvent(
      type: rawType,
      data: data,
      isComplete:
          rawType == 'message.complete' ||
          rawType == 'error' ||
          rawType == 'turn.end' ||
          rawType == 'turn.error',
      sessionId: sessionId,
      turnId: turnId,
      seq: rawSeq is int && rawSeq > 0 ? rawSeq : null,
      messageId: messageId,
      envelope: params,
    );
  }

  /// Whether a `gateway.ready` frame advertises the canonical session
  /// authority (Hermes 0.23+). The gateway nests the flag inside the ready
  /// frame's `params.payload`; a top-level read never matches the real wire
  /// (#291).
  static bool readyFrameHasSessionAuthority(Map<String, dynamic>? frame) {
    final params = frame?['params'];
    final payload = params is Map<String, dynamic> ? params['payload'] : null;
    return _wsBool(
      () => rust_ws.wsReadyAuthority(
        framePresent: frame != null,
        paramsIsMap: params is Map<String, dynamic>,
        payloadIsMap: payload is Map<String, dynamic>,
        flagIsTrue:
            payload is Map<String, dynamic> &&
            payload['session_authority'] == true,
      ),
      () =>
          payload is Map<String, dynamic> &&
          payload['session_authority'] == true,
    );
  }

  /// Whether this socket's gateway routes session RPCs through the canonical
  /// session authority (Hermes 0.23+). Its params models forbid legacy-only
  /// keys (`inline_images` on resume) and enum values (`source: 'desktop'`
  /// on create), so callers must send the canonical shapes instead (#291).
  bool get sessionAuthority =>
      readyFrameHasSessionAuthority(_gatewayReadyFrame);

  /// Wait for the capability-bearing greeting emitted by this exact socket.
  Future<Map<String, dynamic>> waitForGatewayReady({
    Duration timeout = const Duration(seconds: 15),
  }) {
    final failure = _gatewayReadyFailure;
    if (failure != null) return Future<Map<String, dynamic>>.error(failure);
    final frame = _gatewayReadyFrame;
    if (frame != null) return Future<Map<String, dynamic>>.value(frame);
    final ready = _gatewayReadyCompleter;
    if (ready == null) {
      throw StateError('connect must run before waiting for gateway.ready');
    }
    return ready.future.timeout(timeout);
  }

  /// An independent observer, never a replacement for the active turn reader.
  void Function() watchSessionEvents(
    String runtimeId,
    StreamCallback listener,
  ) {
    final list = _sessionStreams.putIfAbsent(runtimeId, () => []);
    list.add(listener);
    return () {
      list.remove(listener);
      if (list.isEmpty && identical(_sessionStreams[runtimeId], list)) {
        _sessionStreams.remove(runtimeId);
      }
    };
  }

  void _dispatchEvent(StreamEvent event) {
    _noteExecutionGeneration(
      event.sessionId,
      event.envelope['execution_generation'],
    );
    _sessionRevisions.noteEvent(event.type, event.sessionId, event.data);
    if (sessionAuthority) {
      final canonical = _canonical;
      canonical.noteEvent(event.type, event.sessionId, event.data);
      // The owner publishes an approval or a question as an event carrying
      // its prompt id. Both layouts already show the legacy server request
      // of the same kind, so hand them that (as Hermes Desktop projects it)
      // and answer by prompt id.
      final prompt = onServerRequest == null
          ? null
          : canonical.adoptPromptEvent(
              event.type,
              event.sessionId,
              event.data,
              event.envelope['execution_generation'],
            );
      var deliverOk = false;
      if (prompt != null) {
        _noteExecutionGeneration(
          event.sessionId,
          event.data['execution_generation'],
        );
        deliverOk = _deliverServerRequest(
          prompt.id,
          prompt.method,
          prompt.params,
        );
      }
      final settled = deliverOk
          ? null
          : canonical.settlePromptEvent(event.type, event.data);
      final dispatchGate = _ws2Plan(
        () => rust_ws.ws2DispatchEvent(
          sessionAuthority: true,
          hasListener: onServerRequest != null,
          promptPresent: prompt != null,
          deliverOk: deliverOk,
          settledPresent: !deliverOk && settled != null,
        ),
        () => deliverOk
            ? 1
            : settled != null
            ? 2
            : 0,
        2,
      );
      if (dispatchGate == 1) return;
      if (dispatchGate == 2) {
        _dispatchToListeners(event);
        // Answered here or by another viewer: the card comes down.
        _dispatchToListeners(
          StreamEvent(
            type: 'request.cancel',
            data: {
              'id': settled,
              'request_id': settled,
              'reason': 'resolved',
              'session_id': ?event.sessionId,
            },
            sessionId: event.sessionId,
            envelope: event.envelope,
          ),
        );
        return;
      }
    }
    _dispatchToListeners(event);
  }

  /// A prompt event a chat read back from `session.events.since` because it
  /// missed it live (the app was away, or the owner retired its
  /// subscription). A canonical owner keeps these questions and approvals
  /// out of the replay's `open_requests`, so the replayed frame is the only
  /// place they come back: surface or settle it exactly as the live frame
  /// would have. A prompt this socket already holds is not delivered again,
  /// so a card being answered is not reset. True when [event] was a prompt
  /// event.
  /// Whether [id] is a question or approval the canonical owner published
  /// as an event and this socket still shows.
  bool holdsCanonicalPrompt(String id) =>
      sessionAuthority && _canonical.holdsPrompt(id);

  bool replayPromptEvent(StreamEvent event) {
    final authority = sessionAuthority;
    final hasListener = onServerRequest != null;
    if (!authority || !hasListener) {
      final gate = _ws2Plan(
        () => rust_ws.ws2ReplayPrompt(
          sessionAuthority: authority,
          hasListener: hasListener,
          isPromptType:
              event.type == 'approval.request' ||
              event.type == 'clarify.request',
          holdsPrompt: false,
          promptPresent: false,
          settledPresent: false,
        ),
        () => 0,
        3,
      );
      return gate != 0;
    }
    final canonical = _canonical;
    final type = event.type;
    if (type == 'approval.request' || type == 'clarify.request') {
      final id = event.data['prompt_id'];
      final holds = id is String && canonical.holdsPrompt(id);
      final prompt = holds
          ? null
          : canonical.adoptPromptEvent(
              type,
              event.sessionId,
              event.data,
              event.envelope['execution_generation'],
            );
      final gate = _ws2Plan(
        () => rust_ws.ws2ReplayPrompt(
          sessionAuthority: true,
          hasListener: true,
          isPromptType: true,
          holdsPrompt: holds,
          promptPresent: !holds && prompt != null,
          settledPresent: false,
        ),
        () => holds
            ? 1
            : prompt != null
            ? 2
            : 0,
        3,
      );
      if (gate == 1) return true;
      if (gate == 0) return false;
      _deliverServerRequest(
        prompt!.id,
        prompt.method,
        prompt.params,
        replayed: true,
      );
      return true;
    }
    final settled = canonical.settlePromptEvent(type, event.data);
    final gate = _ws2Plan(
      () => rust_ws.ws2ReplayPrompt(
        sessionAuthority: true,
        hasListener: true,
        isPromptType: false,
        holdsPrompt: false,
        promptPresent: false,
        settledPresent: settled != null,
      ),
      () => settled == null ? 0 : 3,
      3,
    );
    if (gate == 0) return false;
    _dispatchToListeners(
      StreamEvent(
        type: 'request.cancel',
        data: {
          'id': settled,
          'request_id': settled,
          'reason': 'resolved',
          'session_id': ?event.sessionId,
        },
        sessionId: event.sessionId,
        envelope: event.envelope,
      ),
    );
    return true;
  }

  void _dispatchToListeners(StreamEvent event) {
    try {
      onStreamEvent?.call(event);
    } catch (_) {
      // Global observers cannot block the session-scoped listener chain.
    }
    for (final tap in List.of(_eventTaps)) {
      try {
        tap(event);
      } catch (_) {
        // Nor can one tap block another.
      }
    }
    final sessionId = event.sessionId;
    final listeners = sessionId == null || sessionId.isEmpty
        ? null
        : _sessionStreams[sessionId];
    final listenersGate = _ws2Plan(
      () => rust_ws.ws2ListenersGate(
        sessionPresent: sessionId != null,
        sessionEmpty: sessionId != null && sessionId.isEmpty,
        listenersPresent:
            sessionId != null && sessionId.isNotEmpty && listeners != null,
      ),
      () => sessionId == null || sessionId.isEmpty || listeners == null ? 0 : 1,
      1,
    );
    if (listenersGate == 0) return;
    for (final listener in List<StreamCallback>.from(listeners!)) {
      try {
        listener(event);
      } catch (_) {
        // One session observer cannot block other listeners or cleanup.
      }
    }
  }

  /// The execution generation this socket last admitted for [sessionId] on
  /// the canonical session authority, or null when none was seen.
  int? executionGenerationFor(String sessionId) =>
      _executionGenerations[sessionId];

  void _noteExecutionGeneration(String? sessionId, Object? value) {
    final known = sessionId == null ? null : _executionGenerations[sessionId];
    if (!_wsBool(
      () => rust_ws.wsGenerationStep(
        sessionNonempty: sessionId != null && sessionId.isNotEmpty,
        valueIsInt: value is int,
        known: known,
        value: value is int ? value : 0,
      ),
      () =>
          sessionId != null &&
          sessionId.isNotEmpty &&
          value is int &&
          (known == null || value > known),
    )) {
      return;
    }
    _executionGenerations[sessionId!] = value as int;
  }

  /// The revision this socket was last told for [sessionId] on the canonical
  /// session authority, or null when none was seen.
  int? sessionRevisionFor(String sessionId) => _sessionRevisions.of(sessionId);

  /// A reply's fences: a snapshot or receipt names the session's revision,
  /// and a fence refusal names the owner's current revision and generation
  /// (Desktop's `CanonicalDesktopProtocol.result` / `failure`).
  void _noteSessionFences(_Pending pending, Map<String, dynamic> reply) {
    final result = reply['result'];
    _sessionRevisions.noteResult(pending.method, result);
    if (result is Map) {
      // A snapshot or receipt names its session and the execution it
      // belongs to; an admission receipt names the session in `ref`. A
      // caller that sends these verbs raw (NextGen) learns them here.
      final ref = result['ref'];
      final sessionId =
          result['session_id'] ?? (ref is Map ? ref['session_id'] : null);
      if (sessionId is String) {
        _noteExecutionGeneration(sessionId, result['execution_generation']);
      }
    }
    final error = reply['error'];
    final data = error is Map ? error['data'] : null;
    if (data is! Map || !isFenceRefusal(data)) return;
    _sessionRevisions.noteRefusal(pending.sessionId, data);
    _noteExecutionGeneration(pending.sessionId, data['execution_generation']);
  }

  /// The generation a canonical Stop/Steer for [sessionId] must carry,
  /// captured before anything awaits; null on a legacy gateway, whose strict
  /// params refuse the key. A canonical socket that has admitted no
  /// generation for the session refuses locally rather than guess one.
  int? _controlGeneration(String method, String sessionId) {
    final generation = _executionGenerations[sessionId];
    final controlPlan = _wsCode(
      () => rust_ws.wsControlGeneration(
        sessionAuthority: sessionAuthority,
        generationPresent: generation != null,
      ),
      () => !sessionAuthority ? 0 : (generation == null ? 1 : 2),
    );
    if (controlPlan == 0) return null;
    if (controlPlan == 1) {
      throw JsonRpcError(
        method,
        'The running turn is not known yet.',
        reason: 'execution_generation_unknown',
      );
    }
    return generation;
  }

  /// Dispatch a streaming event to a specific request's subscribers.
  void _dispatchStreamEvent(int id, String type, Map<String, dynamic> data) {
    final listeners = _streams.remove(id);
    if (listeners == null) return;
    final event = StreamEvent(
      type: type,
      data: data,
      isComplete: type == 'done' || type == 'error',
    );
    for (final listener in List<StreamCallback>.from(listeners)) {
      try {
        listener(event);
      } catch (_) {
        // Stream observers run only after internal completion and cleanup.
      }
    }
  }

  /// Send a JSON-RPC method call and wait for response.
  ///
  /// On a session-authority socket a truncating `prompt.submit` (edit,
  /// regenerate, restore) is first split as Hermes Desktop's
  /// `canonicalRedirect` does: the owner's rewind, then the plain submit.
  /// Every other request goes through the canonical guard
  /// ([CanonicalWire]): a legacy shape the owner has a canonical form for
  /// is translated, and one it has none for is answered here with a
  /// [canonicalRefusalCode] error, never sent. A legacy socket sends
  /// [params] as given.
  Future<Map<String, dynamic>> send(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
    void Function()? onSent,
    bool includeProfile = true,
  }) {
    if (!sessionAuthority) {
      return _sendRequest(
        method,
        params,
        timeout: timeout,
        onSent: onSent,
        includeProfile: includeProfile,
      );
    }
    if (method == 'prompt.submit') {
      final RewindSubmitSplit? split;
      try {
        split = splitRewindSubmit(params);
      } on RewindTargetUnsaved {
        return Future.error(
          JsonRpcError(
            method,
            rewindTargetUnsavedMessage,
            reason: rewindTargetUnsavedReason,
          ),
        );
      }
      if (split != null) {
        return _sendRewindSubmit(
          split,
          timeout: timeout,
          onSent: onSent,
          includeProfile: includeProfile,
        );
      }
    }
    return _sendCanonical(
      method,
      params,
      timeout: timeout,
      onSent: onSent,
      includeProfile: includeProfile,
    );
  }

  Future<Map<String, dynamic>> _sendCanonical(
    String method,
    Map<String, dynamic> params, {
    required Duration timeout,
    required void Function()? onSent,
    required bool includeProfile,
  }) {
    if (!_wsBool(
      () => rust_ws.wsSendGate(
        connected: _connected,
        hasChannel: _channel != null,
      ),
      () => _connected && _channel != null,
    )) {
      return Future.error(Exception('Not connected'));
    }
    final canonical = _canonical;
    return canonical.run(
      method,
      params,
      // The caller's own request reports when it was written; a read the
      // guard adds first (the session's fences) does not.
      wire: (wireMethod, wireParams, {required bool own}) => _sendRequest(
        wireMethod,
        wireParams,
        timeout: timeout,
        onSent: own ? onSent : null,
        includeProfile: includeProfile,
      ),
      noteGeneration: _noteExecutionGeneration,
      // A replaced socket starts with no canonical state: an answer from
      // the old one is passed through untouched.
      current: () => identical(canonical, _canonical),
    );
  }

  /// Desktop's `canonicalRedirect` for a truncating submit: its
  /// `session.rewind` (on the wire a `session.mutate` with operation
  /// `rewind`, fenced by the session's revision and generation), then the
  /// submit without any truncation key. A refused rewind wrote nothing and
  /// is returned as the answer: the prompt is not submitted after it.
  Future<Map<String, dynamic>> _sendRewindSubmit(
    RewindSubmitSplit split, {
    required Duration timeout,
    required void Function()? onSent,
    required bool includeProfile,
  }) async {
    final rewind = split.rewind;
    if (rewind != null) {
      final sessionId = rewind['session_id'];
      final revision = sessionId is String
          ? _sessionRevisions.of(sessionId)
          : null;
      final generation = sessionId is String
          ? _executionGenerations[sessionId]
          : null;
      if (revision == null || generation == null) {
        // Never a guessed fence: the owner would refuse it, or worse, a
        // stale one could cut a transcript another viewer has moved on.
        throw JsonRpcError(
          'session.rewind',
          rewindFencesUnknownMessage,
          reason: rewindFencesUnknownReason,
        );
      }
      final cut = await _sendRequest(
        'session.mutate',
        rewindMutation(
          rewind,
          requestId: const Uuid().v4(),
          revision: revision,
          generation: generation,
        ),
        timeout: timeout,
        includeProfile: includeProfile,
      );
      if (cut['error'] != null) return cut;
    }
    // The plain submit still goes through the guard (it is identified
    // input on the owner: a submission id is added when missing).
    return _sendCanonical(
      'prompt.submit',
      split.submit,
      timeout: timeout,
      onSent: onSent,
      includeProfile: includeProfile,
    );
  }

  Future<Map<String, dynamic>> _sendRequest(
    String method,
    Map<String, dynamic> params, {
    Duration timeout = const Duration(seconds: 30),
    void Function()? onSent,
    bool includeProfile = true,
  }) async {
    if (!_wsBool(
      () => rust_ws.wsSendGate(
        connected: _connected,
        hasChannel: _channel != null,
      ),
      () => _connected && _channel != null,
    )) {
      throw Exception('Not connected');
    }

    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    final generation = _connectionGeneration;
    final isBinding = method == 'session.create' || method == 'session.resume';
    final requestedId = params['session_id'];
    final requestedProfile =
        params['profile'] ?? (includeProfile ? _profile?.trim() : null);
    final timer = Timer(timeout, () {
      _pending.remove(id);
      if (!completer.isCompleted) {
        completer.completeError(JsonRpcError(method, 'Timeout'));
      }
    });

    _pending[id] = _Pending(
      method,
      completer,
      timer,
      sessionId: requestedId is String ? requestedId : null,
    );
    try {
      _channel!.sink.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'method': method,
          'params': includeProfile ? withProfile(params, _profile) : params,
          'id': id,
        }),
      );
    } catch (_) {
      timer.cancel();
      _pending.remove(id);
      rethrow;
    }
    try {
      onSent?.call();
    } catch (_) {
      // A local observer must not turn a successfully emitted RPC into an
      // apparent transport failure.
    }
    if (!isBinding && method != 'session.close') return completer.future;
    final reply = await completer.future;
    if (generation != _connectionGeneration || reply['error'] != null) {
      return reply;
    }
    if (!isBinding) {
      if (requestedId is String) _noteWorkspaceReceipt(id, [requestedId]);
      _workspaceBindings.removeWhere(
        (id, b) => id == requestedId || b.runtimeId == requestedId,
      );
    } else {
      _noteWorkspaceBinding(
        id,
        reply['result'],
        method == 'session.resume' ? requestedId : null,
        requestedProfile,
      );
    }
    _notifyWorkspaceBindings();
    return reply;
  }

  // Evidence on THIS socket only. A session coordinator can use its own
  // independent socket; its IDs must not leak into workspace dispatch.
  void _noteWorkspaceBinding(
    int requestId,
    Object? result,
    Object? expectedId,
    Object? requestedProfile,
  ) {
    final runtime = result is Map ? result['session_id'] : null;
    final info = result is Map ? result['info'] : null;
    final infoId = info is Map ? info['stored_session_id'] : null;
    final stored = result is Map ? result['stored_session_id'] ?? infoId : null;
    final entryMask = _ws2Plan(
      () => rust_ws.ws2BindingEntry(
        resultIsMap: result is Map,
        runtimeOk: result is Map && runtime is String && runtime.isNotEmpty,
        storedIsString:
            result is Map &&
            runtime is String &&
            runtime.isNotEmpty &&
            stored is String,
        expectedIsString:
            result is Map &&
            runtime is String &&
            runtime.isNotEmpty &&
            expectedId is String,
      ),
      () => result is! Map || runtime is! String || runtime.isEmpty
          ? 0
          : 1 | (stored is String ? 2 : 0) | (expectedId is String ? 4 : 0),
      7,
    );
    if (entryMask & 1 == 0) return;
    final ids = {
      runtime as String,
      if (entryMask & 2 != 0) stored as String,
      if (entryMask & 4 != 0) expectedId as String,
    };
    if (!_noteWorkspaceReceipt(requestId, ids)) {
      // Completion order disagrees with request order. Neither ordering is
      // server-side proof: require a new receipt, don't pick a winner.
      _workspaceBindings.removeWhere(
        (id, b) => ids.contains(id) || ids.contains(b.runtimeId),
      );
      return;
    }
    _workspaceBindings.removeWhere(
      (id, b) => b.runtimeId == runtime && id != stored,
    );
    if (stored is! String || stored.isEmpty) return;
    final reportedProfile = info is Map ? info['profile_name'] : null;
    final profile = reportedProfile ?? requestedProfile;
    final cwd = info is Map ? info['cwd'] : null;
    final backend = info is Map ? info['terminal_backend'] : null;
    final mismatchGate = _ws2Plan(
      () => rust_ws.ws2BindingMismatch(
        infoIdMismatch: infoId != null && stored != infoId,
        profileMismatch:
            requestedProfile != null &&
            reportedProfile != null &&
            reportedProfile != requestedProfile,
        expectedMismatch: expectedId != null && stored != expectedId,
        profileBadType: profile != null && profile is! String,
        cwdBadType: cwd != null && cwd is! String,
        backendBadType: backend != null && backend is! String,
      ),
      () =>
          (infoId != null && stored != infoId) ||
              (requestedProfile != null &&
                  reportedProfile != null &&
                  reportedProfile != requestedProfile) ||
              (expectedId != null && stored != expectedId) ||
              (profile != null && profile is! String) ||
              (cwd != null && cwd is! String) ||
              (backend != null && backend is! String)
          ? 1
          : 0,
      1,
    );
    if (mismatchGate == 1) {
      _workspaceBindings.remove(stored);
      _workspaceBindings.remove(expectedId);
      return;
    }
    final old = _workspaceBindings[stored];
    final replaceGate = _ws2Plan(
      () => rust_ws.ws2BindingReplace(
        hasOld: old != null,
        runtimeDiff: old != null && old.runtimeId != runtime,
        profileDiff: old != null && old.profile != profile,
        cwdDiff: old != null && old.cwd != cwd,
        backendDiff: old != null && old.backend != backend,
      ),
      () =>
          old == null ||
              old.runtimeId != runtime ||
              old.profile != profile ||
              old.cwd != cwd ||
              old.backend != backend
          ? 1
          : 0,
      1,
    );
    if (replaceGate == 1) {
      _workspaceBindings[stored] = WorkspaceRuntime._(
        runtime,
        profile as String?,
        cwd as String?,
        backend as String?,
      );
    }
  }

  bool _noteWorkspaceReceipt(int requestId, Iterable<String> ids) {
    var ordered = true;
    for (final id in ids) {
      final prev = _workspaceReceipt[id] ?? -1;
      final step = _ws2Plan(
        () => rust_ws.ws2ReceiptStep(prevRequest: prev, requestId: requestId),
        () => prev > requestId ? 0 : 3,
        3,
      );
      if (step & 1 == 0) {
        ordered = false;
      }
      if (step & 2 != 0) {
        _workspaceReceipt[id] = requestId;
      }
    }
    return ordered;
  }

  /// Send a JSON-RPC method call and receive streaming events.
  /// Returns the final response when the stream completes.
  Future<Map<String, dynamic>> sendStreaming(
    String method,
    Map<String, dynamic> params, {
    StreamCallback? onEvent,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    if (!_wsBool(
      () => rust_ws.wsSendGate(
        connected: _connected,
        hasChannel: _channel != null,
      ),
      () => _connected && _channel != null,
    )) {
      throw Exception('Not connected');
    }

    final id = _nextId++;
    if (onEvent != null) {
      _streams[id] = [onEvent];
    }
    final completer = Completer<Map<String, dynamic>>();
    final timer = Timer(timeout, () {
      _pending.remove(id);
      _streams.remove(id);
      if (!completer.isCompleted) {
        completer.completeError(JsonRpcError(method, 'Timeout'));
      }
    });

    _pending[id] = _Pending(method, completer, timer);
    _channel!.sink.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'method': method,
        'params': withProfile(params, _profile),
        'id': id,
      }),
    );
    return completer.future;
  }

  /// Sends `prompt.submit`, then waits for the gateway's terminal turn event.
  /// The RPC acknowledgement only confirms that the turn was accepted; it is
  /// not the end of streamed model output.
  int _submitAdmissionCode(WebSocketChannel? source, bool Function()? maySend) {
    // Preserve the original short-circuit: maySend is not evaluated
    // when the socket is already gone.
    final connected = _connected;
    final channelSame = identical(source, _channel);
    final may = connected && channelSame ? maySend?.call() : null;
    return _wsCode(() {
      final code = rust_ws.wsSubmitAdmissionCode(
        connected: connected,
        channelSame: channelSame,
        maySendCode: may == null ? 0 : (may ? 1 : -1),
      );
      if (code < 0) throw StateError('decline');
      return code;
    }, () => !connected || !channelSame ? 1 : (may == false ? 2 : 0));
  }

  Future<void> submitPrompt(
    String message, {
    required String sessionId,
    required StreamCallback onEvent,
    void Function()? onSent,
    void Function()? onAccepted,
    bool Function()? maySend,
    Future<bool> Function()? beforeSend,
    String? submissionId,
    Future<void> Function()? beforeLegacy,
    Future<void> Function(Object?, String)? onReceipt,
    Duration timeout = const Duration(minutes: 10),
    Map<String, Object?> extraParams = const {},
  }) async {
    final source = _channel;
    final promptText = await _androidPromptText(message);
    if (beforeSend != null && !await beforeSend()) {
      throw StateError('Notification admission revoked');
    }
    // The read-only configuration lookup is an async boundary, not admission
    // authority. Never lend its result to a replacement socket or stale owner.
    final admission = _submitAdmissionCode(source, maySend);
    if (admission == 1) {
      throw JsonRpcError(
        'prompt.submit',
        'Desktop gateway connection closed',
        reason: 'connection_closed',
      );
    }
    if (admission == 2) {
      throw StateError('Prompt admission is no longer owned.');
    }
    final completion = Completer<void>();
    final terminalFuture = completion.future;
    // A close before the RPC acknowledgement rejects both the pending request
    // and this terminal watcher. Observe the secondary future immediately so
    // the request error remains the single surfaced failure.
    terminalFuture.ignore();
    late final StreamCallback listener;
    Timer? timer;
    final closeListenerToken = _addConnectionClosedListener(() {
      if (!completion.isCompleted) {
        completion.completeError(
          JsonRpcError(
            'prompt.submit',
            'Desktop gateway connection closed',
            reason: 'connection_closed',
          ),
        );
      }
    });

    listener = (event) {
      if (event.isComplete && !completion.isCompleted) {
        if (event.type == 'error' || event.type == 'turn.error') {
          completion.completeError(
            JsonRpcError(
              'prompt.submit',
              event.data['message']?.toString() ?? 'Gateway turn failed',
              // A session event has no request correlation. The application
              // owner must reconcile it, not attribute its error text to the
              // prompt whose terminal watcher happened to receive it.
              reason: 'stream_terminal',
            ),
          );
        } else {
          completion.complete();
        }
      }
      try {
        onEvent(event);
      } catch (_) {
        // Terminal state and other session listeners remain authoritative.
      }
    };

    final listeners = _sessionStreams.putIfAbsent(sessionId, () => []);
    listeners.add(listener);
    timer = Timer(timeout, () {
      if (!completion.isCompleted) {
        completion.completeError(JsonRpcError('prompt.submit', 'Timeout'));
      }
    });

    try {
      final effectiveSubmissionId = submissionId ?? const Uuid().v4();
      final baseParams = <String, dynamic>{
        // A regenerate's truncation target (Desktop's truncateSubmitParams),
        // or a voice-live delegation's surface and context.
        ...extraParams,
        'session_id': sessionId,
        'text': promptText,
        // Stock gateways use this only for title generation. The app's note
        // must not become the subject of an otherwise short user prompt.
        if (promptText != message) 'title_preview': message,
      };
      var response = await send('prompt.submit', {
        ...baseParams,
        'submission_id': effectiveSubmissionId,
      }, onSent: onSent);
      var error = response['error'];
      if (error != null) {
        final rpcError = _gatewayResponseError(
          'prompt.submit',
          error,
          fallbackMessage: 'Unknown error',
        );
        // Backends predating confirm_deep_truncate reject it at contract
        // admission (4000, handler never runs). The user already confirmed
        // the deep cut, so retry once without only that field — mirror of
        // Desktop's runRewindSubmit (rewind.ts).
        final sent = <String, dynamic>{
          ...baseParams,
          'submission_id': effectiveSubmissionId,
        };
        final deepRejected = isRejectedDeepTruncatePayload(
          code: rpcError.code,
          message: rpcError.message,
          sentParams: sent,
        );
        final retryCode = _wsCode(
          () {
            final code = rust_ws.wsSubmitRetryCode(
              deepRejected: deepRejected,
              submissionRejected:
                  !deepRejected && isRejectedSubmissionIdError(rpcError),
            );
            if (code < 0) throw StateError('decline');
            return code;
          },
          () => deepRejected
              ? 1
              : isRejectedSubmissionIdError(rpcError)
              ? 2
              : 0,
        );
        if (retryCode == 1) {
          response = await send(
            'prompt.submit',
            stripRejectedDeepTruncate(sent),
            onSent: onSent,
          );
          error = response['error'];
          if (error != null) {
            throw _gatewayResponseError(
              'prompt.submit',
              error,
              fallbackMessage: 'Unknown error',
            );
          }
        } else if (retryCode == 2) {
          if (beforeLegacy != null) await beforeLegacy();
          // The refusal crossed an async boundary: re-validate admission and
          // socket ownership before the compatibility retry writes again, so
          // a stale owner or a replacement socket never receives the prompt.
          if (beforeSend != null && !await beforeSend()) {
            throw StateError('Notification admission revoked');
          }
          final retryAdmission = _submitAdmissionCode(source, maySend);
          if (retryAdmission == 1) {
            throw JsonRpcError(
              'prompt.submit',
              'Desktop gateway connection closed',
              reason: 'connection_closed',
            );
          }
          if (retryAdmission == 2) {
            throw StateError('Prompt admission is no longer owned.');
          }
          response = await send('prompt.submit', baseParams);
          error = response['error'];
          if (error != null) {
            throw _gatewayResponseError(
              'prompt.submit',
              error,
              fallbackMessage: 'Unknown error',
            );
          }
        } else {
          throw rpcError;
        }
      }
      // Stock typed voice controls acknowledge without starting an agent turn
      // or emitting a terminal frame. Do not wait ten minutes for one.
      final result = response['result'];
      if (onReceipt != null) await onReceipt(result, sessionId);
      if (result is Map) {
        // A canonical receipt names the execution its admission started.
        _noteExecutionGeneration(sessionId, result['execution_generation']);
      }
      final receiptMask = _wsCode(
        () {
          final code = rust_ws.wsSubmitReceiptMask(
            resultIsMap: result is Map,
            voiceStopped: result is Map && result['voice_stopped'] == true,
            acceptedStatus:
                result is Map &&
                const {
                  'streaming',
                  'queued',
                  'steered',
                  'interrupted',
                  // The canonical admission receipt: the turn was admitted
                  // and its execution started (`AdmissionStatus.status`).
                  'started',
                }.contains(result['status']),
          );
          if (code < 0) throw StateError('decline');
          return code;
        },
        () =>
            (result is Map &&
                    (result['voice_stopped'] == true ||
                        const {
                          'streaming',
                          'queued',
                          'steered',
                          'interrupted',
                          'started',
                        }.contains(result['status']))
                ? 1
                : 0) |
            (result is Map && result['voice_stopped'] == true ? 2 : 0),
      );
      if (receiptMask & 1 != 0) {
        try {
          onAccepted?.call();
        } catch (_) {
          /* View callbacks never change a receipt. */
        }
      }
      if (receiptMask & 2 != 0) return;
      await terminalFuture;
    } finally {
      timer.cancel();
      _removeConnectionClosedListener(closeListenerToken);
      final current = _sessionStreams[sessionId];
      current?.remove(listener);
      if (current != null && current.isEmpty) {
        _sessionStreams.remove(sessionId);
      }
    }
  }

  /// Queues guidance at a safe boundary without interrupting the active turn.
  /// Never retry this RPC automatically: it has no idempotency key. On the
  /// canonical session authority it names the execution generation this
  /// socket last admitted for [sessionId]; a turn that changed meanwhile
  /// refuses it (`stale_generation`), which is surfaced, not retried.
  Future<bool> steerSession(String sessionId, String text) async {
    final guidance = text.trim();
    if (guidance.isEmpty) {
      final emptyGate = _ws2Plan(
        () => rust_ws.ws2SteerAck(
          guidanceEmpty: true,
          hasError: false,
          resultIsMap: false,
          statusRejected: false,
          statusQueued: false,
          textMatches: false,
        ),
        () => 0,
        3,
      );
      return emptyGate == 1;
    }
    final generation = _controlGeneration('session.steer', sessionId);
    final response = await send('session.steer', {
      'session_id': sessionId,
      'execution_generation': ?generation,
      'text': guidance,
    });
    final error = response['error'];
    final result = response['result'];
    final ackGate = _ws2Plan(
      () => rust_ws.ws2SteerAck(
        guidanceEmpty: false,
        hasError: error != null,
        resultIsMap: error == null && result is Map,
        statusRejected:
            error == null && result is Map && result['status'] == 'rejected',
        statusQueued:
            error == null && result is Map && result['status'] == 'queued',
        textMatches:
            error == null &&
            result is Map &&
            result['status'] == 'queued' &&
            result['text'] == guidance,
      ),
      () => error != null
          ? 2
          : result is Map && result['status'] == 'rejected'
          ? 0
          : result is! Map ||
                result['status'] != 'queued' ||
                result['text'] != guidance
          ? 3
          : 1,
      3,
    );
    if (ackGate == 2) {
      throw _gatewayResponseError(
        'session.steer',
        error,
        fallbackMessage: 'Gateway steer failed',
      );
    }
    if (ackGate == 0) return false;
    if (ackGate == 3) {
      throw JsonRpcError('session.steer', 'Invalid steering acknowledgement');
    }
    return true;
  }

  /// Reads the gateway's slash-command catalogue for [sessionId], or the
  /// profile default when the session is not bound yet. Read-only: never
  /// retried automatically.
  Future<SlashCommandCatalog> commandsCatalog(String? sessionId) async {
    final response = await send('commands.catalog', {'session_id': ?sessionId});
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'commands.catalog',
        error,
        fallbackMessage: 'Gateway command catalogue failed',
      );
    }
    return SlashCommandCatalog.fromResult(response['result']);
  }

  /// Prefix completion from the gateway's own slash completer. Only meaningful
  /// once the catalogue advertises the command; failures are the caller's to
  /// absorb, never a prompt-submission error.
  Future<Map<String, dynamic>> completeSlash(
    String text,
    String? sessionId,
  ) async {
    final response = await send('complete.slash', {
      'text': text,
      'session_id': ?sessionId,
    });
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'complete.slash',
        error,
        fallbackMessage: 'Gateway slash completion failed',
      );
    }
    final result = response['result'];
    return result is Map
        ? Map<String, dynamic>.from(result)
        : const <String, dynamic>{};
  }

  /// Runs one reviewed slash command server-side. `slash.exec` is dispatched
  /// by the same handler as the TUI, so [command] is the text as typed,
  /// including its leading slash. Never retried: the server owns the effects.
  Future<SlashCommandResult> slashExec(
    String sessionId,
    String command, {
    void Function()? onSent,
  }) async {
    final response = await send('slash.exec', {
      'session_id': sessionId,
      'command': command,
    }, onSent: onSent);
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'slash.exec',
        error,
        fallbackMessage: 'Gateway slash command failed',
      );
    }
    return SlashCommandResult.fromResult(response['result']);
  }

  // Kyllene-style delivery: `source: desktop` on session.create/resume
  // selects stock Hermes' desktop platform hint, which already teaches the
  // agent to deliver files as `MEDIA:/absolute/path`. The desktop gateway
  // needs no per-message Android note, so the typed text goes out unchanged.
  // Older saved turns that carried the note are still decoded for display.
  Future<String> _androidPromptText(String message) async => message;

  /// Cooperatively interrupts the active turn for one gateway session. On
  /// the canonical session authority it names the execution generation this
  /// socket last admitted, so a later claim is never stopped by it; its
  /// `stale_generation` refusal is surfaced, never retried against the newer
  /// turn. Legacy gateways keep the bare shape their params require.
  Future<void> interruptSession(String sessionId) async {
    final generation = _controlGeneration('session.interrupt', sessionId);
    final response = await send('session.interrupt', {
      'session_id': sessionId,
      'execution_generation': ?generation,
    });
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'session.interrupt',
        error,
        fallbackMessage: 'Gateway interrupt failed',
      );
    }
  }

  /// Resolves the single in-flight Hermes approval for one gateway session.
  Future<void> respondToApproval({
    required String sessionId,
    required String choice,
  }) async {
    const allowedChoices = {'once', 'session', 'always', 'deny'};
    if (!allowedChoices.contains(choice)) {
      throw ArgumentError.value(
        choice,
        'choice',
        'Unsupported approval choice',
      );
    }
    final response = await send('approval.respond', {
      'session_id': sessionId,
      'choice': choice,
    });
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'approval.respond',
        error,
        fallbackMessage: 'Gateway approval failed',
      );
    }
  }

  Future<void> respondToSudo({
    required String requestId,
    required String password,
  }) {
    return _respondToSensitivePrompt(
      method: 'sudo.respond',
      requestId: requestId,
      valueKey: 'password',
      value: password,
    );
  }

  Future<void> respondToSecret({
    required String requestId,
    required String value,
  }) {
    return _respondToSensitivePrompt(
      method: 'secret.respond',
      requestId: requestId,
      valueKey: 'value',
      value: value,
    );
  }

  Future<Map<String, dynamic>> respondToClarify({
    required String requestId,
    required String answer,
    String? questionId,
    bool lockAnswer = false,
  }) async {
    final hasQuestionId = questionId != null && questionId.trim().isNotEmpty;
    final prePlan = _ws2Plan(
      () => rust_ws.ws2ClarifyPlan(
        requestEmpty: requestId.trim().isEmpty,
        hasQuestionId: requestId.trim().isNotEmpty && hasQuestionId,
        lockAnswer: requestId.trim().isNotEmpty && lockAnswer,
        hasError: false,
        resultIsMap: false,
      ),
      () => requestId.trim().isEmpty
          ? 4
          : lockAnswer && !hasQuestionId
          ? 5
          : (hasQuestionId ? 1 : 0) | (lockAnswer ? 2 : 0),
      6,
    );
    if (prePlan == 4) {
      throw ArgumentError.value(
        requestId,
        'requestId',
        'A Hermes request ID is required',
      );
    }
    final params = <String, dynamic>{'request_id': requestId, 'answer': answer};
    if (prePlan & 1 != 0) {
      params['question_id'] = questionId;
    }
    if (prePlan == 5) {
      throw ArgumentError('questionId is required to lock a clarify answer');
    }
    final method = prePlan & 2 != 0 ? 'clarify.lock' : 'clarify.respond';
    final response = await send(method, params);
    final error = response['error'];
    final rawResult = response['result'];
    final postPlan = _ws2Plan(
      () => rust_ws.ws2ClarifyPlan(
        requestEmpty: false,
        hasQuestionId: hasQuestionId,
        lockAnswer: lockAnswer,
        hasError: error != null,
        resultIsMap: error == null && rawResult is Map,
      ),
      () => error != null
          ? 6
          : (hasQuestionId ? 1 : 0) |
                (lockAnswer ? 2 : 0) |
                (rawResult is Map ? 4 : 0),
      6,
    );
    if (postPlan == 6) {
      throw _gatewayResponseError(
        method,
        error,
        fallbackMessage: 'Gateway clarification failed',
      );
    }
    return postPlan & 4 != 0
        ? Map<String, dynamic>.from(rawResult as Map)
        : const <String, dynamic>{};
  }

  Future<void> _respondToSensitivePrompt({
    required String method,
    required String requestId,
    required String valueKey,
    required String value,
  }) async {
    final preGate = _ws2Plan(
      () => rust_ws.ws2SensitiveGate(
        requestEmpty: requestId.trim().isEmpty,
        hasError: false,
      ),
      () => requestId.trim().isEmpty ? 1 : 0,
      2,
    );
    if (preGate == 1) {
      throw ArgumentError.value(
        requestId,
        'requestId',
        'A Hermes request ID is required',
      );
    }
    final response = await send(method, {
      'request_id': requestId,
      valueKey: value,
    });
    final error = response['error'];
    final postGate = _ws2Plan(
      () => rust_ws.ws2SensitiveGate(
        requestEmpty: false,
        hasError: error != null,
      ),
      () => error != null ? 2 : 0,
      2,
    );
    if (postGate == 2) {
      throw _gatewayResponseError(
        method,
        error,
        fallbackMessage: 'Gateway response failed',
      );
    }
  }

  /// Resume an existing session while preserving retained turn state.
  Future<ResumedGatewaySession> resumeSessionDetails(String sessionId) async {
    final result = await send('session.resume', {
      'session_id': sessionId,
      // Stock Hermes calls its attachment-capable graphical chat surface
      // "desktop". Omission inherits the server's launch surface, often TUI,
      // whose prompt explicitly tells the agent it cannot send attachments.
      'source': 'desktop',
      // Session attachment must not carry the rendered transcript. Android
      // hydrates its visible history through bounded REST requests; returning
      // it here duplicates a potentially multi-megabyte transfer and can make
      // the attach RPC itself exceed the request deadline.
      'omit_messages': true,
      'defer_history': true,
      // The canonical resume model (0.23+ session authority) has no
      // inline_images field and refuses unknown keys; legacy gateways
      // still accept it (#291).
      if (!sessionAuthority) 'inline_images': false,
    });
    final rawPayload = result['result'];
    // HEAD order: error throw, then payload-map check, then the cast.
    // Guard the extraction so neither the conversion nor the cast is
    // evaluated before the error/payload gates below.
    final payload = result['error'] == null && rawPayload is Map
        ? Map<String, dynamic>.from(rawPayload)
        : const <String, dynamic>{};
    final runtimeSessionId = result['error'] == null && rawPayload is Map
        ? payload['session_id'] as String?
        : null;
    final resumeGate = _ws2Plan(
      () => rust_ws.ws2ResumeGate(
        hasError: result['error'] != null,
        payloadIsMap: result['error'] == null && rawPayload is Map,
        runtimePresent:
            result['error'] == null &&
            rawPayload is Map &&
            runtimeSessionId != null,
        runtimeEmpty:
            result['error'] == null &&
            rawPayload is Map &&
            runtimeSessionId != null &&
            runtimeSessionId.isEmpty,
      ),
      () => result['error'] != null
          ? 1
          : rawPayload is! Map
          ? 2
          : runtimeSessionId == null || runtimeSessionId.isEmpty
          ? 3
          : 0,
      3,
    );
    if (resumeGate == 1) {
      throw _gatewayResponseError(
        'session.resume',
        result['error'],
        fallbackMessage: 'Unknown error',
      );
    }
    if (resumeGate == 2) {
      throw StateError('session.resume succeeded without a result payload.');
    }
    // A different stored_session_id is not a different chat: the gateway
    // follows a compressed chat to its lineage tip (tui_gateway
    // methods_session._resume_follow_tip), so resuming the original id
    // legitimately returns the continuation's id.
    if (resumeGate == 3) {
      throw StateError(
        'session.resume succeeded without a session_id — refusing to bind '
        'the caller-supplied id, which may not be the runtime session the '
        'gateway resumed.',
      );
    }
    final rawInflight = payload['inflight'];
    final generation = payload['execution_generation'];
    final replayEpoch = payload['replay_epoch'];
    final lastSequence = payload['last_sequence'];
    final pending = payload['pending'];
    _noteExecutionGeneration(runtimeSessionId, generation);
    return ResumedGatewaySession(
      runtimeSessionId: runtimeSessionId!,
      running: payload['running'] as bool?,
      status: payload['status']?.toString(),
      inflight: rawInflight is Map
          ? Map<String, dynamic>.from(rawInflight)
          : null,
      openRequests: payload['open_requests'] is List
          ? List<dynamic>.from(payload['open_requests'] as List)
          : const [],
      executionGeneration: generation is int ? generation : null,
      replayEpoch: replayEpoch is String ? replayEpoch : null,
      lastSequence: lastSequence is int ? lastSequence : null,
      pending: pending is List
          ? [
              for (final row in pending)
                if (row is Map) Map<String, dynamic>.from(row),
            ]
          : const [],
    );
  }

  /// Backward-compatible runtime-id-only resume helper.
  Future<String> resumeSession(String sessionId) async {
    return (await resumeSessionDetails(sessionId)).runtimeSessionId;
  }

  Future<void> setSessionTitle(String sessionId, String title) async {
    final response = await send('session.title', {
      'session_id': sessionId,
      'title': title,
    });
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'session.title',
        error,
        fallbackMessage: 'Could not rename session',
      );
    }
  }

  Future<Map<String, dynamic>> branchSession(
    String sessionId, {
    required String name,
  }) async {
    final response = await send('session.branch', {
      'session_id': sessionId,
      'name': name,
    });
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'session.branch',
        error,
        fallbackMessage: 'Could not branch session',
      );
    }
    final result = response['result'];
    if (result is Map<String, dynamic>) return result;
    throw JsonRpcError('session.branch', 'Gateway returned no branch');
  }

  /// Submit a message to the active session with streaming.
  /// Returns the final response and streams events via callback.
  Future<String> sendMessageStreaming(
    String message, {
    required String sessionId,
    StreamCallback? onEvent,
  }) async {
    await submitPrompt(
      message,
      sessionId: sessionId,
      onEvent: onEvent ?? (_) {},
    );
    return sessionId;
  }

  /// Submit a message to the active session (non-streaming, backward-compatible).
  Future<String> sendMessage(String message) async {
    throw UnsupportedError(
      'Use sendMessageStreaming with a gateway session ID instead.',
    );
  }

  /// Uploads one file or image to a remote Desktop gateway and returns the
  /// canonical `@file:` reference that must be included in the following turn.
  ///
  /// The wire params are exactly the stock gateway's `FileAttachParams`
  /// (`extra="forbid"`: session_id/profile/path/data_url/name). An earlier
  /// revision also sent `source_channel`/`source_profile`; those exist only
  /// in the repo's fixture gateway and stock Hermes rejects them with
  /// "invalid params for file.attach: source_channel: Extra inputs are not
  /// permitted", so they must never go on the wire.
  Future<RemoteFileAttachment> attachFile({
    required String sessionId,
    required String name,
    required String dataUrl,
    String path = '',
  }) async {
    final params = <String, dynamic>{
      'session_id': sessionId,
      'name': name,
      'path': path,
      'data_url': dataUrl,
    };
    final response = await send('file.attach', params);
    final error = response['error'];
    final result = response['result'];
    final refText = result is Map<String, dynamic>
        ? result['ref_text']?.toString() ?? ''
        : '';
    final atlasIntake = result is Map<String, dynamic>
        ? result['atlas_intake']
        : null;
    final attachGate = _ws2Plan(
      () => rust_ws.ws2AttachGate(
        hasError: error != null,
        resultOk:
            error == null &&
            result is Map<String, dynamic> &&
            result['attached'] == true,
        refEmpty:
            error == null &&
            result is Map<String, dynamic> &&
            result['attached'] == true &&
            refText.isEmpty,
        atlasIsMap:
            error == null &&
            result is Map<String, dynamic> &&
            result['attached'] == true &&
            refText.isNotEmpty &&
            atlasIntake is Map<String, dynamic>,
      ),
      () => error != null
          ? 1
          : result is! Map<String, dynamic> || result['attached'] != true
          ? 2
          : refText.isEmpty
          ? 3
          : atlasIntake is Map<String, dynamic>
          ? 4
          : 0,
      4,
    );
    if (attachGate == 1) {
      throw _gatewayResponseError(
        'file.attach',
        error,
        fallbackMessage: 'Unknown error',
      );
    }
    if (attachGate == 2) {
      throw JsonRpcError('file.attach', 'Gateway did not attach the file');
    }
    if (attachGate == 3) {
      throw JsonRpcError('file.attach', 'Gateway returned no file reference');
    }
    final resultMap = result as Map<String, dynamic>;
    return RemoteFileAttachment(
      name: resultMap['name']?.toString() ?? name,
      path: resultMap['path']?.toString() ?? path,
      refText: refText,
      uploaded: resultMap['uploaded'] == true,
      atlasIntakeAccepted: attachGate & 4 != 0
          ? (atlasIntake as Map<String, dynamic>)['accepted'] == true
          : null,
      atlasIntakeStatus: attachGate & 4 != 0
          ? (atlasIntake as Map<String, dynamic>)['status']?.toString()
          : null,
      atlasRelativePath: attachGate & 4 != 0
          ? (atlasIntake as Map<String, dynamic>)['relative_path']?.toString()
          : null,
    );
  }

  /// Create a new chat session using the stock Hermes `session.create`
  /// contract.
  ///
  /// The gateway owns the new runtime session id. [workingDirectory] is sent
  /// as `cwd` so Hermes can associate the session with the matching Project.
  Future<CreatedGatewaySession> createSession({
    String? model,
    String? workingDirectory,
  }) async {
    // CanonicalCreateParams.source only accepts cli/tui/gui/acp/tool/oneshot;
    // 'desktop' is the legacy surface hint and is refused on the authority
    // route (#291). 'gui' is the canonical graphical-chat surface.
    final params = <String, dynamic>{
      'source': sessionAuthority ? 'gui' : 'desktop',
    };
    final cwd = workingDirectory?.trim();
    // Pre-send mask: hasError true forces the throw bit; only the
    // model/cwd include bits are read before the RPC.
    final preMask = _ws2Plan(
      () => rust_ws.ws2CreateMask(
        hasModel: model != null,
        cwdOk: cwd != null && cwd.isNotEmpty,
        hasError: true,
        payloadIsMap: false,
        idsOk: false,
        countIsIntZero: false,
        messagesIsList: false,
        messagesEmpty: false,
      ),
      () =>
          (model != null ? 1 : 0) | (cwd != null && cwd.isNotEmpty ? 2 : 0) | 8,
      15,
    );
    if (preMask & 1 != 0) params['model'] = model;
    if (preMask & 2 != 0) params['cwd'] = cwd;
    final result = await send('session.create', params);
    final payload = result['result'];
    final runtimeSessionId = payload is Map
        ? payload['session_id']?.toString().trim() ?? ''
        : '';
    final storedSessionId = payload is Map
        ? payload['stored_session_id']?.toString().trim() ?? ''
        : '';
    final createMask = _ws2Plan(
      () => rust_ws.ws2CreateMask(
        hasModel: model != null,
        cwdOk: cwd != null && cwd.isNotEmpty,
        hasError: result['error'] != null,
        payloadIsMap: result['error'] == null && payload is Map,
        idsOk:
            result['error'] == null &&
            payload is Map &&
            runtimeSessionId.isNotEmpty &&
            storedSessionId.isNotEmpty,
        countIsIntZero:
            result['error'] == null &&
            payload is Map &&
            runtimeSessionId.isNotEmpty &&
            storedSessionId.isNotEmpty &&
            payload['message_count'] is int &&
            payload['message_count'] == 0,
        messagesIsList:
            result['error'] == null &&
            payload is Map &&
            runtimeSessionId.isNotEmpty &&
            storedSessionId.isNotEmpty &&
            payload['messages'] is List,
        messagesEmpty:
            result['error'] == null &&
            payload is Map &&
            runtimeSessionId.isNotEmpty &&
            storedSessionId.isNotEmpty &&
            payload['messages'] is List &&
            (payload['messages'] as List).isEmpty,
      ),
      () =>
          (model != null ? 1 : 0) |
          (cwd != null && cwd.isNotEmpty ? 2 : 0) |
          (payload is Map &&
                  payload['message_count'] is int &&
                  payload['message_count'] == 0 &&
                  payload['messages'] is List &&
                  (payload['messages'] as List).isEmpty
              ? 4
              : 0) |
          (result['error'] != null ||
                  payload is! Map ||
                  runtimeSessionId.isEmpty ||
                  storedSessionId.isEmpty
              ? 8
              : 0),
      15,
    );
    if (createMask & 8 != 0) {
      if (result['error'] != null) {
        throw _gatewayResponseError(
          'session.create',
          result['error'],
          fallbackMessage: 'Unknown error',
        );
      }
      if (payload is! Map) {
        throw JsonRpcError('session.create', 'Gateway returned no session');
      }
      throw JsonRpcError(
        'session.create',
        'Gateway returned incomplete session identities',
      );
    }
    // A canonical create attaches with the resume snapshot's fields.
    _noteExecutionGeneration(
      runtimeSessionId,
      (payload as Map)['execution_generation'],
    );
    return CreatedGatewaySession(
      runtimeSessionId: runtimeSessionId,
      storedSessionId: storedSessionId,
      // Only explicit, well-typed creation evidence proves an empty baseline.
      // Older gateways may omit these fields; that remains unknown history.
      hasEmptyHistory: createMask & 4 != 0,
    );
  }

  /// Applies a model only to one live gateway session.  Hermes interprets the
  /// `--session` flag as a persistent per-session override; it must never be
  /// replaced with a profile-wide config write from the mobile client.
  Future<void> setSessionModel({
    required String sessionId,
    required String provider,
    required String model,
  }) async {
    final result = await send('config.set', {
      'session_id': sessionId,
      'key': 'model',
      'value': buildSessionModelValue(provider: provider, model: model),
    });
    final payload = result['result'];
    final confirmGate = _ws2Plan(
      () => rust_ws.ws2ModelConfirm(
        hasError: result['error'] != null,
        payloadIsMap: result['error'] == null && payload is Map,
        confirmRequired:
            result['error'] == null &&
            payload is Map &&
            payload['confirm_required'] == true,
      ),
      () => result['error'] != null
          ? 1
          : payload is Map && payload['confirm_required'] == true
          ? 2
          : 0,
      2,
    );
    if (confirmGate == 1) {
      throw _gatewayResponseError(
        'config.set',
        result['error'],
        fallbackMessage: 'Model switch failed',
      );
    }
    if (confirmGate == 2) {
      throw JsonRpcError(
        'config.set',
        (payload as Map)['confirm_message']?.toString() ??
            'This model needs confirmation before it can be selected.',
      );
    }
  }

  /// Returns the effective reasoning effort for one live gateway session.
  Future<String> getSessionReasoning(String sessionId) async {
    final response = await send('config.get', {
      'session_id': sessionId,
      'key': 'reasoning',
    });
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'config.get',
        error,
        fallbackMessage: 'Could not read reasoning effort',
      );
    }
    final result = response['result'];
    if (result is! Map) {
      throw JsonRpcError('config.get', 'Gateway returned no reasoning effort');
    }
    return normalizeReasoningEffort(result['value']);
  }

  /// Applies reasoning effort only to one live gateway session.
  Future<void> setSessionReasoning({
    required String sessionId,
    required String effort,
  }) async {
    final normalized = effort.trim().toLowerCase();
    if (!validReasoningEfforts.contains(normalized)) {
      throw ArgumentError.value(
        effort,
        'effort',
        'Unsupported reasoning effort',
      );
    }
    final response = await send('config.set', {
      'session_id': sessionId,
      'key': 'reasoning',
      'value': normalized,
    });
    final error = response['error'];
    if (error != null) {
      throw _gatewayResponseError(
        'config.set',
        error,
        fallbackMessage: 'Reasoning effort switch failed',
      );
    }
  }

  static const validReasoningEfforts = <String>{
    'none',
    'minimal',
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
    'ultra',
  };

  static String normalizeReasoningEffort(Object? value) {
    final normalized = value?.toString().trim().toLowerCase() ?? '';
    final pick = _wsCode(
      () => rust_ws.wsReasoningPick(
        code: validReasoningEfforts.toList().indexOf(normalized),
      ),
      () => validReasoningEfforts.toList().indexOf(normalized),
    );
    return pick >= 0 ? validReasoningEfforts.toList()[pick] : 'medium';
  }

  /// Builds the gateway `/model` value used for one live session.
  ///
  /// A bare `custom` provider represents the endpoint already stored in the
  /// profile's `model.base_url`; it is not a resolvable named provider before
  /// the deferred agent build finishes. Omitting the redundant provider flag
  /// lets Hermes resolve that endpoint from the active profile immediately.
  static String buildSessionModelValue({
    required String provider,
    required String model,
  }) {
    final normalizedProvider = provider.trim();
    final modelValue = model.trim();
    if (_wsCode(
          () => rust_ws.wsModelValueShape(
            providerEmpty: normalizedProvider.isEmpty,
            providerIsCustom: normalizedProvider == 'custom',
          ),
          () => normalizedProvider.isEmpty || normalizedProvider == 'custom'
              ? 0
              : 1,
        ) ==
        0) {
      return '$modelValue --session';
    }
    return '$modelValue --provider $normalizedProvider --session';
  }

  bool get isConnected => _connected;

  /// Close the connection.
  void close() {
    if (!_wsBool(
      () => rust_ws.wsCloseGate(
        connected: _connected,
        hasChannel: _channel != null,
      ),
      () => _connected || _channel != null,
    )) {
      return;
    }
    final generation = _connectionGeneration;
    final channel = _channel;
    _handleClosedConnection(generation);
    channel?.sink.close();
  }
}

class _Pending {
  final String method;
  final Completer<Map<String, dynamic>> completer;
  final Timer? timer;

  /// The session the request named, for a refusal that carries its fences.
  final String? sessionId;
  _Pending(this.method, this.completer, this.timer, {this.sessionId});
}

class _ConnectionClosedListener {
  final int generation;
  final void Function() callback;

  const _ConnectionClosedListener(this.generation, this.callback);
}
