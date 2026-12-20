// Kyllene-style onboarding: one dashboard address, one sign-in.
//
// Step 1 tests the address (`/api/status`) and shows what the gateway offers;
// it can find dashboards on the local network and store a Cloudflare Access
// service token. Step 2 signs in with a username/password or in the browser,
// picks a profile when the dashboard hosts several, and saves the connection.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/connection_manager.dart';
import '../../core/services/dashboard_api_client.dart';
import '../../core/services/gateway_headers.dart';
import '../../core/services/hermes_sign_in.dart';
import '../../core/services/lan_discovery_service.dart';
import '../../core/services/local_runtime_platform.dart';
import '../../core/utils/session_sources.dart' show SessionSourcesPlanError;
import '../nextgen_preferences.dart';
import '../theme/nextgen_theme.dart';
import 'brand.dart' show NgSetupBrandHeader;
import 'certificate_picker.dart';
import 'cloud_providers_page.dart';
import 'local_runtime_screen.dart';
import 'widgets.dart';
import '../nextgen_l10n.dart';
import '../../src/rust/api/connect_screen.dart' as rust_cs;
import '../../core/widgets/a11y_controls.dart';

final class _CsPlanError extends StateError {
  _CsPlanError(super.message);
}

int _csRaw(Object Function() call) {
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    throw _CsPlanError('connect_screen.dart plan failed: $e');
  }
}

int _csCode(Object Function() call, int max) {
  final code = _csRaw(call);
  if (code < 0 || code > max) {
    throw _CsPlanError(
      'connect_screen.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

bool _csBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _CsPlanError('connect_screen.dart plan failed: $e');
  }
}

/// Connect screen decisions live in Rust (`rust/src/api/connect_screen.rs`);
/// Rust-only plans: native failure or decline throws loud.

/// Header semantics with the original-case label (WCAG 1.3.1).
Widget _csHeaderText(String text, TextStyle style, {TextAlign? textAlign}) =>
    Semantics(
      header: true,
      label: text,
      child: ExcludeSemantics(
        child: Text(text, textAlign: textAlign, style: style),
      ),
    );

class NgConnectScreen extends StatefulWidget {
  const NgConnectScreen({
    super.key,
    required this.connManager,
    required this.onConnected,
    this.existing,
    this.initialAddress,
    this.initialLabel,
    this.fleetEnrollment = false,
    this.firstRun = true,
    this.onCancel,
    this.localRuntime,
  });

  final ConnectionManager connManager;
  final ValueChanged<SavedConnection> onConnected;
  final LocalRuntimeController? localRuntime;

  /// A saved connection to sign in to again (address pre-filled).
  final SavedConnection? existing;

  /// Credential-free suggestion. Unlike a saved account, never auto-probe it.
  final Uri? initialAddress;
  final String? initialLabel;
  final bool fleetEnrollment;
  final bool firstRun;
  final VoidCallback? onCancel;

  @override
  State<NgConnectScreen> createState() => _NgConnectScreenState();
}

class _NgConnectScreenState extends State<NgConnectScreen> {
  final _address = TextEditingController();
  final _clientId = TextEditingController();
  final _clientSecret = TextEditingController();
  final _customHeaders = TextEditingController();
  final _deploymentToken = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();

  bool _testing = false;
  ProbeResult? _probe;
  String? _addressError;
  bool _showAccess = false;
  bool _showCustomHeaders = false;
  bool _showCertificate = false;
  bool _showTokenField = false;
  late final NgCertificateController _certificate = NgCertificateController(
    initial: widget.existing?.clientCertificate,
  );
  bool _signInStep = false;
  bool _signingIn = false;
  bool _waitingForBrowser = false;
  String? _signInError;
  bool _obscure = true;
  bool _obscureToken = true;
  String? _profile;
  // Set once signed in on a gateway whose status probe hid its profiles.
  SavedConnection? _pendingProfileChoice;
  Future<SavedConnection> Function(String?)? _persistPending;
  List<String> _signedInProfiles = const [];

  @override
  void initState() {
    super.initState();
    _certificate.addListener(_onCertificate);
    final localCtrl = widget.localRuntime ?? LocalRuntimeController.instance;
    if (_csBool(
      () => rust_cs.csRefreshLocal(
        isLocalBuild: isLocalRuntimeBuild,
        hasLocalCtrl: widget.localRuntime != null,
      ),
    )) {
      unawaited(localCtrl.refresh());
    }
    final existing = widget.existing;
    if (widget.initialAddress != null) {
      _address.text = widget.initialAddress.toString();
    }
    if (existing != null) {
      _address.text =
          existing.singleLoginUrl ??
          existing.desktopGatewayUrl ??
          existing.baseUrl;
      _username.text = existing.dashboardUsername ?? '';
      _customHeaders.text = headersBlockFromMap(existing.customHeaders);
      final showMask = _csCode(
        () => rust_cs.csShowMask(
          headersNonEmpty: existing.customHeaders.isNotEmpty,
          methodIsToken: existing.signInMethod == 'token',
          tokenNonEmpty: existing.deploymentToken?.isNotEmpty == true,
          certPresent: existing.clientCertificate != null,
        ),
        7,
      );
      _showCustomHeaders = showMask & 1 != 0;
      _deploymentToken.text = existing.deploymentToken ?? '';
      _showTokenField = showMask & 2 != 0;
      _showCertificate = showMask & 4 != 0;
      _profile = existing.gatewayProfile;
      WidgetsBinding.instance.addPostFrameCallback((_) => _test());
    }
  }

  void _onCertificate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _certificate.removeListener(_onCertificate);
    for (final c in [
      _address,
      _clientId,
      _clientSecret,
      _customHeaders,
      _deploymentToken,
      _username,
      _password,
    ]) {
      c.dispose();
    }
    _certificate.dispose();
    super.dispose();
  }

  GatewayUrl? get _url => switch (_probe) {
    final ProbeResult p => p.url,
    null => null,
  };

  GatewayStatus? get _status => switch (_probe) {
    ProbeReachable(:final status) => status,
    _ => null,
  };

  /// The pending choice belongs to one probe and sign-in. Leaving the step
  /// or testing another address must not keep it: the sign-in view would
  /// otherwise offer the old gateway's profiles and connect the old gateway.
  void _clearPendingProfileChoice() {
    _pendingProfileChoice = null;
    _persistPending = null;
    _signedInProfiles = const [];
  }

  Future<void> _test() async {
    FocusScope.of(context).unfocus();
    final GatewayUrl url;
    try {
      url = GatewayUrl.parse(_address.text);
    } on InvalidGatewayUrlException catch (e) {
      setState(() => _addressError = e.toString());
      return;
    }
    final id = _clientId.text.trim();
    final secret = _clientSecret.text.trim();
    final accessCode = _csCode(
      () => rust_cs.csAccessCode(
        idEmpty: id.isEmpty,
        secretEmpty: secret.isEmpty,
      ),
      2,
    );
    if (accessCode == 0) {
      setState(() => _addressError = ngL.ng_enter_both_the_client_id_and);
      return;
    }
    final ParsedRemoteHeaders parsedHeaders;
    try {
      parsedHeaders = parseRemoteHeadersBlock(_customHeaders.text);
    } on GatewayHeadersPlanError {
      setState(() {
        _addressError = ngL.ng_custom_headers_help;
        _showCustomHeaders = true;
      });
      return;
    }
    if (accessCode == 1) {
      await HermesSignInVault.instance.setAccessToken(
        url.canonical,
        AccessToken(id, secret),
      );
      _clientId.clear();
      _clientSecret.clear();
    }
    if (_csBool(
      () =>
          rust_cs.csHeadersBlocked(problemCount: parsedHeaders.problems.length),
    )) {
      setState(() {
        _addressError = describeHeaderIssue(ngL, parsedHeaders.issues.first);
        _showCustomHeaders = true;
      });
      return;
    }
    setState(() {
      _addressError = null;
      _testing = true;
      _probe = null;
      _clearPendingProfileChoice();
    });
    final ProbeResult result;
    try {
      result = await GatewayProbe().probe(
        url,
        certificate: _certificate.config,
        customHeaders: parsedHeaders.headers,
      );
    } on GatewayHeadersPlanError {
      if (mounted) setState(() => _testing = false);
      rethrow;
    }
    if (!mounted) return;
    final profiles = _status?.profiles ?? const [];
    final int probeMask;
    try {
      probeMask = _csCode(
        () => rust_cs.csProbeMask(
          accessBlocked: result is ProbeAccessBlocked,
          certRequired: result is ProbeClientCertRequired,
          profilePresent: _profile != null,
          profilesNonEmpty: profiles.isNotEmpty,
          containsProfile: profiles.contains(_profile),
        ),
        7,
      );
    } on _CsPlanError {
      // Plain fence: testing spinner never sticks.
      if (mounted) setState(() => _testing = false);
      rethrow;
    }
    setState(() {
      _testing = false;
      _probe = result;
      if (probeMask & 1 != 0) _showAccess = true;
      if (probeMask & 2 != 0) _showCertificate = true;
      if (probeMask & 4 != 0) _profile = null;
    });
  }

  /// Profiles from the authenticated API and the one holding the user's
  /// visible chats, when that is clear. Best effort for network failure:
  /// it keeps what the probe offered; a Rust plan failure throws loud.
  Future<(List<String>, String?)> _profilesAndOwner(
    SavedConnection saved,
    List<String> probed, {
    bool countChats = true,
  }) async {
    final client = DashboardApiClient.fromConnection(saved);
    try {
      final profiles =
          _csBool(() => rust_cs.csUseProbed(probedCount: probed.length))
          ? probed
          : await client.listProfiles();
      if (!_csBool(
        () => rust_cs.csCountChats(
          profileCount: profiles.length,
          countFlag: countChats,
        ),
      )) {
        return (profiles, null);
      }
      try {
        final owner = profileHoldingVisibleChats(
          await client.visibleChatCounts(profiles),
        );
        return (profiles, owner);
      } on SessionSourcesPlanError {
        rethrow;
      } catch (_) {
        // A failed count must not cost the chooser the profiles we have.
        return (profiles, null);
      }
    } on _CsPlanError {
      rethrow;
    } on SessionSourcesPlanError {
      rethrow;
    } catch (_) {
      return (probed, null);
    } finally {
      client.close();
    }
  }

  Future<void> _findOnNetwork() async {
    final picked = await showNgSheet<DiscoveredHermesServer>(
      context,
      builder: (_) => _DiscoverySheet(
        known: knownDiscoveryTargets(widget.connManager.getConnections()),
      ),
    );
    if (picked == null || !mounted) return;
    _address.text = picked.connectionUrl;
    await _test();
  }

  Map<String, String> get _customHeadersMap =>
      parseRemoteHeadersBlock(_customHeaders.text).headers;

  bool get _customHeadersPresent {
    try {
      return _customHeadersMap.isNotEmpty;
    } on GatewayHeadersPlanError {
      return false;
    }
  }

  Map<String, String>? _headersOrError() {
    try {
      return _customHeadersMap;
    } on GatewayHeadersPlanError {
      setState(() {
        _signInError = ngL.ng_custom_headers_help;
        _showCustomHeaders = true;
      });
      return null;
    }
  }

  Future<void> _save(String method) async {
    final url = _url!;
    // Validate headers before the certificate commit side effect.
    final Map<String, String> customHeaders;
    try {
      customHeaders = _customHeadersMap;
    } on GatewayHeadersPlanError {
      setState(() {
        _addressError = ngL.ng_custom_headers_help;
        _signInError = ngL.ng_custom_headers_help;
        _showCustomHeaders = true;
      });
      return;
    }
    final certificate = await _certificate.commit();
    final token = _deploymentToken.text.trim();
    final fleetCode = _csCode(
      () => rust_cs.csFleetCode(
        fleetEnrollment: widget.fleetEnrollment,
        initialNull: widget.initialAddress == null,
      ),
      2,
    );
    final labelSource = _csCode(
      () => rust_cs.csLabelSource(
        existingPresent: widget.existing?.label != null,
        urlEqInitial: url.uri == widget.initialAddress,
      ),
      2,
    );
    final methodCode = method == 'password'
        ? 0
        : method == 'token'
        ? 1
        : 2;
    final saveMask = _csCode(
      () => rust_cs.csSaveMask(
        methodCode: methodCode,
        headersEmpty: customHeaders.isEmpty,
        certCleared: _certificate.cleared,
      ),
      31,
    );
    Future<SavedConnection> persist(String? profile) =>
        widget.connManager.saveSingleLoginConnection(
          url: url,
          signInMethod: method,
          fleetKind: fleetCode == 1
              ? 'direct'
              : fleetCode == 2
              ? 'cloud'
              : null,
          label: labelSource == 0
              ? widget.existing?.label
              : labelSource == 1
              ? widget.initialLabel
              : null,
          username: saveMask & 1 != 0 ? _username.text : null,
          password: saveMask & 1 != 0 ? _password.text : null,
          profile: profile,
          clientCertificate: certificate,
          clearClientCertificate: saveMask & 16 != 0,
          deploymentToken: saveMask & 2 != 0 ? token : null,
          clearDeploymentToken: saveMask & 4 != 0,
          customHeaders: customHeaders,
          clearCustomHeaders: saveMask & 8 != 0,
        );
    var saved = await persist(_profile);
    // A multiplexed gateway answers a request without a profile from its
    // default store, so chats kept in another profile would never show. A
    // gated gateway hides its profiles from the status probe, so they are read
    // again now that the sign-in works. When none was chosen and the default
    // holds no chats while exactly one other profile does, use that one.
    final probed = _status?.profiles ?? const <String>[];
    try {
      final (profiles, owner) = await _profilesAndOwner(
        saved,
        probed,
        countChats: _profile == null,
      );
      if (_csBool(
            () => rust_cs.csAdoptOwner(
              profileNull: _profile == null,
              ownerPresent: owner != null,
            ),
          ) &&
          owner != null) {
        _profile = owner;
        saved = await persist(owner);
      }
      if (_csBool(
        () => rust_cs.csOfferChooser(
          probedEmpty: probed.isEmpty,
          profileCount: profiles.length,
        ),
      )) {
        // The chooser was not on the sign-in page: offer it now.
        unawaited(widget.connManager.cleanupUnreferencedCertificates());
        if (!mounted) return;
        setState(() {
          _signedInProfiles = profiles;
          _pendingProfileChoice = saved;
          // A profile removed on the server falls back to the server default.
          _profile = profiles.contains(saved.gatewayProfile)
              ? saved.gatewayProfile
              : null;
          _persistPending = persist;
          _signInStep = true;
        });
        return;
      }
    } on _CsPlanError {
      // Plain fence: persist already succeeded; connect instead of
      // re-running sign-in (which would persist again), then fail loud.
      unawaited(widget.connManager.cleanupUnreferencedCertificates());
      if (mounted) widget.onConnected(saved);
      rethrow;
    } on SessionSourcesPlanError {
      unawaited(widget.connManager.cleanupUnreferencedCertificates());
      if (mounted) widget.onConnected(saved);
      rethrow;
    }
    // A replaced or removed identity is no longer referenced.
    unawaited(widget.connManager.cleanupUnreferencedCertificates());
    if (!mounted) return;
    widget.onConnected(saved);
  }

  Future<void> _finishProfileChoice() async {
    final saved = _pendingProfileChoice!;
    setState(() {
      _signingIn = true;
      _signInError = null;
    });
    try {
      final chosen = saved.gatewayProfile?.trim();
      final wanted = _profile;
      final result =
          _csBool(
            () => rust_cs.csReuseSaved(
              profilesEqual: (chosen ?? '') == (wanted ?? ''),
            ),
          )
          ? saved
          : await _persistPending!(wanted);
      if (!mounted) return;
      widget.onConnected(result);
    } on _CsPlanError {
      rethrow;
    } on GatewayHeadersPlanError {
      rethrow;
    } catch (e) {
      if (mounted) {
        setState(() => _signInError = ngL.ng_couldn_t_save_the_sign_in(e));
      }
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Widget _profileChooser(NgColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: _csHeaderText(
          ngL.ng_profile,
          NgType.label.copyWith(color: c.text2),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: Text(ngL.ng_server_default),
            selected: _profile == null,
            onSelected: (_) => setState(() => _profile = null),
          ),
          for (final p
              in _pendingProfileChoice != null
                  ? _signedInProfiles
                  : _status!.profiles)
            ChoiceChip(
              label: Text(p),
              selected: _profile == p,
              onSelected: (_) => setState(() => _profile = p),
            ),
        ],
      ),
    ],
  );

  Future<void> _passwordSignIn() async {
    final user = _username.text.trim();
    final pass = _password.text;
    if (_csBool(
      () => rust_cs.csPasswordError(
        userEmpty: user.isEmpty,
        passEmpty: pass.isEmpty,
      ),
    )) {
      setState(() => _signInError = ngL.ng_enter_your_username_and_password);
      return;
    }
    final headers = _headersOrError();
    if (headers == null) return;
    setState(() {
      _signingIn = true;
      _signInError = null;
    });
    final SignInResult result;
    try {
      result = await HermesSignIn().passwordSignIn(
        _url!,
        username: user,
        password: pass,
        certificate: _certificate.config,
        customHeaders: headers,
      );
    } on GatewayHeadersPlanError {
      if (mounted) setState(() => _signingIn = false);
      rethrow;
    }
    if (!mounted) return;
    await _handle(result, 'password');
  }

  Future<void> _tokenSignIn() async {
    final token = _deploymentToken.text.trim();
    if (_csBool(() => rust_cs.csTokenError(tokenEmpty: token.isEmpty))) {
      setState(() => _signInError = ngL.ng_enter_a_deployment_token);
      return;
    }
    final headers = _headersOrError();
    if (headers == null) return;
    setState(() {
      _signingIn = true;
      _signInError = null;
    });
    final SignInResult result;
    try {
      result = await HermesSignIn().tokenSignIn(
        _url!,
        token: token,
        certificate: _certificate.config,
        customHeaders: headers,
      );
    } on GatewayHeadersPlanError {
      if (mounted) setState(() => _signingIn = false);
      rethrow;
    }
    if (!mounted) return;
    await _handle(result, 'token');
  }

  Future<void> _browserSignIn() async {
    final headers = _headersOrError();
    if (headers == null) return;
    setState(() {
      _signingIn = true;
      _waitingForBrowser = true;
      _signInError = null;
    });
    final SignInResult result;
    try {
      result = await HermesSignIn().browserSignIn(
        _url!,
        certificate: _certificate.config,
        customHeaders: headers,
        openBrowser: (uri) =>
            launchUrl(uri, mode: LaunchMode.externalApplication),
      );
    } on GatewayHeadersPlanError {
      if (mounted) {
        setState(() {
          _signingIn = false;
          _waitingForBrowser = false;
        });
      }
      rethrow;
    }
    if (!mounted) return;
    await _handle(result, 'browser');
  }

  Future<void> _handle(SignInResult result, String method) async {
    switch (result) {
      case SignInOk():
        try {
          await _save(method);
        } on _CsPlanError {
          if (mounted) {
            setState(() {
              _signingIn = false;
              _waitingForBrowser = false;
            });
          }
          rethrow;
        } on SessionSourcesPlanError {
          if (mounted) {
            setState(() {
              _signingIn = false;
              _waitingForBrowser = false;
            });
          }
          rethrow;
        } on GatewayHeadersPlanError {
          if (mounted) {
            setState(() {
              _signingIn = false;
              _waitingForBrowser = false;
            });
          }
          rethrow;
        } catch (e) {
          if (mounted) {
            setState(() => _signInError = ngL.ng_couldn_t_save_the_sign_in(e));
          }
        }
      case SignInInvalidCredentials():
        _signInError = ngL.ng_wrong_username_or_password;
      case SignInRateLimited():
        _signInError = ngL.ng_too_many_attempts_wait_a_moment;
      case SignInFailed(:final message):
        _signInError = message;
      case SignInGatewayHasNoAuth():
        _signInError = ngL.ng_token_gateway_has_no_sign_in;
    }
    if (mounted) {
      setState(() {
        _signingIn = false;
        _waitingForBrowser = false;
      });
    }
  }

  void _showAppearance() {
    final prefs = widget.connManager.prefs;
    showNgSheet<void>(
      context,
      builder: (sheetContext) => ListenableBuilder(
        listenable: NextGenLook.instance,
        builder: (sheetContext, _) {
          final c = NgColors.of(sheetContext);
          final look = NextGenLook.instance;
          final brightness = Theme.of(sheetContext).brightness;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _csHeaderText(
                    ngL.ng_appearance,
                    NgType.title.copyWith(color: c.text),
                  ),
                  const SizedBox(height: 16),
                  _csHeaderText(
                    ngL.ng_theme,
                    NgType.label.copyWith(color: c.text2),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    // tapTargetSize.padded is the mechanism
                    // SegmentedButton actually forwards (minimumSize
                    // is dropped in Flutter 3.44); minimumSize 48x48
                    // stays as the stated floor if that changes, as
                    // on the bots tabs.
                    style: const ButtonStyle(
                      minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text(ngL.ng_system),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text(ngL.ng_light),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text(ngL.ng_dark),
                      ),
                    ],
                    selected: {look.themeMode},
                    onSelectionChanged: (m) =>
                        NextGenPreferences.setThemeMode(prefs, m.single),
                  ),
                  const SizedBox(height: 16),
                  _csHeaderText(
                    ngL.ng_accent,
                    NgType.label.copyWith(color: c.text2),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final a in NgAccent.values)
                        MergeSemantics(
                          child: Semantics(
                            selected: a == look.accent,
                            child: IconButton(
                              // Localised names, as in Settings; the enum
                              // name was English-only (WCAG 4.1.2).
                              tooltip: switch (a) {
                                NgAccent.blue => ngL.theme_palette_blue,
                                NgAccent.violet => ngL.theme_palette_purple,
                                NgAccent.green => ngL.theme_palette_green,
                                NgAccent.orange => ngL.theme_palette_orange,
                                NgAccent.pink => ngL.theme_palette_pink,
                                NgAccent.teal => ngL.theme_palette_teal,
                              },
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              onPressed: () =>
                                  NextGenPreferences.setAccent(prefs, a),
                              icon: CircleAvatar(
                                radius: 18,
                                backgroundColor: ngAccentSwatch(a, brightness),
                                child: a == look.accent
                                    ? Icon(
                                        Icons.check,
                                        size: 18,
                                        color: c.onAccent,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  A11ySwitchTile(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(ngL.ng_pure_black),
                      value: look.pureBlack,
                      onChanged: (v) =>
                          NextGenPreferences.setPureBlack(prefs, v),
                    ),
                  ),
                  A11ySwitchTile(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(ngL.ng_glow),
                      value: look.glow,
                      onChanged: (v) => NextGenPreferences.setGlow(prefs, v),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return PopScope(
      canPop: _csBool(
        () => rust_cs.csCanPop(
          signInStep: _signInStep,
          pendingPresent: _pendingProfileChoice != null,
        ),
      ),
      onPopInvokedWithResult: (didPop, _) {
        if (_csBool(
          () =>
              rust_cs.csInterceptBack(didPop: didPop, signInStep: _signInStep),
        )) {
          setState(() {
            _signInStep = false;
            _clearPendingProfileChoice();
          });
        }
      },
      child: Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          leading: _signInStep
              ? IconButton(
                  tooltip: ngL.appearance_tour_back,
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() {
                    _signInStep = false;
                    _clearPendingProfileChoice();
                  }),
                )
              : widget.onCancel == null
              ? null
              : IconButton(
                  tooltip: ngL.close,
                  icon: const Icon(Icons.close),
                  onPressed: widget.onCancel,
                ),
          actions: [
            if (_csBool(
              () => rust_cs.csShowAppearance(
                firstRun: widget.firstRun,
                signInStep: _signInStep,
              ),
            ))
              IconButton(
                key: const Key('connect-appearance-button'),
                tooltip: context.l10n.appearance,
                icon: const Icon(Icons.palette_outlined),
                onPressed: _showAppearance,
              ),
          ],
        ),
        body: NgGlow(
          child: SafeArea(
            top: false,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: _signInStep ? _signInView(c) : _addressView(c),
            ),
          ),
        ),
      ),
    );
  }

  Widget _addressView(NgColors c) {
    final status = _status;
    final url = _url;
    // Keep the form a readable column on wide windows; the list (and its
    // scrollbar) still spans the window.
    final width = MediaQuery.sizeOf(context).width;
    final side = math.max(24.0, (width - 640) / 2);
    return ListView(
      key: const ValueKey('address'),
      padding: EdgeInsetsDirectional.fromSTEB(side, 8, side, 32),
      children: [
        if (widget.firstRun) ...[
          const NgSetupBrandHeader(key: ValueKey('setup-brand-header')),
          const SizedBox(height: 24),
        ],
        _csHeaderText(
          widget.firstRun ? ngL.ng_welcome_to_hermes : ngL.ng_add_a_gateway,
          NgType.display.copyWith(color: c.text),
          textAlign: widget.firstRun ? TextAlign.center : null,
        ),
        const SizedBox(height: 10),
        Text(
          widget.firstRun
              ? ngL.ng_connect_to_your_hermes_agent_dashboard
              : ngL.ng_connect_to_another_hermes_agent_dashboard,
          textAlign: widget.firstRun ? TextAlign.center : null,
          style: NgType.body.copyWith(color: c.text2),
        ),
        const SizedBox(height: 28),
        NgField(
          controller: _address,
          label: ngL.ng_dashboard_address,
          hint: '192.168.1.20:9119',
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _test(),
          errorText: _addressError,
          suffix: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextButton(
              onPressed: _testing ? null : _test,
              child: Text(_testing ? ngL.ng_testing : ngL.ng_test),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            ngL.ng_where_your_hermes_dashboard_runs_lan,
            style: NgType.caption.copyWith(color: c.text3),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            NgPill(
              ngL.ng_find_on_my_network,
              icon: Icons.wifi_find,
              tone: NgTone.accent,
              onTap: _findOnNetwork,
            ),
            NgPill(
              ngL.ng_which_address_do_i_use,
              icon: Icons.help_outline,
              onTap: () => showNgSheet<void>(
                context,
                builder: (_) => const _AddressGuide(),
              ),
            ),
            NgPill(
              ngL.ng_behind_cloudflare_access,
              icon: Icons.shield_outlined,
              expanded: _showAccess,
              onTap: () => setState(() => _showAccess = !_showAccess),
            ),
            // Configured is not colour-only: check icon +
            // "Ready" in the semantics label (WCAG 1.4.1/4.1.2).
            NgPill(
              ngL.ng_need_a_client_certificate,
              icon: _certificate.config != null
                  ? Icons.check_circle_outline
                  : Icons.badge_outlined,
              tone: _certificate.config != null
                  ? NgTone.success
                  : NgTone.neutral,
              semanticLabelSuffix: _certificate.config != null
                  ? ngL.ng_ready
                  : null,
              expanded: _showCertificate,
              onTap: () => setState(() => _showCertificate = !_showCertificate),
            ),
            NgPill(
              ngL.ng_custom_headers,
              icon: _customHeadersPresent
                  ? Icons.check_circle_outline
                  : Icons.http_outlined,
              tone: _customHeadersPresent ? NgTone.success : NgTone.neutral,
              semanticLabelSuffix: _customHeadersPresent ? ngL.ng_ready : null,
              expanded: _showCustomHeaders,
              onTap: () =>
                  setState(() => _showCustomHeaders = !_showCustomHeaders),
            ),
          ],
        ),
        if (_showAccess) ...[const SizedBox(height: 16), _accessCard(c)],
        if (_showCustomHeaders) ...[
          const SizedBox(height: 16),
          _customHeadersCard(c),
        ],
        if (_showCertificate) ...[
          const SizedBox(height: 16),
          NgCertificateCard(
            controller: _certificate,
            isHttps: GatewayUrl.tryParse(_address.text)?.isHttps ?? true,
          ),
        ],
        if (url != null && url.isExposed) ...[
          const SizedBox(height: 16),
          NgCard(
            color: c.warningSoft,
            borderColor: c.warning.withValues(alpha: 0.4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.warning_amber_rounded, color: c.warning),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    ngL.ng_this_address_isn_t_private_and,
                    style: NgType.bodySmall.copyWith(color: c.text),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_probe != null) ...[const SizedBox(height: 16), _probeCard(c)],
        const SizedBox(height: 24),
        NgPrimaryButton(
          label: ngL.ng_continue_to_sign_in,
          busy: _testing,
          onPressed:
              !_csBool(
                () => rust_cs.csContinueEnabled(statusPresent: status != null),
              )
              ? null
              : () => setState(() {
                  _signInStep = true;
                  _signInError = null;
                }),
        ),
        if (_csBool(
          () => rust_cs.csLocalOption(existingPresent: widget.existing != null),
        ))
          _localDeviceOption(c),
      ],
    );
  }

  Widget _localDeviceOption(NgColors c) {
    final localCtrl = widget.localRuntime ?? LocalRuntimeController.instance;
    return ListenableBuilder(
      listenable: localCtrl,
      builder: (context, _) {
        if (!localCtrl.isSupported) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: NgCard(
            child: NgRow(
              key: const ValueKey('ng-connect-run-local'),
              icon: Icons.phone_android_rounded,
              title: ngL.ng_local_run_on_device,
              subtitle: localCtrl.capabilities.basicChatTextOnly
                  ? ngL.ng_local_run_on_device_subtitle
                  : ngL.ng_local_full_subtitle,
              trailing: localCtrl.capabilities.basicChatTextOnly
                  ? NgPill(
                      ngL.ng_local_experimental_badge,
                      tone: NgTone.warning,
                    )
                  : NgPill(ngL.ng_local_badge_on_device, tone: NgTone.accent),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NgLocalRuntimeScreen(
                      connManager: widget.connManager,
                      controller: localCtrl,
                      // The account is saved; offer the optional cloud
                      // provider step before entering the app.
                      onConnected: (saved) {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute<void>(
                            builder: (stepContext) =>
                                NgCloudProviderOnboardingStep(
                                  connection: saved,
                                  onDone: () {
                                    Navigator.of(stepContext).pop();
                                    widget.onConnected(saved);
                                  },
                                ),
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _accessCard(NgColors c) {
    final url = GatewayUrl.tryParse(_address.text);
    final saved = url == null
        ? null
        : HermesSignInVault.instance.accessTokenFor(url.canonical);
    return NgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ngL.ng_if_cloudflare_access_protects_this_address,
            style: NgType.bodySmall.copyWith(color: c.text2),
          ),
          if (saved != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.check_circle, size: 18, color: c.success),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ngL.ng_a_service_token_is_saved_for,
                    style: NgType.label.copyWith(color: c.text),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await HermesSignInVault.instance.setAccessToken(
                      url!.canonical,
                      null,
                    );
                    if (mounted) setState(() {});
                  },
                  child: Text(ngL.ng_forget),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          NgField(controller: _clientId, label: ngL.ng_client_id),
          const SizedBox(height: 10),
          NgField(
            controller: _clientSecret,
            label: ngL.ng_client_secret,
            obscure: true,
          ),
          const SizedBox(height: 6),
          Text(
            ngL.ng_stored_encrypted_on_this_phone_and,
            style: NgType.caption.copyWith(color: c.text3),
          ),
        ],
      ),
    );
  }

  Widget _customHeadersCard(NgColors c) {
    ParsedRemoteHeaders parsed;
    try {
      parsed = parseRemoteHeadersBlock(_customHeaders.text);
    } on GatewayHeadersPlanError {
      // Build fence: show the field without problem text.
      parsed = const ParsedRemoteHeaders(headers: {}, problems: []);
    }
    return NgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ngL.ng_custom_headers_help,
            style: NgType.bodySmall.copyWith(color: c.text2),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('ng-connect-custom-headers-field'),
            controller: _customHeaders,
            onChanged: (_) => setState(() {}),
            maxLines: 4,
            minLines: 2,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: ngL.custom_headers_label,
              hintText: ngL.custom_headers_hint,
              border: const OutlineInputBorder(),
            ),
          ),
          if (parsed.problems.isNotEmpty) ...[
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              child: Text(
                describeHeaderIssue(ngL, parsed.issues.first),
                style: NgType.caption.copyWith(color: c.danger),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _probeCard(NgColors c) {
    final probe = _probe!;
    if (probe case ProbeReachable(:final status)) {
      // Probe result announced when it lands (WCAG 4.1.3).
      return Semantics(
        liveRegion: true,
        child: NgCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(Icons.check_circle, color: c.success, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      status.version == null
                          ? ngL.ng_hermes_is_reachable
                          : ngL.ng_hermes_is_reachable_2(status.version ?? ''),
                      style: NgType.heading.copyWith(color: c.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 30),
                child: Text(
                  ngL.ng_sign_in_is_tested_next_then,
                  style: NgType.caption.copyWith(color: c.text3),
                ),
              ),
              const Divider(height: 24),
              _kv(
                c,
                ngL.ng_agent_gateway,
                status.gatewayRunning ? ngL.ng_running : ngL.ng_stopped,
                status.gatewayRunning ? c.success : c.warning,
              ),
              _kv(c, ngL.ng_sign_in, switch (status.signInSummary) {
                'Password' => ngL.ng_username_password,
                'Browser' => ngL.ng_in_the_browser_sso,
                'Not required' => ngL.ng_not_required,
                'Password or browser' => ngL.ng_password_or_browser,
                'Unsupported' => ngL.ng_unsupported,
                final other => other,
              }, status.canSignIn ? c.text2 : c.danger),
              if (status.profiles.isNotEmpty)
                _kv(c, ngL.ng_profiles, status.profiles.join(', '), c.text2),
              if (!status.canSignIn) ...[
                const SizedBox(height: 10),
                Text(
                  ngL.ng_release_deployment_sign_in_hint(
                    ngL.ng_this_dashboard_offers_neither_a_username,
                  ),
                  style: NgType.bodySmall.copyWith(color: c.warning),
                ),
              ] else if (!status.authRequired &&
                  !isLikelyPrivateGatewayHost(probe.url.host)) ...[
                const SizedBox(height: 10),
                Text(
                  ngL.ng_the_auth_gate_is_off_on,
                  style: NgType.bodySmall.copyWith(color: c.warning),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final (title, body) = switch (probe) {
      ProbeUnreachable(:final reason) => (
        ngL.ng_couldn_t_reach_the_dashboard,
        ngL.ng_check_the_address_and_port_9119(reason),
      ),
      ProbeNotHermes(:final httpStatus) => (
        ngL.ng_that_isn_t_a_hermes_dashboard,
        httpStatus == null
            ? ngL.ng_something_answered_but_not_a_hermes_2
            : ngL.ng_something_answered_http_but_not_a_2(httpStatus),
      ),
      ProbeAccessBlocked(:final tokenSent, :final httpStatus) => (
        ngL.ng_cloudflare_access_stopped_the_request,
        tokenSent
            ? ngL.ng_cloudflare_access_turned_down_the_service(httpStatus)
            : ngL.ng_add_a_cloudflare_access_service_token_2,
      ),
      ProbeClientCertRequired() => (
        ngL.ng_a_client_certificate_is_needed,
        ngL.ng_this_server_asks_for_a_client,
      ),
      ProbeReachable() => ('', ''),
    };
    return Semantics(
      liveRegion: true,
      child: NgCard(
        color: c.dangerSoft,
        borderColor: c.danger.withValues(alpha: 0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Icon(Icons.error_outline, color: c.danger, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: NgType.heading.copyWith(color: c.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              body,
              style: NgType.bodySmall.copyWith(color: c.text2),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(NgColors c, String k, String v, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    // Key + value read as one node (WCAG 1.3.1).
    child: MergeSemantics(
      child: Row(
        children: [
          Text(k, style: NgType.label.copyWith(color: c.text2)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              v,
              textAlign: TextAlign.end,
              style: NgType.label.copyWith(color: color),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _profileStepView(NgColors c) {
    return ListView(
      key: const ValueKey('profile'),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
      children: [
        _csHeaderText(ngL.ng_profile, NgType.display.copyWith(color: c.text)),
        const SizedBox(height: 22),
        _profileChooser(c),
        if (_signInError != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              _signInError!,
              style: NgType.body.copyWith(color: c.text2),
            ),
          ),
        ],
        const SizedBox(height: 22),
        NgPrimaryButton(
          label: ngL.ng_continue,
          busy: _signingIn,
          onPressed: _finishProfileChoice,
        ),
      ],
    );
  }

  Widget _signInView(NgColors c) {
    if (_pendingProfileChoice != null) return _profileStepView(c);
    final status = _status!;
    final url = _url!;
    final password = status.supportsPasswordLogin;
    final browser = status.supportsNativeSignIn;
    final detail = !status.authRequired
        ? ngL.ng_this_dashboard_doesn_t_ask_for
        : password && browser
        ? ngL.ng_use_the_dashboard_username_and_password(url.display)
        : password
        ? ngL.ng_use_the_dashboard_username_and_password_2(url.display)
        : ngL.ng_sign_in_to_in_your_browser(url.display);
    return ListView(
      key: const ValueKey('signin'),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: NgPill(
            ngL.ng_gateway(url.display),
            icon: Icons.dns_outlined,
            hint: ngL.ng_use_a_different_gateway,
            onTap: () => setState(() => _signInStep = false),
          ),
        ),
        const SizedBox(height: 18),
        _csHeaderText(ngL.ng_sign_in_2, NgType.display.copyWith(color: c.text)),
        const SizedBox(height: 10),
        Text(detail, style: NgType.body.copyWith(color: c.text2)),
        if (_csBool(
          () => rust_cs.csChooserShown(profileCount: status.profiles.length),
        )) ...[
          const SizedBox(height: 22),
          _profileChooser(c),
        ],
        const SizedBox(height: 22),
        if (!status.authRequired)
          NgPrimaryButton(
            label: ngL.ng_continue,
            busy: _signingIn,
            onPressed: () async {
              setState(() => _signingIn = true);
              try {
                await _save('none');
              } finally {
                if (mounted) setState(() => _signingIn = false);
              }
            },
          )
        else ...[
          if (password) ...[
            AutofillGroup(
              child: Column(
                children: [
                  NgField(
                    controller: _username,
                    label: ngL.ng_username,
                    autofillHints: const [AutofillHints.username],
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  NgField(
                    controller: _password,
                    label: ngL.ng_password,
                    obscure: _obscure,
                    autofillHints: const [AutofillHints.password],
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _passwordSignIn(),
                    suffix: IconButton(
                      tooltip: _obscure
                          ? ngL.show_passphrase
                          : ngL.hide_passphrase,
                      icon: Icon(
                        _obscure ? Icons.visibility : Icons.visibility_off,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            NgPrimaryButton(
              label: _signingIn && !_waitingForBrowser
                  ? ngL.ng_signing_in
                  : ngL.ng_sign_in_2,
              busy: _signingIn && !_waitingForBrowser,
              onPressed: _signingIn ? null : _passwordSignIn,
            ),
          ],
          if (password && browser)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(child: Divider(color: c.stroke)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      ngL.ng_release_sign_in_or,
                      style: NgType.caption.copyWith(color: c.text3),
                    ),
                  ),
                  Expanded(child: Divider(color: c.stroke)),
                ],
              ),
            ),
          if (browser && password)
            NgSecondaryButton(
              label: _waitingForBrowser
                  ? ngL.ng_waiting_for_the_browser
                  : ngL.ng_sign_in_with_browser,
              icon: Icons.open_in_browser,
              onPressed: _signingIn ? null : _browserSignIn,
            )
          else if (browser)
            NgPrimaryButton(
              label: _waitingForBrowser
                  ? ngL.ng_waiting_for_the_browser
                  : ngL.ng_sign_in_with_browser,
              icon: Icons.open_in_browser,
              busy: _waitingForBrowser,
              onPressed: _signingIn ? null : _browserSignIn,
            ),
          if (_waitingForBrowser) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                ngL.ng_finish_signing_in_on_the_page,
                textAlign: TextAlign.center,
                style: NgType.caption.copyWith(color: c.text3),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: NgPill(
              ngL.ng_use_a_deployment_token,
              icon: Icons.vpn_key_outlined,
              tone: _showTokenField ? NgTone.accent : NgTone.neutral,
              expanded: _showTokenField,
              onTap: () => setState(() => _showTokenField = !_showTokenField),
            ),
          ),
          if (_showTokenField || (!password && !browser)) ...[
            const SizedBox(height: 12),
            NgField(
              key: const Key('ng-connect-deployment-token-field'),
              controller: _deploymentToken,
              label: ngL.deployment_token_label,
              hint: ngL.deployment_token_hint,
              obscure: _obscureToken,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _tokenSignIn(),
              suffix: IconButton(
                tooltip: _obscureToken
                    ? ngL.show_passphrase
                    : ngL.hide_passphrase,
                icon: Icon(
                  _obscureToken ? Icons.visibility : Icons.visibility_off,
                  size: 20,
                ),
                onPressed: () => setState(() => _obscureToken = !_obscureToken),
              ),
            ),
            const SizedBox(height: 10),
            NgSecondaryButton(
              key: const Key('ng-connect-deployment-token-submit'),
              label: ngL.ng_sign_in_with_deployment_token,
              icon: Icons.vpn_key_outlined,
              onPressed: _signingIn ? null : _tokenSignIn,
            ),
          ],
        ],
        if (_signInError != null) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              _signInError!,
              textAlign: TextAlign.center,
              style: NgType.bodySmall.copyWith(color: c.danger),
            ),
          ),
        ],
        const SizedBox(height: 18),
        TextButton(
          onPressed: () => setState(() => _signInStep = false),
          child: Text(ngL.ng_use_a_different_gateway),
        ),
      ],
    );
  }
}

class _AddressGuide extends StatelessWidget {
  const _AddressGuide();

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    Widget item(IconData icon, String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, color: c.accentText)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _csHeaderText(title, NgType.heading.copyWith(color: c.text)),
                const SizedBox(height: 4),
                Text(body, style: NgType.bodySmall.copyWith(color: c.text2)),
              ],
            ),
          ),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _csHeaderText(
              ngL.ng_which_address_do_i_use,
              NgType.title.copyWith(color: c.text),
            ),
            const SizedBox(height: 18),
            item(
              Icons.wifi,
              ngL.ng_same_wi_fi_or_local_network,
              ngL.ng_use_the_server_s_local_address,
            ),
            item(
              Icons.hub_outlined,
              ngL.ng_tailscale,
              ngL.ng_turn_on_tailscale_on_this_phone,
            ),
            item(
              Icons.lock_outline,
              'HTTPS',
              ngL.ng_use_your_https_address_when_the,
            ),
            const SizedBox(height: 4),
            Text(
              ngL.ng_start_the_dashboard_on_the_server,
              style: NgType.label.copyWith(color: c.text2),
            ),
            const SizedBox(height: 8),
            Semantics(
              button: true,
              label: '${ngL.ng_copy} · hermes dashboard --host 0.0.0.0',
              child: InkWell(
                onTap: () {
                  Clipboard.setData(
                    const ClipboardData(
                      text: 'hermes dashboard --host 0.0.0.0',
                    ),
                  );
                  ngToast(context, ngL.ng_copied);
                },
                child: ExcludeSemantics(
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: c.well,
                      borderRadius: BorderRadius.circular(NgRadii.md),
                    ),
                    child: Text(
                      'hermes dashboard --host 0.0.0.0',
                      style: NgType.code.copyWith(color: c.text),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Addresses the phone already knows from saved connections, probed for a
/// dashboard before the local sweep. A tailnet (100.x / *.ts.net) or a host
/// on another subnet cannot be swept, but a saved one can still be checked.
List<DiscoveryTarget> knownDiscoveryTargets(
  Iterable<SavedConnection> connections,
) {
  final out = <DiscoveryTarget>{};
  for (final c in connections) {
    final gateway = Uri.tryParse(c.desktopGatewayUrl ?? '');
    if (gateway != null && gateway.host.isNotEmpty) {
      out.add(DiscoveryTarget(gateway.host, gateway.port));
      out.add(DiscoveryTarget(gateway.host, 9119));
    }
    if (c.host.trim().isNotEmpty) {
      final host = c.host.trim();
      out.add(DiscoveryTarget(host, c.dashboardPortOverride ?? 9119));
      out.add(DiscoveryTarget(host, 9119));
    }
    if (out.length >= 32) break;
  }
  return out.take(32).toList();
}

class _DiscoverySheet extends StatefulWidget {
  const _DiscoverySheet({this.known = const []});

  final List<DiscoveryTarget> known;

  @override
  State<_DiscoverySheet> createState() => _DiscoverySheetState();
}

class _DiscoverySheetState extends State<_DiscoverySheet> {
  LanDiscoveryService? _service;
  final _port = TextEditingController();
  List<DiscoveredHermesServer>? _found;
  String? _error;
  String? _portError;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final raw = _port.text.trim();
    final custom = raw.isEmpty ? null : int.tryParse(raw);
    if (_csCode(
          () => rust_cs.csPortCode(
            rawEmpty: raw.isEmpty,
            parseOk: custom != null,
            value: custom ?? 0,
          ),
          2,
        ) ==
        2) {
      setState(() => _portError = ngL.ng_enter_a_port_from_1_to);
      return;
    }
    _service?.cancel();
    final service = LanDiscoveryService.dashboards(
      extraPorts: [?custom],
      extraTargets: <DiscoveryTarget>{
        ...widget.known,
        if (custom != null)
          for (final t in widget.known) DiscoveryTarget(t.host, custom),
      }.take(32).toList(),
    );
    _service = service;
    setState(() {
      _found = null;
      _error = null;
      _portError = null;
    });
    try {
      final found = await service.discover();
      if (mounted && _service == service) setState(() => _found = found);
    } catch (e) {
      if (mounted && _service == service) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _service?.cancel();
    _port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final found = _found;
    final port = _port.text.trim();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _csHeaderText(
                ngL.ng_find_on_my_network,
                NgType.title.copyWith(color: c.text),
              ),
              const SizedBox(height: 6),
              Text(
                port.isEmpty
                    ? ngL.ng_looks_for_hermes_dashboards_on_port
                    : ngL.ng_looks_for_hermes_dashboards_on_ports(port),
                style: NgType.bodySmall.copyWith(color: c.text3),
              ),
              const SizedBox(height: 14),
              NgField(
                controller: _port,
                label: ngL.ng_other_port_optional,
                hint: '9119',
                keyboardType: TextInputType.number,
                errorText: _portError,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _run(),
              ),
              const SizedBox(height: 18),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: NgType.bodySmall.copyWith(color: c.danger),
                  ),
                )
              else if (found == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: ngL.loading,
                    ),
                  ),
                )
              else if (found.isEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    ngL.ng_no_dashboards_answered_start_one_with,
                    style: NgType.bodySmall.copyWith(color: c.text2),
                  ),
                )
              else
                for (final s in found)
                  NgRow(
                    icon: Icons.dns_outlined,
                    title: s.label,
                    subtitle: s.displayName,
                    onTap: () => Navigator.pop(context, s),
                  ),
              const SizedBox(height: 12),
              Text(
                ngL.ng_using_tailscale_or_a_vpn_those,
                style: NgType.bodySmall.copyWith(color: c.text3),
              ),
              if (_csBool(
                () => rust_cs.csSearchAgain(
                  foundPresent: found != null,
                  errorPresent: _error != null,
                ),
              )) ...[
                const SizedBox(height: 12),
                NgSecondaryButton(label: ngL.ng_search_again, onPressed: _run),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
