import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';
import '../../src/rust/api/workspace_workers_screen.dart' as rust_wwrk;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _wwrkBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteWwrk();
    return f();
  }
}

int _wwrkInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteWwrk();
    return f();
  }
}

bool _wwrkInit = false;
void _noteWwrk() {
  if (!_wwrkInit) {
    _wwrkInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// Both layouts supply the owner and route that produced the entry. The
/// roster screen never resumes a parent to acquire control of its children.
class WorkspaceWorkersScreen extends StatefulWidget {
  const WorkspaceWorkersScreen({
    super.key,
    required this.owner,
    required this.route,
    required this.label,
    this.group,
  });
  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final String label;
  final WorkspaceWorkerGroup? group;

  factory WorkspaceWorkersScreen.capture(
    RemoteWorkspaceOwner owner,
    String label, {
    String? storedSessionId,
  }) => WorkspaceWorkersScreen(
    owner: owner,
    label: label,
    route: owner.route(storedSessionId: storedSessionId),
  );

  void open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => this));

  @override
  State<WorkspaceWorkersScreen> createState() => _WorkspaceWorkersScreenState();
}

typedef _Snapshot = ({
  WorkspaceTarget target,
  List<WorkspaceWorkerGroup> groups,
  List<WorkspaceWorker> workers,
});

class _WorkspaceWorkersScreenState extends State<WorkspaceWorkersScreen> {
  late WorkspacePane _pane;
  late Future<_Snapshot> _snapshot;
  Object? _account;

  @override
  void initState() {
    super.initState();
    _bind();
    ConnectionMutationBarrier.addListener(_onAccountChange);
  }

  void _bind() {
    _pane = widget.owner.pane();
    _account = ConnectionMutationBarrier.capture(widget.route.connectionId);
    _refresh();
  }

  void _refresh() {
    _pane.invalidate();
    _snapshot = _read();
    _snapshot
        .ignore(); // FutureBuilder may not have subscribed to an immediate refusal yet.
  }

  Future<_Snapshot> _read() async {
    final group = widget.group;
    final target =
        await (_wwrkBool(
              () => rust_wwrk.wwrkBindGroup(groupPresent: group != null),
              () => group != null,
            )
            ? group!.bind(_pane)
            : _pane.bind(widget.route));
    final roster = _wwrkBool(
      () => rust_wwrk.wwrkRoster(
        storedSessionNull: target.route.storedSessionId == null,
      ),
      () => target.route.storedSessionId == null,
    );
    final groups =
        _wwrkBool(() => rust_wwrk.wwrkLoadGroups(roster: roster), () => roster)
        ? await target.workerGroups()
        : const <WorkspaceWorkerGroup>[];
    final workers =
        _wwrkBool(
          () => rust_wwrk.wwrkLoadWorkers(roster: roster),
          () => !roster,
        )
        ? await target.workers()
        : const <WorkspaceWorker>[];
    target.checkCurrent();
    return (target: target, groups: groups, workers: workers);
  }

  void _onAccountChange() {
    if (_wwrkBool(
      () => rust_wwrk.wwrkAccountRefresh(
        isCurrent: ConnectionMutationBarrier.isCurrent(
          widget.route.connectionId,
          _account,
        ),
      ),
      () => !ConnectionMutationBarrier.isCurrent(
        widget.route.connectionId,
        _account,
      ),
    )) {
      setState(_refresh);
    }
  }

  @override
  void didUpdateWidget(WorkspaceWorkersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_wwrkBool(
      () => rust_wwrk.wwrkRebind(
        ownerNeq: oldWidget.owner != widget.owner,
        routeNeq: oldWidget.route != widget.route,
        groupNeq: oldWidget.group != widget.group,
      ),
      () =>
          oldWidget.owner != widget.owner ||
          oldWidget.route != widget.route ||
          oldWidget.group != widget.group,
    )) {
      _pane.close();
      _bind();
    }
  }

  @override
  void dispose() {
    ConnectionMutationBarrier.removeListener(_onAccountChange);
    _pane.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (_wwrkBool(
          () => rust_wwrk.wwrkPopClose(didPop: didPop),
          () => didPop,
        )) {
          _pane.close();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.workspace_workers),
          actions: [
            IconButton(
              tooltip: l.refresh,
              onPressed: () => setState(_refresh),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<_Snapshot>(
          future: _snapshot,
          builder: (context, snapshot) {
            if (_wwrkBool(
              () => rust_wwrk.wwrkSnapshotLoading(
                stateDone: snapshot.connectionState == ConnectionState.done,
              ),
              () => snapshot.connectionState != ConnectionState.done,
            )) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_wwrkBool(
              () => rust_wwrk.wwrkSnapshotFailure(
                hasError: snapshot.hasError,
                targetCurrent: snapshot.hasError
                    ? false
                    : snapshot.requireData.target.isCurrent,
              ),
              () => snapshot.hasError || !snapshot.requireData.target.isCurrent,
            )) {
              final reason = snapshot.error;
              return Center(
                child: Text(
                  _failure(
                    l,
                    WorkspaceFailure.values[_wwrkInt(
                      () => rust_wwrk.wwrkFailureReasonCode(
                        isWorkspaceException: reason is WorkspaceException,
                        reasonIndex: reason is WorkspaceException
                            ? reason.reason.index
                            : 0,
                      ),
                      () => reason is WorkspaceException
                          ? reason.reason.index
                          : WorkspaceFailure.stale.index,
                    )],
                  ),
                ),
              );
            }
            final data = snapshot.requireData;
            final scope = [
              widget.label,
              ?data.target.effectiveProfile,
              ?data.target.route.storedSessionId,
            ].join(' · ');
            return ListView(
              padding: const EdgeInsets.all(12),
              children: [
                ListTile(title: Text(scope)),
                if (_wwrkBool(
                  () => rust_wwrk.wwrkEmptyVisible(
                    groupsCount: data.groups.length,
                    workersCount: data.workers.length,
                  ),
                  () => data.groups.isEmpty && data.workers.isEmpty,
                ))
                  ListTile(title: Text(l.ng_slash_command_nothing_running)),
                for (final group in data.groups)
                  ListTile(
                    title: Text(
                      l.task_stored_session(group.route.storedSessionId!),
                    ),
                    subtitle: Text(
                      [
                        l.ng_dock_subagents(group.children),
                        '${l.background_process_report}: ${group.background}',
                        if (_wwrkBool(
                          () => rust_wwrk.wwrkUnattachedVisible(
                            attached: group.attached,
                            children: group.children,
                          ),
                          () => !group.attached && group.children > 0,
                        ))
                          l.workers_unattached,
                      ].join('\n'),
                    ),
                    trailing:
                        _wwrkBool(
                          () => rust_wwrk.wwrkGroupOpenable(
                            attached: group.attached,
                            children: group.children,
                          ),
                          () => group.attached && group.children > 0,
                        )
                        ? const Icon(Icons.chevron_right)
                        : null,
                    onTap:
                        _wwrkBool(
                          () => rust_wwrk.wwrkGroupOpenable(
                            attached: group.attached,
                            children: group.children,
                          ),
                          () => group.attached && group.children > 0,
                        )
                        ? () {
                            final page = WorkspaceWorkersScreen(
                              owner: widget.owner,
                              route: group.route,
                              group: group,
                              label: widget.label,
                            );
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => page),
                            );
                          }
                        : null,
                  ),
                if (_wwrkBool(
                  () => rust_wwrk.wwrkWorkersVisible(
                    workersCount: data.workers.length,
                  ),
                  () => data.workers.isNotEmpty,
                ))
                  _WorkerSelection(
                    key: ObjectKey(data.target),
                    target: data.target,
                    workers: data.workers,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

String _failure(AppLocalizations l, WorkspaceFailure why) {
  final code = _wwrkInt(
    () => rust_wwrk.wwrkFailureLabelCode(reasonIndex: why.index),
    () => switch (why) {
      WorkspaceFailure.unsupported => 0,
      WorkspaceFailure.denied => 1,
      WorkspaceFailure.unbound => 2,
      WorkspaceFailure.stale || WorkspaceFailure.mismatch => 3,
      WorkspaceFailure.insecure => 4,
      _ => 5,
    },
  );
  return switch (code) {
    0 => l.ng_unsupported,
    1 => l.ng_notify_permission_denied,
    2 => l.workers_unattached,
    3 => l.ng_the_gateway_connection_dropped_try_again,
    4 => 'HTTPS · ${l.check_the_connection_and_try_again}',
    _ => l.check_the_connection_and_try_again,
  };
}

class _WorkerSelection extends StatefulWidget {
  const _WorkerSelection({
    super.key,
    required this.target,
    required this.workers,
  });
  final WorkspaceTarget target;
  final List<WorkspaceWorker> workers;
  @override
  State<_WorkerSelection> createState() => _WorkerSelectionState();
}

class _WorkerSelectionState extends State<_WorkerSelection> {
  final _draft = TextEditingController();
  WorkspaceWorker? _selected;
  String? _notice;
  bool _sending = false;

  void _select(WorkspaceWorker row) {
    if (_wwrkBool(
      () => rust_wwrk.wwrkSelectBlocked(
        sending: _sending,
        identicalSelected: identical(row, _selected),
      ),
      () => _sending || identical(row, _selected),
    )) {
      return;
    }
    setState(() {
      _selected = row;
      _draft.clear(); // Never carry an instruction over to a different worker.
      _notice = null;
    });
  }

  Future<void> _steer(WorkspaceWorker row) async {
    if (_wwrkBool(
      () => rust_wwrk.wwrkSteerBlocked(
        sending: _sending,
        identicalSelected: identical(row, _selected),
        draftTrimEmpty: _draft.text.trim().isEmpty,
      ),
      () =>
          _sending || !identical(row, _selected) || _draft.text.trim().isEmpty,
    )) {
      return;
    }
    final l = context.sharedL10n;
    setState(() {
      _sending = true;
      _notice = null;
    });
    try {
      final receipt = await row.steer(_draft.text);
      if (!_wwrkBool(
        () => rust_wwrk.wwrkSteerContinue(mounted: mounted),
        () => mounted,
      )) {
        return;
      }
      widget.target.checkCurrent();
      if (_wwrkInt(
            () => rust_wwrk.wwrkReceiptCode(receiptIndex: receipt.index),
            () => receipt == WorkerSteerReceipt.queued ? 0 : 1,
          ) ==
          0) {
        _draft.clear();
        _notice = l.ng_subagent_queued; // Never claim delivery.
      } else {
        _notice = l.ng_steer_rejected;
      }
    } on WorkspaceException catch (e) {
      if (!_wwrkBool(
        () => rust_wwrk.wwrkSteerContinue(mounted: mounted),
        () => mounted,
      )) {
        return;
      }
      _notice =
          _wwrkInt(
                () => rust_wwrk.wwrkSteerErrorCode(reasonIndex: e.reason.index),
                () => switch (e.reason) {
                  WorkspaceFailure.unsupported || WorkspaceFailure.denied => 0,
                  _ => 1,
                },
              ) ==
              0
          ? _failure(l, e.reason)
          : l.running_message_delivery_unknown;
    } finally {
      if (_wwrkBool(
        () => rust_wwrk.wwrkResetSending(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _sending = false);
      }
    }
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    return Column(
      children: [
        for (final w in widget.workers) ...[
          ListTile(
            title: Text(
              _wwrkInt(
                        () => rust_wwrk.wwrkGoalCode(
                          goalPresentNonempty: w.goal?.isNotEmpty == true,
                        ),
                        () => w.goal?.isNotEmpty == true ? 0 : 1,
                      ) ==
                      0
                  ? w.goal!
                  : l.ng_subagent,
            ),
            subtitle: Text(
              '${l.task_identity(w.id)} · ${l.task_status(_workerStatusLabel(l, w.status))}',
            ),
            selected: _wwrkBool(
              () =>
                  rust_wwrk.wwrkRowSelected(identical: identical(w, _selected)),
              () => identical(w, _selected),
            ),
            trailing: w.canSteer ? const Icon(Icons.edit_outlined) : null,
            onTap:
                _wwrkBool(
                  () => rust_wwrk.wwrkWorkerTappable(
                    canSteer: w.canSteer,
                    sending: _sending,
                  ),
                  () => w.canSteer && !_sending,
                )
                ? () => _select(w)
                : null,
          ),
          if (_wwrkBool(
            () => rust_wwrk.wwrkRowSelected(identical: identical(w, _selected)),
            () => identical(w, _selected),
          )) ...[
            TextField(
              controller: _draft,
              readOnly: _sending,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(labelText: '${l.ng_steer} · ${w.id}'),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _draft,
              builder: (_, value, _) => FilledButton(
                onPressed:
                    _wwrkBool(
                      () => rust_wwrk.wwrkSendEnabled(
                        sending: _sending,
                        draftTrimEmpty: value.text.trim().isEmpty,
                      ),
                      () => !_sending && value.text.trim().isNotEmpty,
                    )
                    ? () => _steer(w)
                    : null,
                child: Text(l.ng_steer),
              ),
            ),
            if (_wwrkBool(
              () => rust_wwrk.wwrkNoticeVisible(noticePresent: _notice != null),
              () => _notice != null,
            ))
              Semantics(liveRegion: true, child: Text(_notice!)),
          ],
        ],
      ],
    );
  }
}

String _workerStatusLabel(AppLocalizations l10n, String? status) {
  const statuses = [
    '',
    'queued',
    'requested',
    'running',
    'thinking',
    'tool',
    'completed',
    'done',
    'failed',
    'error',
    'interrupted',
    'cancelled',
    'canceled',
    'stopped',
  ];
  final index = statuses.indexOf(status ?? '');
  final code = _wwrkInt(
    () => rust_wwrk.wwrkStatusLabelCode(statusIndex: index),
    () => switch (index) {
      0 => 0,
      1 || 2 => 1,
      >= 3 && <= 5 => 2,
      6 || 7 => 3,
      8 || 9 => 4,
      >= 10 && <= 13 => 5,
      _ => 6,
    },
  );
  return switch (code) {
    0 => l10n.task_not_supplied,
    1 => l10n.ng_subagent_queued,
    2 => l10n.ng_subagent_running,
    3 => l10n.ng_subagent_done,
    4 => l10n.ng_subagent_failed,
    5 => l10n.ng_subagent_stopped,
    _ => status!,
  };
}
