import 'dart:convert';

import 'package:http/http.dart' as http;

import '../l10n/service_strings.dart';
import '../../src/rust/api/ai_search_rewrite.dart' as rust_ai_search;
import '../models/client_certificate.dart';
import 'hermes_sign_in.dart' show NoGatewayRedirects;
import 'tls_client_factory.dart';

/// Rust plan failed/malformed: fail loud, never masked as a rewrite error.
/// Decline (Unicode trim / non-string JSON) stays Dart plain below.
final class AiSearchPlanError extends StateError {
  AiSearchPlanError(super.message);
}

T _aiPlan<T>(T Function() call) {
  try {
    return call();
  } catch (e) {
    throw AiSearchPlanError('ai search plan failed: $e');
  }
}

/// Rewrites a natural-language question into a short lexical query through
/// Hermes' lightweight provider endpoint.
///
/// Provider credentials stay on the Hermes host. The endpoint does not create
/// an agent or session, load memories, or expose tools, so inexpensive models
/// receive only a tiny fixed prompt plus the user's query.
class AiSearchQueryRewriter {
  final http.Client _http;
  final String _baseUrl;
  final String _apiKey;

  AiSearchQueryRewriter({
    required String baseUrl,
    required String apiKey,
    String pathPrefix = '',
    ClientCertificateConfig? clientCertificate,
    TlsClientFactory tlsClientFactory = const TlsClientFactory(),
    http.Client? httpClient,
  }) : _baseUrl = _joinBaseUrl(baseUrl, pathPrefix),
       _apiKey = apiKey.trim(),
       // The rewrite endpoint sits behind the same reverse proxy as chat and
       // search; an mTLS-enforcing proxy must receive the client certificate
       // here too.
       _http = NoGatewayRedirects(
         httpClient ?? tlsClientFactory.createRestClient(clientCertificate),
       );

  Future<String> rewrite({
    required String query,
    required String provider,
    required String model,
  }) async {
    final original = query.trim();
    if (original.isEmpty) return '';
    if (provider.trim().isEmpty || model.trim().isEmpty) {
      throw AiSearchRewriteException(
        serviceStrings.choose_an_ai_search_model_before_using_ai_search,
      );
    }

    late http.Response response;
    try {
      response = await _http
          .post(
            Uri.parse('$_baseUrl/v1/search/rewrite'),
            headers: {
              'Authorization': 'Bearer $_apiKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'query': original,
              'provider': provider.trim(),
              'model': model.trim(),
            }),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      // AI-assisted rewriting is an enhancement, never a dependency of search.
      // A disconnected host, timeout, or provider outage degrades to the user's
      // original full-text query rather than turning Search into an error page.
      return original;
    }

    final statusCode = _aiPlan(
      () => rust_ai_search.aiSearchStatusCode(status: response.statusCode),
    );
    final wantStatus = switch (response.statusCode) {
      200 => 0,
      401 || 403 => 1,
      404 || 429 => 2,
      >= 300 && <= 399 => 2,
      >= 500 => 2,
      _ => 3,
    };
    if (statusCode != wantStatus) {
      throw AiSearchPlanError('status code malformed');
    }
    if (statusCode == 1) {
      throw AiSearchRewriteException(
        serviceStrings.rel_svc_backup_ai_search_api_key_rejected,
      );
    }
    if (statusCode == 2) return original;
    if (statusCode == 3) {
      throw AiSearchRewriteException(
        _errorMessage(response.body) ??
            serviceStrings.rel_svc_backup_ai_search_http_failed(
              response.statusCode,
            ),
      );
    }

    try {
      final plan = _aiPlan(
        () => rust_ai_search.aiSearchRewrittenQueryPlan(body: response.body),
      );
      if (plan.isEmpty ||
          !const {'malformed', 'empty', 'decline', 'ok'}.contains(plan.first) ||
          (plan.first == 'ok' && plan.length != 2) ||
          (plan.first != 'ok' && plan.length != 1)) {
        throw AiSearchPlanError('rewritten plan malformed');
      }
      // Exact classification vs Dart twin before acting on the plan.
      final wantClass = () {
        Object? decoded;
        try {
          decoded = jsonDecode(response.body);
        } catch (_) {
          return 'malformed';
        }
        if (decoded is! Map) return 'malformed';
        final query = decoded['query'];
        if (query == null) return 'empty';
        if (query is! String) return 'decline';
        final trimDeclines = query.runes.any(
          (r) =>
              r > 127 && (String.fromCharCode(r).trim().isEmpty || r == 0xfeff),
        );
        if (trimDeclines) return 'decline';
        return query.trim().isEmpty ? 'empty' : 'ok';
      }();
      if (plan.first != wantClass) {
        throw AiSearchPlanError('rewritten plan malformed');
      }
      if (plan.first != 'decline') {
        if (plan.first == 'malformed') {
          throw const FormatException('response is not an object');
        }
        if (plan.first == 'empty') {
          throw AiSearchRewriteException(
            serviceStrings.rel_svc_backup_ai_search_no_usable_query,
          );
        }
        // Exact: ok payload must equal the Dart-parsed trimmed query.
        final decoded = jsonDecode(response.body);
        final want = decoded is Map<String, dynamic>
            ? decoded['query']?.toString().trim() ?? ''
            : '';
        if (want.isEmpty || plan[1] != want) {
          throw AiSearchPlanError('rewritten plan malformed');
        }
        return plan[1];
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('response is not an object');
      }
      final rewritten = decoded['query']?.toString().trim() ?? '';
      if (rewritten.isEmpty) {
        throw AiSearchRewriteException(
          serviceStrings.rel_svc_backup_ai_search_no_usable_query,
        );
      }
      return rewritten;
    } on AiSearchPlanError {
      rethrow;
    } on AiSearchRewriteException {
      rethrow;
    } catch (_) {
      throw AiSearchRewriteException(
        serviceStrings.rel_svc_backup_ai_search_malformed_response,
      );
    }
  }

  static String? _errorMessage(String body) {
    {
      final plan = _aiPlan(
        () => rust_ai_search.aiSearchErrorMessagePlan(body: body),
      );
      if (plan.length > 1) throw AiSearchPlanError('error plan malformed');
      if (plan.isEmpty) {
        // Exact: empty only when Dart twin also finds no message, unless
        // the message is a non-string/trim-decline (plan would be ['']).
        try {
          final decoded = jsonDecode(body);
          if (decoded is Map && decoded['error'] is Map) {
            final m = (decoded['error'] as Map)['message'];
            if (m != null && !(m is String && m.trim().isEmpty)) {
              throw AiSearchPlanError('error plan malformed');
            }
          }
        } on AiSearchPlanError {
          rethrow;
        } catch (_) {}
        return null;
      }
      if (plan.first.isNotEmpty) {
        final decoded = jsonDecode(body);
        final want = decoded is Map && decoded['error'] is Map
            ? (decoded['error'] as Map)['message']?.toString().trim()
            : null;
        if (plan.first != want) {
          throw AiSearchPlanError('error plan malformed');
        }
        return plan.first;
      }
    }
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final error = decoded['error'];
      if (error is! Map) return null;
      final message = error['message']?.toString().trim();
      return message == null || message.isEmpty ? null : message;
    } catch (_) {
      return null;
    }
  }

  static String _joinBaseUrl(String baseUrl, String prefix) {
    {
      final joined = _aiPlan(
        () => rust_ai_search.aiSearchJoinBaseUrl(
          baseUrl: baseUrl,
          prefix: prefix,
        ),
      );
      if (joined != null) {
        final base = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl;
        final clean = prefix.trim().replaceAll(RegExp(r'^/+|/+$'), '');
        final want = clean.isEmpty ? base : '$base/$clean';
        if (joined != want) throw AiSearchPlanError('join plan malformed');
        return joined;
      }
    }
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final cleanPrefix = prefix.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    return cleanPrefix.isEmpty ? base : '$base/$cleanPrefix';
  }

  void close() => _http.close();
}

class AiSearchRewriteException implements Exception {
  final String message;

  const AiSearchRewriteException(this.message);

  @override
  String toString() => message;
}
