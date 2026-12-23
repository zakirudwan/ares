import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;

import '../l10n/service_strings.dart';
import 'allowed_private_hosts.dart' show allowedPrivateHosts;
import 'connection_manager.dart';
import 'connection_mutation_barrier.dart';
import 'hermes_sign_in.dart' show NoGatewayRedirects;
import 'public_host_guard.dart'
    show isAllowedPrivateHost, isPrivateHost, pinnedPublicConnectionFactory;
import '../../src/rust/api/client_direct_voice.dart' as rust_cdv;

final class _CdvPlanError extends StateError {
  _CdvPlanError(super.message);
}

/// Rust-only plan: native failure or decline/out-of-range throws loud.
int _cdvPlan(Object Function() call, int max) {
  final int code;
  try {
    final v = call();
    code = v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    throw _CdvPlanError('client_direct_voice.dart plan failed: $e');
  }
  if (code < 0 || code > max) {
    throw _CdvPlanError(
      'client_direct_voice.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Process-wide, scope-keyed stores. A store is bound to one saved
/// connection exactly as it was when the store was made (host, ports,
/// prefixes, credentials, headers, certificate): its credentials are dropped
/// by [VoiceClientConfigStore.clear] on background, and the whole store is
/// closed when that connection is edited or deleted (through
/// [ConnectionMutationBarrier]) or on sign-out ([closeAll]). A store a caller
/// still holds after that serves nothing, so no provider key can come from
/// the old host; [storeFor] then makes a new one for the new connection.
class VoiceClientRuntime {
  VoiceClientRuntime._();

  static final Map<String, _VoiceStoreEntry> _stores = {};
  static bool _observing = false;

  static VoiceClientConfigStore storeFor(
    SavedConnection connection, {
    required String connectionId,
    String? profile,
  }) {
    _observe();
    final key = '$connectionId::${profile ?? ''}';
    final identity = _connectionIdentity(connection);
    final existing = _stores[key];
    final identityEq = existing != null && existing.identity == identity;
    final int reusePlan;
    try {
      reusePlan = _cdvPlan(
        () => rust_cdv.cdvStoreReuse(
          hasExisting: existing != null,
          identityEq: identityEq,
          current: identityEq && existing.current,
        ),
        2,
      );
    } catch (_) {
      // Plain fence: an unprovable store never retains credentials.
      if (existing != null) {
        _stores.remove(key);
        existing.close();
      }
      rethrow;
    }
    if (reusePlan == 1) return existing!.store;
    if (reusePlan == 2) {
      _stores.remove(key);
      existing!.close();
    }
    // Dedicated client: a chat closing its own dashboard must not invalidate
    // the cached credentials resolver.
    final dashboard = DashboardClient.fromConnection(connection);
    final epoch = ConnectionMutationBarrier.capture(connectionId);
    late final _VoiceStoreEntry entry;
    final store = VoiceClientConfigStore(
      fetchConfig: () async {
        // Never while the connection is being edited, nor after: the old
        // host must not be asked for keys again.
        if (!entry.current) return null;
        final response = await dashboard.apiRequest(
          'GET',
          'audio/voice-config',
          queryParameters: profile == null ? null : {'profile': profile},
        );
        final current = entry.current;
        if (_cdvPlan(
              () => rust_cdv.cdvFetchPost(
                current: current,
                statusOk: current && response.statusCode == 200,
              ),
              1,
            ) ==
            0) {
          return null;
        }
        return jsonDecode(response.body);
      },
    );
    entry = _VoiceStoreEntry(
      connectionId: connectionId,
      epoch: epoch,
      identity: identity,
      store: store,
      dashboard: dashboard,
    );
    _stores[key] = entry;
    return store;
  }

  static void _observe() {
    if (_observing) return;
    _observing = true;
    ConnectionMutationBarrier.addListener(_onConnectionMutation);
  }

  /// An edit or deletion of a saved connection begins here, before anything
  /// is committed: close every store bound to it.
  static void _onConnectionMutation() {
    // Plain fence: a plan failure must not retain stale credentials;
    // close every store whose currency cannot be proven, then rethrow.
    Object? firstError;
    for (final key in _stores.keys.toList()) {
      final entry = _stores[key]!;
      bool current;
      try {
        current = entry.current;
      } catch (e) {
        firstError ??= e;
        current = false;
      }
      if (!current) {
        _stores.remove(key);
        try {
          entry.close();
        } catch (e) {
          firstError ??= e;
        }
      }
    }
    if (firstError != null) throw firstError;
  }

  /// Sign-out: drops every store and the credentials it holds.
  static void closeAll() {
    final entries = _stores.values.toList();
    _stores.clear();
    Object? firstError;
    for (final entry in entries) {
      try {
        entry.close();
      } catch (e) {
        firstError ??= e;
      }
    }
    if (firstError != null) throw firstError;
  }
}

class _VoiceStoreEntry {
  _VoiceStoreEntry({
    required this.connectionId,
    required this.epoch,
    required this.identity,
    required this.store,
    required this.dashboard,
  });

  final String connectionId;
  final Object? epoch;
  final int identity;
  final VoiceClientConfigStore store;
  final DashboardClient dashboard;
  bool _closed = false;

  /// Still the connection the store was made for, with no edit in progress.
  bool get current =>
      _cdvPlan(
        () => rust_cdv.cdvEntryCurrent(
          closed: _closed,
          barrierCurrent:
              !_closed &&
              ConnectionMutationBarrier.isCurrent(connectionId, epoch),
        ),
        1,
      ) ==
      1;

  void close() {
    if (_closed) return;
    try {
      if (_cdvPlan(() => rust_cdv.cdvCloseGate(alreadyClosed: _closed), 1) ==
          0) {
        return;
      }
    } finally {
      // Plain fence: credentials are always dropped.
      _closed = true;
      try {
        store.dispose();
      } finally {
        dashboard.close();
      }
    }
  }
}

/// Everything about a saved connection that decides which host is asked and
/// with which credentials. In memory only.
int _connectionIdentity(SavedConnection c) {
  final headers = c.customHeaders.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  return Object.hashAll([
    c.host,
    c.port,
    c.useHttps,
    c.gatewayPrefix,
    c.dashboardPrefix,
    c.dashboardProxied,
    c.desktopGatewayUrl,
    c.dashboardPortOverride,
    c.dashboardUsername,
    c.dashboardPassword,
    c.gatewayProfile,
    c.singleLogin,
    c.signInMethod,
    c.apiKey,
    c.deploymentToken,
    c.clientCertificate,
    for (final header in headers) ...[header.key, header.value],
  ]);
}

/// Client-direct voice: the gateway resolves the active profile's provider
/// credentials through the same chain its relay endpoints use, and the client
/// calls those provider HTTP APIs itself. Keys live in this object's memory
/// only: never preferences, secure storage, logs, crash reports or wire
/// responses back to the gateway. `{"mode":"relay"}` (unknown provider,
/// server-host-only engine, resolution error, older backend) keeps callers on
/// the existing `/api/audio/*` relay path.
@immutable
class DirectSttConfig {
  const DirectSttConfig({
    required this.wire,
    required this.provider,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required this.language,
    required this.timeoutSeconds,
    required this.hallucinationPhrases,
    required this.repeatPattern,
  });

  final String wire;
  final String provider;
  final String baseUrl;
  final String apiKey;
  final String? model;
  final String? language;
  final double timeoutSeconds;
  final List<String> hallucinationPhrases;
  final String? repeatPattern;

  @override
  String toString() => 'DirectSttConfig($wire, $provider)'; // never the key
}

@immutable
class DirectTtsConfig {
  const DirectTtsConfig({
    required this.wire,
    required this.provider,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required this.voice,
    required this.speed,
    required this.extraBody,
  });

  final String wire;
  final String provider;
  final String baseUrl;
  final String apiKey;
  final String? model;
  final String? voice;
  final double? speed;
  final Map<String, dynamic> extraBody;

  @override
  String toString() => 'DirectTtsConfig($wire, $provider)'; // never the key
}

@immutable
class VoiceClientConfig {
  const VoiceClientConfig({
    required this.stt,
    required this.tts,
    this.sttStreaming = false,
  });

  final DirectSttConfig? stt;
  final DirectTtsConfig? tts;

  /// True when the gateway reports `stt.streaming: true` in
  /// `GET /api/audio/voice-config` (`speech/voice/client_config.py:256`),
  /// indicating `/api/audio/transcribe-stream` has a live STT provider.
  final bool sttStreaming;

  bool get sttIsDirect => stt != null;
  bool get ttsIsDirect => tts != null;
}

/// Provider rejection: callers surface a short, key-free message. A rejected
/// direct request is NOT retried through the relay — that would repeat the
/// same failure through a slower path and hide the real error.
class ClientDirectVoiceException implements Exception {
  const ClientDirectVoiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Direct-voice base URLs carry a provider API key: https only, except
/// exact loopback for a local provider. LAN/private http is refused
/// (plaintext key + client-side SSRF); such providers must relay.
bool secureDirectVoiceBaseUrl(
  String base, {
  Set<String> allowedPrivateHosts = const {},
}) {
  if (base.isEmpty ||
      base.length > 4096 ||
      RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(base)) {
    return false;
  }
  final uri = Uri.tryParse(base);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return false;
  }
  const loopback = {'localhost', '127.0.0.1', '::1'};
  final host = uri.host.toLowerCase();
  if (loopback.contains(host)) {
    // Loopback port/path free, as upstream local providers vary.
    return uri.scheme == 'https' || uri.scheme == 'http';
  }
  // Private/LAN https only for an exact host the user opted in
  // (allowed_private pattern, default empty); never server-granted.
  return uri.scheme == 'https' &&
      (!isPrivateHost(uri.host) ||
          isAllowedPrivateHost(allowedPrivateHosts, host));
}

String _trim(Object? value) => value?.toString().trim() ?? '';

double? _positiveSeconds(Object? value) {
  final number = value is num ? value : double.tryParse(_trim(value));
  return _cdvPlan(
            () => rust_cdv.cdvPositiveSeconds(
              hasNumber: number != null,
              positive: number != null && number > 0,
            ),
            1,
          ) ==
          1
      ? number!.toDouble()
      : null;
}

DirectSttConfig? _parseStt(
  Object? raw, {
  Set<String> allowedPrivateHosts = const {},
}) {
  final map = raw is Map ? raw : null;
  final modeDirect = map != null && map['mode'] == 'direct';
  final wire = modeDirect ? _trim(map['wire']) : '';
  final wireKnown =
      modeDirect &&
      const {'openai-multipart', 'xai-stt', 'elevenlabs-stt'}.contains(wire);
  final key = wireKnown ? _trim(map['api_key']) : '';
  final base = wireKnown ? _trim(map['base_url']) : '';
  if (_cdvPlan(
        () => rust_cdv.cdvParseSttGate(
          isMap: map != null,
          modeDirect: modeDirect,
          wireKnown: wireKnown,
          keyEmpty: wireKnown && key.isEmpty,
          baseEmpty:
              wireKnown &&
              (base.isEmpty ||
                  !secureDirectVoiceBaseUrl(
                    base,
                    allowedPrivateHosts: allowedPrivateHosts,
                  )),
        ),
        1,
      ) ==
      0) {
    return null;
  }
  final rawMap = map!;
  final filter = rawMap['hallucination_filter'];
  final phrases = <String>[];
  String? repeat;
  final filterMap = filter is Map ? filter : null;
  final filterValues = filterMap?['phrases'];
  final filterMask = _cdvPlan(
    () => rust_cdv.cdvFilterMask(
      filterIsMap: filterMap != null,
      valuesIsList: filterMap != null && filterValues is List,
      repeatNonempty:
          filterMap != null && _trim(filterMap['repeat_regex']).isNotEmpty,
    ),
    3,
  );
  if (filterMap != null) {
    if (filterMask & 1 != 0) {
      for (final value in filterValues as List) {
        final phrase = _trim(value).toLowerCase();
        if (phrase.isNotEmpty) phrases.add(phrase);
      }
    }
    repeat = filterMask & 2 == 0 ? null : _trim(filterMap['repeat_regex']);
  }
  return DirectSttConfig(
    wire: wire,
    provider: _trim(rawMap['provider']),
    baseUrl: base.replaceFirst(RegExp(r'/+$'), ''),
    apiKey: key,
    model: _trim(rawMap['model']).isEmpty ? null : _trim(rawMap['model']),
    language: _trim(rawMap['language']).isEmpty
        ? null
        : _trim(rawMap['language']),
    timeoutSeconds: _positiveSeconds(rawMap['timeout_s']) ?? 60,
    hallucinationPhrases: List.unmodifiable(phrases),
    repeatPattern: repeat,
  );
}

DirectTtsConfig? _parseTts(
  Object? raw, {
  Set<String> allowedPrivateHosts = const {},
}) {
  final map = raw is Map ? raw : null;
  final modeDirect = map != null && map['mode'] == 'direct';
  final wire = modeDirect ? _trim(map['wire']) : '';
  final wireKnown =
      modeDirect && const {'openai-speech', 'elevenlabs-tts'}.contains(wire);
  final key = wireKnown ? _trim(map['api_key']) : '';
  final base = wireKnown ? _trim(map['base_url']) : '';
  if (_cdvPlan(
        () => rust_cdv.cdvParseTtsGate(
          isMap: map != null,
          modeDirect: modeDirect,
          wireKnown: wireKnown,
          keyEmpty: wireKnown && key.isEmpty,
          baseEmpty:
              wireKnown &&
              (base.isEmpty ||
                  !secureDirectVoiceBaseUrl(
                    base,
                    allowedPrivateHosts: allowedPrivateHosts,
                  )),
        ),
        1,
      ) ==
      0) {
    return null;
  }
  final rawMap = map!;
  final speed = _positiveSeconds(rawMap['speed']);
  final extra = rawMap['extra_body'];
  return DirectTtsConfig(
    wire: wire,
    provider: _trim(rawMap['provider']),
    baseUrl: base.replaceFirst(RegExp(r'/+$'), ''),
    apiKey: key,
    model: _trim(rawMap['model']).isEmpty ? null : _trim(rawMap['model']),
    voice: _trim(rawMap['voice']).isEmpty ? null : _trim(rawMap['voice']),
    speed: speed,
    extraBody: extra is Map
        ? Map<String, dynamic>.from(extra)
        : <String, dynamic>{},
  );
}

/// Parses a `GET /api/audio/voice-config` response. A malformed or absent
/// direction is a relay verdict, never a reason to surface provider details.
VoiceClientConfig? parseVoiceClientConfig(
  Object? body, {
  Set<String> allowedPrivateHosts = const {},
}) {
  final map = body is Map ? body : null;
  if (_cdvPlan(
        () => rust_cdv.cdvParseConfigGate(
          isMap: map != null,
          okTrue: map != null && map['ok'] == true,
        ),
        1,
      ) ==
      0) {
    return null;
  }
  return VoiceClientConfig(
    stt: _parseStt(map!['stt'], allowedPrivateHosts: allowedPrivateHosts),
    tts: _parseTts(map['tts'], allowedPrivateHosts: allowedPrivateHosts),
    sttStreaming: map['stt'] is Map && (map['stt'] as Map)['streaming'] == true,
  );
}

/// In-memory, scope-keyed config cache. Dropped on sign-out/profile mutation,
/// connection switch and app background; it has no disk backing whatsoever.
http.Client _pinnedDirectVoiceClient() {
  final inner = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = (uri, proxyHost, proxyPort) =>
        pinnedPublicConnectionFactory(
          uri,
          proxyHost,
          proxyPort,
          allowLoopback: true,
          // Read at connect time so a Settings change applies live.
          allowedPrivateHosts: allowedPrivateHosts.value,
        );
  return IOClient(inner);
}

class VoiceClientConfigStore {
  VoiceClientConfigStore({
    required this.fetchConfig,
    this.ttl = const Duration(seconds: 60),
    http.Client? httpClient,
  }) : _http = NoGatewayRedirects(httpClient ?? _pinnedDirectVoiceClient()) {
    // A plain observer, not an AppLifecycleListener: the listener asserts a
    // strict state order (resumed > inactive > hidden > paused) that some
    // platforms and the app's own tests skip, and one live listener makes
    // every such jump throw. Hidden, paused and detached all clear the cache.
    _lifetime = _VoiceConfigLifecycle(_onLifecycle);
    WidgetsBinding.instance.addObserver(_lifetime);
    ConnectionMutationBarrier.addListener(_onAccountMutation);
    // Opt-in changes re-parse the config: a LAN provider rejected before
    // the user opted its host in must not stay relay-only from cache.
    allowedPrivateHosts.addListener(_onAccountMutation);
  }

  /// Fetches the profile-scoped config JSON, or null on an older/unreachable
  /// backend. Injected so tests use a fake gateway.
  final Future<Object?> Function() fetchConfig;
  final Duration ttl;
  final http.Client _http;
  late final _VoiceConfigLifecycle _lifetime;

  String? _scopeKey;
  VoiceClientConfig? _cached;
  DateTime? _cachedAt;
  Future<VoiceClientConfig?>? _inFlight;
  bool _disposed = false;

  void _onLifecycle(AppLifecycleState state) {
    try {
      if (_cdvPlan(
            () => rust_cdv.cdvLifecycleClear(
              paused: state == AppLifecycleState.paused,
              hidden: state == AppLifecycleState.hidden,
              detached: state == AppLifecycleState.detached,
            ),
            1,
          ) ==
          1) {
        clear();
      }
    } on _CdvPlanError {
      // Plain fence: backgrounding always drops credentials.
      if (state != AppLifecycleState.resumed) clear();
      rethrow;
    }
  }

  void _onAccountMutation() => clear();

  /// Discards every held credential. Safe to call from any sign-out, profile
  /// change, connection switch or backgrounding path.
  void clear() {
    _scopeKey = null;
    _cached = null;
    _cachedAt = null;
    _inFlight = null;
  }

  /// The scope's config, or null to relay. A backend's answer is kept for
  /// [ttl] whichever way it went: a backend that relays (an older one, or no
  /// client-callable provider) is not asked again before every spoken reply.
  /// A failed fetch is not an answer and is retried on the next call.
  Future<VoiceClientConfig?> configFor(String scopeKey) async {
    final disposed = _disposed;
    final now = disposed ? null : DateTime.now();
    final scopeEq = !disposed && _scopeKey == scopeKey;
    final hasCachedAt = scopeEq && _cachedAt != null;
    final fresh = hasCachedAt && now!.difference(_cachedAt!).compareTo(ttl) < 0;
    final pending = !disposed && !fresh ? _inFlight : null;
    final gate = _cdvPlan(
      () => rust_cdv.cdvConfigForGate(
        disposed: disposed,
        scopeEq: scopeEq,
        hasCachedAt: hasCachedAt,
        fresh: fresh,
        hasPending: pending != null && scopeEq,
      ),
      3,
    );
    if (gate == 0) return null;
    if (gate == 1) return _cached;
    if (gate == 2) return pending;

    // Plain fence: a new scope never inherits the old scope's cache.
    if (_scopeKey != scopeKey) {
      _cached = null;
      _cachedAt = null;
    }
    _scopeKey = scopeKey;
    final flight = _load(scopeKey);
    _inFlight = flight;
    try {
      return await flight;
    } finally {
      if (identical(_inFlight, flight)) _inFlight = null;
    }
  }

  Future<VoiceClientConfig?> _load(String scopeKey) async {
    try {
      final config = parseVoiceClientConfig(
        await fetchConfig(),
        allowedPrivateHosts: allowedPrivateHosts.value,
      );
      final disposed = _disposed;
      if (_cdvPlan(
            () => rust_cdv.cdvLoadPost(
              disposed: disposed,
              scopeEq: !disposed && _scopeKey == scopeKey,
            ),
            1,
          ) ==
          0) {
        return null;
      }
      _cached = config;
      _cachedAt = DateTime.now();
      return config;
    } on _CdvPlanError {
      rethrow;
    } catch (_) {
      // Older backend / transient gateway failure → the caller relays.
      return null;
    }
  }

  /// Uploads one recording to the configured provider. Returns the transcript,
  /// or null when this direction is not client-callable so callers relay.
  Future<String?> transcribe(
    String path, {
    required String fileName,
    required String mimeType,
    VoiceClientConfig? config,
    String scopeKey = 'local',
  }) async {
    final stt = config?.stt ?? (await configFor(scopeKey))?.stt;
    if (stt == null) return null;
    if (!secureDirectVoiceBaseUrl(
      stt.baseUrl,
      allowedPrivateHosts: allowedPrivateHosts.value,
    )) {
      throw const ClientDirectVoiceException(
        'Direct voice provider URL is not secure.',
      );
    }
    final wireXai = stt.wire == 'xai-stt';
    final wireCode = _cdvPlan(
      () => rust_cdv.cdvSttWire(
        wireXai: wireXai,
        wireEleven: !wireXai && stt.wire == 'elevenlabs-stt',
      ),
      2,
    );
    final uri = wireCode == 1
        ? Uri.parse('${stt.baseUrl}/stt')
        : wireCode == 2
        ? Uri.parse('${stt.baseUrl}/speech-to-text')
        : Uri.parse('${stt.baseUrl}/audio/transcriptions');
    final request = http.MultipartRequest('POST', uri);
    if (wireCode == 2) {
      request.headers['xi-api-key'] = stt.apiKey;
    } else {
      request.headers['Authorization'] = 'Bearer ${stt.apiKey}';
    }
    request.files.add(
      await http.MultipartFile.fromPath('file', path, filename: fileName),
    );
    // The fields branch's else is elevenlabs-style even for an unknown
    // wire, unlike the URI/header else above; keep both mappings exact.
    final fieldsWireCode = stt.wire == 'openai-multipart'
        ? 0
        : (stt.wire == 'xai-stt' ? 1 : 2);
    final fieldsMask = _cdvPlan(
      () => rust_cdv.cdvSttFields(
        wireCode: fieldsWireCode,
        hasModel: stt.model != null,
        hasLanguage: stt.language != null,
      ),
      7,
    );
    if (fieldsWireCode == 0) {
      if (fieldsMask & 1 != 0) request.fields['model'] = stt.model!;
      request.fields['response_format'] = 'text';
      if (fieldsMask & 2 != 0) request.fields['language'] = stt.language!;
    } else if (fieldsWireCode == 1) {
      if (fieldsMask & 1 != 0) request.fields['model'] = stt.model!;
      if (fieldsMask & 2 != 0) {
        request.fields['language'] = stt.language!;
        if (fieldsMask & 4 != 0) request.fields['format'] = 'true';
      }
    } else {
      if (fieldsMask & 1 != 0) request.fields['model_id'] = stt.model!;
      if (fieldsMask & 2 != 0) {
        request.fields['language_code'] = stt.language!;
      }
    }

    http.StreamedResponse response;
    try {
      response = await _http
          .send(request)
          .timeout(Duration(milliseconds: (stt.timeoutSeconds * 1000).round()));
    } on TimeoutException {
      throw ClientDirectVoiceException(
        serviceStrings.voice_direct_stt_timeout(
          '${stt.timeoutSeconds}',
          stt.provider,
        ),
      );
    }
    final body = await http.Response.fromStream(response);
    if (_cdvPlan(() => rust_cdv.cdvHttpOk(statusCode: body.statusCode), 1) ==
        0) {
      throw ClientDirectVoiceException(
        serviceStrings.voice_direct_stt_error(
          stt.provider,
          '${body.statusCode}',
        ),
      );
    }
    final transcript = transcriptFromProviderBody(stt.wire, body.body);
    return isSilenceHallucination(transcript, stt) ? '' : transcript;
  }

  /// Synthesizes one reply segment to MP3 bytes. Returns null when this
  /// direction is not client-callable so callers use the relay/TTS fallback.
  Future<Uint8List?> synthesize(
    String text, {
    VoiceClientConfig? config,
    String scopeKey = 'local',
  }) async {
    final ttsOrNull = config?.tts ?? (await configFor(scopeKey))?.tts;
    if (ttsOrNull != null &&
        text.trim().isNotEmpty &&
        !secureDirectVoiceBaseUrl(
          ttsOrNull.baseUrl,
          allowedPrivateHosts: allowedPrivateHosts.value,
        )) {
      throw const ClientDirectVoiceException(
        'Direct voice provider URL is not secure.',
      );
    }
    if (_cdvPlan(
          () => rust_cdv.cdvSynthesizeGate(
            hasTts: ttsOrNull != null,
            textEmpty: ttsOrNull != null && text.trim().isEmpty,
          ),
          1,
        ) ==
        0) {
      return null;
    }
    final tts = ttsOrNull!;
    final isOpenAi = tts.wire == 'openai-speech';
    final uri = isOpenAi
        ? Uri.parse('${tts.baseUrl}/audio/speech')
        : Uri.parse(
            '${tts.baseUrl}/text-to-speech/${Uri.encodeComponent(tts.voice ?? '')}',
          );
    final hasSpeed = isOpenAi && tts.speed != null;
    final payloadMask = _cdvPlan(
      () => rust_cdv.cdvTtsPayloadMask(
        isOpenai: isOpenAi,
        hasSpeed: hasSpeed,
        speedNeOne: hasSpeed && tts.speed != 1,
      ),
      7,
    );
    final payload = <String, dynamic>{
      if (payloadMask & 1 != 0) ...tts.extraBody,
      if (payloadMask & 1 != 0) 'model': tts.model,
      if (payloadMask & 1 != 0) 'voice': tts.voice,
      if (payloadMask & 1 != 0) 'input': text.trim(),
      if (payloadMask & 2 != 0) 'text': text.trim(),
      if (payloadMask & 1 != 0) 'response_format': 'mp3',
      if (payloadMask & 2 != 0) 'model_id': tts.model,
    };
    if (payloadMask & 4 != 0) {
      payload['speed'] = tts.speed;
    }
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (isOpenAi) 'Authorization': 'Bearer ${tts.apiKey}',
      if (!isOpenAi) 'xi-api-key': tts.apiKey,
      if (!isOpenAi) 'Accept': 'audio/mpeg',
    };
    late final http.Response response;
    try {
      response = await _http.post(
        uri,
        headers: headers,
        body: jsonEncode(payload),
      );
    } catch (_) {
      throw ClientDirectVoiceException(
        serviceStrings.voice_direct_tts_failed(tts.provider),
      );
    }
    if (_cdvPlan(
          () => rust_cdv.cdvHttpOk(statusCode: response.statusCode),
          1,
        ) ==
        0) {
      throw ClientDirectVoiceException(
        serviceStrings.voice_direct_tts_error(
          tts.provider,
          '${response.statusCode}',
        ),
      );
    }
    return response.bodyBytes.isEmpty ? null : response.bodyBytes;
  }

  void dispose() {
    if (_disposed) return;
    try {
      if (_cdvPlan(() => rust_cdv.cdvCloseGate(alreadyClosed: _disposed), 1) ==
          0) {
        return;
      }
    } finally {
      // Plain fence: dispose always completes.
      _disposed = true;
      clear();
      ConnectionMutationBarrier.removeListener(_onAccountMutation);
      allowedPrivateHosts.removeListener(_onAccountMutation);
      WidgetsBinding.instance.removeObserver(_lifetime);
      _http.close();
    }
  }
}

/// Mistral Voxtral ignores `response_format=text` and returns `{text: ...}`.
String transcriptFromProviderBody(String wire, String body) {
  final trimmed = body.trim();
  final trimmedEmpty = trimmed.isEmpty;
  final wireOpenai = !trimmedEmpty && wire == 'openai-multipart';
  final pre = _cdvPlan(
    () => rust_cdv.cdvTranscriptPre(
      trimmedEmpty: trimmedEmpty,
      wireOpenai: wireOpenai,
      startsBrace: wireOpenai && trimmed.startsWith('{'),
    ),
    2,
  );
  if (pre == 0) return '';
  if (pre == 1) return trimmed;
  try {
    final decoded = jsonDecode(trimmed);
    final decodedMap = decoded is Map ? decoded : null;
    final text = decodedMap?['text'];
    if (_cdvPlan(
          () => rust_cdv.cdvTranscriptDecoded(
            isMap: decodedMap != null,
            textIsString: decodedMap != null && text is String,
          ),
          1,
        ) ==
        1) {
      return (text as String).trim();
    }
  } on _CdvPlanError {
    rethrow;
  } catch (_) {
    if (wire == 'openai-multipart') return trimmed;
  }
  return '';
}

/// Mirrors the relay's Whisper-silence filter, including repetitive filler.
bool isSilenceHallucination(String transcript, DirectSttConfig stt) {
  final cleaned = transcript.trim().toLowerCase();
  final cleanedEmpty = cleaned.isEmpty;
  final stripped = cleanedEmpty
      ? ''
      : cleaned.replaceFirst(RegExp(r'[.!]+$'), '');
  final phraseContains =
      !cleanedEmpty && stt.hallucinationPhrases.contains(stripped);
  final pattern = !cleanedEmpty && !phraseContains ? stt.repeatPattern : null;
  final plan = _cdvPlan(
    () => rust_cdv.cdvHallucination(
      cleanedEmpty: cleanedEmpty,
      phraseContains: phraseContains,
      hasPattern: pattern != null,
    ),
    2,
  );
  if (plan == 1) return true;
  if (plan == 0) return false;
  try {
    return RegExp(pattern!, caseSensitive: false).hasMatch(cleaned);
  } catch (_) {
    return false;
  }
}

/// Forwards app lifecycle changes to the config store without the ordering
/// assertions of [AppLifecycleListener].
class _VoiceConfigLifecycle with WidgetsBindingObserver {
  _VoiceConfigLifecycle(this._onChange);

  final void Function(AppLifecycleState state) _onChange;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _onChange(state);
}
