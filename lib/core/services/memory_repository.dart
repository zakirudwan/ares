import 'package:http/http.dart' as http;
import 'tailnet_runtime.dart';

import '../models/memory_fact.dart';
import 'connection_manager.dart';
import 'desktop_gateway_client.dart';
import '../../src/rust/api/profile_memory.dart' as rust_memory;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class MemoryRepositoryPlanError extends StateError {
  MemoryRepositoryPlanError(super.message);
}

T _memoryPlan<T>(T Function() call) {
  try {
    return call();
  } on MemoryRepositoryPlanError {
    rethrow;
  } catch (err) {
    throw MemoryRepositoryPlanError('plan failed: $err');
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
    final profile = connection.gatewayProfile?.trim();
    final profilePlan = _memoryPlan(
      () => rust_memory.memoryProfilePlan(
        profile: connection.gatewayProfile ?? '',
      ),
    );
    // Decline sah: non-ASCII profile keeps Dart trim.
    if (profilePlan.isEmpty) {
      if ((connection.gatewayProfile ?? '').codeUnits.every(
        (unit) => unit <= 127,
      )) {
        throw MemoryRepositoryPlanError('profile declined plain input');
      }
    } else if (profilePlan.length != 1 ||
        profilePlan.single != (profile ?? '')) {
      throw MemoryRepositoryPlanError('profile plan mismatch');
    }
    return MemoryRepository._(
      DashboardClient(
        host: origin.host,
        port: origin.port,
        useHttps: origin.scheme == 'https',
        pathPrefix: () {
          final want = origin.path == '/' ? '' : origin.path;
          final prefix = _memoryPlan(
            () => rust_memory.memoryPathPrefix(path: origin.path),
          );
          if (prefix != want) {
            throw MemoryRepositoryPlanError('path prefix mismatch');
          }
          return want;
        }(),
        proxied: connection.dashboardProxied,
        username: connection.dashboardUsername,
        password: connection.dashboardPassword,
        clientCertificate: connection.clientCertificate,
        deploymentToken: connection.deploymentToken,
        customHeaders: connection.customHeaders,
        tlsClientFactory: TailnetRuntime.factoryForConnection(connection),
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
    final want =
        detail['ok'] != true ||
            detail['kind'] != 'memory' ||
            detail['id'] != fact.id ||
            content is! String ||
            content.trim().isEmpty ||
            !content.startsWith(fact.content)
        ? 0
        : 1;
    final code = _memoryPlan(
      () => rust_memory.memoryFullFactCode(
        ok: detail['ok'] == true,
        kindIsMemory: detail['kind'] == 'memory',
        idMatches: detail['id'] == fact.id,
        contentIsString: content is String,
        content: content is String ? content : '',
        factContent: fact.content,
      ),
    );
    // Decline sah: non-ASCII content keeps Dart plain checks.
    if (code == -1) {
      final plain =
          (content is! String ||
              content.codeUnits.every((unit) => unit <= 127)) &&
          fact.content.codeUnits.every((unit) => unit <= 127);
      if (plain) {
        throw MemoryRepositoryPlanError('full fact declined plain input');
      }
    } else if (code != want) {
      throw MemoryRepositoryPlanError('full fact mismatch: $code');
    }
    if (want != 1) {
      throw const FormatException(
        'Expected full content for the requested fact',
      );
    }
    return content as String;
  }

  void close() => _client.close();
}
