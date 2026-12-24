/// Phone browser/PKCE completion. Codes and callback URLs live only in this route's
/// memory and the authenticated Hermes request; tokens never enter Ares storage.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../desktop/desktop_os.dart';
import '../l10n/l10n.dart';
import '../models/provider_browser_oauth.dart';
import '../models/provider_oauth.dart';
import '../services/connection_manager.dart';
import '../services/hermes_deeplink.dart';
import '../services/local_runtime_platform.dart';
import '../../src/rust/api/provider_browser_oauth.dart' as rust_pob;

final class _PobPlanError extends StateError {
  _PobPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _pobBool(bool Function() call) {
  try {
    return call();
  } on DesktopOsPlanError {
    rethrow;
  } catch (e) {
    throw _PobPlanError('provider_browser_oauth plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _pobCode(int Function() call, int max) {
  final int v;
  try {
    v = call();
  } on DesktopOsPlanError {
    rethrow;
  } catch (e) {
    throw _PobPlanError('provider_browser_oauth plan failed: $e');
  }
  if (v < 0 || v > max) {
    throw _PobPlanError('provider_browser_oauth plan out-of-range: $v');
  }
  return v;
}

/// Custom Tabs keep the Android/iOS return in Ares's task. Desktop runners
/// use their default browser; url_launcher has no in-app browser view there.
/// The mode decision itself lives in Rust (`pobLaunchModeCode`).
LaunchMode providerOAuthBrowserLaunchMode() => switch (_pobCode(
  () => rust_pob.pobLaunchModeCode(desktop: isDesktopOs),
  1,
)) {
  0 => LaunchMode.externalApplication,
  _ => LaunchMode.inAppBrowserView,
};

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
  bool _readingBack = false;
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
    );
    if (_pobBool(
      () => rust_pob.pobRestartNeeded(
        providerChanged: providerChanged,
        clientChanged: clientChanged,
        embeddedRotation: embeddedEndpointRotation,
      ),
    )) {
      final closeOwned = _pobBool(
        () => rust_pob.pobCloseOwned(
          hasExternalClient: oldWidget.dashboardClient != null,
        ),
      );
      _retire();
      if (closeOwned) {
        _client.close();
      }
      _connection = widget.connection;
      _client = _makeClient(_connection);
      _code.clear();
      _approved = false;
      _connected = false;
      unawaited(_start());
    } else if (embeddedEndpointRotation) {
      _rotateEmbeddedClient(
        closeOld: oldWidget.dashboardClient == null,
        connection: widget.connection,
      );
    }
    if (oldWidget.deepLinks != widget.deepLinks) {
      (oldWidget.deepLinks ?? HermesDeepLinkService.shared).pendingOAuthReturn
          .removeListener(_consumeReturn);
      _deepLinks = widget.deepLinks ?? HermesDeepLinkService.shared;
      _deepLinks.pendingOAuthReturn.addListener(_consumeReturn);
      _consumeReturn();
    }
  }

  void _rotateEmbeddedClient({
    required bool closeOld,
    required SavedConnection connection,
  }) {
    // The stable on-device account survives loopback port/token rotation. Keep
    // its Hermes-owned session, fence old I/O, and resume on the new endpoint.
    final session = _session;
    final rotateCode = _pobCode(
      () => rust_pob.pobRotateCode(
        approved: _approved,
        hasSession: session != null,
      ),
      2,
    );
    _connection = connection;
    _generation++;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    final oldClient = _client;
    _client = _makeClient(_connection);
    if (closeOld) oldClient.close();
    _polling = false;
    _submitting = false;
    _readingBack = false;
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

  bool _plainCurrent(int generation) => mounted && generation == _generation;

  bool _current(int generation) => _pobBool(
    () => rust_pob.pobCurrent(
      mounted: mounted,
      generation: generation,
      current: _generation,
    ),
  );

  Future<void> _start() async {
    final generation = ++_generation;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    _readingBack = false;
    // Every superseded in-flight poll/submit skips its own flag reset
    // behind the bumped fence; clear both here so this new session's
    // scheduler can run. _rotateEmbeddedClient mirrors this reset for the
    // resume path that skips _start.
    _polling = false;
    _submitting = false;
    setState(() {
      _session = null;
      _busy = true;
      _approved = false;
      _connected = false;
      _message = null;
    });
    OAuthBrowserSession? created;
    try {
      final data = await _client.startProviderOAuth(
        widget.provider.id,
        mobileBrowserReturn: _connection.isLocalDevice,
      );
      final session = OAuthBrowserSession.fromJson(data);
      created = session;
      if (!_current(generation)) {
        await _cancelHost(session.id);
        return;
      }
      setState(() {
        _session = session;
        _busy = false;
      });
      _expiryTimer = Timer(session.lifetime, () {
        if (_plainCurrent(generation) && identical(_session, session)) {
          unawaited(_finish(_BrowserNotice.expired, cancel: true));
        }
      });
      _schedulePoll(generation);
      _consumeReturn();
    } on _PobPlanError {
      if (created != null && !identical(_session, created)) {
        unawaited(_cancelHost(created.id));
      }
      if (_plainCurrent(generation)) setState(() => _busy = false);
      rethrow;
    } on OAuthUrlPlanError {
      if (_plainCurrent(generation)) setState(() => _busy = false);
      rethrow;
    } catch (_) {
      if (!_plainCurrent(generation)) return;
      setState(() {
        _busy = false;
        _message = _BrowserNotice.startFailed;
      });
    }
  }

  void _schedulePoll(int generation) {
    final session = _session;
    final allowed =
        session != null &&
        _pobBool(
          () => rust_pob.pobSchedulePoll(
            hasSession: true,
            foreground: _foreground,
            polling: _polling,
            submitting: _submitting,
          ),
        );
    _pollTimer?.cancel();
    if (!allowed) {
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
    } on _PobPlanError {
      rethrow;
    } on OAuthUrlPlanError {
      rethrow;
    } catch (_) {
      // A Custom Tab return can drop this status read while the host finishes
      // the callback and rotates its loopback endpoint. Keep the same session
      // for the next poll. Denial, expiry, and explicit host errors still end it.
      final current = _plainCurrent(generation);
      if (_pobBool(
        () => rust_pob.pobRetainSession(
          current: current,
          sameSession: current && identical(_session, session),
        ),
      )) {
        retainSession = true;
      }
    } finally {
      if (generation == _generation) {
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

  /// One durable account read. Plan failures stay fail-loud; every other
  /// failure (transport, missing/unconfirmed catalog row) is simply
  /// "not confirmed yet" so the caller may retry once.
  Future<bool> _confirmAccount(int generation) async {
    try {
      final catalog = await _client.getProviderOAuthCatalog();
      if (!_current(generation)) return false;
      final rows = catalog['providers'];
      if (rows is! List) return false;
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
      )) {
        return false;
      }
      if (!_current(generation)) return false;
      setState(() => _connected = true);
      return true;
    } on _PobPlanError {
      rethrow;
    } on OAuthUrlPlanError {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  Future<void> _readback(int generation) async {
    if (!_pobBool(
      () => rust_pob.pobReadbackEntry(
        current: _current(generation),
        readingBack: _readingBack,
      ),
    )) {
      return;
    }
    _readingBack = true;
    try {
      var confirmed = false;
      // Belt: Rust gate decides retry; Dart cap stops a Rust regression
      // from looping forever.
      for (var attempt = 0; attempt < 2 && !confirmed; attempt++) {
        if (attempt != 0) {
          // Returning from a Custom Tab can race the local runtime's resume.
          // Retry the durable account read once before showing an error.
          await Future<void>.delayed(const Duration(milliseconds: 750));
        }
        if (!_current(generation)) return;
        setState(() {
          _busy = true;
          _message = null;
        });
        confirmed = await _confirmAccount(generation);
        if (!_current(generation)) return;
        if (!_pobBool(
          () =>
              rust_pob.pobReadbackRetry(attempt: attempt, confirmed: confirmed),
        )) {
          break;
        }
      }
      if (!_current(generation)) return;
      if (!confirmed) {
        setState(() {
          _message = _BrowserNotice.verificationUnavailable;
          _busy = false;
        });
        return;
      }
      try {
        // Refresh through the same scoped dashboard after the credential is durable.
        await _client.getModelOptions();
        if (!_current(generation)) return;
        setState(() {
          _message = _BrowserNotice.connected;
          _busy = false;
        });
      } on _PobPlanError {
        if (_plainCurrent(generation)) setState(() => _busy = false);
        rethrow;
      } on OAuthUrlPlanError {
        if (_plainCurrent(generation)) setState(() => _busy = false);
        rethrow;
      } catch (_) {
        if (!_plainCurrent(generation)) return;
        setState(() {
          _message = _BrowserNotice.modelRefreshFailed;
          _busy = false;
        });
      }
    } on _PobPlanError {
      if (_plainCurrent(generation)) setState(() => _busy = false);
      rethrow;
    } on OAuthUrlPlanError {
      if (_plainCurrent(generation)) setState(() => _busy = false);
      rethrow;
    } finally {
      var clear = false;
      try {
        clear = _pobBool(
          () => rust_pob.pobClearFlag(
            generation: generation,
            current: _generation,
          ),
        );
      } finally {
        // Even if the gate throws, never leave this generation's flag stuck.
        if (clear || generation == _generation) _readingBack = false;
      }
    }
  }

  Future<void> _finish(_BrowserNotice notice, {bool cancel = false}) async {
    final session = _session;
    final cancelHost =
        _pobBool(
          () => rust_pob.pobCancelHost(
            cancel: cancel,
            hasSession: session != null,
          ),
        ) &&
        session != null;
    final generation = ++_generation;
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    // The generation bump fences any in-flight readback, whose finally
    // will not clear the flag for the new generation; clear it here so
    // resume/retry are not blocked by a stale guard.
    _readingBack = false;
    if (mounted) {
      setState(() {
        _session = null;
        _busy = false;
        _message = notice;
      });
    }
    if (cancelHost) {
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
    )) {
      return;
    }
    final cleaned = value.trim();
    if (_pobBool(() => rust_pob.pobCodeRejected(length: cleaned.length))) {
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
    var planFailed = false;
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
        5,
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
    } on _PobPlanError {
      planFailed = true;
      if (_plainCurrent(generation)) setState(() => _busy = false);
      rethrow;
    } on OAuthUrlPlanError {
      planFailed = true;
      if (_plainCurrent(generation)) setState(() => _busy = false);
      rethrow;
    } catch (_) {
      // Returning from a Custom Tab can race the embedded runtime's loopback resume.
      // Keep the server session: its callback may already have completed. The next
      // bounded poll performs approval/readback; persistent failures still offer Retry.
      if (_plainCurrent(generation) && identical(_session, session)) {
        setState(() => _busy = false);
        _schedulePoll(generation);
      }
    } finally {
      if (generation == _generation) {
        _submitting = false;
        if (_plainCurrent(generation) && _session != null) {
          setState(() => _busy = false);
          if (!planFailed) _schedulePoll(generation);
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
                mode: providerOAuthBrowserLaunchMode(),
              ));
      if (!opened) throw StateError('Browser unavailable');
    } on _PobPlanError {
      rethrow;
    } on DesktopOsPlanError {
      rethrow;
    } catch (_) {
      if (mounted && identical(_session, session)) {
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
            ) &&
            current != null) {
          _rotateEmbeddedClient(
            closeOld: widget.dashboardClient == null,
            connection: current,
          );
          return;
        }
      } on _PobPlanError {
        rethrow;
      } on OAuthUrlPlanError {
        rethrow;
      } catch (_) {
        // The bounded poll below retains the existing retry/failure behavior.
      }
    }
    _consumeReturn();
    final generation = _generation;
    // Once connected, resume must not re-read (no sequential loop, and a
    // transient catalog failure must not overwrite the Connected notice).
    if (_pobBool(
      () => rust_pob.pobResumeReadback(
        approved: _approved,
        readingBack: _readingBack,
        connected: _connected,
      ),
    )) {
      // A readback that raced the browser return must recover on resume too.
      unawaited(_readback(generation));
      return;
    }
    final session = _session;
    if (_pobBool(
      () => rust_pob.pobResumePoll(
        hasSession: session != null,
        polling: _polling,
        submitting: _submitting,
      ),
    )) {
      unawaited(_poll(generation, session!));
    }
  }

  void _retry() {
    final code = _pobCode(() => rust_pob.pobRetryCode(approved: _approved), 1);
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
        if (_busy)
          LinearProgressIndicator(semanticsLabel: context.l10n.loading),
        if (_message case final message?) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              _notice(message),
              key: const ValueKey('browser-oauth-message'),
            ),
          ),
          if (_pobBool(
            () => rust_pob.pobRetryVisible(
              isConnectedNotice: message == _BrowserNotice.connected,
            ),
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
