/// Host-managed device authorization; no provider tokens enter device storage.
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/provider_oauth.dart';
import '../l10n/l10n.dart';
import '../services/connection_manager.dart';
import '../services/desktop_gateway_client.dart';
import '../services/local_runtime_platform.dart';
import '../services/provider_oauth_flow_store.dart';
import 'provider_browser_oauth_screen.dart';
import '../../src/rust/api/provider_oauth_screen.dart' as rust_pos;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _posNativeFailed = false;
void _posNoteFailure(Object error) {
  if (_posNativeFailed) return;
  _posNativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _posNativeFailed = false;
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) _posNativeFailed = false;
      });
}

bool _posBool(bool Function() call, bool Function() fallback) {
  if (_posNativeFailed) return fallback();
  try {
    return call();
  } catch (e) {
    _posNoteFailure(e);
    return fallback();
  }
}

void _ignorePreferenceWrite(Future<void> operation) {
  unawaited(operation.catchError((Object _) {}));
}

enum _OAuthNotice {
  transportInitFailed,
  httpsRequired,
  authRequired,
  catalogFailed,
  expired,
  startFailed,
  checkingAccount,
  verificationUnavailable,
  connected,
  denied,
  cancelled,
  hostFailed,
  pollFailed,
  browserFailed,
}

class ProviderOAuthScreen extends StatefulWidget {
  final SavedConnection connection;
  final DashboardClient? dashboardClient;
  final Future<bool> Function(Uri)? openBrowser;
  final VoidCallback? onProviderChanged;
  final ProviderOAuthFlowStore? flowStore;
  final DashboardClient Function(SavedConnection)? browserClientFactory;
  const ProviderOAuthScreen({
    required this.connection,
    this.dashboardClient,
    this.openBrowser,
    this.onProviderChanged,
    this.flowStore,
    this.browserClientFactory,
    super.key,
  });
  static final _mountedFlowKeys = <String>{};
  static bool hasMountedFlow(String key) => _mountedFlowKeys.contains(key);

  @override
  State<ProviderOAuthScreen> createState() => _ProviderOAuthScreenState();
}

class _ProviderOAuthScreenState extends State<ProviderOAuthScreen>
    with WidgetsBindingObserver {
  DashboardClient? _client;
  List<OAuthProvider> _providers = const [];
  OAuthDeviceSession? _session;
  OAuthProvider? _provider;
  Future<void>? _starting;
  OAuthDeviceSession? _polling;
  Timer? _pollTimer;
  int _pollTransportFailures = 0;
  Timer? _expiryTimer;
  int _generation = 0;
  bool _loading = true;
  bool _busy = false;
  bool _foreground = true;
  _OAuthNotice? _unavailable;
  _OAuthNotice? _message;
  bool _cancellationUnconfirmed = false;
  bool _copied = false;
  ModalRoute<void>? _route;

  String? get _flowKey => widget.flowStore?.keyFor(widget.connection);

  @override
  void initState() {
    super.initState();
    final key = _flowKey;
    if (_posBool(
      () => rust_pos.posHasKey(hasKey: key != null),
      () => key != null,
    )) {
      ProviderOAuthScreen._mountedFlowKeys.add(key!);
    }
    WidgetsBinding.instance.addObserver(this);
    _connect();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  void _connect() {
    try {
      final origin = Uri.parse(
        DesktopGatewayClient.normalizedGatewayBaseUrl(widget.connection),
      );
      _client =
          widget.dashboardClient ??
          DashboardClient(
            host: origin.host,
            port: origin.port,
            useHttps: _posBool(
              () => rust_pos.posHttpsScheme(isHttps: origin.scheme == 'https'),
              () => origin.scheme == 'https',
            ),
            pathPrefix:
                _posBool(
                  () => rust_pos.posPathPrefixEmpty(isRoot: origin.path == '/'),
                  () => origin.path == '/',
                )
                ? ''
                : origin.path,
            proxied: widget.connection.dashboardProxied,
            username: widget.connection.dashboardUsername,
            password: widget.connection.dashboardPassword,
            gatewayProfile: widget.connection.gatewayProfile,
            clientCertificate: widget.connection.clientCertificate,
            deploymentToken: widget.connection.deploymentToken,
            customHeaders: widget.connection.customHeaders,
          );
      _unavailable = switch (_client!.providerOAuthUnavailableReason) {
        OAuthTransportUnavailableReason.httpsRequired =>
          _OAuthNotice.httpsRequired,
        OAuthTransportUnavailableReason.authenticationRequired =>
          _OAuthNotice.authRequired,
        null => null,
      };
    } catch (_) {
      _unavailable = _OAuthNotice.transportInitFailed;
    }
    if (_posBool(
      () => rust_pos.posUnavailable(hasUnavailable: _unavailable != null),
      () => _unavailable != null,
    )) {
      _loading = false;
    } else {
      unawaited(_loadCatalog());
    }
  }

  @override
  void didUpdateWidget(covariant ProviderOAuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldLocal = oldWidget.connection.isLocalDevice;
    final newLocal = widget.connection.isLocalDevice;
    final idEqual = oldWidget.connection.id == widget.connection.id;
    final sameDevice = _posBool(
      () => rust_pos.posSameDevice(
        oldLocal: oldLocal,
        newLocal: newLocal,
        idEqual: idEqual,
      ),
      () => oldLocal && newLocal && idEqual,
    );
    if (sameDevice) {
      // A parent rebuild, including a loopback port/token rotation while the
      // browser is open, must not cancel the device session. The credential
      // is often already saved by the time this screen hears about it.
      final portDiffers = oldWidget.connection.port != widget.connection.port;
      final tokenDiffers =
          oldWidget.connection.deploymentToken !=
          widget.connection.deploymentToken;
      final endpointMoved = _posBool(
        () => rust_pos.posEndpointMoved(
          portDiffers: portDiffers,
          tokenDiffers: tokenDiffers,
        ),
        () => portDiffers || tokenDiffers,
      );
      final identicalClient = identical(
        oldWidget.dashboardClient,
        widget.dashboardClient,
      );
      final clientMoved = _posBool(
        () => rust_pos.posClientMoved(identicalClient: identicalClient),
        () => !identicalClient,
      );
      final adoptClient = _posBool(
        () => rust_pos.posAdoptClient(
          clientMoved: clientMoved,
          hasClient: widget.dashboardClient != null,
        ),
        () => clientMoved && widget.dashboardClient != null,
      );
      if (adoptClient) {
        _generation++;
        _pollTimer?.cancel();
        _polling = null;
        _client = widget.dashboardClient;
      } else if (_posBool(
        () => rust_pos.posBindEndpoint(
          clientAdopted: adoptClient,
          endpointMoved: endpointMoved,
        ),
        () => !adoptClient && endpointMoved,
      )) {
        _bindOwnedClient(widget.connection);
      }
      final session = _session;
      if (_posBool(
        () => rust_pos.posPollForeground(
          foreground: _foreground,
          hasSession: session != null,
        ),
        () => _foreground && session != null,
      )) {
        unawaited(_poll(_generation, session!));
      }
      return;
    }
    final connectionDiffers = oldWidget.connection != widget.connection;
    final clientDiffers = oldWidget.dashboardClient != widget.dashboardClient;
    if (_posBool(
      () => rust_pos.posWidgetChanged(
        connectionDiffers: connectionDiffers,
        clientDiffers: clientDiffers,
      ),
      () => connectionDiffers || clientDiffers,
    )) {
      final oldKey = oldWidget.flowStore?.keyFor(oldWidget.connection);
      if (_posBool(
        () => rust_pos.posHasKey(hasKey: oldKey != null),
        () => oldKey != null,
      )) {
        ProviderOAuthScreen._mountedFlowKeys.remove(oldKey);
      }
      final newKey = _flowKey;
      if (_posBool(
        () => rust_pos.posHasKey(hasKey: newKey != null),
        () => newKey != null,
      )) {
        ProviderOAuthScreen._mountedFlowKeys.add(newKey!);
      }
      _retire(
        close: oldWidget.dashboardClient == null,
        store: oldWidget.flowStore,
        connection: oldWidget.connection,
      );
      _providers = const [];
      _provider = null;
      _message = null;
      _cancellationUnconfirmed = false;
      _unavailable = null;
      _loading = true;
      _busy = false;
      _connect();
    }
  }

  // Capture the OLD authority. A late start is cancelled before closing its
  // owned client, never via the replacement connection/profile.
  void _retire({
    required bool close,
    bool preserve = false,
    ProviderOAuthFlowStore? store,
    SavedConnection? connection,
  }) {
    _generation++;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    final client = _client;
    final session = _session;
    final starting = _starting;
    final providerId = _provider?.id;
    _session = null;
    _starting = null;
    _client = null;
    if (_posBool(
      () => rust_pos.posClearStore(preserve: preserve, hasStore: true),
      () => !preserve,
    )) {
      final effectiveStore = store ?? widget.flowStore;
      final effectiveConnection = connection ?? widget.connection;
      if (_posBool(
        () => rust_pos.posClearStore(
          preserve: preserve,
          hasStore: effectiveStore != null,
        ),
        () => !preserve && effectiveStore != null,
      )) {
        _ignorePreferenceWrite(
          effectiveStore!.clear(
            effectiveConnection,
            providerId: providerId,
            sessionId: session?.id,
          ),
        );
      }
    }
    unawaited(() async {
      if (_posBool(
        () => rust_pos.posCancelOnRetire(
          preserve: preserve,
          hasSession: session != null,
          hasClient: client != null,
        ),
        () => !preserve && session != null && client != null,
      )) {
        await _cancelHost(client!, session!.id);
      }
      await starting;
      if (_posBool(
        () => rust_pos.posCloseClient(close: close, hasClient: client != null),
        () => close && client != null,
      )) {
        client!.close();
      }
    }());
  }

  @override
  void dispose() {
    final key = _flowKey;
    if (_posBool(
      () => rust_pos.posHasKey(hasKey: key != null),
      () => key != null,
    )) {
      ProviderOAuthScreen._mountedFlowKeys.remove(key);
    }
    WidgetsBinding.instance.removeObserver(this);
    // Removing the entire app/activity tree is not a route cancellation. Keep
    // the host session for cold restoration; an intentional pop still retires
    // it because this route is no longer current by the time it is disposed.
    final preserve = _posBool(
      () => rust_pos.posPreserveDispose(
        hasStore: widget.flowStore != null,
        routeCurrent: _route?.isCurrent ?? false,
      ),
      () => widget.flowStore != null && (_route?.isCurrent ?? false),
    );
    _retire(close: widget.dashboardClient == null, preserve: preserve);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _posBool(
      () => rust_pos.posForeground(resumed: state == AppLifecycleState.resumed),
      () => state == AppLifecycleState.resumed,
    );
    if (!_foreground) {
      _pollTimer?.cancel();
      return;
    }
    // Opening the external browser pauses the app. Read the live loopback
    // endpoint, then the status, immediately. A dropped poll is not a failed
    // login: the host often finishes and stores the credential while this
    // screen is paused.
    unawaited(_resumeAfterBrowser());
  }

  Future<void> _resumeAfterBrowser() async {
    if (widget.connection.isLocalDevice) {
      try {
        final current = await LocalRuntimeController.instance
            .refreshLiveConnection(widget.connection);
        if (!mounted) return;
        final portDiffers =
            current != null && current.port != widget.connection.port;
        final tokenDiffers =
            current != null &&
            current.deploymentToken != widget.connection.deploymentToken;
        if (_posBool(
          () => rust_pos.posResumeBind(
            hasCurrent: current != null,
            portDiffers: portDiffers,
            tokenDiffers: tokenDiffers,
          ),
          () => current != null && (portDiffers || tokenDiffers),
        )) {
          _bindOwnedClient(current!);
        }
      } catch (_) {
        // Keep the existing client. A later catalog read can still see a
        // credential the host already stored.
      }
    }
    final session = _session;
    if (_posBool(
      () => rust_pos.posResumePoll(
        foreground: _foreground,
        hasSession: session != null,
        alreadyPolling: identical(_polling, session),
      ),
      () => _foreground && session != null && !identical(_polling, session),
    )) {
      unawaited(_poll(_generation, session!, fromResume: true));
    }
  }

  void _bindOwnedClient(SavedConnection connection) {
    final replacement = DashboardClient.fromConnection(connection);
    final previous = _client;
    _generation++;
    _pollTimer?.cancel();
    _polling = null;
    _client = replacement;
    if (_posBool(
      () => rust_pos.posClosePrevious(
        owned: widget.dashboardClient == null,
        hasPrevious: previous != null,
        identicalClient: identical(previous, replacement),
      ),
      () =>
          widget.dashboardClient == null &&
          previous != null &&
          !identical(previous, replacement),
    )) {
      previous!.close();
    }
  }

  bool _current(int generation) {
    final generationEqual = generation == _generation;
    return _posBool(
      () => rust_pos.posCurrent(
        mounted: mounted,
        generationEqual: generationEqual,
      ),
      () => mounted && generationEqual,
    );
  }

  Future<void> _loadCatalog() async {
    final generation = _generation;
    try {
      final data = await _client!.getProviderOAuthCatalog();
      final rows = data['providers'];
      if (rows is! List) throw const FormatException('Missing catalog');
      final providers = rows
          .map(
            (row) =>
                OAuthProvider.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
      if (!_current(generation)) return;
      setState(() {
        _providers = providers;
        _loading = false;
      });
      _restorePendingFlow(generation);
    } catch (_) {
      if (!_current(generation)) return;
      setState(() {
        _loading = false;
        _unavailable = _OAuthNotice.catalogFailed;
      });
    }
  }

  bool _phoneBrowser(OAuthProvider provider) {
    final pkceFlow = provider.flow == 'pkce';
    return _posBool(
      () => rust_pos.posPhoneBrowser(
        localDevice: widget.connection.isLocalDevice,
        pkceFlow: pkceFlow,
      ),
      () => widget.connection.isLocalDevice && pkceFlow,
    );
  }

  bool _disabled(OAuthProvider provider) {
    final hasReason = provider.disabledReason != null;
    final phoneBrowser = _phoneBrowser(provider);
    return _posBool(
      () => rust_pos.posDisabled(
        hasReason: hasReason,
        phoneBrowser: phoneBrowser,
      ),
      () => hasReason && !phoneBrowser,
    );
  }

  String? _phoneRequirement(OAuthProvider provider) {
    if (!_posBool(
      () => rust_pos.posPhoneRequirement(
        localDevice: widget.connection.isLocalDevice,
        disabled: _disabled(provider),
      ),
      () => widget.connection.isLocalDevice && _disabled(provider),
    )) {
      return null;
    }
    return switch (provider.id) {
      'qwen-oauth' => context.l10n.provider_oauth_qwen_discontinued,
      'claude-code' => context.l10n.provider_oauth_claude_code_required,
      _ => context.l10n.provider_oauth_computer_required(
        provider.cliCommand ?? 'hermes auth add ${provider.id}',
      ),
    };
  }

  Future<void> _openPhoneBrowser(OAuthProvider provider) async {
    if (_posBool(
      () => rust_pos.posOpenBlocked(busy: _busy, hasSession: _session != null),
      () => _busy || _session != null,
    )) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final connected = await Navigator.of(context, rootNavigator: true)
        .push<bool>(
          MaterialPageRoute(
            builder: (_) => ProviderBrowserOAuthScreen(
              connection: widget.connection,
              clientFactory: widget.browserClientFactory,
              provider: provider,
              openBrowser: widget.openBrowser,
            ),
          ),
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (_posBool(
      () => rust_pos.posConnectedReload(connectedTrue: connected == true),
      () => connected == true,
    )) {
      unawaited(_loadCatalog());
    }
  }

  void _restorePendingFlow(int generation) {
    final store = widget.flowStore;
    if (_posBool(
      () => rust_pos.posRestoreBlocked(
        hasStore: store != null,
        current: _current(generation),
        busy: _busy,
        hasSession: _session != null,
        hasProvider: _provider != null,
      ),
      () =>
          store == null ||
          !_current(generation) ||
          _busy ||
          _session != null ||
          _provider != null,
    )) {
      return;
    }
    final pending = store!.read(widget.connection);
    if (pending == null) return;
    final matches = _providers
        .where((provider) => provider.id == pending.providerId)
        .toList();
    final hasDisabledReason =
        matches.length == 1 && matches.single.disabledReason != null;
    if (_posBool(
      () => rust_pos.posRestoreInvalid(
        matchCount: matches.length,
        hasDisabledReason: hasDisabledReason,
      ),
      () => matches.length != 1 || hasDisabledReason,
    )) {
      _ignorePreferenceWrite(
        store.clear(widget.connection, providerId: pending.providerId),
      );
      return;
    }
    final provider = matches.single;
    final session = pending.session;
    if (session == null) {
      // The process may have died while the host start request was in flight.
      // No session was durably known, so restart that explicit provider intent.
      _start(provider);
      return;
    }
    setState(() {
      _provider = provider;
      _session = session;
      _message = null;
      _busy = false;
      _copied = false;
    });
    _armSession(generation, session);
    if (_posBool(
      () =>
          rust_pos.posPollForeground(foreground: _foreground, hasSession: true),
      () => _foreground,
    )) {
      unawaited(_poll(generation, session));
    }
  }

  void _armSession(int generation, OAuthDeviceSession session) {
    _expiryTimer?.cancel();
    _expiryTimer = Timer(session.lifetime, () {
      if (_posBool(
        () => rust_pos.posPollForeground(
          foreground: _current(generation),
          hasSession: identical(_session, session),
        ),
        () => _current(generation) && identical(_session, session),
      )) {
        unawaited(_finish(_OAuthNotice.expired, cancel: true));
      }
    });
    _schedulePoll(generation);
  }

  void _start(OAuthProvider provider) {
    if (_phoneBrowser(provider)) {
      unawaited(_openPhoneBrowser(provider));
      return;
    }
    if (_posBool(
      () => rust_pos.posStartBlocked(
        busy: _busy,
        hasSession: _session != null,
        disabled: _disabled(provider),
      ),
      () => _busy || _session != null || _disabled(provider),
    )) {
      return;
    }
    final store = widget.flowStore;
    if (_posBool(
      () => rust_pos.posHasKey(hasKey: store != null),
      () => store != null,
    )) {
      _ignorePreferenceWrite(store!.begin(widget.connection, provider.id));
    }
    setState(() {
      _busy = true;
      _message = null;
      _cancellationUnconfirmed = false;
      _copied = false;
      _provider = provider;
    });
    final generation = _generation;
    final client = _client!;
    final flight = _startSession(provider, client, generation);
    _starting = flight;
    unawaited(
      flight.whenComplete(() {
        if (_posBool(
          () => rust_pos.posClientMoved(
            identicalClient: !identical(_starting, flight),
          ),
          () => identical(_starting, flight),
        )) {
          _starting = null;
        }
      }),
    );
  }

  Future<void> _startSession(
    OAuthProvider provider,
    DashboardClient client,
    int generation,
  ) async {
    String? sessionId;
    try {
      final data = await client.startProviderOAuth(provider.id);
      final rawId = data['session_id'];
      final validId =
          rawId is String && OAuthDeviceSession.validSessionId(rawId);
      if (_posBool(
        () => rust_pos.posValidSessionId(
          isString: rawId is String,
          valid: validId,
        ),
        () => validId,
      )) {
        sessionId = rawId as String;
      }
      if (!_posBool(
        () => rust_pos.posCurrent(
          mounted: mounted,
          generationEqual: generation == _generation,
        ),
        () => _current(generation),
      )) {
        if (_posBool(
          () => rust_pos.posHasKey(hasKey: sessionId != null),
          () => sessionId != null,
        )) {
          await _cancelHost(client, sessionId!);
        }
        return;
      }
      final session = OAuthDeviceSession.fromJson(data);
      final store = widget.flowStore;
      if (store != null) {
        _ignorePreferenceWrite(
          store.save(widget.connection, provider.id, session),
        );
      }
      setState(() {
        _session = session;
        _busy = false;
      });
      _armSession(generation, session);
    } catch (_) {
      if (sessionId != null) await _cancelHost(client, sessionId);
      if (!_current(generation)) return;
      final store = widget.flowStore;
      if (store != null) {
        _ignorePreferenceWrite(
          store.clear(widget.connection, providerId: provider.id),
        );
      }
      setState(() {
        _busy = false;
        _message = _OAuthNotice.startFailed;
      });
    }
  }

  void _schedulePoll(int generation) {
    _pollTimer?.cancel();
    final session = _session;
    if (_posBool(
      () => rust_pos.posScheduleBlocked(
        hasSession: session != null,
        foreground: _foreground,
        alreadyPolling: identical(_polling, session),
      ),
      () => session == null || !_foreground || identical(_polling, session),
    )) {
      return;
    }
    _pollTimer = Timer(
      session!.pollInterval,
      () => unawaited(_poll(generation, session)),
    );
  }

  Future<void> _poll(
    int generation,
    OAuthDeviceSession session, {
    bool fromResume = false,
  }) async {
    if (_posBool(
      () => rust_pos.posPollBlocked(
        current: _current(generation),
        identicalSession: identical(_session, session),
        alreadyPolling: identical(_polling, session),
      ),
      () =>
          !_current(generation) ||
          !identical(_session, session) ||
          identical(_polling, session),
    )) {
      return;
    }
    _polling = session;
    try {
      final data = await _client!.pollProviderOAuth(_provider!.id, session.id);
      if (identical(_polling, session)) _polling = null;
      if (!_current(generation) || !identical(_session, session)) return;
      final status = parseOAuthStatus(data, session.id);
      _pollTransportFailures = 0;
      switch (status) {
        case OAuthLoginStatus.pending:
          _schedulePoll(generation);
        case OAuthLoginStatus.approved:
          await _refreshAfterApproval(generation);
        case OAuthLoginStatus.denied:
          await _finish(_OAuthNotice.denied, cancel: true);
        case OAuthLoginStatus.expired:
          await _finish(_OAuthNotice.expired, cancel: true);
        case OAuthLoginStatus.cancelled:
          await _finish(_OAuthNotice.cancelled);
        case OAuthLoginStatus.error:
          // Nous can persist the credential and then report the device
          // session as error (timeout, consumed code, a dropped poller).
          // The saved login is the result; do not tell the user to start again.
          if (!await _adoptSavedLogin(generation)) {
            await _finish(_OAuthNotice.hostFailed, cancel: true);
          }
      }
    } catch (_) {
      if (_current(generation) && identical(_session, session)) {
        if (await _adoptSavedLogin(generation)) return;
        // The check that runs as the browser closes is the one that drops.
        // Retry it once. Any other failure still ends the attempt immediately.
        if (_posBool(
          () => rust_pos.posRetryResume(
            fromResume: fromResume,
            failures: _pollTransportFailures,
          ),
          () => fromResume && _pollTransportFailures < 1,
        )) {
          _pollTransportFailures++;
          _polling = null;
          _schedulePoll(generation);
          return;
        }
        final restore = widget.flowStore != null;
        await _finish(
          _OAuthNotice.pollFailed,
          cancel: !restore,
          preservePending: restore,
        );
      }
    } finally {
      if (identical(_polling, session)) _polling = null;
    }
  }

  /// The host's provider catalog is the durable result. A device session can
  /// end in `error` or its status request can throw after Nous has already
  /// stored the credential. That must show Connected, not "start again".
  Future<bool> _adoptSavedLogin(int generation) async {
    final providerId = _provider?.id;
    final client = _client;
    if (_posBool(
      () => rust_pos.posAdoptBlocked(
        hasProvider: providerId != null,
        hasClient: client != null,
        current: _current(generation),
      ),
      () => providerId == null || client == null || !_current(generation),
    )) {
      return false;
    }
    try {
      final catalog = await client!.getProviderOAuthCatalog();
      if (!_current(generation) || _provider?.id != providerId) return false;
      final rows = catalog['providers'];
      if (rows is! List) return false;
      final saved = rows.whereType<Map>().any((row) {
        final provider = OAuthProvider.fromJson(Map<String, dynamic>.from(row));
        final idEqual = provider.id == providerId;
        return _posBool(
          () => rust_pos.posSavedLogin(
            idEqual: idEqual,
            statusKnown: provider.statusKnown,
            loggedIn: provider.loggedIn,
          ),
          () => idEqual && provider.statusKnown && provider.loggedIn,
        );
      });
      if (!_posBool(() => rust_pos.posHasKey(hasKey: saved), () => saved)) {
        return false;
      }
    } catch (_) {
      return false;
    }
    if (!_current(generation)) return false;
    await _refreshAfterApproval(generation);
    return true;
  }

  Future<void> _refreshAfterApproval(int generation) async {
    final client = _client!;
    final providerId = _provider!.id;
    await _finish(
      _OAuthNotice.checkingAccount,
      keepBusy: true,
      preservePending: true,
    );
    if (!_current(generation)) return;
    try {
      // OAuth-scoped transport rejects redirects and retains profile/auth/mTLS.
      // Generic inventory/analytics reads do not establish account identity.
      final catalog = await client.getProviderOAuthCatalog();
      if (!_current(generation)) return;
      final rows = catalog['providers'];
      if (rows is! List) throw const FormatException('Missing catalog');
      final providers = rows
          .map(
            (row) =>
                OAuthProvider.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
      final matches = providers.where((p) => p.id == providerId).toList();
      final statusKnown = matches.length == 1 && matches.single.statusKnown;
      final loggedIn = matches.length == 1 && matches.single.loggedIn;
      if (_posBool(
        () => rust_pos.posAccountUnconfirmed(
          matchCount: matches.length,
          statusKnown: statusKnown,
          loggedIn: loggedIn,
        ),
        () => matches.length != 1 || !statusKnown || !loggedIn,
      )) {
        throw const FormatException('Account status unconfirmed');
      }
      // Approved sessions retain historical account_email after host account
      // replacement. Replaying one cannot verify the current account, even
      // alongside logged_in:true. Keep approval distinct from identity proof.
      if (!_current(generation)) return;
      setState(() {
        _providers = providers;
        _message = _OAuthNotice.connected;
        _busy = false;
      });
      final store = widget.flowStore;
      if (store != null) {
        _ignorePreferenceWrite(
          store.clear(widget.connection, providerId: providerId),
        );
      }
      // The host has confirmed credentials. Do not infer an account identity,
      // but do invalidate model discovery through the account that signed in.
      widget.onProviderChanged?.call();
    } catch (_) {
      if (!_current(generation)) return;
      // Approval is durable on the host. A transient catalog/readback failure
      // (notably while a local runtime changes its loopback endpoint on
      // resume) must not erase the restorable session before Connected.
      setState(() {
        // Do not retain a pre-approval logged-in snapshot on failed readback.
        _providers = const [];
        _message = _OAuthNotice.verificationUnavailable;
        _busy = false;
      });
    }
  }

  Future<void> _cancelHost(DashboardClient client, String id) async {
    try {
      await client.cancelProviderOAuth(id);
    } catch (_) {
      // Best effort on a lost transport; host expiry remains authoritative.
    }
  }

  Future<void> _finish(
    _OAuthNotice message, {
    bool cancel = false,
    bool keepBusy = false,
    bool preservePending = false,
  }) async {
    final session = _session;
    final client = _client;
    final generation = _generation;
    final providerId = _provider?.id;
    final store = widget.flowStore;
    if (_posBool(
      () => rust_pos.posFinishClear(
        preservePending: preservePending,
        hasStore: store != null,
      ),
      () => !preservePending && store != null,
    )) {
      _ignorePreferenceWrite(
        store!.clear(
          widget.connection,
          providerId: providerId,
          sessionId: session?.id,
        ),
      );
    }
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    setState(() {
      _session = null;
      _busy = _posBool(
        () => rust_pos.posFinishBusy(cancel: cancel, keepBusy: keepBusy),
        () => cancel || keepBusy,
      );
      _message = message;
      _cancellationUnconfirmed = false;
    });
    if (_posBool(
      () => rust_pos.posFinishCancel(
        cancel: cancel,
        hasSession: session != null,
        hasClient: client != null,
      ),
      () => cancel && session != null && client != null,
    )) {
      try {
        await client!.cancelProviderOAuth(session!.id);
      } catch (_) {
        if (_current(generation)) {
          setState(() {
            _cancellationUnconfirmed = true;
          });
        }
      }
    }
    if (_current(generation)) {
      setState(() {
        _busy = keepBusy;
      });
    }
  }

  Future<void> _openBrowser() async {
    final session = _session;
    final generation = _generation;
    if (session == null) return;
    try {
      // Only the provider HTTPS URL goes to the OS browser. No cookie, gateway
      // password, bearer token, client certificate or custom headers are sent.
      final opened =
          await (widget.openBrowser?.call(session.verificationUrl) ??
              launchUrl(
                session.verificationUrl,
                mode: LaunchMode.externalApplication,
              ));
      if (!opened) throw StateError('Browser unavailable');
    } catch (_) {
      if (_current(generation) && identical(_session, session)) {
        setState(() {
          _message = _OAuthNotice.browserFailed;
          _cancellationUnconfirmed = false;
        });
      }
    }
  }

  Future<void> _copyCode() async {
    final session = _session;
    if (session == null) return;
    await Clipboard.setData(ClipboardData(text: session.userCode));
    if (!mounted || !identical(_session, session)) return;
    setState(() => _copied = true);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.code_copied)));
  }

  bool get _canRetry {
    final retryableNotice = const {
      _OAuthNotice.startFailed,
      _OAuthNotice.expired,
      _OAuthNotice.denied,
      _OAuthNotice.cancelled,
      _OAuthNotice.hostFailed,
      _OAuthNotice.pollFailed,
    }.contains(_message);
    return _posBool(
      () => rust_pos.posCanRetry(
        busy: _busy,
        hasSession: _session != null,
        hasProvider: _provider != null,
        retryableNotice: retryableNotice,
      ),
      () => !_busy && _session == null && _provider != null && retryableNotice,
    );
  }

  String _notice(_OAuthNotice notice) => switch (notice) {
    _OAuthNotice.transportInitFailed =>
      context.l10n.provider_oauth_transport_init_failed,
    _OAuthNotice.httpsRequired => context.l10n.provider_oauth_https_required,
    _OAuthNotice.authRequired => context.l10n.provider_oauth_auth_required,
    _OAuthNotice.catalogFailed => context.l10n.provider_oauth_catalog_failed,
    _OAuthNotice.expired => context.l10n.provider_oauth_expired,
    _OAuthNotice.startFailed => context.l10n.provider_oauth_start_failed,
    _OAuthNotice.checkingAccount =>
      context.l10n.provider_oauth_checking_account,
    _OAuthNotice.verificationUnavailable =>
      context.l10n.provider_oauth_verification_unavailable,
    _OAuthNotice.connected => context.l10n.ng_connected,
    _OAuthNotice.denied => context.l10n.provider_oauth_denied,
    _OAuthNotice.cancelled => context.l10n.provider_oauth_cancelled,
    _OAuthNotice.hostFailed => context.l10n.provider_oauth_host_failed,
    _OAuthNotice.pollFailed => context.l10n.provider_oauth_poll_failed,
    _OAuthNotice.browserFailed => context.l10n.provider_oauth_browser_failed,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.provider_oauth_title)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(context.l10n.provider_oauth_intro),
        Text(context.l10n.provider_oauth_defaults_notice),
        if (_loading) const LinearProgressIndicator(),
        if (_unavailable case final reason?) ...[
          Text(_notice(reason)),
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    setState(() {
                      _loading = true;
                      _unavailable = null;
                    });
                    if (_client == null) {
                      _connect();
                    } else {
                      unawaited(_loadCatalog());
                    }
                  },
            child: Text(context.l10n.provider_oauth_retry),
          ),
        ],
        if (_message case final message?) ...[
          Text(
            _cancellationUnconfirmed
                ? context.l10n.provider_oauth_cancellation_unconfirmed(
                    _notice(message),
                  )
                : _notice(message),
          ),
          if (_canRetry)
            TextButton(
              key: const ValueKey('provider-oauth-retry'),
              onPressed: () => _start(_provider!),
              child: Text(context.l10n.provider_oauth_retry),
            ),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_session case final session?)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.provider_oauth_complete(_provider!.name)),
                  Text(context.l10n.provider_oauth_code_instruction),
                  const SizedBox(height: 8),
                  SelectableText(
                    session.userCode,
                    key: const ValueKey('provider-oauth-user-code'),
                    style: const TextStyle(
                      fontFamily: 'GeistMono',
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('provider-oauth-copy-code'),
                    onPressed: _copyCode,
                    icon: Icon(_copied ? Icons.check : Icons.copy_outlined),
                    label: Text(
                      _copied
                          ? context.l10n.code_copied
                          : context.l10n.copy_code,
                    ),
                  ),
                  Text(session.verificationUrl.host),
                  Text(context.l10n.provider_oauth_waiting),
                  TextButton(
                    onPressed: _openBrowser,
                    child: Text(context.l10n.provider_oauth_open_browser),
                  ),
                  TextButton(
                    onPressed: () => unawaited(
                      _finish(_OAuthNotice.cancelled, cancel: true),
                    ),
                    child: Text(context.l10n.provider_oauth_cancel),
                  ),
                ],
              ),
            ),
          ),
        for (final provider in _providers)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    provider.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    provider.loggedIn
                        ? context.l10n.ng_connected
                        : provider.statusKnown
                        ? context.l10n.provider_oauth_signed_out
                        : context.l10n.provider_oauth_account_status_unknown,
                  ),
                  if (provider.loggedIn)
                    Text(context.l10n.provider_oauth_credentials_unverified),
                  if (_phoneRequirement(provider) case final requirement?)
                    Text(requirement)
                  else if (_disabled(provider))
                    Text(context.l10n.provider_oauth_cli_required),
                  FilledButton(
                    onPressed:
                        _posBool(
                          () => rust_pos.posStartEnabled(
                            unavailable: _unavailable != null,
                            busy: _busy,
                            hasSession: _session != null,
                            disabled: _disabled(provider),
                          ),
                          () =>
                              _unavailable == null &&
                              !_busy &&
                              _session == null &&
                              !_disabled(provider),
                        )
                        ? () => _start(provider)
                        : null,
                    child: Text(
                      provider.loggedIn
                          ? context.l10n.provider_oauth_sign_in_again
                          : context.l10n.provider_oauth_sign_in,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
