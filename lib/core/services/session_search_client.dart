import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../src/rust/api/discovery_search.dart' as rust_ds;
import '../l10n/service_strings.dart';
import '../models/client_certificate.dart';
import '../models/session_search_hit.dart';
import 'connection_manager.dart';
import 'hermes_sign_in.dart' show NoGatewayRedirects;
import 'tls_client_factory.dart';

/// Rust-only plan failure: native throw or malformed/mismatched plan.
/// Fail-loud; Dart keeps only documented declines.
final class SessionSearchClientPlanError extends StateError {
  SessionSearchClientPlanError(super.message);
}

bool _dsUnpairedSurrogate(String s) {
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

/// Decline sah for Rust trim plans: a non-ASCII edge, or non-ASCII Dart
/// whitespace inside the leading/trailing trim run (Rust trims ASCII only),
/// so Dart trim stays exact.
bool _dsTrimDecline(String s) {
  if (s.isEmpty) return false;
  final units = s.codeUnits;
  if (units.first > 0x7f || units.last > 0x7f) return true;
  bool dartWs(int c) =>
      (c >= 0x09 && c <= 0x0d) ||
      c == 0x20 ||
      c == 0x85 ||
      c == 0xa0 ||
      c == 0x1680 ||
      (c >= 0x2000 && c <= 0x200a) ||
      c == 0x2028 ||
      c == 0x2029 ||
      c == 0x202f ||
      c == 0x205f ||
      c == 0x3000 ||
      c == 0xfeff;
  var i = 0;
  while (i < units.length && dartWs(units[i])) {
    if (units[i] > 0x7f) return true;
    i++;
  }
  var j = units.length - 1;
  while (j >= 0 && dartWs(units[j])) {
    if (units[j] > 0x7f) return true;
    j--;
  }
  return false;
}

String? _trimmedQuery(String query) {
  final trimmed = query.trim();
  final want = trimmed.isEmpty ? null : trimmed;
  if (_dsUnpairedSurrogate(query) || _dsTrimDecline(query)) return want;
  final List<String> plan;
  try {
    plan = rust_ds.searchQueryPlan(query: query);
  } catch (e) {
    throw SessionSearchClientPlanError('search query plan failed: $e');
  }
  final ok = want == null
      ? plan.length == 1 && plan[0] == '0'
      : plan.length == 2 && plan[0] == '1' && plan[1] == want;
  if (!ok) {
    throw SessionSearchClientPlanError('search query plan mismatch');
  }
  return want;
}

int _safeLimit(int limit) {
  final want = limit.clamp(1, SessionSearchClient.maxLimit);
  final int code;
  try {
    code = rust_ds.searchLimitCode(limit: limit.toDouble());
  } catch (e) {
    throw SessionSearchClientPlanError('search limit plan failed: $e');
  }
  if (code != want) {
    throw SessionSearchClientPlanError('search limit plan mismatch: $code');
  }
  return want;
}

/// Raised when a server-side session search cannot be completed.
///
/// Carries a human-readable reason so the session list can explain the failure
/// and offer local search instead of silently returning nothing.
class SessionSearchException implements Exception {
  final String message;

  const SessionSearchException(this.message);

  @override
  String toString() => message;
}

/// Queries the dashboard's full-text session search.
///
/// The Hermes dashboard exposes `GET /api/sessions/search`, which runs an FTS5
/// query across stored message content, applies prefix wildcards so partial
/// words match, and de-duplicates results by compression lineage. That is
/// strictly more capable than filtering the loaded list on device, which only
/// sees titles, previews, and model names.
///
/// This client owns HTTP only. Deciding *whether* to use it belongs to
/// [SessionSearchPreferences]; rendering belongs to the session list.
class SessionSearchClient {
  /// Upper bound accepted by the dashboard endpoint. Larger values are clamped
  /// server-side; clamping here keeps the request honest and the UI bounded.
  static const int maxLimit = 100;

  final http.Client _http;
  final String _baseUrl;
  final String? profile;
  final Future<Map<String, String>> Function() _authHeaders;

  SessionSearchClient({
    required String baseUrl,
    this.profile,
    required Future<Map<String, String>> Function() headers,
    ClientCertificateConfig? clientCertificate,
    TlsClientFactory tlsClientFactory = const TlsClientFactory(),
    http.Client? httpClient,
  }) : // Trailing slashes would produce `//api/...` once joined below.
       _baseUrl = _stripBaseSlash(baseUrl),
       _authHeaders = headers,
       // Reuse the connection's mTLS identity. Passing only the dashboard's
       // auth headers would send a cookie over a transport that cannot present
       // the client certificate, so a proxy enforcing mTLS would reject search
       // even though the session list loaded.
       //
       // The headers carry the deployment token (X-Hermes-Session-Token) and
       // the connection's custom headers. dart:io strips only Authorization
       // and Cookie when it follows a redirect, so a 3xx to another origin
       // would hand those to a third party. Refuse every redirect, as the
       // gateway's own clients do, and report the 3xx as a failure.
       _http = NoGatewayRedirects(
         httpClient ?? tlsClientFactory.createRestClient(clientCertificate),
       );

  /// Runs a full-text search and returns the matching sessions.
  ///
  /// Returns an empty list for a blank query rather than asking the server for
  /// everything. Throws [SessionSearchException] when the dashboard is
  /// unreachable, rejects the credentials, or answers with an unexpected shape
  /// — the caller surfaces that instead of showing an empty result set that
  /// would read as "no matches". A Rust plan failure throws
  /// [SessionSearchClientPlanError] fail-loud instead.
  Future<List<SessionSearchHit>> search(String query, {int limit = 20}) async {
    final trimmed = _trimmedQuery(query);
    if (trimmed == null) return const [];

    final safeLimit = _safeLimit(limit);
    final uri = Uri.parse('$_baseUrl/api/sessions/search').replace(
      queryParameters: {
        'q': trimmed,
        'limit': '$safeLimit',
        'profile': ?profile,
      },
    );

    final http.Response response;
    try {
      response = await _http.get(uri, headers: await _authHeaders());
    } catch (error) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_dashboard_unreachable('$error'),
      );
    }

    return _readResponse(response, trimmed, profile, safeLimit);
  }

  /// The active browsers borrow the selected dashboard's authenticated,
  /// mTLS-aware transport rather than opening a second client.
  static Future<List<SessionSearchHit>> searchDashboard(
    DashboardClient dashboard,
    String query, {
    String? profile,
    int limit = 60,
    bool Function()? maySend,
    Duration timeout = ApiClient.requestTimeout,
  }) async {
    final term = _trimmedQuery(query);
    if (term == null) return const [];
    final selected = profile ?? dashboard.gatewayProfile;
    final safeLimit = _safeLimit(limit);
    final response = await dashboard.apiRequest(
      'GET',
      'sessions/search',
      queryParameters: {'q': term, 'limit': '$safeLimit', 'profile': ?selected},
      timeout: timeout,
      maySend: maySend,
    );
    return _readResponse(response, term, selected, safeLimit);
  }

  static List<SessionSearchHit> _readResponse(
    http.Response response,
    String query,
    String? profile,
    int limit,
  ) {
    final wantStatus = switch (response.statusCode) {
      200 => 0,
      401 || 403 => 1,
      404 || 405 || 501 => 2,
      >= 300 && < 400 => 3,
      _ => 4,
    };
    final int statusCode;
    try {
      statusCode = rust_ds.searchStatusCode(status: response.statusCode);
    } catch (e) {
      throw SessionSearchClientPlanError('search status plan failed: $e');
    }
    if (statusCode != wantStatus) {
      throw SessionSearchClientPlanError(
        'search status plan mismatch: $statusCode',
      );
    }
    if (statusCode == 1) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_credentials_rejected,
      );
    }
    if (statusCode == 2) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_not_supported,
      );
    }
    if (statusCode == 3) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_redirected(response.statusCode),
      );
    }
    if (statusCode != 0) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_http_failed(response.statusCode),
      );
    }

    return _decodeHits(response.body, query, profile, limit);
  }

  static List<SessionSearchHit> _decodeHits(
    String body,
    String query,
    String? profile,
    int limit,
  ) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_malformed_response,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_unexpected_response,
      );
    }

    final results = decoded['results'];
    bool wrongProfile(Map<String, dynamic> data) =>
        data['profile'] != null && data['profile'] != (profile ?? 'default');
    final echoMismatch = [
      decoded['q'],
      decoded['query'],
    ].any((echo) => echo != null && echo != query);
    final wantGate = results is List && results.length > limit
        ? 1
        : (results is! List || wrongProfile(decoded) || echoMismatch)
        ? 2
        : 0;
    final int gate;
    try {
      gate = rust_ds.searchResultsGateCode(
        isList: results is List,
        length: results is List ? results.length.toDouble() : 0,
        limit: limit.toDouble(),
        wrongProfile: wrongProfile(decoded),
        echoMismatch: echoMismatch,
      );
    } catch (e) {
      throw SessionSearchClientPlanError('search results gate failed: $e');
    }
    if (gate != wantGate) {
      throw SessionSearchClientPlanError('search results gate mismatch: $gate');
    }
    if (gate == 1) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_search_too_many_results,
      );
    }
    if (gate != 0) {
      throw SessionSearchException(
        serviceStrings.rel_svc_backup_message_search_unexpected_response,
      );
    }
    for (final row in results as List) {
      if (row is! Map<String, dynamic>) {
        throw SessionSearchException(
          serviceStrings.rel_svc_backup_message_search_unexpected_result,
        );
      }
      final rawId = row['session_id'] ?? row['id'];
      final wantRow =
          (wrongProfile(row) ||
              rawId is! String ||
              rawId.trim().isEmpty ||
              (row['id'] is String &&
                  row['session_id'] != null &&
                  row['id'] != row['session_id']))
          ? 1
          : 0;
      final int rowCode;
      if (rawId is String &&
          (_dsUnpairedSurrogate(rawId) || _dsTrimDecline(rawId))) {
        rowCode = wantRow;
      } else {
        try {
          rowCode = rust_ds.searchRowCode(
            id: rawId is String ? rawId : '',
            idIsString: rawId is String,
            wrongProfile: wrongProfile(row),
            altIdIsString: row['id'] is String,
            sessionIdPresent: row['session_id'] != null,
            idsEqual: row['id'] == row['session_id'],
          );
        } catch (e) {
          throw SessionSearchClientPlanError('search row plan failed: $e');
        }
        if (rowCode != wantRow) {
          throw SessionSearchClientPlanError(
            'search row plan mismatch: $rowCode',
          );
        }
      }
      if (rowCode != 0) {
        throw SessionSearchException(
          serviceStrings.rel_svc_backup_message_search_unexpected_result,
        );
      }
    }

    return results
        .whereType<Map<String, dynamic>>()
        .map(SessionSearchHit.fromJson)
        .toList(growable: false);
  }

  static String _stripBaseSlash(String baseUrl) {
    final want = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (_dsUnpairedSurrogate(baseUrl)) return want;
    final String got;
    try {
      got = rust_ds.searchBaseUrl(base: baseUrl);
    } catch (e) {
      throw SessionSearchClientPlanError('search base url plan failed: $e');
    }
    if (got != want) {
      throw SessionSearchClientPlanError('search base url plan mismatch');
    }
    return want;
  }

  void close() => _http.close();
}
