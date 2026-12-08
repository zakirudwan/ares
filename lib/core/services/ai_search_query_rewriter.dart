import 'dart:convert';

import 'package:http/http.dart' as http;

import '../l10n/service_strings.dart';
import '../../src/rust/api/ai_search_rewrite.dart' as rust_ai_search;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/client_certificate.dart';
import 'tls_client_factory.dart';

bool _rustAiSearchInitStarted = false;

void _noteRustAiSearchFailure() {
  if (!_rustAiSearchInitStarted) {
    _rustAiSearchInitStarted = true;
    RustLib.init().catchError((_) {});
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
       _http =
           httpClient ?? tlsClientFactory.createRestClient(clientCertificate);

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

    int? statusCode;
    try {
      statusCode = rust_ai_search.aiSearchStatusCode(
        status: response.statusCode,
      );
    } catch (_) {
      _noteRustAiSearchFailure();
    }
    if (statusCode == 1 ||
        (statusCode == null &&
            (response.statusCode == 401 || response.statusCode == 403))) {
      throw AiSearchRewriteException(
        serviceStrings.rel_svc_backup_ai_search_api_key_rejected,
      );
    }
    if (statusCode == 2 ||
        (statusCode == null &&
            (response.statusCode == 404 ||
                response.statusCode == 429 ||
                response.statusCode >= 500))) {
      return original;
    }
    if (statusCode == 3 || (statusCode == null && response.statusCode != 200)) {
      throw AiSearchRewriteException(
        _errorMessage(response.body) ??
            serviceStrings.rel_svc_backup_ai_search_http_failed(
              response.statusCode,
            ),
      );
    }

    try {
      List<String>? plan;
      try {
        plan = rust_ai_search.aiSearchRewrittenQueryPlan(body: response.body);
      } catch (_) {
        _noteRustAiSearchFailure();
      }
      if (plan != null && plan.isNotEmpty && plan.first != 'decline') {
        if (plan.first == 'malformed') {
          throw const FormatException('response is not an object');
        }
        if (plan.first == 'empty') {
          throw AiSearchRewriteException(
            serviceStrings.rel_svc_backup_ai_search_no_usable_query,
          );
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
    } on AiSearchRewriteException {
      rethrow;
    } catch (_) {
      throw AiSearchRewriteException(
        serviceStrings.rel_svc_backup_ai_search_malformed_response,
      );
    }
  }

  static String? _errorMessage(String body) {
    try {
      final plan = rust_ai_search.aiSearchErrorMessagePlan(body: body);
      if (plan.isEmpty) return null;
      if (plan.first.isNotEmpty) return plan.first;
    } catch (_) {
      _noteRustAiSearchFailure();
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
    try {
      final joined = rust_ai_search.aiSearchJoinBaseUrl(
        baseUrl: baseUrl,
        prefix: prefix,
      );
      if (joined != null) return joined;
    } catch (_) {
      _noteRustAiSearchFailure();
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
