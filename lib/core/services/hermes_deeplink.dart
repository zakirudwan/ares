/// Validated `hermes://` deep-link router.
///
/// The rules mirror the Electron Desktop client
/// (`desktop/apps/desktop/src/lib/deeplink-routes.ts` and
/// `hermes-open-target.ts`) so a URL that is accepted by Desktop is accepted by
/// Ares. This is deliberately narrow:
///
///  - only documented routes are recognized; anything else is ignored;
///  - ids are schema-validated, never echoed as executable input;
///  - a deep link can prefill a draft and navigate, but it NEVER sends a
///    message, installs a plugin, or executes a command on open;
///  - everything is validated before any UI is touched — the router performs
///    no I/O and no side effects.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier, immutable;
import 'package:flutter/services.dart';
import '../../src/rust/api/deeplink.dart' as rust_deeplink;
import '../models/provider_browser_oauth.dart';

/// Allowlisted deep-link routes.
enum HermesDeepLinkKind { launch, open, settings, session, install, ignore }

String? _normalizedProfile(String? profile) {
  final trimmed = profile?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The connection, and the gateway profile it talks to, that an in-app link
/// belongs to. Only in-process producers (quick entry) set it; a
/// `hermes://` URL never carries one. A shell consumes an owned link only
/// when it shows that same connection and profile.
@immutable
class HermesLinkOwner {
  HermesLinkOwner({required this.connectionId, String? profile})
    : profile = _normalizedProfile(profile);

  final String connectionId;

  /// The gateway profile (`SavedConnection.gatewayProfile`), null for the
  /// server's default.
  final String? profile;

  bool matches(String connectionId, String? profile) =>
      this.connectionId == connectionId &&
      this.profile == _normalizedProfile(profile);

  @override
  bool operator ==(Object other) =>
      other is HermesLinkOwner &&
      other.connectionId == connectionId &&
      other.profile == profile;

  @override
  int get hashCode => Object.hash(connectionId, profile);
}

/// Result of parsing a `hermes://` URL. `kind == ignore` means the URL was
/// rejected and must not be acted on.
class HermesDeepLink {
  const HermesDeepLink._({
    required this.kind,
    this.path,
    this.prefill,
    this.params = const {},
    this.sessionId,
    this.installTarget,
    this.installId,
    this.owner,
  });

  const HermesDeepLink.launch() : this._(kind: HermesDeepLinkKind.launch);
  const HermesDeepLink.open(
    String path, {
    String? prefill,
    Map<String, String>? params,
  }) : this._(
         kind: HermesDeepLinkKind.open,
         path: path,
         prefill: prefill,
         params: params ?? const {},
       );
  const HermesDeepLink.settings(String tab)
    : this._(kind: HermesDeepLinkKind.settings, path: '/settings/$tab');
  const HermesDeepLink.session(String id, {String? prefill})
    : this._(kind: HermesDeepLinkKind.session, sessionId: id, prefill: prefill);
  const HermesDeepLink.install({
    required String target,
    required String identifier,
  }) : this._(
         kind: HermesDeepLinkKind.install,
         installTarget: target,
         installId: identifier,
       );
  const HermesDeepLink.ignore() : this._(kind: HermesDeepLinkKind.ignore);

  final HermesDeepLinkKind kind;

  /// In-app route (e.g. `/settings/appearance`) — never a raw external URL.
  final String? path;

  /// Text to prefill into the composer. Never sent automatically.
  final String? prefill;

  /// Allowlisted query parameters (e.g. `tab`), never for arbitrary payloads.
  final Map<String, String> params;

  /// Validated session id — never sent, never a raw `sessionId` to a command.
  final String? sessionId;

  /// Validated capability target (`skill`, `plugin`, `mcp`) for navigation-only
  /// install review — never auto-installed on open.
  final String? installTarget;

  /// Validated identifier for a capability review link — never executed.
  final String? installId;

  /// Set only by in-process producers ([HermesDeepLinkService.handleRawLink]
  /// with an owner): the connection and profile this link must open in.
  final HermesLinkOwner? owner;

  bool get isIgnored => kind == HermesDeepLinkKind.ignore;

  /// Whether a shell showing [connectionId] / [profile] may consume this
  /// link: any shell for an unowned link, only its owner's otherwise.
  bool isFor(String connectionId, String? profile) =>
      owner?.matches(connectionId, profile) ?? true;

  HermesDeepLink withOwner(HermesLinkOwner? owner) => HermesDeepLink._(
    kind: kind,
    path: path,
    prefill: prefill,
    params: params,
    sessionId: sessionId,
    installTarget: installTarget,
    installId: installId,
    owner: owner,
  );
}

/// A session/chat/object id: conservative charset, bounded length.
final RegExp _idRe = RegExp(r'^[A-Za-z0-9._-]{1,128}$');

/// A skill/plugin/mcp catalog or repo identifier: conservative charset, no
/// traversal, no backslashes or scheme smuggling.
final RegExp _installIdRe = RegExp(r'^[A-Za-z0-9._/@:-]{1,160}$');

bool _isValidInstallId(String? value) {
  if (value == null || value.isEmpty) return false;
  if (value != value.trim()) return false;
  if (value.contains('..') || value.contains('://') || value.contains(r'\')) {
    return false;
  }
  return _installIdRe.hasMatch(value);
}

/// Route params this build understands and allows through after validation.
const _knownOpenParams = {'prefill', 'session', 'archived', 'pinned'};

const _knownSettingsTabs = {
  'general',
  'language',
  'chat',
  'sessions',
  'voice',
  'device',
  'desktop',
  'connections',
  'models',
  'privacy',
  'security',
  'backup',
  'about',
  'help',
  'advanced',
  'appearance',
  'gateway',
  'notifications',
  'shortcuts',
  'connection',
};

final RegExp _routeSegmentRe = RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$');
final RegExp _controlRe = RegExp(
  r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]',
);

/// Rust deeplink plan failed or returned a malformed shape.
/// Ingress must ignore the link, never act on it.
final class HermesDeepLinkPlanError extends StateError {
  HermesDeepLinkPlanError(super.message);
}

/// Parses and validates a `hermes://` URL. Returns `HermesDeepLink.ignore()`
/// for anything that does not match a recognized route — it must never be
/// acted on.
///
/// The Rust port (`rust/src/api/deeplink.rs`, same allowlists and rejection
/// rules) is authoritative; native failure or a malformed plan throws
/// [HermesDeepLinkPlanError] and ingress ignores the link.
HermesDeepLink? parseHermesDeepLink(String? raw) {
  final String encoded;
  try {
    encoded = rust_deeplink.parseHermesDeepLink(raw: raw);
  } catch (_) {
    throw HermesDeepLinkPlanError('deeplink plan failed');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(encoded);
  } catch (_) {
    throw HermesDeepLinkPlanError('deeplink plan malformed');
  }
  if (decoded is! Map) {
    throw HermesDeepLinkPlanError('deeplink plan malformed');
  }
  final map = decoded;
  String reqString(String key) {
    final v = map[key];
    if (v is! String || v.isEmpty) {
      throw HermesDeepLinkPlanError('deeplink plan malformed');
    }
    return v;
  }

  String? optPrefill() {
    final v = map['prefill'];
    if (v == null) return null;
    if (v is! String ||
        v.length > 4000 ||
        _controlRe.hasMatch(v) ||
        v.trim().isEmpty ||
        v != v.trimLeft() ||
        (v != v.trimRight() && v.length != 4000)) {
      throw HermesDeepLinkPlanError('deeplink plan malformed');
    }
    return v;
  }

  switch (map['kind']) {
    case 'launch':
      return const HermesDeepLink.launch();
    case 'open':
      final path = reqString('path');
      final segments = path.split('/').where((s) => s.isNotEmpty);
      if (!path.startsWith('/') ||
          path.length > 256 ||
          path.contains('//') ||
          segments.isEmpty ||
          segments.any((s) => !_routeSegmentRe.hasMatch(s))) {
        throw HermesDeepLinkPlanError('deeplink plan malformed');
      }
      final rawParams = map['params'];
      if (rawParams is! Map) {
        throw HermesDeepLinkPlanError('deeplink plan malformed');
      }
      final params = <String, String>{};
      for (final entry in rawParams.entries) {
        if (entry.key is! String ||
            entry.value is! String ||
            !_knownOpenParams.contains(entry.key)) {
          throw HermesDeepLinkPlanError('deeplink plan malformed');
        }
        params[entry.key as String] = entry.value as String;
      }
      final sessionParam = params['session'];
      if (sessionParam != null && !_idRe.hasMatch(sessionParam)) {
        throw HermesDeepLinkPlanError('deeplink plan malformed');
      }
      // Cross-field exact: sanitized raw params.prefill must equal
      // the plan prefill (raw params may carry control/long text).
      final prefill = optPrefill();
      final rawPrefill = params['prefill'];
      final stripped = rawPrefill?.replaceAll(_controlRe, '').trim();
      final sanitized = stripped == null || stripped.isEmpty
          ? null
          : stripped.length > 4000
          ? stripped.substring(0, 4000)
          : stripped;
      if (sanitized != prefill) {
        throw HermesDeepLinkPlanError('deeplink plan malformed');
      }
      return HermesDeepLink.open(path, prefill: prefill, params: params);
    case 'settings':
      final path = reqString('path');
      if (!path.startsWith('/settings/') ||
          !_knownSettingsTabs.contains(path.substring('/settings/'.length))) {
        throw HermesDeepLinkPlanError('deeplink plan malformed');
      }
      return HermesDeepLink._(kind: HermesDeepLinkKind.settings, path: path);
    case 'session':
      final id = reqString('sessionId');
      if (!_idRe.hasMatch(id)) {
        throw HermesDeepLinkPlanError('deeplink plan malformed');
      }
      return HermesDeepLink.session(id, prefill: optPrefill());
    case 'install':
      final target = reqString('installTarget');
      final id = reqString('installId');
      if (!const {'skill', 'plugin', 'mcp'}.contains(target) ||
          !_isValidInstallId(id)) {
        throw HermesDeepLinkPlanError('deeplink plan malformed');
      }
      return HermesDeepLink.install(target: target, identifier: id);
    case 'ignore':
      return const HermesDeepLink.ignore();
    default:
      throw HermesDeepLinkPlanError('deeplink plan malformed');
  }
}

/// Formats a parsed link for a human-readable diagnostics line — never a log
/// of the raw URL (a deep link can contain a session id, which must not be
/// written into logs).
String describeHermesDeepLink(HermesDeepLink link) {
  switch (link.kind) {
    case HermesDeepLinkKind.launch:
      return 'launch';
    case HermesDeepLinkKind.open:
      return 'open /${link.path?.substring(1)}';
    case HermesDeepLinkKind.settings:
      return 'settings /${link.path?.substring(1)}';
    case HermesDeepLinkKind.session:
      return 'session';
    case HermesDeepLinkKind.install:
      return 'install ${link.installTarget}';
    case HermesDeepLinkKind.ignore:
      return 'ignored';
  }
}

/// The composer text once a deep-link prefill arrives for a chat that may
/// already hold an unsent draft: the prefill on its own for an empty
/// composer, otherwise appended after the draft on a new paragraph. A link
/// never replaces what the user typed, and the same prefill is not added
/// twice when the link is opened again.
String appendComposerPrefill(String draft, String prefill) {
  final String result;
  try {
    result = rust_deeplink.appendComposerPrefill(
      draft: draft,
      prefill: prefill,
    );
  } catch (_) {
    throw HermesDeepLinkPlanError('deeplink prefill plan failed');
  }
  final addition = prefill.trim();
  final expected = draft.trim().isEmpty
      ? prefill
      : addition.isEmpty || draft.trimRight().endsWith(addition)
      ? draft
      : '${draft.trimRight()}\n\n$prefill';
  if (result != expected) {
    throw HermesDeepLinkPlanError('deeplink prefill plan mismatch');
  }
  return result;
}

/// Primary-window `hermes://` deep-link bridge.
///
/// Only the primary application shell owns this service (pop-out child windows
/// exit before constructing the app root). Incoming URLs from either the
/// `com.hermesagent.ares/deeplink` channel or Flutter's platform route observer
/// are validated with [parseHermesDeepLink] before any UI state changes:
///  - invalid or non-`hermes://` links are dropped;
///  - `hermes://launch` focuses/opens only (never navigates or prefills);
///  - `open`, `settings` and `session` links publish to [pendingLink] for the
///    active Classic or NextGen shell to navigate and prefill without sending.
class HermesDeepLinkService {
  HermesDeepLinkService({MethodChannel? channel})
    : _channel = channel ?? defaultChannel;

  static const defaultChannel = MethodChannel('com.hermesagent.ares/deeplink');

  /// Shared instance owned by the primary [HermesApp], or replaced in tests.
  static HermesDeepLinkService shared = HermesDeepLinkService();

  final MethodChannel _channel;
  final ValueNotifier<HermesDeepLink?> pendingLink = ValueNotifier(null);

  /// In-memory only. Authorization codes never enter navigation state, logs or preferences.
  final ValueNotifier<String?> pendingOAuthReturn = ValueNotifier(null);
  String? _lastDiagnostic;
  int _launchCount = 0;
  bool _initialized = false;

  /// Safe diagnostic string from [describeHermesDeepLink]; never raw URLs/IDs.
  String? get lastDiagnostic => _lastDiagnostic;

  /// Number of `hermes://launch` focus-only links accepted in this session.
  int get launchCount => _launchCount;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleMethodCall);
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.isNotEmpty) {
        handleRawLink(initial);
      }
    } on MissingPluginException {
      // Runner does not implement the custom deep-link channel yet.
    } on PlatformException {
      // Never block startup on a deep-link channel error.
    }
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method != 'onDeepLink' && call.method != 'deepLink') return;
    final raw = switch (call.arguments) {
      final String s => s,
      final Map<Object?, Object?> m => m['url'] as String?,
      _ => null,
    };
    handleRawLink(raw);
  }

  /// Validates [raw] and publishes only allowlisted navigation/prefill links.
  /// Returns `true` when [raw] was recognized as a valid `hermes://` link
  /// (including `launch`), `false` when ignored. [owner] (in-process
  /// producers only) limits the link to that connection and profile.
  bool handleRawLink(String? raw, {HermesLinkOwner? owner}) {
    final oauthReturn = parseProviderOAuthReturn(raw);
    if (oauthReturn != null) {
      _lastDiagnostic = 'oauth callback';
      pendingOAuthReturn.value = raw;
      return true;
    }
    final HermesDeepLink? parsed;
    try {
      parsed = parseHermesDeepLink(raw);
    } on HermesDeepLinkPlanError {
      _lastDiagnostic = 'ignored';
      return false;
    }
    if (parsed == null || parsed.isIgnored) {
      _lastDiagnostic = 'ignored';
      return false;
    }
    _lastDiagnostic = describeHermesDeepLink(parsed);
    if (parsed.kind == HermesDeepLinkKind.launch) {
      _launchCount++;
      return true;
    }
    pendingLink.value = owner == null ? parsed : parsed.withOwner(owner);
    return true;
  }

  HermesDeepLink? takePendingLink() {
    final link = pendingLink.value;
    if (link != null) pendingLink.value = null;
    return link;
  }

  /// Consumes a callback only for the live host session it names. A callback for another
  /// account/session remains queued for its own screen and is never submitted here.
  String? takeProviderOAuthReturn(String sessionId) {
    final raw = pendingOAuthReturn.value;
    final parsed = parseProviderOAuthReturn(raw);
    if (raw == null || parsed == null || parsed.sessionId != sessionId) {
      return null;
    }
    pendingOAuthReturn.value = null;
    return raw;
  }

  /// Clears test state without disposing the shared notifier.
  void resetForTesting() {
    _initialized = false;
    _lastDiagnostic = null;
    _launchCount = 0;
    pendingLink.value = null;
    pendingOAuthReturn.value = null;
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    pendingLink.dispose();
    pendingOAuthReturn.dispose();
  }
}
