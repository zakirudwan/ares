// Single sign-in for a Hermes dashboard ("remote gateway").
//
// One address and one sign-in reach everything: the dashboard's REST routes
// (sessions, cron, config, skills, analytics…) and its `/api/ws` JSON-RPC chat
// socket. There is no separate API-server key and no second dashboard login.
//
// Adapted from the way Kyllene (MIT, github.com/Giton22/kyllene) connects:
//   * the public `GET /api/status` probe discovers the version, whether a
//     sign-in is needed, which providers/flows the gateway offers and its
//     profiles (hermes_cli/web_routers/status.py `_auth_gate_status`),
//   * a password sign-in uses `POST /auth/password-login` (session cookie),
//   * a browser sign-in uses RFC 8252 + PKCE through a loopback redirect
//     (`/auth/native/authorize`, `/auth/native/token`, `/auth/native/refresh`)
//     and authenticates with `Authorization: Bearer`,
//   * gateways behind Cloudflare Access get a per-host service token.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../l10n/service_strings.dart';
import '../models/client_certificate.dart';
import 'gateway_headers.dart';
import 'tls_client_factory.dart';
import '../../src/rust/api/hermes_sign_in.dart' as rust_hs;
import '../../src/rust/api/projects_signin.dart' as rust_ps;

final class _HsPlanError extends StateError {
  _HsPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _hsBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _HsPlanError('hermes_sign_in plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _hsInt(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _HsPlanError('hermes_sign_in plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _HsPlanError(
      'hermes_sign_in plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust signed code validated to min..max (sentinel values are valid).
int _hsSigned(Object Function() call, int min, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _HsPlanError('hermes_sign_in plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < min || code > max) {
    throw _HsPlanError(
      'hermes_sign_in plan decline/out-of-range: $code ($min..$max)',
    );
  }
  return code;
}

(int, int) _hsSignedRange(int v) =>
    v < 0 ? (v, v.abs() < 0 ? 9223372036854775807 : -v) : (-v, v);

(int, int) _hsCountRange(Object? value) => value is int
    ? _hsSignedRange(value)
    : value is List
    ? (-value.length, value.length)
    : _hsSignedRange(int.tryParse('$value') ?? 0);

(int, int) _hsExpiresRange(Map<dynamic, dynamic> json) {
  final v = json['expires_at'];
  if (v is int) return _hsSignedRange(v);
  if (v is num) return _hsSignedRange(v.toInt());
  return (0, 0);
}

/// Why an address isn't usable.
enum GatewayUrlProblem { required, scheme, invalid, noHost }

class InvalidGatewayUrlException implements Exception {
  final GatewayUrlProblem problem;
  final String detail;
  const InvalidGatewayUrlException(this.problem, [this.detail = '']);

  @override
  String toString() => switch (problem) {
    GatewayUrlProblem.required =>
      serviceStrings.ng_rel_svc_backup_gateway_address_required,
    GatewayUrlProblem.scheme =>
      serviceStrings.ng_rel_svc_backup_gateway_address_scheme(detail),
    GatewayUrlProblem.invalid =>
      serviceStrings.ng_rel_svc_backup_gateway_address_invalid,
    GatewayUrlProblem.noHost =>
      serviceStrings.ng_rel_svc_backup_gateway_address_no_host,
  };
}

/// The normalised base URL of a Hermes dashboard, e.g.
/// `http://100.64.0.1:9119` or `https://hermes.example.ts.net/hermes`.
///
/// Scheme-less `host:port` gets `http://`, only http/https are accepted,
/// query/fragment are dropped and trailing slashes are trimmed.
@immutable
class GatewayUrl {
  final String value;
  const GatewayUrl._(this.value);

  Uri get uri => Uri.parse(value);
  String get host => uri.host;
  bool get isHttps => uri.scheme == 'https';

  /// The explicit port, or the scheme default.
  int get port => _hsInt(
    () => rust_ps.gatewayPortCode(
      hasPort: uri.hasPort,
      port: uri.hasPort ? uri.port : 0,
      isHttps: isHttps,
    ),
    uri.hasPort && uri.port > 65535 ? uri.port : 65535,
  );

  /// Path prefix (no trailing slash), '' at the root.
  String get pathPrefix {
    final path = uri.path;
    return _hsBool(() => rust_hs.hsPathPrefixEmpty(pathIsRoot: path == '/'))
        ? ''
        : path;
  }

  /// `scheme://host:port/prefix` with an explicit port. The form
  /// [DashboardClient] uses for its base URL, so credentials can be found by
  /// either spelling of the same gateway.
  String get canonical =>
      '${Uri(scheme: uri.scheme, host: host)}:$port$pathPrefix';

  /// `ws(s)://host[:port][/prefix]/api/ws`.
  String get webSocketUrl {
    final scheme = _hsBool(() => rust_hs.hsWsSecure(isHttps: isHttps))
        ? 'wss'
        : 'ws';
    return '$scheme://${uri.authority}$pathPrefix/api/ws';
  }

  /// Address without the scheme, for lists.
  String get display => value.replaceFirst(RegExp(r'^https?://'), '');

  /// Plain http to a host that isn't on a private network: the password,
  /// session cookie and every message cross the internet readable.
  bool get isExposed {
    final code = _hsInt(
      () => rust_ps.gatewayExposedCode(
        isHttps: isHttps,
        isPrivate: isLikelyPrivateGatewayHost(host),
      ),
      1,
    );
    return code == 1;
  }

  String resolve(String path) =>
      '$value/${_hsBool(() => rust_hs.hsResolveStripSlash(startsWithSlash: path.startsWith('/'))) ? path.substring(1) : path}';

  static final _scheme = RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false);

  static GatewayUrl parse(String raw) {
    var input = raw.trim();
    final hasScheme = _scheme.hasMatch(input);
    final schemeOk =
        hasScheme &&
        const {
          'http',
          'https',
        }.contains(input.substring(0, input.indexOf('://')).toLowerCase());
    final stage = _hsInt(
      () => rust_hs.hsParseStage(
        inputEmpty: input.isEmpty,
        hasScheme: hasScheme,
        schemeOkGuarded: schemeOk,
      ),
      2,
    );
    if (stage == 0) {
      throw const InvalidGatewayUrlException(GatewayUrlProblem.required);
    }
    if (!hasScheme) input = 'http://$input';
    final scheme = input.substring(0, input.indexOf('://')).toLowerCase();
    if (stage == 1) {
      throw InvalidGatewayUrlException(GatewayUrlProblem.scheme, '$scheme://');
    }
    final Uri uri;
    try {
      uri = Uri.parse(input);
    } on FormatException catch (e) {
      throw InvalidGatewayUrlException(GatewayUrlProblem.invalid, e.message);
    }
    if (_hsBool(
      () => rust_hs.hsHostMissing(hostTrimEmpty: uri.host.trim().isEmpty),
    )) {
      throw const InvalidGatewayUrlException(GatewayUrlProblem.noHost);
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final normalised = Uri(
      scheme: scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: path,
    ).toString();
    return GatewayUrl._(normalised);
  }

  static GatewayUrl? tryParse(String raw) {
    try {
      return parse(raw);
    } on InvalidGatewayUrlException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is GatewayUrl && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// Canonical key (`scheme://host:port/prefix`) for any spelling of a base URL.
String canonicalGatewayKey(String baseUrl) =>
    GatewayUrl.tryParse(baseUrl)?.canonical ?? baseUrl;

/// Heuristic: does [host] look like a loopback, LAN or Tailscale
/// (100.64.0.0/10, MagicDNS `.ts.net`) gateway, or a local-only name?
///
/// This is NOT a security fence. It only drives the "plain http to a
/// public host is exposed" warning, so a false negative costs a missing
/// warning and a false positive a spurious one. It does not recognise
/// numeric host spellings (hex/octal/single-integer), does not resolve
/// DNS (rebinding is invisible to it), and must never be used to allow
/// a private destination or to block a public one -- that fence is
/// `isPrivateHost` in public_host_guard.dart, with DNS pinning.
bool isLikelyPrivateGatewayHost(String host) {
  final code = _hsSigned(() => rust_ps.privateHostCode(host: host), -1, 1);
  if (code >= 0) return code == 1;
  return _isLikelyPrivateGatewayHostDart(host);
}

bool _isLikelyPrivateGatewayHostDart(String host) {
  var name = host.toLowerCase().trim();
  if (name.startsWith('[')) name = name.substring(1);
  if (name.endsWith(']')) name = name.substring(0, name.length - 1);
  while (name.endsWith('.')) {
    name = name.substring(0, name.length - 1);
  }
  const suffixes = [
    '.ts.net',
    '.local',
    '.lan',
    '.home.arpa',
    '.internal',
    '.localhost',
  ];
  if (name == 'localhost' ||
      suffixes.any(name.endsWith) ||
      (!name.contains('.') && !name.contains(':'))) {
    return true;
  }
  if (name.contains(':')) {
    return name == '::1' ||
        name.startsWith('fc') ||
        name.startsWith('fd') ||
        name.startsWith('fe80');
  }
  final octets = name.split('.').map(int.tryParse).toList();
  if (octets.length != 4 || octets.any((o) => o == null)) return false;
  final a = octets[0]!, b = octets[1]!;
  return a == 10 ||
      a == 127 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 100 && b >= 64 && b <= 127) ||
      (a == 169 && b == 254);
}

/// The subset of the public `GET /api/status` probe the app reads.
@immutable
class GatewayStatus {
  final String? version;
  final String? releaseDate;
  final bool gatewayRunning;
  final String? gatewayState;
  final int activeAgents;
  final int activeSessions;
  final bool authRequired;
  final List<String> authProviders;
  final List<String> authFlows;
  final List<String> profiles;
  final String? overall;

  const GatewayStatus({
    this.version,
    this.releaseDate,
    this.gatewayRunning = false,
    this.gatewayState,
    this.activeAgents = 0,
    this.activeSessions = 0,
    this.authRequired = false,
    this.authProviders = const [],
    this.authFlows = const [],
    this.profiles = const [],
    this.overall,
  });

  factory GatewayStatus.fromJson(Map<String, dynamic> json) {
    // Tier 15 (integrate29): accept String values only; non-string wire
    // values are skipped/null rather than stringified.
    String? str(Object? value) => value is String ? value : null;
    List<String> strings(Object? value) => value is List
        ? value
              .map((e) {
                if (e is Map) {
                  if (e.containsKey('name')) {
                    final name = e['name'];
                    return name is String ? name : null;
                  }
                  final id = e['id'];
                  return id is String ? id : null;
                }
                return e is String ? e : null;
              })
              .whereType<String>()
              .where((e) => e.isNotEmpty)
              .toList()
        : const [];
    int count(Object? value) => _hsSigned(
      () => rust_hs.hsStatusCount(
        kind: value is int
            ? 0
            : value is List
            ? 1
            : 2,
        intValue: value is int ? value : 0,
        listLen: value is List ? value.length : 0,
        parsedValue: int.tryParse('$value') ?? 0,
        parseOk: int.tryParse('$value') != null,
      ),
      _hsCountRange(value).$1,
      _hsCountRange(value).$2,
    );
    return GatewayStatus(
      version: str(json['version']),
      releaseDate: str(json['release_date']),
      gatewayRunning: json['gateway_running'] == true,
      gatewayState: str(json['gateway_state']),
      activeAgents: count(json['active_agents']),
      activeSessions: count(json['active_sessions']),
      authRequired: json['auth_required'] == true,
      authProviders: strings(json['auth_providers']),
      authFlows: strings(json['auth_flows']),
      profiles: strings(json['profiles']),
      overall: str(json['overall']),
    );
  }

  /// The bundled username/password provider is registered.
  bool get supportsPasswordLogin => authProviders.contains('basic');

  /// RFC 8252 native PKCE sign-in is advertised.
  bool get supportsNativeSignIn => authFlows.contains('native_pkce');

  /// A gated dashboard needs a password provider or browser sign-in.
  bool get canSignIn => _hsBool(
    () => rust_hs.hsCanSignIn(
      authRequired: authRequired,
      supportsPassword: supportsPasswordLogin,
      supportsNative: supportsNativeSignIn,
    ),
  );

  /// How the user signs in, in words.
  String get signInSummary {
    final code = _hsInt(
      () => rust_hs.hsSummaryCode(
        authRequired: authRequired,
        supportsPassword: supportsPasswordLogin,
        supportsNative: supportsNativeSignIn,
      ),
      4,
    );
    return switch (code) {
      0 => serviceStrings.ng_not_required,
      1 => serviceStrings.ng_password_or_browser,
      2 => serviceStrings.ng_password,
      3 => serviceStrings.ng_browser,
      _ => serviceStrings.ng_unsupported,
    };
  }
}

/// What the probe found at an address.
sealed class ProbeResult {
  final GatewayUrl url;
  const ProbeResult(this.url);
}

/// A Hermes dashboard answered `/api/status`.
class ProbeReachable extends ProbeResult {
  final GatewayStatus status;
  const ProbeReachable(super.url, this.status);
}

/// Something answered, but not like a Hermes dashboard.
class ProbeNotHermes extends ProbeResult {
  final int? httpStatus;
  const ProbeNotHermes(super.url, this.httpStatus);
}

/// Cloudflare Access stopped the request before it reached Hermes.
class ProbeAccessBlocked extends ProbeResult {
  final int httpStatus;
  final bool tokenSent;
  const ProbeAccessBlocked(super.url, this.httpStatus, this.tokenSent);
}

/// Nothing answered (DNS, refused, timeout, TLS…).
class ProbeUnreachable extends ProbeResult {
  final String reason;
  const ProbeUnreachable(super.url, this.reason);
}

/// The server wants a client certificate.
class ProbeClientCertRequired extends ProbeResult {
  final String reason;
  const ProbeClientCertRequired(super.url, this.reason);
}

/// A Cloudflare Access service token for gateways behind Access.
@immutable
class AccessToken {
  final String clientId;
  final String clientSecret;
  const AccessToken(this.clientId, this.clientSecret);

  Map<String, String> toJson() => {
    'client_id': clientId,
    'client_secret': clientSecret,
  };

  static AccessToken? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['client_id'], secret = json['client_secret'];
    if (!_hsBool(
      () => rust_hs.hsAccessTokenValid(
        isMap: true,
        idIsString: id is String,
        secretIsString: secret is String,
      ),
    )) {
      return null;
    }
    return AccessToken(id as String, secret as String);
  }
}

const cfAccessClientIdHeader = 'CF-Access-Client-Id';
const cfAccessClientSecretHeader = 'CF-Access-Client-Secret';

/// Provider marker for a Hermes Cloud agent bearer `<redacted>` by RFC 8693 token
/// exchange (`hermes-agent/apps/desktop/electron/portal-oauth.ts:33`).
/// Such a session carries no refresh token; `userId` holds the agent id.
const cloudAgentTokenProvider = 'hermes-cloud-agent';

/// Bearer tokens from a browser sign-in. [expiresAt] is Unix seconds.
@immutable
class NativeSession {
  final String accessToken;
  final String refreshToken;
  final int expiresAt;
  final String? provider;
  final String? userId;

  const NativeSession({
    required this.accessToken,
    required this.refreshToken,
    this.expiresAt = 0,
    this.provider,
    this.userId,
  });

  Map<String, dynamic> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'expires_at': expiresAt,
    'provider': ?provider,
    'user_id': ?userId,
  };

  static NativeSession? fromJson(Object? json) {
    if (json is! Map) return null;
    // Tier 12 (integrate26): non-finite expires_at, or a present
    // non-string provider/user_id (null stays absent), declines
    // the session instead of toInt() throwing or toString-
    // spoofing the identity refresh routing trusts.
    final expires = json['expires_at'];
    if (expires is num && !expires.isFinite) return null;
    for (final field in const ['provider', 'user_id']) {
      final value = json[field];
      if (value != null && value is! String) return null;
    }
    final access = json['access_token'], refresh = json['refresh_token'];
    if (!_hsBool(
      () => rust_hs.hsNativeSessionValid(
        isMap: true,
        accessIsString: access is String,
        accessEmptyGuarded: access is String && access.isEmpty,
      ),
    )) {
      return null;
    }
    return NativeSession(
      accessToken: access as String,
      refreshToken:
          _hsBool(() => rust_hs.hsRefreshTokenKeep(isString: refresh is String))
          ? refresh as String
          : '',
      expiresAt: _hsSigned(
        () => rust_hs.hsExpiresValue(
          kind: json['expires_at'] is int
              ? 0
              : json['expires_at'] is num
              ? 1
              : 2,
          intValue: json['expires_at'] is int ? json['expires_at'] as int : 0,
          numValue: json['expires_at'] is num
              ? (json['expires_at'] as num).toDouble()
              : 0,
        ),
        _hsExpiresRange(json).$1,
        _hsExpiresRange(json).$2,
      ),
      provider: json['provider'] as String?,
      userId: json['user_id'] as String?,
    );
  }
}

/// Minimal secure key/value store, so tests can swap the platform keystore.
abstract interface class SignInSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _PlatformSignInSecretStore implements SignInSecretStore {
  static const _options = AndroidOptions(
    resetOnError: false,
    migrateWithBackup: true,
    storageNamespace: 'hermes_android_sign_in',
  );
  // macOS: login keychain (data-protection keychain needs Developer ID
  // signing; unsigned local builds would fail with -34018).
  static const _macOptions = MacOsOptions(usesDataProtectionKeychain: false);
  final _storage = const FlutterSecureStorage(
    aOptions: _options,
    mOptions: _macOptions,
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory store used when the platform keystore isn't available (tests).
class MemorySignInSecretStore implements SignInSecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// The browser sign-in tokens and Cloudflare Access service tokens, kept in
/// the platform secure store and mirrored in memory so every HTTP client and
/// WebSocket in the app (classic and NextGen) can authenticate synchronously.
class HermesSignInVault extends ChangeNotifier {
  HermesSignInVault._(this._store, {this.windowOrigin});

  /// A separate chat window must never rotate a refresh token concurrently
  /// with the main app or replace its shared secure-store token maps.
  final String? windowOrigin;
  bool get readOnly =>
      _hsBool(() => rust_hs.hsReadOnly(hasWindowOrigin: windowOrigin != null));
  static void useReadOnlyWindowStore(String baseUrl) {
    instance = HermesSignInVault._(
      _PlatformSignInSecretStore(),
      windowOrigin: canonicalGatewayKey(baseUrl),
    );
  }

  static HermesSignInVault instance = HermesSignInVault._(
    _PlatformSignInSecretStore(),
  );

  /// Replace the backing store (tests).
  @visibleForTesting
  static void resetForTesting([SignInSecretStore? store]) {
    instance = HermesSignInVault._(store ?? MemorySignInSecretStore());
    instance._loaded = true;
  }

  static const _tokensKey = 'native_tokens.v1';
  static const _accessKey = 'cf_access_tokens.v1';

  final SignInSecretStore _store;
  final Map<String, NativeSession> _tokens = {};
  final Map<String, AccessToken> _access = {};
  final Map<String, Future<NativeSession?>> _refreshing = {};
  final Map<String, DateTime> _refreshFailedAt = {};
  bool _loaded = false;
  Future<void>? _loading;

  /// Loads persisted tokens once. Safe to call repeatedly.
  Future<void> load() {
    if (_loaded) return Future.value();
    return _loading ??= () async {
      final loadedTokens = <String, NativeSession>{};
      final loadedAccess = <String, AccessToken>{};
      try {
        final tokens = await _store.read(_tokensKey);
        if (tokens != null) {
          final decoded = jsonDecode(tokens);
          if (decoded is Map) {
            for (final e in decoded.entries) {
              final session = NativeSession.fromJson(e.value);
              if (session != null &&
                  _hsBool(
                    () => rust_hs.hsLoadKeep(
                      readOnly: readOnly,
                      keyMatchesOriginGuarded: e.key == windowOrigin,
                    ),
                  )) {
                loadedTokens[e.key.toString()] = session;
              }
            }
          }
        }
        final access = await _store.read(_accessKey);
        if (access != null) {
          final decoded = jsonDecode(access);
          if (decoded is Map) {
            for (final e in decoded.entries) {
              final token = AccessToken.fromJson(e.value);
              if (token != null &&
                  _hsBool(
                    () => rust_hs.hsLoadKeep(
                      readOnly: readOnly,
                      keyMatchesOriginGuarded:
                          readOnly &&
                          e.key == _hostKey(Uri.parse(windowOrigin!).host),
                    ),
                  )) {
                loadedAccess[e.key.toString()] = token;
              }
            }
          }
        }
      } on _HsPlanError {
        // Fail-loud without latching the failed future or committing a
        // partial map; a retry re-reads the store.
        _loading = null;
        rethrow;
      } catch (_) {
        // A damaged entry signs the user out of browser sessions; it never
        // blocks startup.
      }
      _tokens.addAll(loadedTokens);
      _access.addAll(loadedAccess);
      _loaded = true;
      _loading = null;
      notifyListeners();
    }();
  }

  Future<void> _persistTokens({bool? delete}) =>
      (delete ??
          _hsBool(() => rust_hs.hsPersistDelete(isEmpty: _tokens.isEmpty)))
      ? _store.delete(_tokensKey)
      : _store.write(
          _tokensKey,
          jsonEncode(_tokens.map((k, v) => MapEntry(k, v.toJson()))),
        );

  Future<void> _persistAccess({bool? delete}) =>
      (delete ??
          _hsBool(() => rust_hs.hsPersistDelete(isEmpty: _access.isEmpty)))
      ? _store.delete(_accessKey)
      : _store.write(
          _accessKey,
          jsonEncode(_access.map((k, v) => MapEntry(k, v.toJson()))),
        );

  /// Bearer tokens for the gateway whose base URL is [baseUrl], if any.
  NativeSession? sessionFor(String baseUrl) =>
      _tokens[canonicalGatewayKey(baseUrl)];

  /// Tokens for the gateway a request to [requestUrl] goes to: the longest
  /// base-URL prefix on the same host and port wins.
  NativeSession? sessionForRequest(Uri requestUrl) {
    final port = _hsInt(
      () => rust_hs.hsRequestPort(
        hasPort: requestUrl.hasPort,
        port: requestUrl.hasPort ? requestUrl.port : 0,
        isHttps: requestUrl.scheme == 'https',
        isWss: requestUrl.scheme == 'wss',
      ),
      requestUrl.hasPort && requestUrl.port > 65535 ? requestUrl.port : 65535,
    );
    final authority = '${requestUrl.host.toLowerCase()}:$port';
    String? best;
    for (final key in _tokens.keys) {
      final base = Uri.tryParse(key);
      if (base == null) continue;
      final basePort = base.hasPort
          ? base.port
          : (base.scheme == 'https' ? 443 : 80);
      if ('${base.host.toLowerCase()}:$basePort' != authority) continue;
      final reqScheme = requestUrl.scheme == 'wss'
          ? 'https'
          : requestUrl.scheme == 'ws'
          ? 'http'
          : requestUrl.scheme;
      if (base.scheme != reqScheme) continue;
      final prefix = base.path == '/' ? '' : base.path;
      if (!_hsBool(
        () => rust_hs.hsPrefixAllows(
          prefixEmpty: prefix.isEmpty,
          pathEqualsPrefixGuarded: requestUrl.path == prefix,
          pathStartsPrefixSlashGuarded: requestUrl.path.startsWith('$prefix/'),
        ),
      )) {
        continue;
      }
      if (_hsBool(
        () => rust_hs.hsBestReplace(
          hasBest: best != null,
          keyLen: key.length,
          bestLenGuarded: best?.length ?? 0,
        ),
      )) {
        best = key;
      }
    }
    return best == null ? null : _tokens[best];
  }

  Future<void> setSession(String baseUrl, NativeSession? session) async {
    if (_hsBool(() => rust_hs.hsSetRefused(readOnly: readOnly))) {
      throw StateError(serviceStrings.ng_rel_svc_backup_sign_in_main_window);
    }
    final key = canonicalGatewayKey(baseUrl);
    final bool delete;
    if (session == null) {
      final removedMissing = !_tokens.containsKey(key);
      if (_hsBool(
        () => rust_hs.hsSetNoop(
          isNull: true,
          removedMissingGuarded: removedMissing,
        ),
      )) {
        return;
      }
      delete = _hsBool(
        () => rust_hs.hsPersistDelete(isEmpty: _tokens.length == 1),
      );
      _tokens.remove(key);
    } else {
      delete = _hsBool(() => rust_hs.hsPersistDelete(isEmpty: false));
      _tokens[key] = session;
    }
    await _persistTokens(delete: delete);
    notifyListeners();
  }

  static String _originKey(Uri uri) {
    final scheme = uri.scheme == 'wss' ? 'https' : uri.scheme;
    final port = uri.hasPort ? uri.port : (scheme == 'https' ? 443 : 80);
    return '$scheme://${_hostKey(uri.host)}:$port';
  }

  AccessToken? accessTokenFor(String hostOrOrigin) {
    final uri = Uri.tryParse(hostOrOrigin);
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
      return _access[_originKey(uri)];
    }
    return _access[_hostKey(hostOrOrigin)];
  }

  Future<void> setAccessToken(String host, AccessToken? token) async {
    if (_hsBool(() => rust_hs.hsSetRefused(readOnly: readOnly))) {
      throw StateError(serviceStrings.ng_rel_svc_backup_sign_in_main_window);
    }
    final parsed = Uri.tryParse(host);
    final key = (parsed != null && parsed.hasScheme && parsed.host.isNotEmpty)
        ? _originKey(parsed)
        : _hostKey(host);
    final bool delete;
    if (token == null) {
      final removedMissing = !_access.containsKey(key);
      if (_hsBool(
        () => rust_hs.hsSetNoop(
          isNull: true,
          removedMissingGuarded: removedMissing,
        ),
      )) {
        return;
      }
      delete = _hsBool(
        () => rust_hs.hsPersistDelete(isEmpty: _access.length == 1),
      );
      _access.remove(key);
    } else {
      delete = _hsBool(() => rust_hs.hsPersistDelete(isEmpty: false));
      _access[key] = token;
    }
    await _persistAccess(delete: delete);
    notifyListeners();
  }

  static String _hostKey(String host) {
    var name = host.toLowerCase().trim();
    if (name.startsWith('[')) name = name.substring(1);
    if (name.endsWith(']')) name = name.substring(0, name.length - 1);
    while (name.endsWith('.')) {
      name = name.substring(0, name.length - 1);
    }
    return name;
  }

  /// The Cloudflare Access headers for [uri]. Only over TLS: the secret must
  /// never cross a network in plain text.
  Map<String, String> accessHeadersFor(Uri uri) {
    final token = (uri.scheme == 'https' || uri.scheme == 'wss')
        ? (_access[_originKey(uri)] ??
              // Legacy host-only keys only ever apply to the standard
              // https port; other ports are a different origin.
              ((uri.hasPort ? uri.port : 443) == 443
                  ? _access[_hostKey(uri.host)]
                  : null))
        : null;
    if (!_hsBool(
      () => rust_hs.hsAccessHeadersAllowed(
        isHttps: uri.scheme == 'https',
        isWss: uri.scheme == 'wss',
        hasTokenGuarded: token != null,
      ),
    )) {
      return const {};
    }
    return {
      cfAccessClientIdHeader: token!.clientId,
      cfAccessClientSecretHeader: token.clientSecret,
    };
  }

  /// Refreshes the bearer tokens of [baseUrl] once; concurrent callers share
  /// the refresh so a burst of 401s cannot replay a rotated refresh token.
  ///
  /// Returns the new session, or null when the gateway rejected the refresh
  /// (the tokens are then forgotten and the user must sign in again).
  /// Throws [SocketException] when the gateway couldn't refresh right now.
  Future<NativeSession?> refresh(
    String baseUrl, {
    http.Client? client,
    String? expiredAccessToken,
    Map<String, String> customHeaders = const <String, String>{},
  }) {
    final key = canonicalGatewayKey(baseUrl);
    final inFlight = readOnly ? null : _refreshing[key];
    final current = (readOnly || inFlight != null) ? null : _tokens[key];
    final expiredProvided = current != null && expiredAccessToken != null;
    final tokenMatches =
        expiredProvided && current.accessToken == expiredAccessToken;
    final failed = (current != null && !(expiredProvided && !tokenMatches))
        ? _refreshFailedAt[current.accessToken]
        : null;
    final failedRecent =
        failed != null &&
        DateTime.now().difference(failed) < const Duration(seconds: 30);
    final stage = _hsInt(
      () => rust_hs.hsRefreshStage(
        readOnly: readOnly,
        hasInflightGuarded: inFlight != null,
        hasCurrentGuarded: current != null,
        expiredProvidedGuarded: expiredProvided,
        tokenMatchesGuarded: tokenMatches,
        failedRecentGuarded: failedRecent,
      ),
      5,
    );
    if (stage == 0 || stage == 2) return Future.value(null);
    if (stage == 1) return inFlight!;
    if (stage == 3) {
      // Another caller already refreshed while this one waited.
      return Future.value(current);
    }
    if (stage == 4) {
      return Future.error(
        SocketException(serviceStrings.rel_svc_backup_sign_in_renewal_failed),
      );
    }
    final currentSession = current!;
    final future = () async {
      final owned = NoGatewayRedirects(client ?? signInHttpClient(null));
      try {
        final response = await owned
            .post(
              Uri.parse('$key/auth/native/refresh'),
              headers: {
                ...normalizeRemoteHeaders(customHeaders),
                ...accessHeadersFor(Uri.parse(key)),
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'refresh_token': currentSession.refreshToken,
                'provider': currentSession.provider ?? '',
              }),
            )
            .timeout(const Duration(seconds: 20));
        final responseCode = _hsInt(
          () => rust_hs.hsRefreshResponseCode(status: response.statusCode),
          2,
        );
        if (responseCode == 0) {
          final next = NativeSession.fromJson(jsonDecode(response.body));
          if (next == null) throw const FormatException('No tokens returned');
          _refreshFailedAt.remove(currentSession.accessToken);
          await setSession(key, next);
          return next;
        }
        if (responseCode == 1) {
          await setSession(key, null);
          return null;
        }
        _refreshFailedAt[currentSession.accessToken] = DateTime.now();
        throw SocketException(
          serviceStrings.rel_svc_backup_sign_in_provider_unreachable,
        );
      } on FormatException {
        _refreshFailedAt[currentSession.accessToken] = DateTime.now();
        rethrow;
      } on _HsPlanError {
        // Refresh may already have rotated server-side; never replay it.
        _refreshFailedAt[currentSession.accessToken] = DateTime.now();
        rethrow;
      } on SocketException {
        _refreshFailedAt[currentSession.accessToken] = DateTime.now();
        rethrow;
      } on TimeoutException {
        _refreshFailedAt[currentSession.accessToken] = DateTime.now();
        throw SocketException(
          serviceStrings.rel_svc_backup_sign_in_renewal_timed_out,
        );
      } finally {
        if (client == null) owned.close();
      }
    }();
    _refreshing[key] = future;
    future.whenComplete(() => _refreshing.remove(key)).ignore();
    return future;
  }
}

/// Builds the HTTP client used for probes and sign-in, honouring a client
/// certificate when the connection has one.
http.Client signInHttpClient(ClientCertificateConfig? certificate) =>
    const TlsClientFactory().createRestClient(certificate);

/// Authenticated calls are a transaction with one origin. In particular,
/// dart:io may retain credentials on a redirect to a related hostname or a
/// different port. Surface that response instead of following even one hop.
final class NoGatewayRedirects extends http.BaseClient {
  NoGatewayRedirects(this._client);
  final http.Client _client;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.followRedirects = false;
    return _client.send(request);
  }

  @override
  void close() => _client.close();
}

/// Public liveness probe used by "Test connection" before any sign-in.
class GatewayProbe {
  GatewayProbe({this._client, this.timeout = const Duration(seconds: 15)});

  final http.Client? _client;
  final Duration timeout;

  Future<ProbeResult> probe(
    GatewayUrl url, {
    ClientCertificateConfig? certificate,
    Map<String, String> customHeaders = const <String, String>{},
    TlsClientFactory tlsClientFactory = const TlsClientFactory(),
  }) async {
    final client = _client ?? tlsClientFactory.createRestClient(certificate);
    try {
      final uri = Uri.parse(url.resolve('api/status'));
      final accessHeaders = HermesSignInVault.instance.accessHeadersFor(uri);
      final normalizedCustom = normalizeRemoteHeaders(customHeaders);
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers.addAll({
          ...normalizedCustom,
          'Accept': 'application/json',
          ...accessHeaders,
        });
      final streamed = await client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamed);
      final code = response.statusCode;
      final contentType = response.headers['content-type'] ?? '';
      final isJson = contentType.contains('json');
      final tokenSent = accessHeaders.isNotEmpty;
      final location = response.headers['location'];
      final server = response.headers['server'];
      final cloudflareRefused = _hsBool(
        () => rust_hs.hsCloudflareRefused(
          status: code,
          isJson: isJson,
          serverIsCloudflareGuarded: server?.toLowerCase() == 'cloudflare',
        ),
      );
      final early = _hsInt(
        () => rust_hs.hsProbeEarlyCode(
          accessRedirect: _isAccessLoginRedirect(code, location),
          cloudflareRefused: cloudflareRefused,
          tokenSent: tokenSent,
          isJson: isJson,
          certReplyGuarded: !isJson && _isClientCertReply(code, response.body),
          status: code,
        ),
        4,
      );
      if (early == 0) return ProbeAccessBlocked(url, code, tokenSent);
      if (early == 1) return ProbeClientCertRequired(url, 'HTTP $code');
      if (early == 2) return ProbeAccessBlocked(url, code, false);
      if (early == 3) return ProbeNotHermes(url, code);
      final decoded = jsonDecode(response.body);
      final status = decoded is Map<String, dynamic>
          ? GatewayStatus.fromJson(decoded)
          : null;
      final late = _hsSigned(
        () => rust_hs.hsProbeLateCode(
          decodedIsMap: decoded is Map<String, dynamic>,
          hasVersionGuarded: status?.version != null,
        ),
        3,
        4,
      );
      if (late != 4 || status == null) return ProbeNotHermes(url, code);
      return ProbeReachable(url, status);
    } on FormatException {
      return ProbeNotHermes(url, null);
    } on TimeoutException {
      return ProbeUnreachable(
        url,
        serviceStrings.ng_rel_svc_backup_probe_timed_out,
      );
    } on HandshakeException catch (e) {
      if (_isClientCertDemand(e)) {
        return ProbeClientCertRequired(url, e.message);
      }
      return ProbeUnreachable(
        url,
        serviceStrings.ng_rel_svc_backup_probe_tls_failed(e.message),
      );
    } on _HsPlanError {
      rethrow;
    } on GatewayHeadersPlanError {
      rethrow;
    } catch (e) {
      return ProbeUnreachable(url, _describe(e));
    } finally {
      if (_client == null) client.close();
    }
  }

  static bool _isAccessLoginRedirect(int code, String? location) {
    final host = location == null
        ? ''
        : Uri.tryParse(location)?.host.toLowerCase() ?? '';
    return _hsBool(
      () => rust_hs.hsAccessRedirect(
        status: code,
        hasLocation: location != null,
        hostSuffixGuarded: host.endsWith('.cloudflareaccess.com'),
        containsPathGuarded: location?.contains('/cdn-cgi/access/') ?? false,
      ),
    );
  }

  static bool _isClientCertReply(int code, String body) {
    final text = code == 400
        ? (body.length > 2048
              ? body.substring(0, 2048).toLowerCase()
              : body.toLowerCase())
        : '';
    return _hsBool(
      () => rust_hs.hsClientCertReply(
        status: code,
        containsNoCertGuarded: text.contains(
          'no required ssl certificate was sent',
        ),
        containsSslErrorGuarded: text.contains('the ssl certificate error'),
      ),
    );
  }

  static bool _isClientCertDemand(HandshakeException e) {
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    return _hsBool(
      () => rust_hs.hsClientCertDemand(
        hasCertificateRequired: text.contains('certificate_required'),
        hasBadCertificate: text.contains('bad_certificate'),
        hasCertificateUnknown: text.contains('certificate_unknown'),
        hasUnknownCa: text.contains('unknown_ca'),
      ),
    );
  }
}

String _describe(Object error) {
  final code = _hsInt(
    () => rust_hs.hsDescribeCode(
      isSocket: error is SocketException,
      osMessageNonemptyGuarded:
          error is SocketException && error.osError?.message.isNotEmpty == true,
      isHttpGuarded: error is HttpException,
    ),
    3,
  );
  return switch (code) {
    0 => (error as SocketException).osError!.message,
    1 => (error as SocketException).message,
    2 => (error as HttpException).message,
    _ => error.toString(),
  };
}

/// The outcome of a sign-in attempt.
sealed class SignInResult {
  const SignInResult();
}

class SignInOk extends SignInResult {
  final String? user;
  const SignInOk([this.user]);
}

class SignInInvalidCredentials extends SignInResult {
  const SignInInvalidCredentials();
}

class SignInRateLimited extends SignInResult {
  const SignInRateLimited();
}

class SignInFailed extends SignInResult {
  final String message;
  const SignInFailed(this.message);
}

/// The gateway answers its protected routes without any credential: it has
/// no sign-in, so a deployment token cannot be verified there. Token sign-in
/// fails closed with this instead of accepting any token.
class SignInGatewayHasNoAuth extends SignInResult {
  const SignInGatewayHasNoAuth();
}

/// Who the stored sign-in belongs to (`GET /api/auth/me`).
@immutable
class AuthUser {
  final String? userId;
  final String? email;
  final String? displayName;
  final String? provider;
  const AuthUser({this.userId, this.email, this.displayName, this.provider});

  // Tier 12: a non-string user_id/provider declines to null
  // (label falls back) instead of toString-spoofing identity.
  // Tier 15 (integrate29): email/display_name follow the same rule.
  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
    userId: json['user_id'] is String ? json['user_id'] as String : null,
    email: json['email'] is String ? json['email'] as String : null,
    displayName: json['display_name'] is String
        ? json['display_name'] as String
        : null,
    provider: json['provider'] is String ? json['provider'] as String : null,
  );

  String get label {
    final code = _hsInt(
      () => rust_hs.hsLabelCode(
        hasDisplay: displayName != null,
        hasEmail: email != null,
        hasUserId: userId != null,
      ),
      3,
    );
    return switch (code) {
      0 => displayName!,
      1 => email!,
      2 => userId!,
      _ => serviceStrings.portal_signed_in,
    };
  }
}

/// Sign-in calls against a dashboard (hermes_cli/dashboard_auth/routes.py).
class HermesSignIn {
  HermesSignIn({this._client});

  final http.Client? _client;

  Future<T> _with<T>(
    ClientCertificateConfig? certificate,
    Future<T> Function(http.Client) body,
  ) async {
    final client = NoGatewayRedirects(_client ?? signInHttpClient(certificate));
    try {
      return await body(client);
    } finally {
      if (_client == null) client.close();
    }
  }

  Map<String, String> _headers(
    Uri uri, {
    bool json = false,
    Map<String, String> customHeaders = const <String, String>{},
  }) => {
    ...normalizeRemoteHeaders(customHeaders),
    if (json) 'Content-Type': 'application/json',
    'Accept': 'application/json',
    ...HermesSignInVault.instance.accessHeadersFor(uri),
  };

  /// Verifies an explicit deployment session token (`X-Hermes-Session-Token`).
  ///
  /// Tries `GET /api/auth/me` first. An older gateway without that route
  /// (HTTP 404) is checked on `GET /api/model/info` instead, and only counts
  /// as verified when that route also refuses the same request without the
  /// token: a gateway that answers it either way has no sign-in, and the
  /// result is [SignInGatewayHasNoAuth] (fail closed), never a sign-in.
  Future<SignInResult> tokenSignIn(
    GatewayUrl url, {
    required String token,
    ClientCertificateConfig? certificate,
    Map<String, String> customHeaders = const <String, String>{},
  }) => _with(certificate, (client) async {
    final clean = sanitizeHeaderValue(token);
    if (_hsInt(
          () => rust_hs.hsTokenMeCode(
            cleanEmpty: clean.isEmpty,
            meStatusGuarded: 0,
          ),
          5,
        ) ==
        0) {
      return const SignInInvalidCredentials();
    }
    try {
      final meUri = Uri.parse(url.resolve('api/auth/me'));
      final meRes = await client
          .get(
            meUri,
            headers: {
              ..._headers(meUri, customHeaders: customHeaders),
              'X-Hermes-Session-Token': clean,
            },
          )
          .timeout(const Duration(seconds: 20));
      final meCode = _hsInt(
        () => rust_hs.hsTokenMeCode(
          cleanEmpty: false,
          meStatusGuarded: meRes.statusCode,
        ),
        5,
      );
      if (meCode == 1) {
        return const SignInInvalidCredentials();
      }
      if (meCode == 2) return const SignInRateLimited();
      if (meCode == 3) {
        final decoded = jsonDecode(meRes.body);
        final user = decoded is Map<String, dynamic>
            ? AuthUser.fromJson(decoded).label
            : null;
        await HermesSignInVault.instance.setSession(url.canonical, null);
        return SignInOk(user);
      }
      if (meCode == 4) {
        final modelUri = Uri.parse(url.resolve('api/model/info'));
        final modelRes = await client
            .get(
              modelUri,
              headers: {
                ..._headers(modelUri, customHeaders: customHeaders),
                'X-Hermes-Session-Token': clean,
              },
            )
            .timeout(const Duration(seconds: 20));
        final modelCode = _hsInt(
          () => rust_hs.hsTokenModelCode(modelStatus: modelRes.statusCode),
          4,
        );
        if (modelCode == 1) {
          return const SignInInvalidCredentials();
        }
        if (modelCode == 2) return const SignInRateLimited();
        if (modelCode == 3) {
          return SignInFailed(
            serviceStrings.ng_rel_svc_backup_gateway_answered_http(
              modelRes.statusCode,
            ),
          );
        }
        // Same request without the token: a gateway that answers it too
        // never looked at the token.
        final bareRes = await client
            .get(
              modelUri,
              headers: _headers(modelUri, customHeaders: customHeaders),
            )
            .timeout(const Duration(seconds: 20));
        final bareCode = _hsInt(
          () => rust_hs.hsTokenBareCode(bareStatus: bareRes.statusCode),
          2,
        );
        if (bareCode == 0) {
          return const SignInGatewayHasNoAuth();
        }
        if (bareCode == 1) {
          return SignInFailed(
            serviceStrings.ng_rel_svc_backup_gateway_answered_http(
              bareRes.statusCode,
            ),
          );
        }
        await HermesSignInVault.instance.setSession(url.canonical, null);
        return const SignInOk('deployment-token');
      }
      return SignInFailed(
        serviceStrings.ng_rel_svc_backup_gateway_answered_http(
          meRes.statusCode,
        ),
      );
    } on TimeoutException {
      return SignInFailed(
        serviceStrings.ng_rel_svc_backup_gateway_answer_timed_out,
      );
    } on _HsPlanError {
      rethrow;
    } on GatewayHeadersPlanError {
      rethrow;
    } catch (e) {
      return SignInFailed(_describe(e));
    }
  });

  /// `POST /auth/password-login` with the `basic` provider. The password is
  /// verified here, then kept in the connection's secure credentials so the
  /// app can re-establish the session cookie later without asking again.
  Future<SignInResult> passwordSignIn(
    GatewayUrl url, {
    required String username,
    required String password,
    String provider = 'basic',
    ClientCertificateConfig? certificate,
    Map<String, String> customHeaders = const <String, String>{},
  }) => _with(certificate, (client) async {
    final uri = Uri.parse(url.resolve('auth/password-login'));
    try {
      final res = await client
          .post(
            uri,
            headers: _headers(uri, json: true, customHeaders: customHeaders),
            body: jsonEncode({
              'provider': provider,
              'username': username,
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));
      final passwordCode = _hsInt(
        () => rust_hs.hsPasswordCode(status: res.statusCode),
        4,
      );
      if (passwordCode == 1) {
        return const SignInInvalidCredentials();
      }
      if (passwordCode == 2) return const SignInRateLimited();
      if (passwordCode == 3) {
        return SignInFailed(
          serviceStrings.ng_rel_svc_backup_gateway_answered_http(
            res.statusCode,
          ),
        );
      }
      // Any previous browser sign-in would win over the cookie; forget it.
      await HermesSignInVault.instance.setSession(url.canonical, null);
      return SignInOk(username);
    } on TimeoutException {
      return SignInFailed(
        serviceStrings.ng_rel_svc_backup_gateway_answer_timed_out,
      );
    } on _HsPlanError {
      rethrow;
    } on GatewayHeadersPlanError {
      rethrow;
    } catch (e) {
      return SignInFailed(_describe(e));
    }
  });

  /// RFC 8252 browser sign-in: listens on the phone's loopback, opens the
  /// gateway's `/auth/native/authorize` page in the system browser, waits for
  /// the one-time code and redeems it with the PKCE verifier.
  Future<SignInResult> browserSignIn(
    GatewayUrl url, {
    required Future<bool> Function(Uri) openBrowser,
    String? provider,
    ClientCertificateConfig? certificate,
    Map<String, String> customHeaders = const <String, String>{},
    Duration timeout = const Duration(minutes: 10),
  }) async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (e) {
      return SignInFailed(
        serviceStrings.ng_rel_svc_backup_browser_callback_not_ready(
          _describe(e),
        ),
      );
    }
    try {
      final verifier = _randomToken(32);
      final challenge = _base64Url(sha256.convert(utf8.encode(verifier)).bytes);
      final state = _randomToken(16);
      final redirectUri = 'http://127.0.0.1:${server.port}/callback';
      final authorize = Uri.parse(url.resolve('auth/native/authorize')).replace(
        queryParameters: {
          if (_hsBool(
            () => rust_hs.hsProviderIncluded(
              hasProvider: provider != null,
              providerNonemptyGuarded: provider?.isNotEmpty ?? false,
            ),
          ))
            'provider': provider!,
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          'redirect_uri': redirectUri,
          'state': state,
        },
      );
      final code = Completer<String>();
      final subscription = server.listen((request) async {
        final query = request.uri.queryParameters;
        var matches = false;
        _HsPlanError? planError;
        try {
          matches = _hsBool(
            () => rust_hs.hsBrowserCallbackMatches(
              pathIsCallback: request.uri.path == '/callback',
              stateMatchesGuarded: query['state'] == state,
              codeNonemptyGuarded: query['code']?.isNotEmpty ?? false,
            ),
          );
        } on _HsPlanError catch (e) {
          planError = e;
        }
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write(
            matches
                ? _callbackPage(
                    serviceStrings.portal_signed_in,
                    serviceStrings.ng_rel_svc_backup_browser_signed_in_body,
                  )
                : _callbackPage(
                    serviceStrings.ng_rel_svc_backup_browser_waiting_title,
                    serviceStrings.ng_rel_svc_backup_browser_not_current,
                  ),
          );
        await request.response.close();
        if (planError != null) {
          if (!code.isCompleted) code.completeError(planError);
        } else if (matches && !code.isCompleted) {
          code.complete(query['code']!);
        }
      });
      try {
        final opened = await openBrowser(authorize);
        if (!opened) {
          return SignInFailed(
            serviceStrings.ng_rel_svc_backup_browser_open_failed,
          );
        }
        final String received;
        try {
          received = await code.future.timeout(timeout);
        } on TimeoutException {
          return SignInFailed(
            serviceStrings.ng_rel_svc_backup_browser_sign_in_timed_out,
          );
        }
        return await _with(certificate, (client) async {
          final uri = Uri.parse(url.resolve('auth/native/token'));
          final res = await client
              .post(
                uri,
                headers: _headers(
                  uri,
                  json: true,
                  customHeaders: customHeaders,
                ),
                body: jsonEncode({'code': received, 'code_verifier': verifier}),
              )
              .timeout(const Duration(seconds: 20));
          if (res.statusCode < 200 || res.statusCode >= 300) {
            return SignInFailed(
              serviceStrings.ng_rel_svc_backup_gateway_refused_sign_in(
                res.statusCode,
              ),
            );
          }
          final session = NativeSession.fromJson(jsonDecode(res.body));
          if (session == null) {
            return SignInFailed(
              serviceStrings.rel_svc_backup_sign_in_no_tokens,
            );
          }
          await HermesSignInVault.instance.setSession(url.canonical, session);
          return SignInOk(session.userId);
        });
      } finally {
        await subscription.cancel();
      }
    } on _HsPlanError {
      rethrow;
    } on GatewayHeadersPlanError {
      rethrow;
    } catch (e) {
      return SignInFailed(_describe(e));
    } finally {
      await server.close(force: true);
    }
  }

  /// `GET /api/auth/me` with whatever credentials the caller supplies.
  Future<AuthUser?> me(
    GatewayUrl url, {
    required Map<String, String> authHeaders,
    ClientCertificateConfig? certificate,
  }) => _with(certificate, (client) async {
    final uri = Uri.parse(url.resolve('api/auth/me'));
    final res = await client
        .get(uri, headers: {..._headers(uri), ...authHeaders})
        .timeout(const Duration(seconds: 15));
    final decoded = res.statusCode == 200 ? jsonDecode(res.body) : null;
    return _hsBool(
          () => rust_hs.hsMeOk(
            status: res.statusCode,
            decodedIsMapGuarded: decoded is Map<String, dynamic>,
          ),
        )
        ? AuthUser.fromJson(decoded as Map<String, dynamic>)
        : null;
  });

  /// Best-effort server-side sign-out, then forget the local tokens.
  Future<void> signOut(
    GatewayUrl url, {
    Map<String, String> authHeaders = const {},
    ClientCertificateConfig? certificate,
    Map<String, String> customHeaders = const <String, String>{},
  }) async {
    _HsPlanError? planError;
    try {
      await _with(certificate, (client) async {
        final uri = Uri.parse(url.resolve('auth/logout'));
        await client
            .post(
              uri,
              headers: {
                ..._headers(uri, customHeaders: customHeaders),
                ...authHeaders,
              },
            )
            .timeout(const Duration(seconds: 10));
      });
    } on _HsPlanError catch (e) {
      planError = e;
    } catch (_) {
      // Offline sign-out still clears the local session.
    }
    await HermesSignInVault.instance.setSession(url.canonical, null);
    if (planError != null) throw planError;
  }
}

String _callbackPage(String title, String body) =>
    '<!doctype html><html><head><meta name="viewport" '
    'content="width=device-width,initial-scale=1"><title>$title</title>'
    '<style>body{font-family:system-ui,sans-serif;background:rgb(10,10,12);'
    'color:rgb(244,244,246);display:flex;align-items:center;justify-content:center;'
    'height:100vh;margin:0}main{text-align:center;padding:24px}'
    'h1{font-size:22px;margin:0 0 8px}p{color:rgb(138,138,148)}</style></head>'
    '<body><main><h1>$title</h1><p>$body</p></main></body></html>';

final _random = Random.secure();

String _randomToken(int bytes) =>
    _base64Url(List<int>.generate(bytes, (_) => _random.nextInt(256)));

String _base64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// RFC 7636 helpers, exposed for tests.
@visibleForTesting
String pkceChallengeFor(String verifier) =>
    _base64Url(sha256.convert(utf8.encode(verifier)).bytes);
