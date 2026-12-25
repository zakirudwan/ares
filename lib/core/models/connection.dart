import '../../src/rust/api/connection_model.dart' as rust_cm;
import 'client_certificate.dart';

/// Rust connection-model plan failed/malformed. Fail-loud, fence callers.
final class ConnectionPlanError extends StateError {
  ConnectionPlanError(super.message);
}

T _connPlan<T>(T Function() call) {
  try {
    return call();
  } on ConnectionPlanError {
    rethrow;
  } catch (_) {
    throw ConnectionPlanError('connection plan failed');
  }
}

bool _hasUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

bool _nonAscii(String s) => s.codeUnits.any((c) => c > 127);

/// Connection model for remote Hermes Gateway API Server.
class NormalizedConnectionHost {
  final String host;
  final int port;
  final bool useHttps;

  const NormalizedConnectionHost({
    required this.host,
    required this.port,
    this.useHttps = false,
  });
}

class SavedConnection {
  final String id;
  final String label;
  final String host;
  final int port;
  final String apiKey;
  final bool useHttps;
  final String? gatewayPrefix;
  final String? dashboardPrefix;
  final bool dashboardProxied;

  /// Optional dashboard / Desktop Gateway origin override. A distinct host
  /// supplies the scheme, port and path for dashboard HTTP and WebSocket calls;
  /// the mobile OpenAI-compatible API keeps its own host and credentials.
  final String? desktopGatewayUrl;

  /// Explicit dashboard port. When null, [dashboardPort] falls back to the
  /// default topology (see below). Set this when the dashboard is exposed on a
  /// non-default port.
  final int? dashboardPortOverride;

  /// Optional dashboard credentials for a basic-auth (password-protected)
  /// dashboard. When both are set, [DashboardClient] performs the
  /// `/auth/password-login` flow and authenticates with the resulting session
  /// cookie (same as hermes-desktop). When empty, it falls back to scraping the
  /// SPA session token, which only works on an insecure (open) dashboard.
  final String? dashboardUsername;
  final String? dashboardPassword;

  /// Optional Hermes profile name for the Desktop gateway transport.
  ///
  /// A machine-level `hermes dashboard` / `hermes serve` hosts every profile
  /// on the machine and scopes each `/api/ws` JSON-RPC call by the `profile`
  /// field in its params (`session.create` / `session.resume` store it on the
  /// session); without it the chat silently runs as the server's own
  /// (default) profile. Set this to the profile this connection is meant to
  /// talk to (e.g. `sol`). Leave null for an isolated per-profile dashboard,
  /// where the server already knows its profile.
  final String? gatewayProfile;

  /// Optional client certificate for reverse proxies that enforce mutual TLS.
  /// Only meaningful together with [useHttps]; null means no client
  /// certificate is presented.
  final ClientCertificateConfig? clientCertificate;

  /// A single-login connection: one dashboard address and one sign-in reach
  /// everything (REST and the `/api/ws` chat socket). There is no API-server
  /// key. [host]/[port]/[useHttps]/[dashboardPrefix] all describe the
  /// dashboard itself, and [desktopGatewayUrl] holds its full address.
  final bool singleLogin;

  /// Sign-in method value reserved for the native on-device Hermes runtime.
  static const String localDeviceSignInMethod = 'local_device';

  /// How a [singleLogin] connection signs in: `password`, `browser`, `token`,
  /// `local_device`, or `none` (an open dashboard). Null for classic connections.
  final String? signInMethod;

  /// Explicit enrollment provenance. Older/imported unknown entries may be
  /// used for chat but are never implicitly eligible for a fleet update.
  final String? fleetKind;
  final bool fleetReconnect;

  /// Non-secret on-device opt-in marker. Detailed settings and the auth key
  /// remain in secure storage; backups deliberately restore this as false.
  final bool tailnetEnabled;

  /// Operator-supplied, per-connection HTTP headers passed through to the
  /// gateway after validation. These never cross the plaintext
  /// [toMap] boundary; they are held in the platform secure store.
  final Map<String, String> customHeaders;

  /// Deployment session token (HERMES_DASHBOARD_SESSION_TOKEN) — used for the
  /// REST/WS transport of this gateway when set. Never crosses the plaintext
  /// [toMap] boundary; it is held in the platform secure store.
  final String? deploymentToken;

  SavedConnection({
    required this.id,
    required this.label,
    required this.host,
    required this.port,
    required this.apiKey,
    this.useHttps = false,
    this.gatewayPrefix,
    this.dashboardPrefix,
    this.dashboardProxied = false,
    this.desktopGatewayUrl,
    this.dashboardPortOverride,
    this.dashboardUsername,
    this.dashboardPassword,
    this.gatewayProfile,
    this.clientCertificate,
    this.singleLogin = false,
    this.signInMethod,
    this.fleetKind,
    this.fleetReconnect = false,
    this.tailnetEnabled = false,
    this.customHeaders = const <String, String>{},
    this.deploymentToken,
  });

  /// The dashboard address of a [singleLogin] connection.
  String? get singleLoginUrl => singleLogin ? desktopGatewayUrl : null;

  /// Whether a browser (bearer-token) sign-in authenticates this connection.
  bool get usesBrowserSignIn {
    final twin = singleLogin && signInMethod == 'browser';
    final method = signInMethod ?? '';
    if (_hasUnpairedSurrogate(method)) return twin;
    final code = _connPlan(
      () => rust_cm.connBrowserSigninCode(
        singleLogin: singleLogin,
        method: method,
      ),
    );
    if (code != (twin ? 1 : 0)) {
      throw ConnectionPlanError('connBrowserSigninCode payload');
    }
    return twin;
  }

  /// Whether this connection targets the native on-device Hermes runtime on
  /// private loopback. Independent of ephemeral port or worker restarts.
  bool get isLocalDevice {
    final twin = singleLogin && signInMethod == localDeviceSignInMethod;
    final method = signInMethod ?? '';
    if (_hasUnpairedSurrogate(method)) return twin;
    final code = _connPlan(
      () =>
          rust_cm.connLocalDeviceCode(singleLogin: singleLogin, method: method),
    );
    if (code != (twin ? 1 : 0)) {
      throw ConnectionPlanError('connLocalDeviceCode payload');
    }
    return twin;
  }

  /// Whether the dashboard and its `/api/ws` socket can be authenticated:
  /// a proxy in front, stored dashboard credentials, a browser sign-in, or an
  /// open single-login dashboard.
  bool get hasDashboardAuth {
    // Hanya presence flag menyeberang; secret tetap Dart.
    final tokenPresent = deploymentToken?.trim().isNotEmpty == true;
    final userPresent = dashboardUsername?.trim().isNotEmpty == true;
    final passwordPresent = dashboardPassword?.trim().isNotEmpty == true;
    final twin =
        dashboardProxied ||
        singleLogin ||
        tokenPresent ||
        (userPresent && passwordPresent);
    final code = _connPlan(
      () => rust_cm.connDashboardAuthCode(
        proxied: dashboardProxied,
        singleLogin: singleLogin,
        tokenPresent: tokenPresent,
        userPresent: userPresent,
        passwordPresent: passwordPresent,
      ),
    );
    if (code != (twin ? 1 : 0)) {
      throw ConnectionPlanError('connDashboardAuthCode payload');
    }
    return twin;
  }

  String get baseUrl {
    final scheme = useHttps ? 'https' : 'http';
    // Uri omits scheme-default ports; retain the explicit origin contract.
    return '${Uri(scheme: scheme, host: host)}:$port';
  }

  /// Dashboard/API-server topology differs between local LAN and HTTPS proxy
  /// setups. Local Gateway chat connections normally use 8642 while the
  /// dashboard lives on 9119. HTTPS reverse-proxy deployments usually expose
  /// both API surfaces on the same external HTTPS port. An explicit
  /// [dashboardPortOverride] always wins.
  int get dashboardPort {
    final twin = dashboardPortOverride ?? (useHttps ? port : 9119);
    final rust = _connPlan(
      () => rust_cm.connDashboardPort(
        hasOverride: dashboardPortOverride != null,
        overridePort: (dashboardPortOverride ?? 0).toDouble(),
        useHttps: useHttps,
        port: port.toDouble(),
      ),
    );
    if (rust == -1) {
      if (twin >= -2147483648 && twin <= 2147483647 && twin != -1) {
        throw ConnectionPlanError('connDashboardPort decline');
      }
      return twin;
    }
    if (rust != twin) throw ConnectionPlanError('connDashboardPort payload');
    return twin;
  }

  /// Joins a base URL with an optional path prefix, normalising slashes.
  static String joinBaseUrl(String baseUrl, String pathPrefix) {
    var url = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (pathPrefix.isNotEmpty) {
      var prefix = pathPrefix.startsWith('/') ? pathPrefix : '/$pathPrefix';
      prefix = prefix.endsWith('/')
          ? prefix.substring(0, prefix.length - 1)
          : prefix;
      url = '$url$prefix';
    }
    if (_hasUnpairedSurrogate(baseUrl) || _hasUnpairedSurrogate(pathPrefix)) {
      return url;
    }
    final rust = _connPlan(
      () => rust_cm.connJoinBaseUrl(baseUrl: baseUrl, pathPrefix: pathPrefix),
    );
    if (rust != url) throw ConnectionPlanError('connJoinBaseUrl payload');
    return url;
  }

  /// Parses [input] as a URI and extracts host, port, and HTTPS flag.
  ///
  /// When the user provides an explicit port inside the URL (e.g.
  /// `https://example.com:8443`) that port is always used.
  ///
  /// When the URL has no explicit port, [fallbackPort] is used. Callers should
  /// pass the value typed by the user in the Port field, so custom ports (e.g.
  /// 8443, or 8642 over HTTPS) are preserved. Pass `null` when the Port field is
  /// blank: the scheme default is then inferred, `443` for HTTPS and `8642` for
  /// HTTP.
  static NormalizedConnectionHost normalizeHostAndPort(
    String input,
    int? fallbackPort,
  ) {
    var raw = input.trim();
    final twinHttps = raw.toLowerCase().startsWith('https://');
    final twinPort = fallbackPort ?? (twinHttps ? 443 : 8642);
    if (!_hasUnpairedSurrogate(input)) {
      final plan = _connPlan(
        () => rust_cm.connNormalizePlan(
          input: input,
          hasFallback: fallbackPort != null,
          fallbackPort: (fallbackPort ?? 0).toDouble(),
        ),
      );
      if (plan.length == 1 && plan[0] == -1) {
        final trigger =
            _nonAscii(input) ||
            (fallbackPort != null &&
                (fallbackPort < -2147483648 || fallbackPort > 2147483647));
        if (!trigger) {
          throw ConnectionPlanError('connNormalizePlan decline');
        }
      } else if (plan.length != 3 ||
          plan[0] != (twinHttps ? 1 : 0) ||
          plan[1] != twinPort ||
          plan[2] != (raw.isEmpty ? 1 : 0)) {
        throw ConnectionPlanError('connNormalizePlan payload');
      }
    }
    final bool detectedHttps = twinHttps;
    final int inferredPort = twinPort;
    if (raw.isEmpty) {
      return NormalizedConnectionHost(
        host: raw,
        port: inferredPort,
        useHttps: detectedHttps,
      );
    }

    if (!raw.contains('://')) raw = 'http://$raw';
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) {
      return NormalizedConnectionHost(
        host: input.trim(),
        port: inferredPort,
        useHttps: detectedHttps,
      );
    }

    return NormalizedConnectionHost(
      host: uri.host,
      port: uri.hasPort ? uri.port : inferredPort,
      useHttps: detectedHttps || (uri.scheme == 'https'),
    );
  }

  /// Serializes non-secret connection metadata for SharedPreferences.
  ///
  /// [apiKey] and [dashboardPassword] intentionally never cross this boundary;
  /// [ConnectionManager] persists them in the platform secure store instead.
  Map<String, dynamic> toMap() {
    final m = <String, dynamic>{
      'id': id,
      'label': label,
      'host': host,
      'port': port,
      'use_https': useHttps,
      'dashboard_port': dashboardPortOverride,
    };
    final flags = <bool>[
      gatewayPrefix?.isNotEmpty == true,
      dashboardPrefix?.isNotEmpty == true,
      dashboardProxied,
      desktopGatewayUrl?.isNotEmpty == true,
      dashboardUsername?.isNotEmpty == true,
      gatewayProfile?.isNotEmpty == true,
      clientCertificate != null,
      singleLogin,
      fleetReconnect,
      tailnetEnabled,
    ];
    var twinMask = 0;
    for (var i = 0; i < flags.length; i++) {
      if (flags[i]) twinMask |= 1 << i;
    }
    final mask = _connPlan(
      () => rust_cm.connToMapMask(
        gatewayPrefix: flags[0],
        dashboardPrefix: flags[1],
        proxied: flags[2],
        desktopUrl: flags[3],
        username: flags[4],
        profile: flags[5],
        certificate: flags[6],
        singleLogin: flags[7],
        fleetReconnect: flags[8],
        tailnet: flags[9],
      ),
    );
    if (mask != twinMask) {
      throw ConnectionPlanError('connToMapMask payload');
    }
    bool include(int bit, bool original) => original;
    if (include(0, gatewayPrefix != null && gatewayPrefix!.isNotEmpty)) {
      m['gateway_prefix'] = gatewayPrefix;
    }
    if (include(1, dashboardPrefix != null && dashboardPrefix!.isNotEmpty)) {
      m['dashboard_prefix'] = dashboardPrefix;
    }
    if (include(2, dashboardProxied)) {
      m['dashboard_proxied'] = dashboardProxied;
    }
    if (include(
      3,
      desktopGatewayUrl != null && desktopGatewayUrl!.isNotEmpty,
    )) {
      m['desktop_gateway_url'] = desktopGatewayUrl;
    }
    if (include(
      4,
      dashboardUsername != null && dashboardUsername!.isNotEmpty,
    )) {
      m['dashboard_username'] = dashboardUsername;
    }
    if (include(5, gatewayProfile != null && gatewayProfile!.isNotEmpty)) {
      m['gateway_profile'] = gatewayProfile;
    }
    if (include(6, clientCertificate != null)) {
      m['client_certificate'] = clientCertificate!.toJson();
    }
    if (include(7, singleLogin)) {
      m['single_login'] = true;
      if (fleetKind != null) m['fleet_kind'] = fleetKind;
      if (signInMethod != null) m['sign_in_method'] = signInMethod;
    }
    if (include(8, fleetReconnect)) m['fleet_reconnect'] = true;
    if (include(9, tailnetEnabled)) m['tailnet_enabled'] = true;
    return m;
  }

  factory SavedConnection.fromMap(Map<String, dynamic> map) {
    String? optString(String field, Object? v) {
      if (v == null || v is String) return v as String?;
      throw ConnectionPlanError('invalid connection field: $field');
    }

    bool optBool(String field, Object? v, {bool fallback = false}) {
      if (v == null) return fallback;
      if (v is bool) return v;
      throw ConnectionPlanError('invalid connection field: $field');
    }

    String? nonEmpty(Object? v) {
      final s = optString('string', v);
      final trimmed = s?.trim();
      final twin = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
      if (s != null && _hasUnpairedSurrogate(s)) return twin;
      final plan = _connPlan(
        () => rust_cm.connNonEmptyPlan(value: s ?? '', present: s != null),
      );
      if (plan.length == 1 && plan[0] == '-1') {
        if (s == null || !_nonAscii(s)) {
          throw ConnectionPlanError('connNonEmptyPlan decline');
        }
        return twin;
      }
      if (twin == null) {
        if (plan.length != 1 || plan[0] != '0') {
          throw ConnectionPlanError('connNonEmptyPlan payload');
        }
        return null;
      }
      if (plan.length != 2 || plan[0] != '1' || plan[1] != twin) {
        throw ConnectionPlanError('connNonEmptyPlan payload');
      }
      return twin;
    }

    // Secret values never enter Rust; keep the Dart original for these.
    String? nonEmptySecret(Object? v) {
      final s = optString('dashboard_password', v)?.trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    // Tier 15 (integrate29): validate every field before constructing so a
    // malformed saved connection raises a typed ConnectionPlanError instead
    // of a raw TypeError, and a malformed client certificate is never
    // silently dropped (which would disable mTLS).
    final rawId = map['id'];
    final rawLabel = map['label'];
    final rawHost = map['host'];
    if (rawId is! String || rawLabel is! String || rawHost is! String) {
      throw ConnectionPlanError('invalid connection identity');
    }
    final rawPort = map['port'];
    if (rawPort != null && rawPort is! int) {
      throw ConnectionPlanError('invalid connection field: port');
    }
    final rawDashboardPort = map['dashboard_port'];
    if (rawDashboardPort != null && rawDashboardPort is! int) {
      throw ConnectionPlanError('invalid connection field: dashboard_port');
    }
    final rawApiKey = optString('api_key', map['api_key']);
    final rawGatewayPrefix = optString('gateway_prefix', map['gateway_prefix']);
    final rawDashboardPrefix = optString(
      'dashboard_prefix',
      map['dashboard_prefix'],
    );

    final rawCertificate = map['client_certificate'];
    ClientCertificateConfig? certificate;
    if (rawCertificate != null) {
      if (rawCertificate is! Map) {
        throw ConnectionPlanError('invalid client certificate metadata');
      }
      try {
        certificate = ClientCertificateConfig.fromJson(
          Map<String, dynamic>.from(rawCertificate),
        );
      } on ConnectionPlanError {
        rethrow;
      } catch (_) {
        throw ConnectionPlanError('invalid client certificate metadata');
      }
    }

    return SavedConnection(
      id: rawId,
      label: rawLabel,
      host: rawHost,
      port: rawPort ?? 8642,
      // Legacy plaintext fields are accepted only so ConnectionManager can
      // migrate existing installs before rewriting sanitized metadata.
      apiKey: rawApiKey ?? '',
      useHttps: optBool('use_https', map['use_https']),
      gatewayPrefix: rawGatewayPrefix,
      dashboardPrefix: rawDashboardPrefix,
      dashboardProxied: optBool(
        'dashboard_proxied',
        map['dashboard_proxied'],
      ),
      desktopGatewayUrl: nonEmpty(map['desktop_gateway_url']),
      dashboardPortOverride: rawDashboardPort,
      dashboardUsername: nonEmpty(map['dashboard_username']),
      dashboardPassword: nonEmptySecret(map['dashboard_password']),
      gatewayProfile: nonEmpty(map['gateway_profile']),
      clientCertificate: certificate,
      singleLogin: optBool('single_login', map['single_login']),
      signInMethod: nonEmpty(map['sign_in_method']),
      fleetKind: nonEmpty(map['fleet_kind']),
      fleetReconnect: optBool('fleet_reconnect', map['fleet_reconnect']),
      tailnetEnabled: optBool('tailnet_enabled', map['tailnet_enabled']),
    );
  }

  /// Returns a copy with the given fields replaced. Pass `clearDashboard*`
  /// flags to explicitly null out optional fields (since null args can't
  /// distinguish "leave unchanged" from "clear").
  SavedConnection copyWith({
    bool? fleetReconnect,
    bool? tailnetEnabled,
    String? label,
    String? host,
    int? port,
    String? apiKey,
    bool? useHttps,
    String? gatewayPrefix,
    String? dashboardPrefix,
    bool? dashboardProxied,
    String? desktopGatewayUrl,
    int? dashboardPortOverride,
    String? dashboardUsername,
    String? dashboardPassword,
    String? gatewayProfile,
    ClientCertificateConfig? clientCertificate,
    bool? singleLogin,
    String? signInMethod,
    bool clearGatewayPrefix = false,
    bool clearDashboardPrefix = false,
    bool clearDashboardPort = false,
    bool clearDashboardUsername = false,
    bool clearDashboardPassword = false,
    bool clearDesktopGatewayUrl = false,
    bool clearGatewayProfile = false,
    bool clearClientCertificate = false,
    bool clearDeploymentToken = false,
    bool clearCustomHeaders = false,
    Map<String, String>? customHeaders,
    String? deploymentToken,
  }) {
    return SavedConnection(
      id: id,
      label: label ?? this.label,
      host: host ?? this.host,
      port: port ?? this.port,
      apiKey: apiKey ?? this.apiKey,
      useHttps: useHttps ?? this.useHttps,
      gatewayPrefix: clearGatewayPrefix
          ? null
          : (gatewayPrefix ?? this.gatewayPrefix),
      dashboardPrefix: clearDashboardPrefix
          ? null
          : (dashboardPrefix ?? this.dashboardPrefix),
      dashboardProxied: dashboardProxied ?? this.dashboardProxied,
      desktopGatewayUrl: clearDesktopGatewayUrl
          ? null
          : (desktopGatewayUrl ?? this.desktopGatewayUrl),
      dashboardPortOverride: clearDashboardPort
          ? null
          : (dashboardPortOverride ?? this.dashboardPortOverride),
      dashboardUsername: clearDashboardUsername
          ? null
          : (dashboardUsername ?? this.dashboardUsername),
      dashboardPassword: clearDashboardPassword
          ? null
          : (dashboardPassword ?? this.dashboardPassword),
      gatewayProfile: clearGatewayProfile
          ? null
          : (gatewayProfile ?? this.gatewayProfile),
      clientCertificate: clearClientCertificate
          ? null
          : (clientCertificate ?? this.clientCertificate),
      singleLogin: singleLogin ?? this.singleLogin,
      signInMethod: signInMethod ?? this.signInMethod,
      fleetKind: fleetKind,
      fleetReconnect: fleetReconnect ?? this.fleetReconnect,
      tailnetEnabled: tailnetEnabled ?? this.tailnetEnabled,
      customHeaders: clearCustomHeaders
          ? const <String, String>{}
          : (customHeaders ?? this.customHeaders),
      deploymentToken: clearDeploymentToken
          ? null
          : (deploymentToken ?? this.deploymentToken),
    );
  }
}
