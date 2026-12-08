import 'package:http/http.dart' as http;

import '../models/memory_fact.dart';
import 'connection_manager.dart';
import 'desktop_gateway_client.dart';
import '../../src/rust/api/profile_memory.dart' as rust_memory;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustMemoryInitStarted = false;

void _noteRustMemoryFailure() {
  if (!_rustMemoryInitStarted) {
    _rustMemoryInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Read-only access to the dashboard's profile-scoped built-in memory facts.
/// Owns its HTTP client; no settings, files or external memories are mutated.
class MemoryRepository {
  final DashboardClient _client;
  final String? _profile;

  MemoryRepository._(this._client, this._profile);

  factory MemoryRepository.fromConnection(
    SavedConnection connection, {
    http.Client? httpClient,
  }) {
    final origin = Uri.parse(
      DesktopGatewayClient.normalizedGatewayBaseUrl(connection),
    );
    var profile = connection.gatewayProfile?.trim();
    try {
      final plan = rust_memory.memoryProfilePlan(
        profile: connection.gatewayProfile ?? '',
      );
      if (plan.length == 1) profile = plan[0];
    } catch (_) {
      _noteRustMemoryFailure();
    }
    return MemoryRepository._(
      DashboardClient(
        host: origin.host,
        port: origin.port,
        useHttps: origin.scheme == 'https',
        pathPrefix: () {
          try {
            return rust_memory.memoryPathPrefix(path: origin.path);
          } catch (_) {
            _noteRustMemoryFailure();
            return origin.path == '/' ? '' : origin.path;
          }
        }(),
        proxied: connection.dashboardProxied,
        username: connection.dashboardUsername,
        password: connection.dashboardPassword,
        clientCertificate: connection.clientCertificate,
        deploymentToken: connection.deploymentToken,
        customHeaders: connection.customHeaders,
        httpClient: httpClient,
      ),
      profile == null || profile.isEmpty ? null : profile,
    );
  }

  Map<String, String> _query([Map<String, String> values = const {}]) => {
    ...values,
    'profile': ?_profile,
  };

  Future<List<MemoryFact>> loadFacts() async {
    final graph = await _client.apiGet(
      'learning/graph',
      queryParameters: _query(),
    );
    return MemoryFact.parseGraph(graph);
  }

  Future<String> loadFullFact(MemoryFact fact) async {
    if (!fact.hasStableIdentity) {
      throw const FormatException(
        'Full memory reads require fingerprinted IDs',
      );
    }
    final detail = await _client.apiGet(
      'learning/node',
      queryParameters: _query({'id': fact.id}),
    );
    final content = detail['content'];
    int? code;
    try {
      code = rust_memory.memoryFullFactCode(
        ok: detail['ok'] == true,
        kindIsMemory: detail['kind'] == 'memory',
        idMatches: detail['id'] == fact.id,
        contentIsString: content is String,
        content: content is String ? content : '',
        factContent: fact.content,
      );
      if (code < 0) code = null;
    } catch (_) {
      _noteRustMemoryFailure();
    }
    code ??=
        detail['ok'] != true ||
            detail['kind'] != 'memory' ||
            detail['id'] != fact.id ||
            content is! String ||
            content.trim().isEmpty ||
            !content.startsWith(fact.content)
        ? 0
        : 1;
    if (code != 1) {
      throw const FormatException(
        'Expected full content for the requested fact',
      );
    }
    return content as String;
  }

  void close() => _client.close();
}
