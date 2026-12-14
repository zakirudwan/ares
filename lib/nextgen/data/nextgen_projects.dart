// One Projects authority per NextGen gateway (connection + Hermes profile).
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/project_folder_discovery.dart';
import '../../core/services/project_folder_provisioner.dart';
import '../../core/services/projects_gateway_client.dart';
import '../../core/services/projects_repository.dart';
import '../../core/services/projects_root_preference.dart';
import '../../core/services/projects_root_resolver.dart';
import '../../core/services/remote_files_client.dart';
import '../../core/services/ws_client.dart';
import '../../src/rust/api/projects_readaloud.dart' as rust_pr;
import 'nextgen_gateway.dart';
import '../nextgen_l10n.dart';

/// Alias of the core [ProjectsPlanError] so repository fences catch it.
typedef NgProjectsPlanError = ProjectsPlanError;

T _prPlan<T>(T Function() call) {
  try {
    return call();
  } on NgProjectsPlanError {
    rethrow;
  } catch (_) {
    throw NgProjectsPlanError('projects plan failed');
  }
}

bool _hasUnpairedSurrogate(String s) {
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

bool _isAscii(String s) => s.codeUnits.every((c) => c < 0x80);

List<String> _sortedHeaderKeys(Map<String, String> headers) {
  final keys = headers.keys.toList();
  final twin = [...keys]..sort();
  // Non-ASCII names decline ([-1]) in Rust; Dart UTF-16 sort stays exact.
  // Unpaired surrogates never cross FFI.
  if (keys.any((k) => !_isAscii(k) || _hasUnpairedSurrogate(k))) return twin;
  final plan = _prPlan(() => rust_pr.projectsHeaderOrderPlan(names: keys));
  if (plan.length != keys.length) {
    throw NgProjectsPlanError('projectsHeaderOrderPlan payload');
  }
  final planned = <String>[];
  for (final i in plan) {
    if (i < 0 || i >= keys.length) {
      throw NgProjectsPlanError('projectsHeaderOrderPlan payload');
    }
    planned.add(keys[i]);
  }
  for (var i = 0; i < twin.length; i++) {
    if (planned[i] != twin[i]) {
      throw NgProjectsPlanError('projectsHeaderOrderPlan payload');
    }
  }
  return twin;
}

int _extrasCode(bool hasToken, int headerCount) {
  final twin = (hasToken || headerCount > 0) ? 1 : 0;
  if (headerCount > 2147483647) return twin;
  final code = _prPlan(
    () => rust_pr.projectsScopeExtrasCode(
      hasDeploymentToken: hasToken,
      headerCount: headerCount,
    ),
  );
  if (code != twin) {
    throw NgProjectsPlanError('projectsScopeExtrasCode payload');
  }
  return twin;
}

int _openCode(bool closed) {
  final twin = closed ? 0 : 1;
  final code = _prPlan(() => rust_pr.projectsOpenCode(closed: closed));
  if (code != twin) throw NgProjectsPlanError('projectsOpenCode payload');
  return twin;
}

class NgProjects {
  NgProjects(this.gateway, SharedPreferences preferences) {
    final connection = gateway.connection;
    final roots = ProjectsRootPreference(preferences);
    String? readConfiguredRoot() => roots.read(
      connectionIdentity: ProjectsRootPreference.identityOf(connection),
    );
    final cacheScope = sha256.convert(
      utf8.encode(
        jsonEncode([
          connection.toMap(),
          connection.apiKey,
          connection.dashboardPassword,
          connection.clientCertificate?.privateKeyPassword,
          if (_extrasCode(
                connection.deploymentToken != null,
                connection.customHeaders.length,
              ) ==
              1) ...[
            connection.deploymentToken,
            {
              for (final k in _sortedHeaderKeys(connection.customHeaders))
                k: connection.customHeaders[k],
            },
          ],
        ]),
      ),
    );
    repository = ProjectsRepository(
      client: ProjectsGatewayClient(_call),
      preferences: preferences,
      connectionId: () {
        final twin = 'nextgen_$cacheScope';
        final id = _prPlan(
          () => rust_pr.projectsConnectionId(cacheScope: '$cacheScope'),
        );
        if (id != twin) {
          throw NgProjectsPlanError('projectsConnectionId payload');
        }
        return twin;
      }(),
      folderProvisioner: DashboardFolderProvisioner(
        gateway.dashboard,
        readConfiguredRoot: readConfiguredRoot,
      ),
    );
    final files = RemoteFilesClient(
      dashboard: gateway.dashboard,
      profile: gateway.profile,
    );
    folderDiscovery = DashboardProjectFolderDiscovery(
      listDirectory: files.listDirectory,
      roots: ProjectsRootResolver(
        dashboard: gateway.dashboard,
        readConfiguredRoot: readConfiguredRoot,
      ),
    );
  }

  final NextGenGateway gateway;
  late final ProjectsRepository repository;
  late final ProjectFolderDiscovery folderDiscovery;
  bool _closed = false;
  Future<void>? _loading;

  // Non-blocking greeting discovery shares the browser's cache and transport.
  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);
  Future<void> _load() async {
    final supportUnknown =
        repository.current.support == ProjectsSupport.unknown;
    final loadCached = _prPlan(
      () => rust_pr.projectsLoadCachedCode(supportUnknown: supportUnknown),
    );
    if (loadCached != (supportUnknown ? 1 : 0)) {
      throw NgProjectsPlanError('projectsLoadCachedCode payload');
    }
    if (loadCached == 1) {
      await repository.loadCached();
    }
    if (_openCode(_closed) == 1) await repository.refresh();
  }

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, dynamic> params,
  ) async {
    if (_openCode(_closed) == 0) {
      throw StateError(ngL.ng_release_projects_scope_changed);
    }
    await gateway.connected();
    if (_openCode(_closed) == 0) {
      throw StateError(ngL.ng_release_projects_scope_changed);
    }
    try {
      return {'result': await gateway.call(method, params)};
    } on JsonRpcError catch (error) {
      return {
        'error': {
          'code': error.code,
          'message': error.message,
          'data': error.data,
        },
      };
    }
  }

  void close() {
    _closed = true;
    unawaited(repository.close());
    // All clients above borrow the gateway's authenticated dashboard/socket.
  }
}
