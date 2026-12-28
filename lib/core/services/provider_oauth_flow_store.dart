/// Device-local restoration metadata for a host-managed provider OAuth flow.
///
/// The host remains the authority and keeps every provider token. Only the
/// temporary device-session display fields needed to resume polling are saved.
library;

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/oauth_cue.dart' as rust_oauth_cue;
import '../models/provider_oauth.dart';
import 'connection_manager.dart';
import 'server_profile_switcher.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class OAuthFlowPlanError extends StateError {
  OAuthFlowPlanError(super.message);
}

T _oauthFlowPlan<T>(T Function() call) {
  try {
    return call();
  } on OAuthFlowPlanError {
    rethrow;
  } catch (err) {
    throw OAuthFlowPlanError('plan failed: $err');
  }
}

class PendingProviderOAuthFlow {
  const PendingProviderOAuthFlow({
    required this.providerId,
    required this.session,
    required this.expiresAt,
  });

  final String providerId;
  final OAuthDeviceSession? session;
  final DateTime expiresAt;
}

class ProviderOAuthFlowStore {
  const ProviderOAuthFlowStore(this.preferences);

  static const keyPrefix = 'ares.provider_oauth_pending.';
  static const _defaultProfile = '__default__';
  static const _pendingIntentLifetime = Duration(minutes: 15);

  final SharedPreferences preferences;

  String keyFor(SavedConnection connection) {
    // Connection id + profile never enter Rust; the key is Dart-only.
    final profile =
        normalizeServerProfile(connection.gatewayProfile) ?? _defaultProfile;
    return '$keyPrefix${Uri.encodeComponent(connection.id)}::profile:'
        '${Uri.encodeComponent(profile)}';
  }

  /// Reads the pending flow, or `null` for corrupt/stale metadata (which is
  /// dropped). [OAuthFlowPlanError] and [OAuthUrlPlanError] deliberately
  /// propagate: a plan failure must not delete the pending flow as if it
  /// were corrupt, and a plan mismatch must stay loud.
  PendingProviderOAuthFlow? read(SavedConnection connection, {DateTime? now}) {
    final key = keyFor(connection);
    final raw = preferences.getString(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('Invalid OAuth flow');
      final json = Map<String, dynamic>.from(decoded);
      final providerId = json['provider_id'];
      final expiresMs = json['expires_at_ms'];
      if (providerId is! String ||
          !OAuthProvider.validId(providerId) ||
          expiresMs is! int) {
        throw const FormatException('Invalid OAuth flow');
      }
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(expiresMs);
      final effectiveNow = now ?? DateTime.now();
      final alive = expiresAt.isAfter(effectiveNow);
      final expiryCode = _oauthFlowPlan(
        () => rust_oauth_cue.oauthFlowExpiryCode(
          expiresMs: expiresMs.toDouble(),
          nowMs: effectiveNow.millisecondsSinceEpoch.toDouble(),
        ),
      );
      // Decline sah: huge/non-finite ms keeps Dart DateTime compare.
      if (expiryCode == -1) {
        if (expiresMs.abs() <= 9007199254740992) {
          throw OAuthFlowPlanError('expiry declined plain input');
        }
      } else if (expiryCode != (alive ? 1 : 0)) {
        throw OAuthFlowPlanError('expiry mismatch: $expiryCode');
      }
      if (!alive) {
        unawaited(preferences.remove(key));
        return null;
      }
      final rawSession = json['session'];
      OAuthDeviceSession? session;
      if (rawSession != null) {
        if (rawSession is! Map) {
          throw const FormatException('Invalid OAuth session');
        }
        final parsed = OAuthDeviceSession.fromJson(
          Map<String, dynamic>.from(rawSession),
        );
        session = OAuthDeviceSession(
          id: parsed.id,
          userCode: parsed.userCode,
          verificationUrl: parsed.verificationUrl,
          lifetime: expiresAt.difference(now ?? DateTime.now()),
          pollInterval: parsed.pollInterval,
        );
      }
      return PendingProviderOAuthFlow(
        providerId: providerId,
        session: session,
        expiresAt: expiresAt,
      );
    } on OAuthUrlPlanError {
      // Plan failure must not delete the pending flow as if corrupt.
      rethrow;
    } on OAuthFlowPlanError {
      rethrow;
    } catch (_) {
      // Corrupt or stale restoration metadata must never block normal launch.
      unawaited(preferences.remove(key));
      return null;
    }
  }

  Future<void> begin(SavedConnection connection, String providerId) {
    return _write(
      connection,
      providerId,
      null,
      DateTime.now().add(_pendingIntentLifetime),
    );
  }

  Future<void> save(
    SavedConnection connection,
    String providerId,
    OAuthDeviceSession session,
  ) {
    return _write(
      connection,
      providerId,
      session,
      DateTime.now().add(session.lifetime),
    );
  }

  Future<void> _write(
    SavedConnection connection,
    String providerId,
    OAuthDeviceSession? session,
    DateTime expiresAt,
  ) {
    if (!OAuthProvider.validId(providerId)) {
      throw ArgumentError.value(providerId, 'providerId');
    }
    final value = <String, dynamic>{
      'version': 1,
      'provider_id': providerId,
      'expires_at_ms': expiresAt.millisecondsSinceEpoch,
      if (session != null)
        'session': {
          'session_id': session.id,
          'flow': 'device_code',
          'user_code': session.userCode,
          'verification_url': session.verificationUrl.toString(),
          'expires_in': session.lifetime.inMilliseconds / 1000,
          'poll_interval': session.pollInterval.inMilliseconds / 1000,
        },
    };
    return preferences.setString(keyFor(connection), jsonEncode(value));
  }

  Future<void> clear(
    SavedConnection connection, {
    String? providerId,
    String? sessionId,
  }) async {
    final key = keyFor(connection);
    final raw = preferences.getString(key);
    if (raw == null) return;
    if (providerId != null || sessionId != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) throw const FormatException('Invalid OAuth flow');
        final json = Map<String, dynamic>.from(decoded);
        final session = json['session'];
        final wantRemove =
            !(providerId != null && json['provider_id'] != providerId) &&
            !(sessionId != null &&
                (session is! Map || session['session_id'] != sessionId));
        final code = _oauthFlowPlan(
          () => rust_oauth_cue.oauthFlowClearCode(
            hasProviderFilter: providerId != null,
            providerMatch: json['provider_id'] == providerId,
            hasSessionFilter: sessionId != null,
            sessionIsMap: session is Map,
            sessionMatch: session is Map && session['session_id'] == sessionId,
          ),
        );
        if (code != (wantRemove ? 1 : 0)) {
          throw OAuthFlowPlanError('clear mismatch: $code');
        }
        if (!wantRemove) return;
      } on OAuthFlowPlanError {
        rethrow;
      } catch (_) {
        // Malformed data is safe to remove; it cannot identify a live flow.
      }
    }
    await preferences.remove(key);
  }
}
