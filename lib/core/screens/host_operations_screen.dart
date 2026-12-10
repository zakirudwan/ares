import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/connection_manager.dart';
import '../services/remote_workspace.dart';
import '../../src/rust/api/host_operations_screen.dart' as rust_hos;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _hosBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteHos();
    return f();
  }
}

int _hosInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteHos();
    return f();
  }
}

bool _hosInit = false;
void _noteHos() {
  if (!_hosInit) {
    _hosInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// Remote-host logs, health, maintenance, Curator and update. This is not the
/// Ares client update check and it does not operate this device.
class HostOperationsScreen extends StatefulWidget {
  const HostOperationsScreen({
    super.key,
    required this.owner,
    required this.route,
    required this.connection,
  });

  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final SavedConnection connection;

  @override
  State<HostOperationsScreen> createState() => _HostOperationsScreenState();
}

class _HostOperationsScreenState extends State<HostOperationsScreen> {
  // These are log identifiers and wire-level severity tokens, not UI labels.
  static const _files = ['agent', 'errors', 'gateway', 'desktop'];
  WorkspacePane? _pane;
  WorkspaceTarget? _target;
  var _file = 'gateway';
  String? _level;
  final _search = TextEditingController();
  var _consent = false;
  var _busy = false;
  Object? _error;
  // Resolve at render time, including when the locale changes after an action.
  // Async operations (and _open from initState) never read inherited strings.
  String Function(AppLocalizations)? _output;
  RemoteHostStatus? _status;
  RemoteHostLogs? _logs;
  HostUpdateEligibility? _eligibility;
  RemoteComputerUse? _computer;
  RemoteCuratorStatus? _curator;
  String? _launchedUpdate;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _search.dispose();
    _pane?.close();
    super.dispose();
  }

  Future<WorkspaceTarget> _bound() async {
    final current = _target;
    if (_hosBool(
      () => rust_hos.hosBoundReuse(
        hasTarget: current != null,
        isCurrent: current?.isCurrent ?? false,
      ),
      () => current != null && current.isCurrent,
    )) {
      return current!;
    }
    _pane?.close();
    final pane = _pane = widget.owner.pane();
    final target = await pane.bind(widget.route);
    _target = target;
    return target;
  }

  Future<void> _open() async {
    // Snapshot input before awaiting: its controller may be disposed meanwhile.
    final search = _search.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final target = await _bound();
      final status = await target.hostStatus();
      final logs = await target.hostLogs(
        file: _file,
        level: _level,
        search:
            _hosInt(
                  () => rust_hos.hosSearchCode(empty: search.isEmpty),
                  () => search.isEmpty ? 0 : 1,
                ) ==
                0
            ? null
            : search,
      );
      final eligibility = await target.updateEligibility();
      final computer = await target.computerUse();
      final curator = await target.curatorStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _logs = logs;
        _eligibility = eligibility;
        _computer = computer;
        _curator = curator;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _errorText(AppLocalizations l, Object error) {
    // Do not surface client service exception prose or raw FormatExceptions.
    // WorkspaceException exposes the structured reason without server text.
    if (_hosInt(
          () => rust_hos.hosErrorCode(isWorkspace: error is WorkspaceException),
          () => error is WorkspaceException ? 0 : 1,
        ) ==
        0) {
      return switch ((error as WorkspaceException).reason) {
        WorkspaceFailure.stale => l.rel_ops_host_error_stale,
        WorkspaceFailure.mismatch => l.rel_ops_host_error_mismatch,
        WorkspaceFailure.unbound => l.rel_ops_host_error_unbound,
        WorkspaceFailure.unsupported => l.rel_ops_host_error_unsupported,
        WorkspaceFailure.denied => l.rel_ops_host_error_denied,
        WorkspaceFailure.ineligible => l.rel_ops_host_error_ineligible,
        WorkspaceFailure.unavailable => l.rel_ops_host_error_unavailable,
        WorkspaceFailure.invalid => l.rel_ops_host_error_invalid,
        WorkspaceFailure.insecure => l.rel_ops_host_error_insecure,
      };
    }
    return l.rel_ops_host_error_request;
  }

  String _refusalText(AppLocalizations l, String refusal) {
    // The service mixes local admission messages and server refusal text in
    // this field. Map its known local fallbacks; preserve other server prose.
    return switch (_hosInt(
      () => rust_hos.hosRefusalCode(
        eqUnknown:
            refusal ==
            'This installation is unknown, so the update was not sent',
        eqBusy: refusal == 'A chat on this installation is running',
        eqRefused: refusal == 'Remote update refused',
      ),
      () =>
          refusal == 'This installation is unknown, so the update was not sent'
          ? 0
          : refusal == 'A chat on this installation is running'
          ? 1
          : refusal == 'Remote update refused'
          ? 2
          : 3,
    )) {
      0 => l.rel_ops_host_update_unknown_installation,
      1 => l.rel_ops_host_update_busy_installation,
      2 => l.rel_ops_host_update_refused,
      _ => refusal,
    };
  }

  Future<bool> _confirm(String title, String body) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.sharedL10n.rel_ops_host_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.sharedL10n.rel_ops_host_confirm),
          ),
        ],
      ),
    );
    return _hosBool(
      () => rust_hos.hosConfirmProceed(
        answerTrue: answer == true,
        mounted: mounted,
      ),
      () => answer == true && mounted,
    );
  }

  String _profile(AppLocalizations l) =>
      _hosBool(
        () => rust_hos.hosProfileFallback(
          hasProfile: widget.route.profile != null,
        ),
        () => widget.route.profile == null,
      )
      ? l.rel_ops_host_default_profile
      : widget.route.profile!;

  Future<void> _update() async {
    final eligibility = _eligibility;
    if (!_hosBool(
      () => rust_hos.hosUpdateProceed(
        hasEligibility: eligibility != null,
        mayStart: eligibility != null && hostUpdateMayStart(eligibility),
      ),
      () => eligibility != null && hostUpdateMayStart(eligibility),
    )) {
      return;
    }
    final l = context.sharedL10n;
    final agreed = await _confirm(
      l.rel_ops_host_update,
      l.rel_ops_host_update_confirmation(_profile(l)),
    );
    if (!agreed) return;
    await _guard(() async {
      final target = await _bound();
      final launch = await target.startHostUpdate();
      if (_hosInt(
            () => rust_hos.hosPresentCode(has: launch.refused != null),
            () => launch.refused != null ? 1 : 0,
          ) ==
          1) {
        final refusal = launch.refused!;
        _output = (l) => _refusalText(l, refusal);
        return;
      }
      await _readUpdate(target, launch.actionId!);
    });
  }

  Future<void> _recheckUpdate() async {
    final actionId = _launchedUpdate;
    if (_hosInt(
          () => rust_hos.hosPresentCode(has: actionId != null),
          () => actionId != null ? 1 : 0,
        ) ==
        0) {
      return;
    }
    await _guard(() async {
      await _readUpdate(await _bound(), actionId!);
    });
  }

  /// Reads the receipt for [actionId]. Does not send another update.
  Future<void> _readUpdate(WorkspaceTarget target, String actionId) async {
    final status = await target.actionStatus('hermes-update');
    final verdict = judgeHostUpdate(
      actionId: actionId,
      running: status.running,
      receipt: status.receipt,
    );
    final unmatched = _hosBool(
      () => rust_hos.hosUnmatched(
        hasReceipt: status.receipt != null,
        idEq: status.receipt?.actionId == actionId,
      ),
      () => status.receipt == null || status.receipt!.actionId != actionId,
    );
    _launchedUpdate = actionId;
    _output = (l) => switch (_hosInt(
      () => rust_hos.hosUpdateOutputCode(
        unmatched: unmatched,
        running: status.running,
        verdictCode: verdict.index,
      ),
      () => unmatched && status.running ? 0 : verdict.index + 1,
    )) {
      0 => l.rel_ops_host_update_awaiting,
      2 => l.rel_ops_host_receipt_success,
      3 => l.rel_ops_host_receipt_partial,
      4 => l.rel_ops_host_receipt_failed,
      5 => l.rel_ops_host_receipt_refused,
      1 => l.rel_ops_host_update_running,
      _ => l.rel_ops_host_update_unknown,
    };
  }

  Future<void> _restart() async {
    final shared = _status?.sharedWith ?? const <String>[];
    final l = context.sharedL10n;
    final profile = _profile(l);
    final agreed = await _confirm(
      l.rel_ops_host_restart,
      _hosInt(
                () => rust_hos.hosRestartSharedCode(sharedCount: shared.length),
                () => shared.length > 1 ? 1 : 0,
              ) ==
              1
          ? l.rel_ops_host_restart_shared_confirmation(shared.join(', '))
          : l.rel_ops_host_restart_confirmation(profile),
    );
    if (!agreed) return;
    await _guard(() async {
      final target = await _bound();
      await target.restartHost();
      final status = await target.actionStatus('gateway-restart');
      _output = (l) => switch (_hosInt(
        () => rust_hos.hosActionOutputCode(
          running: status.running,
          exitZero: status.exitCode == 0,
        ),
        () => status.running
            ? 0
            : status.exitCode == 0
            ? 1
            : 2,
      )) {
        0 => l.rel_ops_host_restart_running,
        1 => l.rel_ops_host_restart_finished,
        _ => l.rel_ops_host_restart_failed,
      };
    });
  }

  Future<void> _maintenance(String name) async {
    await _guard(() async {
      final target = await _bound();
      final status = await target.startMaintenance(name);
      _output = (l) {
        // name is the exact command identifier; diagnostics are server output.
        final head = switch (_hosInt(
          () => rust_hos.hosActionOutputCode(
            running: status.running,
            exitZero: status.exitCode == 0,
          ),
          () => status.running
              ? 0
              : status.exitCode == 0
              ? 1
              : 2,
        )) {
          0 => l.rel_ops_host_maintenance_running(name),
          1 => l.rel_ops_host_maintenance_finished(name),
          _ => l.rel_ops_host_maintenance_failed(name),
        };
        return '$head\n${status.lines.join('\n')}';
      };
    });
  }

  Future<void> _pauseCurator(bool paused) async {
    await _guard(() async {
      final target = await _bound();
      _curator = await target.setCuratorPaused(paused);
      _output = (l) =>
          _hosInt(
                () => rust_hos.hosCuratorOutputCode(paused: paused),
                () => paused ? 0 : 1,
              ) ==
              0
          ? l.rel_ops_host_curator_paused_result
          : l.rel_ops_host_curator_resumed_result;
    });
  }

  Future<void> _reset(String targetName) async {
    final l = context.sharedL10n;
    final agreed = await _confirm(
      l.rel_ops_host_reset,
      l.rel_ops_host_reset_confirmation(targetName, _profile(l)),
    );
    if (!agreed) return;
    await _guard(() async {
      final target = await _bound();
      final deleted = await target.resetMemoryFiles(targetName);
      _output = (l) => l.rel_ops_host_reset_result(targetName, deleted.length);
    });
  }

  Future<void> _share() async {
    if (!_hosBool(
      () => rust_hos.hosShareProceed(consent: _consent),
      () => _consent,
    )) {
      return;
    }
    await _guard(() async {
      final target = await _bound();
      final share = await target.shareDiagnostics(consent: true);
      if (_hosInt(
            () => rust_hos.hosShareCode(redacted: share.redacted),
            () => share.redacted ? 1 : 0,
          ) ==
          0) {
        _output = (l) => l.rel_ops_host_share_not_redacted;
        return;
      }
      // Bundle identifiers and URLs come from the server and remain verbatim.
      final links = share.urls.entries
          .map((e) => '${e.key}: ${e.value}')
          .join('\n');
      _output = (_) => links;
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) _error = error;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    final scheme = Theme.of(context).colorScheme;
    final eligibility = _eligibility;
    final mayUpdate = _hosBool(
      () => rust_hos.hosMayUpdate(
        hasEligibility: eligibility != null,
        mayStart: eligibility != null && hostUpdateMayStart(eligibility),
      ),
      () => eligibility != null && hostUpdateMayStart(eligibility),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(l.rel_ops_host_title),
        actions: [
          IconButton(
            tooltip: l.rel_ops_host_refresh,
            onPressed:
                _hosBool(
                  () => rust_hos.hosBusyDisabled(busy: _busy),
                  () => _busy,
                )
                ? null
                : _open,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            l.rel_ops_host_scope(widget.connection.label, _profile(l)),
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          if (_hosInt(
                () => rust_hos.hosPresentCode(has: _error != null),
                () => _error != null ? 1 : 0,
              ) ==
              1)
            Text(_errorText(l, _error!), key: const Key('host-error')),
          if (_hosInt(
                () => rust_hos.hosPresentCode(has: _status != null),
                () => _status != null ? 1 : 0,
              ) ==
              1)
            Text(
              _hosInt(
                        () =>
                            rust_hos.hosRunningCode(running: _status!.running),
                        () => _status!.running ? 1 : 0,
                      ) ==
                      1
                  ? l.rel_ops_host_health_running(
                      _status!.version,
                      _status!.activeSessions,
                    )
                  : l.rel_ops_host_health_stopped(
                      _status!.version,
                      _status!.activeSessions,
                    ),
              key: const Key('host-health'),
            ),
          if (_hosInt(
                () => rust_hos.hosPresentCode(
                  has: _status?.heartbeatStaleSeconds != null,
                ),
                () => _status?.heartbeatStaleSeconds != null ? 1 : 0,
              ) ==
              1)
            Text(
              l.rel_ops_host_heartbeat_stale(_status!.heartbeatStaleSeconds!),
            ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                key: const Key('host-restart'),
                onPressed:
                    _hosBool(
                      () => rust_hos.hosBusyDisabled(busy: _busy),
                      () => _busy,
                    )
                    ? null
                    : _restart,
                child: Text(l.rel_ops_host_restart),
              ),
              FilledButton(
                key: const Key('host-update'),
                onPressed:
                    _hosBool(
                      () => rust_hos.hosUpdateDisabled(
                        busy: _busy,
                        mayUpdate: mayUpdate,
                      ),
                      () => _busy || !mayUpdate,
                    )
                    ? null
                    : _update,
                child: Text(l.rel_ops_host_update),
              ),
              OutlinedButton(
                onPressed:
                    _hosBool(
                      () => rust_hos.hosBusyDisabled(busy: _busy),
                      () => _busy,
                    )
                    ? null
                    : () => _maintenance('doctor'),
                child: Text(l.rel_ops_host_doctor),
              ),
              OutlinedButton(
                onPressed:
                    _hosBool(
                      () => rust_hos.hosBusyDisabled(busy: _busy),
                      () => _busy,
                    )
                    ? null
                    : () => _maintenance('security-audit'),
                child: Text(l.rel_ops_host_security_audit),
              ),
            ],
          ),
          // Eligibility message, logs, driver checks and last-run timestamp are
          // explicit backend diagnostics, not client-authored status labels.
          if (_hosInt(
                () =>
                    rust_hos.hosPresentCode(has: eligibility?.message != null),
                () => eligibility?.message != null ? 1 : 0,
              ) ==
              1)
            Text(eligibility!.message!, key: const Key('host-update-message')),
          Text(
            _hosInt(
                      () => rust_hos.hosPresentCode(has: _output != null),
                      () => _output != null ? 1 : 0,
                    ) ==
                    1
                ? _output!.call(l)
                : '',
            key: const Key('host-output'),
          ),
          if (_hosInt(
                () => rust_hos.hosPresentCode(has: _launchedUpdate != null),
                () => _launchedUpdate != null ? 1 : 0,
              ) ==
              1)
            OutlinedButton(
              key: const Key('host-update-recheck'),
              onPressed:
                  _hosBool(
                    () => rust_hos.hosBusyDisabled(busy: _busy),
                    () => _busy,
                  )
                  ? null
                  : _recheckUpdate,
              child: Text(l.rel_ops_host_check_receipt),
            ),
          const SizedBox(height: 12),
          Text(l.rel_ops_host_logs),
          Wrap(
            spacing: 8,
            children: [
              for (final file in _files)
                ChoiceChip(
                  label: Text(file),
                  selected: _hosBool(
                    () => rust_hos.hosSelected(eq: _file == file),
                    () => _file == file,
                  ),
                  onSelected: _busy
                      ? null
                      : (_) {
                          setState(() => _file = file);
                          _open();
                        },
                ),
              for (final level in ['INFO', 'WARNING', 'ERROR'])
                ChoiceChip(
                  label: Text(level),
                  selected: _hosBool(
                    () => rust_hos.hosSelected(eq: _level == level),
                    () => _level == level,
                  ),
                  onSelected: _busy
                      ? null
                      : (selected) {
                          setState(
                            () => _level =
                                _hosInt(
                                      () => rust_hos.hosLevelNextCode(
                                        selected: selected,
                                      ),
                                      () => selected ? 1 : 0,
                                    ) ==
                                    1
                                ? level
                                : null,
                          );
                          _open();
                        },
                ),
            ],
          ),
          TextField(
            controller: _search,
            decoration: InputDecoration(labelText: l.rel_ops_host_search_logs),
            onSubmitted: (_) => _open(),
          ),
          Text(_logs?.lines.join('\n') ?? '', key: const Key('host-logs')),
          const SizedBox(height: 12),
          Text(l.rel_ops_host_driver),
          Text(l.rel_ops_host_driver_scope),
          if (_hosInt(
                () => rust_hos.hosPresentCode(has: _computer != null),
                () => _computer != null ? 1 : 0,
              ) ==
              1)
            Text(
              l.rel_ops_host_computer_status(
                _computer!.platform,
                _hosInt(
                          () => rust_hos.hosPresentCode(
                            has: _computer!.installed,
                          ),
                          () => _computer!.installed ? 1 : 0,
                        ) ==
                        1
                    ? l.rel_ops_host_true
                    : l.rel_ops_host_false,
                switch (_hosInt(
                  () => rust_hos.hosReadyCode(
                    hasReady: _computer!.ready != null,
                    ready: _computer!.ready ?? false,
                  ),
                  () => switch (_computer!.ready) {
                    true => 0,
                    false => 1,
                    null => 2,
                  },
                )) {
                  0 => l.rel_ops_host_true,
                  1 => l.rel_ops_host_false,
                  _ => l.rel_ops_host_null,
                },
              ),
              key: const Key('host-computer-use'),
            ),
          for (final check in _computer?.checks ?? const [])
            Text('${check.label}: ${check.status}. ${check.message}'),
          const SizedBox(height: 12),
          Text(l.rel_ops_host_curator),
          if (_hosInt(
                () => rust_hos.hosPresentCode(has: _curator != null),
                () => _curator != null ? 1 : 0,
              ) ==
              1)
            SwitchListTile(
              key: const Key('host-curator-paused'),
              title: Text(
                _hosInt(
                          () =>
                              rust_hos.hosPausedCode(paused: _curator!.paused),
                          () => _curator!.paused ? 1 : 0,
                        ) ==
                        1
                    ? l.rel_ops_host_curator_paused
                    : l.rel_ops_host_curator_running,
              ),
              subtitle: Text(
                _hosInt(
                          () => rust_hos.hosPresentCode(
                            has: _curator!.lastRunAt != null,
                          ),
                          () => _curator!.lastRunAt != null ? 1 : 0,
                        ) ==
                        1
                    ? _curator!.lastRunAt!
                    : l.rel_ops_host_no_run,
              ),
              value:
                  _hosInt(
                    () => rust_hos.hosPausedCode(paused: _curator!.paused),
                    () => _curator!.paused ? 1 : 0,
                  ) ==
                  1,
              onChanged:
                  _hosBool(
                    () => rust_hos.hosBusyDisabled(busy: _busy),
                    () => _busy,
                  )
                  ? null
                  : _pauseCurator,
            ),
          OutlinedButton(
            onPressed:
                _hosBool(
                  () => rust_hos.hosBusyDisabled(busy: _busy),
                  () => _busy,
                )
                ? null
                : () => _maintenance('curator-run'),
            child: Text(l.rel_ops_host_run_curator),
          ),
          const SizedBox(height: 12),
          Text(l.rel_ops_host_reset),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                key: const Key('host-reset-memory'),
                onPressed:
                    _hosBool(
                      () => rust_hos.hosBusyDisabled(busy: _busy),
                      () => _busy,
                    )
                    ? null
                    : () => _reset('memory'),
                child: Text(l.rel_ops_host_reset_memory),
              ),
              OutlinedButton(
                onPressed:
                    _hosBool(
                      () => rust_hos.hosBusyDisabled(busy: _busy),
                      () => _busy,
                    )
                    ? null
                    : () => _reset('user'),
                child: Text(l.rel_ops_host_reset_user),
              ),
              OutlinedButton(
                onPressed:
                    _hosBool(
                      () => rust_hos.hosBusyDisabled(busy: _busy),
                      () => _busy,
                    )
                    ? null
                    : () => _reset('all'),
                child: Text(l.rel_ops_host_reset_both),
              ),
            ],
          ),
          CheckboxListTile(
            key: const Key('host-consent'),
            value: _consent,
            onChanged: _busy
                ? null
                : (value) => setState(
                    () => _consent = _hosBool(
                      () => rust_hos.hosConsentValue(
                        hasValue: value != null,
                        value: value ?? false,
                      ),
                      () => value ?? false,
                    ),
                  ),
            title: Text(l.rel_ops_host_share_consent),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          FilledButton(
            key: const Key('host-share'),
            onPressed:
                _hosBool(
                  () =>
                      rust_hos.hosShareDisabled(busy: _busy, consent: _consent),
                  () => _busy || !_consent,
                )
                ? null
                : _share,
            child: Text(l.rel_ops_host_share),
          ),
        ],
      ),
    );
  }
}
