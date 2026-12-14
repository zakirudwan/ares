part of 'remote_workspace.dart';

/// Public registry fields only. Never retain keyPath, tokens or raw errors.
typedef ManagedSshHost = ({String id, String label, String host, int port});
typedef ManagedSshStatus = ({
  String host,
  int localPort,
  int remotePort,
  bool reused,
  String version,
});

final class ManagedSshKeyChanged extends WorkspaceException {
  const ManagedSshKeyChanged() : super(WorkspaceFailure.denied);
}

extension ManagedSshWorkspace on WorkspaceTarget {
  Future<List<ManagedSshHost>> managedSshHosts() => _withOwner(() async {
    final raw = await _owner._dashboard.managedSshJson(
      method: 'GET',
      check: checkCurrent,
    );
    if (raw is! Map || raw['connections'] is! List) {
      _fail(WorkspaceFailure.invalid);
    }
    return _fleetList<ManagedSshHost>(
      (raw['connections'] as List).where((r) {
        if (r is! Map) return false;
        final want = r['kind'] == 'ssh';
        final kind = r['kind'] is String ? r['kind'] as String : '';
        if (_rwUnpairedSurrogate(kind)) return want;
        final int code;
        try {
          code = rust_ssh.managedSshKindCode(kind: kind);
        } catch (e) {
          throw RemoteWorkspacePlanError('managed ssh kind plan failed');
        }
        if (code != (want ? 1 : 0)) {
          throw RemoteWorkspacePlanError(
            'managed ssh kind plan mismatch: $code',
          );
        }
        return want;
      }).toList(),
      (r) {
        final rawPort = r['port'] ?? 22;
        final wantPort = rawPort is int && rawPort >= 1 && rawPort <= 65535
            ? rawPort
            : -1;
        final int port;
        try {
          port = rust_ssh.managedSshPortCode(
            port: rawPort is int && rawPort >= 1 && rawPort <= 65535
                ? rawPort
                : -1,
          );
        } catch (e) {
          throw RemoteWorkspacePlanError('managed ssh port plan failed');
        }
        if (port != wantPort) {
          throw RemoteWorkspacePlanError(
            'managed ssh port plan mismatch: $port',
          );
        }
        if (port < 0) {
          _fail(WorkspaceFailure.invalid);
        }
        return (
          id: _fleetId(r['id']),
          label: _fleetText(r['label']),
          host: _fleetText(r['host']),
          port: port,
        );
      },
      (r) => r.id,
    );
  });

  Future<ManagedSshStatus?> managedSsh(
    ManagedSshHost row, {
    String method = 'GET',
  }) => _withOwner(() async {
    final wantMethod = switch (method) {
      'GET' => 0,
      'POST' => 1,
      'DELETE' => 2,
      _ => -1,
    };
    final int methodCode;
    if (_rwUnpairedSurrogate(method)) {
      methodCode = wantMethod;
    } else {
      try {
        methodCode = rust_ssh.managedSshMethodCode(method: method);
      } catch (e) {
        throw RemoteWorkspacePlanError('managed ssh method plan failed');
      }
      if (methodCode != wantMethod) {
        throw RemoteWorkspacePlanError(
          'managed ssh method plan mismatch: $methodCode',
        );
      }
    }
    final methodOk = methodCode >= 0;
    if (!methodOk) {
      _fail(WorkspaceFailure.invalid);
    }
    // Re-read after confirmation. An edited host/port/id must not inherit consent.
    if (!(await managedSshHosts()).contains(row)) {
      _fail(WorkspaceFailure.mismatch);
    }
    final Object? raw;
    try {
      raw = await _owner._dashboard.managedSshJson(
        connectionId: row.id,
        method: method,
        check: checkCurrent,
      );
    } on DashboardHostKeyChanged {
      throw const ManagedSshKeyChanged();
    }
    if (raw is! Map || raw['ok'] != true) _fail(WorkspaceFailure.invalid);
    if (method == 'DELETE') {
      if (raw['disconnected'] is! bool) _fail(WorkspaceFailure.invalid);
      return null;
    }
    if (raw['connected'] == false) return null;
    if (raw['connected'] != true ||
        raw['host'] != row.host ||
        raw['reused'] is! bool) {
      _fail(WorkspaceFailure.mismatch);
    }
    final data = raw;
    int port(String key) {
      final p = data[key];
      final want = p is int && p >= 1 && p <= 65535 ? p : -1;
      final int code;
      try {
        code = rust_ssh.managedSshPortCode(
          port: p is int && p >= 1 && p <= 65535 ? p : -1,
        );
      } catch (e) {
        throw RemoteWorkspacePlanError('managed ssh port plan failed');
      }
      if (code != want) {
        throw RemoteWorkspacePlanError('managed ssh port plan mismatch: $code');
      }
      if (code < 0) _fail(WorkspaceFailure.invalid);
      return code;
    }

    return (
      host: row.host,
      localPort: port('localPort'),
      remotePort: port('remotePort'),
      reused: data['reused'] as bool,
      // A failed non-essential --version probe is legitimately empty upstream.
      version: data['hermesVersion'] == ''
          ? ''
          : _fleetText(data['hermesVersion']),
    );
  });
}
