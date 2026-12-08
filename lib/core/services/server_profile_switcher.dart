// Authenticated server-profile discovery and per-connection profile scoping.
//
// Reads `GET /api/profiles` (and best-effort `GET /api/profiles/active`)
// through the connection's authenticated DashboardClient. Never calls
// `POST /api/profiles/active`: that endpoint mutates the server's sticky CLI
// default rather than this client's selected profile.
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'connection_manager.dart';
import 'dashboard_api_client.dart';

import '../../src/rust/api/profile_fleet.dart' as rust_pf;
import '../../src/rust/frb_generated.dart' show RustLib;

int? _pf(int Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    return null;
  }
}

List<String>? _pfPlan(List<String> Function() f) {
  try {
    RustLib.init().catchError((Object _) {});
    return f();
  } catch (_) {
    return null;
  }
}

/// Normalizes a Hermes server profile name (trimmed, or `null` when blank).
String? normalizeServerProfile(String? profile) {
  final plan = _pfPlan(() => rust_pf.spNormalizePlan(profile: profile));
  if (plan != null && plan.isNotEmpty && plan[0] != '-1') {
    return plan[0] == '1' ? plan[1] : null;
  }
  final trimmed = profile?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

/// Validates a plain Hermes profile name returned by the server or entered by
/// the user. Rejects path separators, whitespace, and control characters.
bool isValidServerProfileName(String name) {
  final code = _pf(() => rust_pf.spValidCode(name: name));
  if (code != null && code >= 0) return code == 1;
  if (name.isEmpty || name.trim() != name) return false;
  if (name.contains('/') || name.contains('\\')) return false;
  if (RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(name)) return false;
  return true;
}

/// Whether [connection] supports switching server profiles after login.
///
/// Only Dashboard-backed single-login connections route all session, history,
/// chat, and management calls through profile-scoped Dashboard/WS contracts.
/// Legacy API-server connections (port 8642) do not support `?profile=` on
/// `/api/sessions` or `/api/profiles` discovery and must stay unscoped.
/// The experimental local runtime likewise has one fixed, zero-tool profile.
bool supportsServerProfileSwitching(SavedConnection connection) =>
    (_pf(
          () => rust_pf.spSupportsCode(
            singleLogin: connection.singleLogin,
            isLocalDevice: connection.isLocalDevice,
          ),
        ) ??
        (connection.singleLogin && !connection.isLocalDevice ? 1 : 0)) ==
    1;

/// Storage namespace scoped to a saved connection AND its selected server
/// profile.
///
/// When [profile] is `null`/blank (legacy or server-default), returns
/// [connectionId] unchanged so existing persisted preferences, pins, spaces,
/// caches, and tests remain backwards-compatible. When [profile] is named,
/// produces a distinct, collision-free key on the same connection id.
String connectionProfileScopeKey(String connectionId, String? profile) {
  final plan = _pfPlan(
    () => rust_pf.spScopeKeyPlan(connectionId: connectionId, profile: profile),
  );
  if (plan != null && plan.length > 1 && plan[0] == '1') return plan[1];
  final normalized = normalizeServerProfile(profile);
  if (normalized == null) return connectionId;
  return '$connectionId::profile:${Uri.encodeComponent(normalized)}';
}

/// Prefix matching profile-scoped keys for [connectionId] (excluding the base
/// unscoped key).
String connectionProfileScopePrefix(String connectionId) {
  try {
    RustLib.init().catchError((Object _) {});
    return rust_pf.spScopePrefix(connectionId: connectionId);
  } catch (_) {
    return '$connectionId::profile:';
  }
}

@immutable
class ServerProfileOption {
  const ServerProfileOption({
    required this.name,
    this.displayName,
    this.description,
    this.model,
    this.isDefault = false,
  });

  final String name;
  final String? displayName;
  final String? description;
  final String? model;
  final bool isDefault;

  /// Human-facing label: uses [displayName] when distinct from [name].
  String get title {
    final plan = _pfPlan(
      () => rust_pf.spTitlePlan(displayName: displayName, name: name),
    );
    if (plan != null && plan.length > 1 && plan[0] == '1') return plan[1];
    return displayName != null && displayName!.isNotEmpty && displayName != name
        ? '$displayName ($name)'
        : name;
  }
}

@immutable
class ServerProfileDirectory {
  const ServerProfileDirectory({
    required this.profiles,
    this.serverCurrentProfile,
  });

  final List<ServerProfileOption> profiles;

  /// Profile the running dashboard process is scoped to (from best-effort
  /// `GET /api/profiles/active` → `current`), or `null` when unknown.
  final String? serverCurrentProfile;
}

enum ServerProfileLoadFailureKind {
  /// Server does not implement `GET /api/profiles` (e.g. HTTP 404/405/501).
  unsupported,

  /// Authentication or authorization rejected (HTTP 401/403).
  auth,

  /// Server answered 2xx with invalid JSON, missing `profiles`, or invalid rows.
  malformed,

  /// Transport error, timeout, or 5xx/other HTTP failure.
  network,
}

class ServerProfileLoadException implements Exception {
  const ServerProfileLoadException(this.kind, {this.statusCode, this.detail});

  final ServerProfileLoadFailureKind kind;
  final int? statusCode;
  final String? detail;

  @override
  String toString() {
    final code =
        _pf(
          () => rust_pf.spErrorTextCode(
            hasDetail: detail != null,
            hasStatus: statusCode != null,
          ),
        ) ??
        (detail != null ? 0 : (statusCode != null ? 1 : 2));
    return switch (code) {
      0 => detail!,
      1 => 'HTTP $statusCode (${kind.name})',
      _ => 'Server profile load failed (${kind.name})',
    };
  }
}

/// Fetches available server profiles from an authenticated [DashboardClient].
///
/// Strictly validates `GET /api/profiles` so malformed or unsupported responses
/// fail closed instead of silently falling back to default. Reads
/// `GET /api/profiles/active` best-effort to label the server's current launch
/// profile, and never calls `POST /api/profiles/active`.
Future<ServerProfileDirectory> fetchServerProfiles(
  DashboardClient dashboard, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final res = await dashboard.apiRequest('GET', 'profiles', timeout: timeout);
  final statusCode =
      _pf(() => rust_pf.spStatusCode(status: res.statusCode)) ??
      (res.statusCode == 404 || res.statusCode == 405 || res.statusCode == 501
          ? 0
          : res.statusCode == 401 || res.statusCode == 403
          ? 1
          : res.statusCode >= 200 && res.statusCode < 300
          ? 3
          : 2);
  if (statusCode == 0) {
    throw ServerProfileLoadException(
      ServerProfileLoadFailureKind.unsupported,
      statusCode: res.statusCode,
      detail: dashboardErrorMessage(res),
    );
  }
  if (statusCode == 1) {
    throw ServerProfileLoadException(
      ServerProfileLoadFailureKind.auth,
      statusCode: res.statusCode,
      detail: dashboardErrorMessage(res),
    );
  }
  if (statusCode == 2) {
    throw ServerProfileLoadException(
      ServerProfileLoadFailureKind.network,
      statusCode: res.statusCode,
      detail: dashboardErrorMessage(res),
    );
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(res.body);
  } on FormatException {
    throw const ServerProfileLoadException(
      ServerProfileLoadFailureKind.malformed,
      detail: 'Invalid JSON response',
    );
  }
  if (decoded is! Map) {
    throw const ServerProfileLoadException(
      ServerProfileLoadFailureKind.malformed,
      detail: 'Expected JSON object',
    );
  }
  final rawProfiles = decoded['profiles'];
  if (rawProfiles is! List || rawProfiles.isEmpty) {
    throw const ServerProfileLoadException(
      ServerProfileLoadFailureKind.malformed,
      detail: 'Missing or empty profiles list',
    );
  }

  final seen = <String>{};
  final parsed = <ServerProfileOption>[];
  for (final item in rawProfiles) {
    if (item is! Map) {
      throw const ServerProfileLoadException(
        ServerProfileLoadFailureKind.malformed,
        detail: 'Profile entry is not an object',
      );
    }
    final rawName = item['name'];
    if (rawName is! String || !isValidServerProfileName(rawName)) {
      throw const ServerProfileLoadException(
        ServerProfileLoadFailureKind.malformed,
        detail: 'Invalid profile name',
      );
    }
    if (!seen.add(rawName)) continue;
    String? optionalString(Object? value) {
      if (value is! String) return null;
      return normalizeServerProfile(value);
    }

    parsed.add(
      ServerProfileOption(
        name: rawName,
        displayName: optionalString(item['display_name']),
        description: optionalString(item['description']),
        model: optionalString(item['model']),
        isDefault: item['is_default'] == true,
      ),
    );
  }

  if (parsed.isEmpty) {
    throw const ServerProfileLoadException(
      ServerProfileLoadFailureKind.malformed,
      detail: 'No valid profiles returned',
    );
  }

  // Best-effort read of the server's current launch profile for display only.
  String? currentProfile;
  try {
    final activeRes = await dashboard.apiRequest(
      'GET',
      'profiles/active',
      timeout: const Duration(seconds: 5),
    );
    if ((_pf(() => rust_pf.spActiveGateCode(status: activeRes.statusCode)) ??
            (activeRes.statusCode >= 200 && activeRes.statusCode < 300
                ? 1
                : 0)) ==
        1) {
      final activeDecoded = jsonDecode(activeRes.body);
      if (activeDecoded is Map) {
        final rawCurrent = activeDecoded['current'];
        if (rawCurrent is String && isValidServerProfileName(rawCurrent)) {
          currentProfile = rawCurrent;
        }
      }
    }
  } catch (_) {
    // Optional metadata: never fail discovery if /api/profiles/active fails.
  }

  return ServerProfileDirectory(
    profiles: List.unmodifiable(parsed),
    serverCurrentProfile: currentProfile,
  );
}
