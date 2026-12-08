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
import '../../src/rust/frb_generated.dart' show RustLib;
import 'nextgen_gateway.dart';
import '../nextgen_l10n.dart';

bool _rustPrInitStarted = false;
void _rustPrFallbackInit() {
  if (_rustPrInitStarted) return;
  _rustPrInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

T? _rustPr<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    _rustPrFallbackInit();
    return null;
  }
}

List<String> _sortedHeaderKeys(Map<String, String> headers) {
  final keys = headers.keys.toList();
  final plan = _rustPr(() => rust_pr.projectsHeaderOrderPlan(names: keys));
  if (plan != null &&
      plan.length == keys.length &&
      plan.every((i) => i >= 0 && i < keys.length)) {
    return [for (final i in plan) keys[i]];
  }
  return keys..sort();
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
          if ((_rustPr(
                    () => rust_pr.projectsScopeExtrasCode(
                      hasDeploymentToken: connection.deploymentToken != null,
                      headerCount: connection.customHeaders.length,
                    ),
                  ) ??
                  (connection.deploymentToken != null ||
                          connection.customHeaders.isNotEmpty
                      ? 1
                      : 0)) ==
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
      connectionId:
          _rustPr(
            () => rust_pr.projectsConnectionId(cacheScope: '$cacheScope'),
          ) ??
          'nextgen_$cacheScope',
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
    final loadCached =
        _rustPr(
          () => rust_pr.projectsLoadCachedCode(
            supportUnknown:
                repository.current.support == ProjectsSupport.unknown,
          ),
        ) ??
        (repository.current.support == ProjectsSupport.unknown ? 1 : 0);
    if (loadCached == 1) {
      await repository.loadCached();
    }
    final open =
        _rustPr(() => rust_pr.projectsOpenCode(closed: _closed)) ??
        (_closed ? 0 : 1);
    if (open == 1) await repository.refresh();
  }

  Future<Map<String, dynamic>> _call(
    String method,
    Map<String, dynamic> params,
  ) async {
    if ((_rustPr(() => rust_pr.projectsOpenCode(closed: _closed)) ??
            (_closed ? 0 : 1)) ==
        0) {
      throw StateError(ngL.ng_release_projects_scope_changed);
    }
    await gateway.connected();
    if ((_rustPr(() => rust_pr.projectsOpenCode(closed: _closed)) ??
            (_closed ? 0 : 1)) ==
        0) {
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
