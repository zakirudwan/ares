import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/workspace_strings.dart';
import 'package:uuid/uuid.dart';

import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';

import '../../src/rust/api/gateway_queue_screen.dart' as rust_gqs;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _gqsBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteGqs();
    return f();
  }
}

int _gqsInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteGqs();
    return f();
  }
}

bool _gqsInit = false;
void _noteGqs() {
  if (!_gqsInit) {
    _gqsInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// The chat that supplied the entry owns the route. Refresh/reopen reads the
/// server, never drains or replays a local copy of the server's FIFO.
class GatewayQueueScreen extends StatefulWidget {
  const GatewayQueueScreen({
    super.key,
    required this.owner,
    required this.route,
    this.draft = '',
    this.onAdmitted,
  });
  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final String draft;
  final ValueChanged<String>? onAdmitted;

  static Future<void> open(
    BuildContext context,
    RemoteWorkspaceOwner owner,
    WorkspaceRoute route, {
    String draft = '',
    ValueChanged<String>? onAdmitted,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => GatewayQueueScreen(
        owner: owner,
        route: route,
        draft: draft,
        onAdmitted: onAdmitted,
      ),
    ),
  );

  @override
  State<GatewayQueueScreen> createState() => _GatewayQueueScreenState();
}

class _GatewayQueueScreenState extends State<GatewayQueueScreen> {
  late final _pane = widget.owner.pane();
  late final _editor = TextEditingController(text: widget.draft);
  late final _account = ConnectionMutationBarrier.capture(
    widget.route.connectionId,
  );
  WorkspaceTarget? _target;
  GatewayQueue? _queue;
  QueueAdmission? _editing;
  String _previous = '', _request = const Uuid().v4();
  bool _reading = false, _writing = false, _again = false, _closed = false;
  String Function(AppLocalizations)? _message;
  void Function()? _stopWatch;
  bool get _alive => _gqsBool(
    () => rust_gqs.gqsAlive(mounted: mounted, closed: _closed),
    () => mounted && !_closed,
  );

  @override
  void initState() {
    super.initState();
    ConnectionMutationBarrier.addListener(_accountChanged);
    unawaited(_read());
  }

  void _accountChanged() {
    if (_gqsBool(
      () => rust_gqs.gqsAccountRetire(
        current: ConnectionMutationBarrier.isCurrent(
          widget.route.connectionId,
          _account,
        ),
      ),
      () => !ConnectionMutationBarrier.isCurrent(
        widget.route.connectionId,
        _account,
      ),
    )) {
      _retire();
      if (_gqsBool(
        () => rust_gqs.gqsAccountStateShown(mounted: mounted),
        () => mounted,
      )) {
        setState(() {
          _editor.clear();
          _previous = '';
          _editing = null;
          _queue = null;
          _message = (l10n) => l10n
              .release_core_gateway_queue_screen_this_connection_changed_reopen_its_chat;
        });
      }
    }
  }

  void _retire() {
    _closed = true;
    _pane.close();
    _stopWatch?.call();
    _stopWatch = null;
  }

  @override
  void dispose() {
    _retire();
    ConnectionMutationBarrier.removeListener(_accountChanged);
    _editor.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    if (_gqsBool(() => rust_gqs.gqsReadBlocked(alive: _alive), () => !_alive)) {
      return;
    }
    if (_gqsBool(
      () => rust_gqs.gqsReadDefer(reading: _reading, writing: _writing),
      () => _reading || _writing,
    )) {
      _again = true;
      return;
    }
    setState(() => _reading = true);
    try {
      do {
        _again = false;
        var t = _target;
        if (_gqsBool(
          () => rust_gqs.gqsBindNeeded(
            present: t != null,
            current: t?.isCurrent ?? false,
          ),
          () => t == null || !t.isCurrent,
        )) {
          _stopWatch?.call();
          t = _target = await _pane.bind(widget.route);
          if (_gqsBool(
            () => rust_gqs.gqsReadBlocked(alive: _alive),
            () => !_alive,
          )) {
            return;
          }
          if (_gqsBool(
            () =>
                rust_gqs.gqsUnsupported(sessionAuthority: t!.sessionAuthority),
            () => !t!.sessionAuthority,
          )) {
            throw const WorkspaceException(WorkspaceFailure.unsupported);
          }
          _stopWatch = t.watchQueue(() {
            if (_gqsBool(
              () => rust_gqs.gqsReadBlocked(alive: _alive),
              () => !_alive,
            )) {
              return;
            }
            if (_gqsBool(
              () => rust_gqs.gqsWatchDisconnected(current: t!.isCurrent),
              () => !t!.isCurrent,
            )) {
              // Wait for a human refresh after socket loss, never attach in the
              // background simply because an old operation lost its response.
              setState(() {
                _queue = null;
                _message = (l10n) => l10n
                    .release_core_gateway_queue_screen_disconnected_reconnect_the_chat_then_refresh;
              });
            } else {
              unawaited(_read());
            }
          });
        }
        final value = await t!.busyQueue();
        if (_gqsBool(
          () => rust_gqs.gqsReadBlocked(alive: _alive),
          () => !_alive,
        )) {
          return;
        }
        t.checkCurrent();
        // A notification received during this physical read demands a fresh
        // trailing read, not publication of the held earlier snapshot.
        if (_gqsBool(
          () => rust_gqs.gqsPublishSnapshot(again: _again),
          () => !_again,
        )) {
          setState(() => _queue = value);
        }
      } while (_gqsBool(
        () => rust_gqs.gqsReadLoop(again: _again, alive: _alive),
        () => _again && _alive,
      ));
    } on WorkspaceException catch (e) {
      if (_gqsBool(
        () => rust_gqs.gqsApplyResult(alive: _alive),
        () => _alive,
      )) {
        setState(() {
          _queue = null;
          _message = (l10n) =>
              l10n.release_core_gateway_queue_screen_gateway_queue_unavailable(
                workspaceFailureLabel(l10n, e.reason),
              );
        });
      }
    } finally {
      if (_gqsBool(
        () => rust_gqs.gqsApplyResult(alive: _alive),
        () => _alive,
      )) {
        setState(() => _reading = false);
      }
    }
  }

  Future<bool> _perform(
    Future<void> Function() action,
    String Function(AppLocalizations) success,
  ) async {
    if (_gqsBool(
      () => rust_gqs.gqsPerformBlocked(
        alive: _alive,
        writing: _writing,
        reading: _reading,
      ),
      () => !_alive || _writing || _reading,
    )) {
      return false;
    }
    setState(() => _writing = true);
    var ok = false;
    try {
      await action();
      if (_gqsBool(
        () => rust_gqs.gqsReadBlocked(alive: _alive),
        () => !_alive,
      )) {
        return false;
      }
      _target!.checkCurrent();
      ok = true;
      setState(() => _message = success);
    } on WorkspaceException catch (e) {
      if (_gqsBool(
        () => rust_gqs.gqsApplyResult(alive: _alive),
        () => _alive,
      )) {
        setState(
          () => _message = (l10n) => l10n
              .release_core_gateway_queue_screen_not_confirmed_nothing_was_resent(
                workspaceFailureLabel(l10n, e.reason),
              ),
        );
      }
    } finally {
      if (_gqsBool(
        () => rust_gqs.gqsApplyResult(alive: _alive),
        () => _alive,
      )) {
        setState(() => _writing = false);
        await _read();
      }
    }
    return _gqsBool(
      () => rust_gqs.gqsPerformResult(ok: ok, alive: _alive),
      () => ok && _alive,
    );
  }

  void _edit(QueueAdmission row) {
    setState(() {
      _previous = _editor.text;
      _editing = row;
      _editor.text = row.text;
      _request = const Uuid().v4();
    });
  }

  void _finishEdit() {
    _editor.text = _previous;
    _previous = '';
    _editing = null;
    _request = const Uuid().v4();
  }

  Future<void> _save() async {
    final q = _queue, row = _editing;
    final text = _editor.text;
    if (_gqsBool(
      () => rust_gqs.gqsSaveBlocked(
        queuePresent: q != null,
        textEmpty: q == null ? false : text.trim().isEmpty,
      ),
      () => q == null || text.trim().isEmpty,
    )) {
      return;
    }
    final request = _request;
    final ok = await _perform(
      () =>
          _gqsInt(
                () => rust_gqs.gqsSaveActionCode(editing: row != null),
                () => row == null ? 0 : 1,
              ) ==
              1
          ? row!.replace(text, request)
          : q!.enqueue(text, request),
      (l10n) =>
          _gqsInt(
                () => rust_gqs.gqsSaveActionCode(editing: row != null),
                () => row == null ? 0 : 1,
              ) ==
              1
          ? l10n.release_core_gateway_queue_screen_edited_entry_admitted_at_the_end_of_the
          : l10n.release_core_gateway_queue_screen_gateway_confirmed_admission,
    );
    if (_gqsBool(
      () =>
          rust_gqs.gqsSavePostBlocked(ok: ok, requestSame: _request == request),
      () => !ok || _request != request,
    )) {
      return;
    }
    if (_gqsBool(
      () => rust_gqs.gqsAdmittedNotify(editing: row != null),
      () => row == null,
    )) {
      widget.onAdmitted?.call(text);
    }
    setState(() {
      if (_gqsBool(
        () => rust_gqs.gqsFinishEditBranch(editing: row != null),
        () => row != null,
      )) {
        _finishEdit();
      } else {
        _editor.clear();
        _request = const Uuid().v4();
      }
    });
  }

  Future<void> _confirm(QueueAdmission row) async {
    final discard = _gqsBool(
      () => rust_gqs.gqsConfirmDiscard(unknown: row.unknown),
      () => row.unknown,
    );
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _gqsInt(
                    () => rust_gqs.gqsConfirmActionCode(discard: discard),
                    () => discard ? 1 : 0,
                  ) ==
                  1
              ? context
                    .sharedL10n
                    .release_core_gateway_queue_screen_discard_unknown_outcome
              : context
                    .sharedL10n
                    .release_core_gateway_queue_screen_remove_this_entry,
        ),
        content: Text(
          _gqsInt(
                    () => rust_gqs.gqsConfirmActionCode(discard: discard),
                    () => discard ? 1 : 0,
                  ) ==
                  1
              ? context
                    .sharedL10n
                    .release_core_gateway_queue_screen_the_lost_turn_will_not_be_retried_waiting
              : context
                    .sharedL10n
                    .release_core_gateway_queue_screen_if_the_gateway_has_just_started_this_entry,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              context.sharedL10n.release_core_gateway_queue_screen_keep,
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              _gqsInt(
                        () => rust_gqs.gqsConfirmActionCode(discard: discard),
                        () => discard ? 1 : 0,
                      ) ==
                      1
                  ? context
                        .sharedL10n
                        .release_core_gateway_queue_screen_discard_and_resume
                  : context
                        .sharedL10n
                        .release_core_gateway_queue_screen_remove_entry,
            ),
          ),
        ],
      ),
    );
    if (_gqsBool(
      () => rust_gqs.gqsConfirmProceed(yes: yes == true, alive: _alive),
      () => yes == true && _alive,
    )) {
      await _perform(
        _gqsInt(
                  () => rust_gqs.gqsConfirmActionCode(discard: discard),
                  () => discard ? 1 : 0,
                ) ==
                1
            ? row.discardUnknown
            : row.remove,
        (l10n) =>
            _gqsInt(
                  () => rust_gqs.gqsConfirmActionCode(discard: discard),
                  () => discard ? 1 : 0,
                ) ==
                1
            ? l10n.release_core_gateway_queue_screen_lost_admission_resolved_it_was_not_resent
            : l10n.release_core_gateway_queue_screen_gateway_acknowledged_removal,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _queue;
    final busy = _gqsBool(
      () => rust_gqs.gqsBusy(
        reading: _reading,
        writing: _writing,
        closed: _closed,
      ),
      () => _reading || _writing || _closed,
    );
    return PopScope<void>(
      onPopInvokedWithResult: (popped, _) {
        if (_gqsBool(
          () => rust_gqs.gqsRetireOnPop(popped: popped),
          () => popped,
        )) {
          _retire();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            context.sharedL10n.release_core_gateway_queue_screen_gateway_queue,
          ),
          actions: [
            IconButton(
              tooltip: context
                  .sharedL10n
                  .release_core_gateway_queue_screen_refresh_queue,
              onPressed:
                  _gqsBool(
                    () => rust_gqs.gqsRefreshEnabled(busy: busy),
                    () => !busy,
                  )
                  ? () {
                      setState(() => _message = null);
                      _read();
                    }
                  : null,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                [
                  widget.route.connectionId,
                  ?widget.route.profile,
                  ?widget.route.storedSessionId,
                ].join(' · '),
              ),
              if (_gqsBool(
                () => rust_gqs.gqsReadingShown(reading: _reading),
                () => _reading,
              ))
                const LinearProgressIndicator(),
              if (_gqsBool(
                () => rust_gqs.gqsMessageShown(present: _message != null),
                () => _message != null,
              ))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_message!(context.sharedL10n)),
                ),
              if (_gqsBool(
                () => rust_gqs.gqsQueueShown(present: q != null),
                () => q != null,
              )) ...[
                if (_gqsBool(
                  () => rust_gqs.gqsPausedShown(paused: q!.paused),
                  () => q!.paused,
                ))
                  ListTile(
                    leading: Icon(Icons.pause_circle_outline),
                    title: Text(
                      context
                          .sharedL10n
                          .release_core_gateway_queue_screen_queue_paused_unknown_outcome,
                    ),
                    subtitle: Text(
                      context
                          .sharedL10n
                          .release_core_gateway_queue_screen_review_the_lost_admission_before_resuming_nothing_is,
                    ),
                  ),
                if (_gqsBool(
                  () =>
                      rust_gqs.gqsEmptyShown(entriesEmpty: q!.entries.isEmpty),
                  () => q!.entries.isEmpty,
                ))
                  ListTile(
                    title: Text(
                      context
                          .sharedL10n
                          .release_core_gateway_queue_screen_no_pending_admissions,
                    ),
                  ),
                for (final row in q!.entries)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.text,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '#${row.sequence} · ${gatewayQueueStateLabel(context.sharedL10n, row.state)}',
                          ),
                          Wrap(
                            children: [
                              if (_gqsBool(
                                () => rust_gqs.gqsUnknownShown(
                                  unknown: row.unknown,
                                ),
                                () => row.unknown,
                              ))
                                TextButton(
                                  onPressed:
                                      _gqsBool(
                                        () => rust_gqs.gqsRowActionEnabled(
                                          busy: busy,
                                        ),
                                        () => !busy,
                                      )
                                      ? () => _confirm(row)
                                      : null,
                                  child: Text(
                                    context
                                        .sharedL10n
                                        .release_core_gateway_queue_screen_discard,
                                  ),
                                ),
                              if (_gqsBool(
                                () =>
                                    rust_gqs.gqsQueuedShown(queued: row.queued),
                                () => row.queued,
                              )) ...[
                                if (_gqsBool(
                                  () => rust_gqs.gqsReplaceShown(
                                    hasReplace: row.controls.contains(
                                      'replace',
                                    ),
                                  ),
                                  () => row.controls.contains('replace'),
                                ))
                                  TextButton(
                                    onPressed:
                                        _gqsBool(
                                          () => rust_gqs.gqsEditEnabled(
                                            busy: busy,
                                            editingPresent: _editing != null,
                                          ),
                                          () => !(busy || _editing != null),
                                        )
                                        ? () => _edit(row)
                                        : null,
                                    child: Text(context.sharedL10n.edit),
                                  ),
                                if (_gqsBool(
                                  () => rust_gqs.gqsSteerShown(
                                    hasSteer: row.controls.contains('steer'),
                                  ),
                                  () => row.controls.contains('steer'),
                                ))
                                  TextButton(
                                    onPressed:
                                        _gqsBool(
                                          () => rust_gqs.gqsRowActionEnabled(
                                            busy: busy,
                                          ),
                                          () => !busy,
                                        )
                                        ? () => _perform(
                                            row.steer,
                                            (l10n) => l10n
                                                .release_core_gateway_queue_screen_gateway_acknowledged_the_steering_request,
                                          )
                                        : null,
                                    child: Text(
                                      context
                                          .sharedL10n
                                          .release_core_gateway_queue_screen_steer_running_turn,
                                    ),
                                  ),
                                TextButton(
                                  onPressed:
                                      _gqsBool(
                                        () => rust_gqs.gqsRowActionEnabled(
                                          busy: busy,
                                        ),
                                        () => !busy,
                                      )
                                      ? () => _confirm(row)
                                      : null,
                                  child: Text(
                                    context
                                        .sharedL10n
                                        .release_core_gateway_queue_screen_remove,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              if (_gqsBool(
                () => rust_gqs.gqsEditorShown(closed: _closed),
                () => !_closed,
              )) ...[
                TextField(
                  controller: _editor,
                  minLines: 1,
                  maxLines: 5,
                  onChanged: (_) => _request = const Uuid().v4(),
                  decoration: InputDecoration(
                    labelText:
                        _gqsInt(
                              () => rust_gqs.gqsEditorLabelCode(
                                editing: _editing != null,
                              ),
                              () => _editing == null ? 0 : 1,
                            ) ==
                            1
                        ? context
                              .sharedL10n
                              .release_core_gateway_queue_screen_edit_queued_prompt
                        : context
                              .sharedL10n
                              .release_core_gateway_queue_screen_next_prompt,
                  ),
                ),
                Wrap(
                  children: [
                    FilledButton(
                      onPressed:
                          _gqsBool(
                            () => rust_gqs.gqsSaveEnabled(
                              busy: busy,
                              queuePresent: q != null,
                            ),
                            () => !(busy || q == null),
                          )
                          ? _save
                          : null,
                      child: Text(
                        _gqsInt(
                                  () => rust_gqs.gqsSaveLabelCode(
                                    editing: _editing != null,
                                  ),
                                  () => _editing == null ? 0 : 1,
                                ) ==
                                1
                            ? context
                                  .sharedL10n
                                  .release_core_gateway_queue_screen_save_at_queue_end
                            : context
                                  .sharedL10n
                                  .release_core_gateway_queue_screen_submit_to_gateway_queue,
                      ),
                    ),
                    if (_gqsBool(
                      () => rust_gqs.gqsCancelShown(
                        editingPresent: _editing != null,
                      ),
                      () => _editing != null,
                    ))
                      TextButton(
                        onPressed:
                            _gqsBool(
                              () =>
                                  rust_gqs.gqsCancelEnabled(writing: _writing),
                              () => !_writing,
                            )
                            ? () => setState(_finishEdit)
                            : null,
                        child: Text(
                          context
                              .sharedL10n
                              .release_core_gateway_queue_screen_cancel_edit,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
