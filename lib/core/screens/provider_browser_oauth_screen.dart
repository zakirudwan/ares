/// Phone browser/PKCE completion. Codes and callback URLs live only in this route's
/// memory and the authenticated Hermes request; tokens never enter Ares storage.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import '../models/provider_browser_oauth.dart';
import '../models/provider_oauth.dart';
import '../services/connection_manager.dart';
import '../services/hermes_deeplink.dart';
import '../services/local_runtime_platform.dart';
import '../../src/rust/api/provider_browser_oauth.dart' as rust_pob;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _pobInitStarted = false;
void _noteRustPobFailure() {
  if (!_pobInitStarted) {
    _pobInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _pobBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustPobFailure();
    return fallback();
  }
}

int _pobCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustPobFailure();
    return fallback();
  }
}

enum _BrowserNotice {
  startFailed,
  browserFailed,
  denied,
  expired,
  cancelled,
  hostFailed,
  pollFailed,
  verificationUnavailable,
  modelRefreshFailed,
  connected,
  codeRequired,
}

class ProviderBrowserOAuthScreen extends StatefulWidget {
  final SavedConnection connection;
  final DashboardClient? dashboardClient;
  final OAuthProvider provider;
  final Future<bool> Function(Uri)? openBrowser;
  final HermesDeepLinkService? deepLinks;
  final DashboardClient Function(SavedConnection)? clientFactory;
  final Future<SavedConnection?> Function(SavedConnection)? refreshConnection;

  const ProviderBrowserOAuthScreen({
    required this.connection,
    this.dashboardClient,
    required this.provider,
    this.openBrowser,
    this.deepLinks,
    this.clientFactory,
    this.refreshConnection,
    super.key,
  });

  @override
  State<ProviderBrowserOAuthScreen> createState() =>
      _ProviderBrowserOAuthScreenState();
}

class _ProviderBrowserOAuthScreenState extends State<ProviderBrowserOAuthScreen>
    with WidgetsBindingObserver {
  final _code = TextEditingController();
  late final HermesDeepLinkService _deepLinks;
  late DashboardClient _client;
  late SavedConnection _connection;
  OAuthBrowserSession? _session;
  Timer? _pollTimer;
  Timer? _expiryTimer;
  int _generation = 0;
  bool _foreground = true;
  bool _polling = false;
  bool _submitting = false;
  bool _busy = true;
  bool _approved = false;
  bool _connected = false;
  _BrowserNotice? _message;

  @override
  void initState() {
    super.initState();
    _connection = widget.connection;
    _client = _makeClient(_connection);
    _deepLinks = widget.deepLinks ?? HermesDeepLinkService.shared;
    _deepLinks.pendingOAuthReturn.addListener(_consumeReturn);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  DashboardClient _makeClient(SavedConnection connection) =>
      widget.dashboardClient ??
      widget.clientFactory?.call(connection) ??
      DashboardClient.fromConnection(connection);

  @override
  void didUpdateWidget(covariant ProviderBrowserOAuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final providerChanged = oldWidget.provider.id != widget.provider.id;
    final clientChanged =
        oldWidget.dashboardClient != widget.dashboardClient ||
        oldWidget.connection != widget.connection;
    final embeddedEndpointRotation = _pobBool(
      () => rust_pob.pobEmbeddedRotation(
        clientChanged: clientChanged,
        providerChanged: providerChanged,
        oldLocal: oldWidget.connection.isLocalDevice,
        newLocal: widget.connection.isLocalDevice,
        sameId: oldWidget.connection.id == widget.connection.id,
      ),
      () =>
          clientChanged &&
          !providerChanged &&
          oldWidget.connection.isLocalDevice &&
          widget.connection.isLocalDevice &&
          oldWidget.connection.id == widget.connection.id,
    );
    if (_pobBool(
      () => rust_pob.pobRestartNeeded(
        providerChanged: providerChanged,
        clientChanged: clientChanged,
        embeddedRotation: embeddedEndpointRotation,
      ),
      () => providerChanged || (clientChanged && !embeddedEndpointRotation),
    )) {
      _retire();
      if (_pobBool(
        () => rust_pob.pobCloseOwned(
          hasExternalClient: oldWidget.dashboardClient != null,
        ),
        () => oldWidget.dashboardClient == null,
      )) {
        _client.close();
      }
      _connection = widget.connection;
      _client = _makeClient(_connection);
      _code.clear();
      _approved = false;
      _connected = false;
      unawaited(_start());
    } else if (embeddedEndpointRotation) {
      _connection = widget.connection;
      _rotateEmbeddedClient(closeOld: oldWidget.dashboardClient == null);
    }
    if (oldWidget.deepLinks != widget.deepLinks) {
      (oldWidget.deepLinks ?? HermesDeepLinkService.shared).pendingOAuthReturn
          .removeListener(_consumeReturn);
      _deepLinks = widget.deepLinks ?? HermesDeepLinkService.shared;
      _deepLinks.pendingOAuthReturn.addListener(_consumeReturn);
      _consumeReturn();
    }
  }

  void _rotateEmbeddedClient({required bool closeOld}) {
    // The stable on-device account survives loopback port/token rotation. Keep
    // its Hermes-owned session, fence old I/O, and resume on the new endpoint.
    _generation++;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    final oldClient = _client;
    _client = _makeClient(_connection);
    if (closeOld) oldClient.close();
    _polling = false;
    _submitting = false;
    final session = _session;
    final rotateCode = _pobCode(
      () => rust_pob.pobRotateCode(
        approved: _approved,
        hasSession: session != null,
      ),
      () => _approved ? 0 : (session != null ? 1 : 2),
    );
    if (rotateCode == 0) {
      unawaited(_readback(_generation));
    } else if (rotateCode == 1 && session != null) {
      _consumeReturn();
      unawaited(_poll(_generation, session));
    } else {
      unawaited(_start());
    }
  }

  void _retire() {
    _generation++;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    final session = _session;
    _session = null;
    if (session != null) {
      unawaited(_cancelHost(session.id));
    }
  }

  Future<void> _cancelHost(String sessionId) async {
    try {
      await _client.cancelProviderOAuth(sessionId);
    } catch (_) {
      // Host expiry remains authoritative if the loopback transport is gone.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deepLinks.pendingOAuthReturn.removeListener(_consumeReturn);
    _retire();
    if (widget.dashboardClient == null) _client.close();
    _code.dispose();
    super.dispose();
  }

  bool _current(int generation) => _pobBool(
    () => rust_pob.pobCurrent(
      mounted: mounted,
      generation: generation,
      current: _generation,
    ),
    () => mounted && generation == _generation,
  );

  Future<void> _start() async {
    final generation = ++_generation;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    setState(() {
      _session = null;
      _busy = true;
      _approved = false;
      _connected = false;
      _message = null;
    });
    try {
      final data = await _client.startProviderOAuth(
        widget.provider.id,
        mobileBrowserReturn: _connection.isLocalDevice,
      );
      final session = OAuthBrowserSession.fromJson(data);
      if (!_current(generation)) {
        await _cancelHost(session.id);
        return;
      }
      setState(() {
        _session = session;
        _busy = false;
      });
      _expiryTimer = Timer(session.lifetime, () {
        if (_current(generation) && identical(_session, session)) {
          unawaited(_finish(_BrowserNotice.expired, cancel: true));
        }
      });
      _schedulePoll(generation);
      _consumeReturn();
    } catch (_) {
      if (!_current(generation)) return;
      setState(() {
        _busy = false;
        _message = _BrowserNotice.startFailed;
      });
    }
  }

  void _schedulePoll(int generation) {
    _pollTimer?.cancel();
    final session = _session;
    if (session == null) return;
    if (!_pobBool(
      () => rust_pob.pobSchedulePoll(
        hasSession: true,
        foreground: _foreground,
        polling: _polling,
        submitting: _submitting,
      ),
      () => _foreground && !_polling && !_submitting,
    )) {
      return;
    }
    _pollTimer = Timer(
      session.pollInterval,
      () => unawaited(_poll(generation, session)),
    );
  }

  Future<void> _poll(int generation, OAuthBrowserSession session) async {
    final current = _current(generation);
    final sameSession = current && identical(_session, session);
    if (!_pobBool(
      () => rust_pob.pobPollEntry(
        current: current,
        sameSession: sameSession,
        polling: sameSession && _polling,
        submitting: sameSession && !_polling && _submitting,
      ),
      () => current && sameSession && !_polling && !_submitting,
    )) {
      return;
    }
    _polling = true;
    var retainSession = false;
    try {
      final data = await _client.pollProviderOAuth(
        widget.provider.id,
        session.id,
      );
      if (!_current(generation) || !identical(_session, session)) return;
      switch (parseOAuthStatus(data, session.id)) {
        case OAuthLoginStatus.pending:
          _schedulePoll(generation);
        case OAuthLoginStatus.approved:
          await _approval(generation);
        case OAuthLoginStatus.denied:
          await _finish(_BrowserNotice.denied, cancel: true);
        case OAuthLoginStatus.expired:
          await _finish(_BrowserNotice.expired, cancel: true);
        case OAuthLoginStatus.cancelled:
          await _finish(_BrowserNotice.cancelled);
        case OAuthLoginStatus.error:
          await _finish(_BrowserNotice.hostFailed, cancel: true);
      }
    } catch (_) {
      // A Custom Tab return can drop this status read while the host finishes
      // the callback and rotates its loopback endpoint. Keep the same session
      // for the next poll. Denial, expiry, and explicit host errors still end it.
      final current = _current(generation);
      if (_pobBool(
        () => rust_pob.pobRetainSession(
          current: current,
          sameSession: current && identical(_session, session),
        ),
        () => current && identical(_session, session),
      )) {
        retainSession = true;
      }
    } finally {
      if (_pobBool(
        () =>
            rust_pob.pobClearFlag(generation: generation, current: _generation),
        () => generation == _generation,
      )) {
        _polling = false;
      }
    }
    if (retainSession) _schedulePoll(generation);
  }

  Future<void> _approval(int generation) async {
    if (!_current(generation)) return;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    setState(() {
      _session = null;
      _approved = true;
      _busy = true;
      _message = null;
    });
    await _readback(generation);
  }

  Future<void> _readback(int generation) async {
    if (!_current(generation)) return;
    setState(() => _busy = true);
    try {
      final catalog = await _client.getProviderOAuthCatalog();
      if (!_current(generation)) return;
      final rows = catalog['providers'];
      if (rows is! List) throw const FormatException('Missing catalog');
      final matches = rows
          .whereType<Map>()
          .map((row) => OAuthProvider.fromJson(Map<String, dynamic>.from(row)))
          .where((provider) => provider.id == widget.provider.id)
          .toList();
      final single = matches.length == 1;
      final statusKnown = single && matches.single.statusKnown;
      if (!_pobBool(
        () => rust_pob.pobCatalogConfirmed(
          matchCount: matches.length,
          statusKnown: statusKnown,
          loggedIn: statusKnown && matches.single.loggedIn,
        ),
        () => single && statusKnown && matches.single.loggedIn,
      )) {
        throw const FormatException('Account status unconfirmed');
      }
      if (!_current(generation)) return;
      setState(() => _connected = true);
      try {
        // Refresh through the same scoped dashboard after the credential is durable.
        await _client.getModelOptions();
        if (!_current(generation)) return;
        setState(() {
          _message = _BrowserNotice.connected;
          _busy = false;
        });
      } catch (_) {
        if (!_current(generation)) return;
        setState(() {
          _message = _BrowserNotice.modelRefreshFailed;
          _busy = false;
        });
      }
    } catch (_) {
      if (!_current(generation)) return;
      setState(() {
        _message = _BrowserNotice.verificationUnavailable;
        _busy = false;
      });
    }
  }

  Future<void> _finish(_BrowserNotice notice, {bool cancel = false}) async {
    final session = _session;
    final generation = ++_generation;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    if (mounted) {
      setState(() {
        _session = null;
        _busy = false;
        _message = notice;
      });
    }
    if (_pobBool(
          () => rust_pob.pobCancelHost(
            cancel: cancel,
            hasSession: session != null,
          ),
          () => cancel && session != null,
        ) &&
        session != null) {
      await _cancelHost(session.id);
    }
    // Keep the local generation fence monotonic even if cancellation is slow.
    assert(generation == _generation);
  }

  Future<void> _submit(String value) async {
    final session = _session;
    if (session == null) return;
    if (!_pobBool(
      () => rust_pob.pobSubmitEntry(hasSession: true, submitting: _submitting),
      () => !_submitting,
    )) {
      return;
    }
    final cleaned = value.trim();
    if (_pobBool(
      () => rust_pob.pobCodeRejected(length: cleaned.length),
      () => cleaned.isEmpty || cleaned.length > 16384,
    )) {
      setState(() => _message = _BrowserNotice.codeRequired);
      return;
    }
    final generation = _generation;
    _pollTimer?.cancel();
    _submitting = true;
    _code.clear();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await _client.submitProviderOAuth(
        widget.provider.id,
        session.id,
        cleaned,
      );
      if (!_current(generation) || !identical(_session, session)) return;
      final statusCode = switch (result['status']) {
        'approved' => 0,
        'denied' => 1,
        'expired' => 2,
        'cancelled' => 3,
        'pending' => 4,
        _ => 6,
      };
      final submitCode = _pobCode(
        () => rust_pob.pobSubmitCode(
          statusCode: statusCode,
          ok: statusCode == 0 && result['ok'] == true,
        ),
        () => statusCode == 0 && result['ok'] == true
            ? 0
            : statusCode >= 1 && statusCode <= 4
            ? statusCode
            : 5,
      );
      switch (submitCode) {
        case 0:
          await _approval(generation);
        case 1:
          await _finish(_BrowserNotice.denied, cancel: true);
        case 2:
          await _finish(_BrowserNotice.expired, cancel: true);
        case 3:
          await _finish(_BrowserNotice.cancelled);
        case 4:
          _schedulePoll(generation);
        default:
          await _finish(_BrowserNotice.hostFailed, cancel: true);
      }
    } catch (_) {
      // Returning from a Custom Tab can race the embedded runtime's loopback resume.
      // Keep the server session: its callback may already have completed. The next
      // bounded poll performs approval/readback; persistent failures still offer Retry.
      if (_current(generation) && identical(_session, session)) {
        setState(() => _busy = false);
        _schedulePoll(generation);
      }
    } finally {
      if (generation == _generation) {
        _submitting = false;
        if (_current(generation) && _session != null) {
          setState(() => _busy = false);
          _schedulePoll(generation);
        }
      }
    }
  }

  void _consumeReturn() {
    final session = _session;
    if (session == null) return;
    if (!_pobBool(
      () =>
          rust_pob.pobConsumeReturn(hasSession: true, submitting: _submitting),
      () => !_submitting,
    )) {
      return;
    }
    final raw = _deepLinks.takeProviderOAuthReturn(session.id);
    if (raw != null) unawaited(_submit(raw));
  }

  Future<void> _openBrowser() async {
    final session = _session;
    if (session == null) return;
    try {
      // No gateway credentials, cookies, custom headers or tokens cross to the browser.
      final opened =
          await (widget.openBrowser?.call(session.authorizationUrl) ??
              launchUrl(
                session.authorizationUrl,
                // Keep the return in Ares's task via an Android Custom Tab.
                mode: LaunchMode.inAppBrowserView,
              ));
      if (!opened) throw StateError('Browser unavailable');
    } catch (_) {
      if (_pobBool(
        () => rust_pob.pobBrowserFailedNotice(
          mounted: mounted,
          sameSession: mounted && identical(_session, session),
        ),
        () => mounted && identical(_session, session),
      )) {
        setState(() => _message = _BrowserNotice.browserFailed);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = _pobBool(
      () => rust_pob.pobForeground(
        lifecycleCode: state == AppLifecycleState.resumed ? 0 : 1,
      ),
      () => state == AppLifecycleState.resumed,
    );
    if (!_foreground) {
      _pollTimer?.cancel();
      return;
    }
    unawaited(_resume());
  }

  Future<void> _resume() async {
    final captured = _connection;
    if (captured.isLocalDevice) {
      try {
        final current =
            await (widget.refreshConnection?.call(captured) ??
                LocalRuntimeController.instance.refreshLiveConnection(
                  captured,
                ));
        if (!mounted || !identical(_connection, captured)) return;
        final portChanged = current != null && current.port != captured.port;
        if (_pobBool(
              () => rust_pob.pobResumeRotate(
                hasCurrent: current != null,
                portChanged: portChanged,
                tokenChanged:
                    current != null &&
                    !portChanged &&
                    current.deploymentToken != captured.deploymentToken,
              ),
              () =>
                  current != null &&
                  (portChanged ||
                      current.deploymentToken != captured.deploymentToken),
            ) &&
            current != null) {
          _connection = current;
          _rotateEmbeddedClient(closeOld: widget.dashboardClient == null);
          return;
        }
      } catch (_) {
        // The bounded poll below retains the existing retry/failure behavior.
      }
    }
    _consumeReturn();
    final generation = _generation;
    final session = _session;
    if (_pobBool(
      () => rust_pob.pobResumePoll(
        hasSession: true,
        polling: _polling,
        submitting: _submitting,
      ),
      () => session != null && !_polling && !_submitting,
    )) {
      unawaited(_poll(generation, session!));
    }
  }

  void _retry() {
    final code = _pobCode(
      () => rust_pob.pobRetryCode(approved: _approved),
      () => _approved ? 0 : 1,
    );
    if (code == 0) {
      unawaited(_readback(_generation));
    } else {
      unawaited(_start());
    }
  }

  String _notice(_BrowserNotice notice) => switch (notice) {
    _BrowserNotice.startFailed => context.l10n.provider_oauth_start_failed,
    _BrowserNotice.browserFailed => context.l10n.provider_oauth_browser_failed,
    _BrowserNotice.denied => context.l10n.provider_oauth_denied,
    _BrowserNotice.expired => context.l10n.provider_oauth_expired,
    _BrowserNotice.cancelled => context.l10n.provider_oauth_cancelled,
    _BrowserNotice.hostFailed => context.l10n.provider_oauth_host_failed,
    _BrowserNotice.pollFailed => context.l10n.provider_oauth_poll_failed,
    _BrowserNotice.verificationUnavailable =>
      context.l10n.provider_oauth_verification_unavailable,
    _BrowserNotice.modelRefreshFailed =>
      context.l10n.provider_oauth_model_refresh_failed,
    _BrowserNotice.connected => context.l10n.provider_oauth_connected,
    _BrowserNotice.codeRequired => context.l10n.provider_oauth_code_required,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.provider_oauth_title)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.l10n.provider_oauth_browser_instruction(widget.provider.name),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_message case final message?) ...[
          Text(_notice(message), key: const ValueKey('browser-oauth-message')),
          if (_pobBool(
            () => rust_pob.pobRetryVisible(
              isConnectedNotice: message == _BrowserNotice.connected,
            ),
            () => message != _BrowserNotice.connected,
          ))
            TextButton(
              onPressed: _busy ? null : _retry,
              child: Text(context.l10n.provider_oauth_retry),
            ),
        ],
        if (_session case final session?)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.provider_oauth_complete(widget.provider.name),
                  ),
                  if (_pobBool(
                    () => rust_pob.pobAnthropicInstruction(
                      isAnthropic: widget.provider.id == 'anthropic',
                    ),
                    () => widget.provider.id == 'anthropic',
                  ))
                    Text(context.l10n.provider_oauth_anthropic_instruction),
                  Text(session.authorizationUrl.host),
                  Text(context.l10n.provider_oauth_waiting),
                  TextButton(
                    onPressed: _openBrowser,
                    child: Text(context.l10n.provider_oauth_open_browser),
                  ),
                  TextField(
                    key: const ValueKey('provider-oauth-code'),
                    controller: _code,
                    autocorrect: false,
                    enableSuggestions: false,
                    obscureText: true,
                    maxLength: 16384,
                    decoration: InputDecoration(
                      labelText: context.l10n.provider_oauth_paste_label,
                    ),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : () => _submit(_code.text),
                    child: Text(context.l10n.provider_oauth_submit_code),
                  ),
                  TextButton(
                    onPressed: () =>
                        _finish(_BrowserNotice.cancelled, cancel: true),
                    child: Text(context.l10n.provider_oauth_cancel),
                  ),
                ],
              ),
            ),
          ),
        if (_connected)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.provider_oauth_done),
          ),
      ],
    ),
  );
}
