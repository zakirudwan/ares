part of 'remote_workspace.dart';

// Cloud metadata is not authority to sign in to a different origin. Neither
// the discovery response nor a Webapp registry entry is a credential source.
// Decisions are Rust plans (rw_fleet_* in rust/src/api/workspace.rs):
// only flags/codes/counts cross, ids/names/titles/labels/versions/
// addresses/session text stay Dart. Native failure or a decline throws
// _RwPlanError via _rwCode (fail-loud, fenced by _guard), never a Dart
// twin fallback.
typedef FleetOrg = ({String id, String name});
typedef FleetAgent = ({String id, String name, String status, Uri? address});
typedef CloudInventory = ({
  List<FleetOrg> choices,
  FleetOrg? org,
  List<FleetAgent> agents,
});
typedef FleetSession = ({String id, String title, String profile});
typedef WebappGateway = ({String id, String kind, String label});
typedef WebappRegistry = ({
  String primary,
  String lastUsed,
  List<WebappGateway> entries,
});

enum WebappDirection { auto, rtl, ltr }

typedef FleetUpdateCheck = ({String install, String version, bool eligible});

/// The installation became busy after review. Nothing was sent, so the
/// operator may retry once its chats are idle.
final class FleetUpdateHeld extends WorkspaceException {
  const FleetUpdateHeld() : super(WorkspaceFailure.denied);
}

final _fleetControl = RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');
final _fleetIdPattern = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]*$');

String _fleetText(Object? raw, {int max = 256}) {
  final code = _rwCode(
    () => rust_workspace.rwFleetText(
      isString: raw is String,
      len: raw is String ? raw.length : 0,
      max: max,
      hasControl: raw is String && _fleetControl.hasMatch(raw),
    ),
    1,
  );
  if (code == 1) _fail(WorkspaceFailure.invalid);
  return raw as String;
}

String _fleetId(Object? raw) {
  final code = _rwCode(
    () => rust_workspace.rwFleetId(
      isString: raw is String,
      len: raw is String ? raw.length : 0,
      hasControl: raw is String && _fleetControl.hasMatch(raw),
      patternOk: raw is String && _fleetIdPattern.hasMatch(raw),
    ),
    1,
  );
  if (code == 1) _fail(WorkspaceFailure.invalid);
  return raw as String;
}

List<T> _fleetList<T>(
  Object? raw,
  T Function(Map) parse,
  String Function(T) id,
) {
  if (_rwCode(
        () => rust_workspace.rwFleetList(phase: 0, flag: raw is List),
        1,
      ) ==
      1) {
    _fail(WorkspaceFailure.invalid);
  }
  final seen = <String>{};
  final rows = <T>[];
  for (final e in raw as List) {
    if (_rwCode(
          () => rust_workspace.rwFleetList(phase: 1, flag: e is Map),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    final row = parse(e as Map);
    if (_rwCode(
          () => rust_workspace.rwFleetList(
            phase: 2,
            flag: seen.contains(id(row)),
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    seen.add(id(row));
    rows.add(row);
  }
  return List.unmodifiable(rows);
}

FleetOrg _org(Map raw) =>
    (id: _fleetId(raw['id']), name: _fleetText(raw['name']));
Uri? _cloudAddress(Object? raw) {
  if (raw == null) {
    _rwCode(
      () => rust_workspace.rwFleetAddress(
        isNull: true,
        urlNull: false,
        startsHttps: false,
        hostEmpty: false,
        userinfoEmpty: false,
        authorityAt: false,
        hasQuery: false,
        hasFragment: false,
        hasBackslash: false,
        hasPercent: false,
        dotSegment: false,
      ),
      2,
    );
    return null;
  }
  final text = _fleetText(raw, max: 2048);
  // Never open a launch-ticket link, URL credentials, query, user-supplied
  // path traversal or fragments returned by a remote directory.
  final url = Uri.tryParse(text);
  final code = _rwCode(
    () => rust_workspace.rwFleetAddress(
      isNull: false,
      urlNull: url == null,
      startsHttps: text.startsWith('https://'),
      hostEmpty: url != null && url.host.isEmpty,
      userinfoEmpty: url != null && url.userInfo.isEmpty,
      authorityAt: url != null && url.authority.contains('@'),
      hasQuery: url?.hasQuery ?? false,
      hasFragment: url?.hasFragment ?? false,
      hasBackslash: text.contains('\\'),
      hasPercent: text.contains('%'),
      dotSegment: text.split('/').any((s) => s == '.' || s == '..'),
    ),
    2,
  );
  if (code == 2) _fail(WorkspaceFailure.insecure);
  return url;
}

extension FleetWorkspace on WorkspaceTarget {
  /// Only health metadata and the enumerated state are shown. Upstream's
  /// access-status handler is native-grant-only at the pin; 403 is not a
  /// reason to mint a native grant, restart the gateway, or probe other hosts.
  Future<({String version, String access})> fleetDiagnostics() => _withOwner(
    () async {
      final health = await _get(['health']);
      if (_rwCode(
            () => rust_workspace.rwFleetDiag(
              phase: 0,
              a: health is Map,
              b: health is Map && health['ok'] == true,
              stateCode: 5,
            ),
            1,
          ) ==
          1) {
        _fail(WorkspaceFailure.unavailable);
      }
      final version = _fleetText((health as Map)['version']);
      String access;
      try {
        final raw = await _get(['webapp-access', 'status']);
        final gateway = raw is Map ? raw['gateway'] : null;
        final state = gateway is Map ? gateway['state'] : null;
        const states = ['off', 'serving', 'starting', 'stopped', 'unavailable'];
        final stateCode = states.indexOf(state);
        if (_rwCode(
              () => rust_workspace.rwFleetDiag(
                phase: 1,
                a: raw is Map,
                b: gateway is Map,
                stateCode: stateCode < 0 ? 5 : stateCode,
              ),
              1,
            ) ==
            1) {
          _fail(WorkspaceFailure.invalid);
        }
        access = state as String;
      } on DashboardHttpException catch (e) {
        final code = _rwCode(
          () => rust_workspace.rwFleetHttp(phase: 0, status: e.statusCode),
          2,
        );
        if (code == 0) {
          access = 'Host-only access status';
        } else if (code == 1) {
          access = 'No Web Access administration on this listener';
        } else {
          rethrow;
        }
      }
      return (version: version, access: access);
    },
  );
  Future<FleetUpdateCheck> checkFleetUpdate() => _withOwner(() async {
    final roster = await read(WorkspaceRead.profiles) as Map;
    final install = _fleetId(roster['install_id']);
    final raw = await _get(['hermes', 'update', 'check']);
    final code = _rwCode(
      () => rust_workspace.rwFleetUpdateCheck(
        isMap: raw is Map,
        canIsBool: raw is Map && raw['can_apply'] is bool,
        updIsBool: raw is Map && raw['update_available'] is bool,
        installGit: raw is Map && raw['install_method'] == 'git',
        canApply: raw is Map && raw['can_apply'] == true,
        updateAvailable: raw is Map && raw['update_available'] == true,
      ),
      2,
    );
    if (code == 0) _fail(WorkspaceFailure.invalid);
    return (
      install: install,
      version: _fleetText((raw as Map)['current_version']),
      eligible: code == 1,
    );
  });
  Future<String?> startFleetUpdate(
    FleetUpdateCheck reviewed, {
    required bool Function() admit,
  }) => _withOwner(() async {
    // Short-circuit preserved: an ineligible review never re-checks.
    final equal = reviewed.eligible && await checkFleetUpdate() == reviewed;
    if (_rwCode(
          () => rust_workspace.rwFleetGate(
            phase: 2,
            a: reviewed.eligible,
            b: equal,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.mismatch);
    }
    void admitted() {
      if (!admit()) throw const FleetUpdateHeld();
    }

    admitted();
    final raw = await _owner._dashboard.workspaceJson(
      ['hermes', 'update'],
      query: const {},
      check: checkCurrent,
      startFleetUpdate: true,
      beforeSend: admitted,
    );
    final id = raw is Map ? raw['action_id'] : null;
    final code = _rwCode(
      () => rust_workspace.rwFleetUpdateReply(
        isMap: raw is Map,
        okTrue: raw is Map && raw['ok'] == true,
        nameMatch: raw is Map && raw['name'] == 'hermes-update',
        idIsString: id is String,
        idPatternOk: id is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(id),
      ),
      2,
    );
    if (code == 2) _fail(WorkspaceFailure.denied);
    return code == 0 ? id as String : null;
  });
  Future<String> fleetUpdateOutcome(String actionId, String install) =>
      _withOwner(() async {
        final roster = await read(WorkspaceRead.profiles) as Map;
        if (_rwCode(
              () => rust_workspace.rwFleetGate(
                phase: 0,
                a: roster['install_id'] == install,
                b: false,
              ),
              1,
            ) ==
            1) {
          _fail(WorkspaceFailure.mismatch);
        }
        final raw = await _get(
          ['actions', 'hermes-update', 'status'],
          {'lines': '1'},
        );
        final receipt = raw is Map ? raw['receipt'] : null;
        final gate = _rwCode(
          () => rust_workspace.rwFleetOutcomeGate(
            isMap: raw is Map,
            nameMatch: raw is Map && raw['name'] == 'hermes-update',
            receiptIsMap: receipt is Map,
            receiptMatch: receipt is Map && receipt['action_id'] == actionId,
          ),
          2,
        );
        if (gate == 2) _fail(WorkspaceFailure.invalid);
        if (gate == 1) return 'Awaiting matching receipt';
        final outcome = (receipt as Map)['outcome'];
        const outcomes = ['success', 'partial', 'failed', 'refused'];
        final outcomeCode = outcomes.indexOf(outcome);
        final label = _rwCode(
          () => rust_workspace.rwFleetOutcomeLabel(
            outcomeCode: outcomeCode < 0 ? 4 : outcomeCode,
            followupsNonempty:
                outcome == 'success' &&
                (receipt['followups'] as List?)?.isNotEmpty == true,
          ),
          5,
        );
        return const [
          'Updated; follow-up required',
          'Updated',
          'Partially updated',
          'Update failed',
          'Update refused',
          'Not confirmed',
        ][label];
      });

  /// One deliberate send on the exact socket holding the resume receipt.
  /// Never repeat the write after an ambiguous response or reconnect.
  Future<Map<String, dynamic>> submitFleetText(
    String text,
    String submissionId,
  ) => _withOwner(() async {
    // Pre-send gate (status placeholder 0): invalid text never sends.
    if (_rwCode(
          () => rust_workspace.rwFleetSubmit(
            trimEmpty: text.trim().isEmpty,
            len: text.length,
            statusCode: 0,
          ),
          2,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    final result = await _rpc('prompt.submit', {
      'session_id': runtimeSessionId,
      'text': text,
      'submission_id': _fleetId(submissionId),
    });
    const statuses = ['streaming', 'accepted', 'queued', 'running', 'started'];
    final statusCode = statuses.indexOf(result['status']);
    if (_rwCode(
          () => rust_workspace.rwFleetSubmit(
            trimEmpty: text.trim().isEmpty,
            len: text.length,
            statusCode: statusCode < 0 ? 5 : statusCode,
          ),
          2,
        ) ==
        2) {
      _fail(WorkspaceFailure.unavailable);
    }
    return result;
  }, live: true);

  Future<CloudInventory> discoverCloud({String? orgId}) => _withOwner(() async {
    final Object? raw;
    try {
      raw = await _get(
        ['cloud', 'agents'],
        {if (orgId != null) 'org': _fleetId(orgId)},
      );
    } on DashboardHttpException catch (e) {
      if (_rwCode(
            () => rust_workspace.rwFleetHttp(phase: 1, status: e.statusCode),
            1,
          ) ==
          0) {
        _fail(
          WorkspaceFailure.denied,
        ); // Portal sign-in required/expired, not an org list.
      }
      rethrow;
    }
    if (raw is! Map) {
      _rwCode(
        () => rust_workspace.rwFleetCloud(
          isMap: false,
          needsOrg: false,
          orgPresent: false,
          orgIdGiven: orgId != null,
          orgMatch: false,
        ),
        3,
      );
      _fail(WorkspaceFailure.invalid);
    }
    if (raw['needsOrgSelection'] == true) {
      _rwCode(
        () => rust_workspace.rwFleetCloud(
          isMap: true,
          needsOrg: true,
          orgPresent: false,
          orgIdGiven: orgId != null,
          orgMatch: false,
        ),
        3,
      );
      return (
        choices: _fleetList<FleetOrg>(raw['orgs'], _org, (v) => v.id),
        org: null,
        agents: const <FleetAgent>[],
      );
    }
    // Org parse (invalid) before the mismatch gate, as in HEAD.
    final org = raw['org'] == null ? null : _org(raw['org'] as Map);
    final code = _rwCode(
      () => rust_workspace.rwFleetCloud(
        isMap: true,
        needsOrg: false,
        orgPresent: org != null,
        orgIdGiven: orgId != null,
        orgMatch: orgId != null && org != null && orgId == org.id,
      ),
      3,
    );
    if (code == 2) _fail(WorkspaceFailure.mismatch);
    return (
      choices: const <FleetOrg>[],
      org: org,
      agents: _fleetList<FleetAgent>(
        raw['agents'],
        (r) => (
          id: _fleetId(r['id']),
          name: _fleetText(r['name']),
          status: _fleetText(r['status']),
          address: _cloudAddress(r['dashboardUrl']),
        ),
        (v) => v.id,
      ),
    );
  });

  Future<({List<FleetSession> rows, int total})> fleetSessions({
    int offset = 0,
  }) => _withOwner(() async {
    if (_rwCode(
          () => rust_workspace.rwFleetSessions(
            phase: 0,
            a: offset < 0,
            b: false,
            c: false,
            d: false,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    final raw = await _get(
      ['sessions'],
      {'order': 'recent', 'limit': '30', 'offset': '$offset'},
    );
    if (_rwCode(
          () => rust_workspace.rwFleetSessions(
            phase: 1,
            a: raw is Map,
            b: raw is Map && raw['offset'] == offset,
            c: raw is Map && raw['total'] is int,
            d:
                raw is Map &&
                raw['storage'] is Map &&
                (raw['storage'] as Map).isNotEmpty,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.unavailable);
    }
    final rows = _fleetList<FleetSession>((raw as Map)['sessions'], (r) {
      final p = _fleetText(r['profile']);
      final pick = _rwCode(
        () => rust_workspace.rwFleetSessionRow(
          profileMismatch: effectiveProfile != null && effectiveProfile != p,
          titleEmpty: r['title'] == null || r['title'] == '',
        ),
        2,
      );
      if (pick == 2) _fail(WorkspaceFailure.mismatch);
      final id = _fleetId(r['id']);
      return (
        id: id,
        profile: p,
        title: pick == 1 ? id : _fleetText(r['title'], max: 4096),
      );
    }, (r) => r.id);
    return (rows: rows, total: raw['total'] as int);
  });

  Future<Object?> _machineRead(String path) => _owner._dashboard.workspaceJson(
    [path],
    query: const {},
    check: checkCurrent,
  );
  Future<WebappRegistry> webappRegistry() => _withOwner(() async {
    final raw = await _machineRead('gateway-connections');
    if (raw is! Map) {
      _rwCode(
        () => rust_workspace.rwFleetRegistry(
          isMap: false,
          primaryIn: false,
          lastIn: false,
        ),
        1,
      );
      _fail(WorkspaceFailure.invalid);
    }
    final entries = _fleetList<WebappGateway>(
      raw['connections'],
      (r) => (
        id: _fleetId(r['id']),
        label: _fleetText(r['label']),
        kind: _fleetText(r['kind']),
      ),
      (v) => v.id,
    );
    final primary = _fleetId(raw['primary']);
    final last = _fleetId(raw['lastUsed']);
    if (_rwCode(
          () => rust_workspace.rwFleetRegistry(
            isMap: true,
            primaryIn: entries.any((r) => r.id == primary),
            lastIn: entries.any((r) => r.id == last),
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    return (primary: primary, lastUsed: last, entries: entries);
  });
  Future<WebappRegistry> setWebappPrimary(WebappGateway row) =>
      _withOwner(() async {
        final reviewed = await webappRegistry();
        if (_rwCode(
              () => rust_workspace.rwFleetPrimary(
                phase: 0,
                a: reviewed.entries.contains(row),
                b: false,
              ),
              1,
            ) ==
            1) {
          _fail(WorkspaceFailure.mismatch);
        }
        final reply = await _owner._dashboard.workspaceJson(
          ['gateway-connections', _fleetId(row.id), 'primary'],
          query: const {},
          check: checkCurrent,
          makeWebappPrimary: true,
        );
        if (_rwCode(
              () => rust_workspace.rwFleetPrimary(
                phase: 1,
                a: reply is Map,
                b: reply is Map && reply['ok'] == true,
              ),
              1,
            ) ==
            1) {
          _fail(WorkspaceFailure.invalid);
        }
        final actual = await webappRegistry();
        if (_rwCode(
              () => rust_workspace.rwFleetPrimary(
                phase: 2,
                a: actual.primary == row.id,
                b: actual.entries.contains(row),
              ),
              1,
            ) ==
            1) {
          _fail(WorkspaceFailure.mismatch);
        }
        return actual;
      });
  Future<WebappDirection> webappDirection() => _withOwner(() async {
    final raw = await _machineRead('ui-preferences');
    final values = raw is Map ? raw['values'] : null;
    final dir = values is Map ? values['hermes.desktop.textDirection'] : null;
    final dirCode = dir == null
        ? 0
        : dir == 'rtl'
        ? 1
        : dir == 'ltr'
        ? 2
        : 3;
    final code = _rwCode(
      () => rust_workspace.rwFleetDirection(
        isMap: raw is Map,
        existsIsBool: raw is Map && raw['exists'] is bool,
        revisionIsInt: raw is Map && raw['revision'] is int,
        valuesIsMap: values is Map,
        dirCode: values is Map ? dirCode : 3,
      ),
      3,
    );
    if (code == 3) _fail(WorkspaceFailure.invalid);
    return WebappDirection.values[code];
  });
  Future<WebappDirection> setWebappDirection(WebappDirection value) =>
      _withOwner(() async {
        await _owner._dashboard.workspaceJson(
          ['ui-preferences'],
          query: const {},
          check: checkCurrent,
          webappDirection: value.name,
        );
        final actualDirection = await webappDirection();
        if (_rwCode(
              () => rust_workspace.rwFleetGate(
                phase: 1,
                a: actualDirection == value,
                b: false,
              ),
              1,
            ) ==
            1) {
          _fail(WorkspaceFailure.mismatch);
        }
        return value;
      });
}
