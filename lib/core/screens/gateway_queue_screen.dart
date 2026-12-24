import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/workspace_strings.dart';
import 'package:uuid/uuid.dart';

import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';

import '../../src/rust/api/gateway_queue_screen.dart' as rust_gqs;

final class _GqsPlanError extends StateError {
  _GqsPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _gqsBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    if (e is _GqsPlanError) rethrow;
    throw _GqsPlanError('gateway_queue_screen plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _gqsCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _GqsPlanError('gateway_queue_screen plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _GqsPlanError(
      'gateway_queue_screen plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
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
  bool get _alive =>
      _gqsBool(() => rust_gqs.gqsAlive(mounted: mounted, closed: _closed));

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
    )) {
      final shown = _gqsBool(
        () => rust_gqs.gqsAccountStateShown(mounted: mounted),
      );
      _retire();
      if (shown) {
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
    if (_gqsBool(() => rust_gqs.gqsReadBlocked(alive: _alive))) {
      return;
    }
    if (_gqsBool(
      () => rust_gqs.gqsReadDefer(reading: _reading, writing: _writing),
    )) {
      _again = true;
      return;
    }
    setState(() => _reading = true);
    var planFailed = false;
    try {
      do {
        _again = false;
        var t = _target;
        if (_gqsBool(
          () => rust_gqs.gqsBindNeeded(
            present: t != null,
            current: t?.isCurrent ?? false,
          ),
        )) {
          _stopWatch?.call();
          t = _target = await _pane.bind(widget.route);
          if (_gqsBool(() => rust_gqs.gqsReadBlocked(alive: _alive))) {
            return;
          }
          if (_gqsBool(
            () =>
                rust_gqs.gqsUnsupported(sessionAuthority: t!.sessionAuthority),
          )) {
            throw const WorkspaceException(WorkspaceFailure.unsupported);
          }
          _stopWatch = t.watchQueue(() {
            if (_gqsBool(() => rust_gqs.gqsReadBlocked(alive: _alive))) {
              return;
            }
            if (_gqsBool(
              () => rust_gqs.gqsWatchDisconnected(current: t!.isCurrent),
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
        if (_gqsBool(() => rust_gqs.gqsReadBlocked(alive: _alive))) {
          return;
        }
        t.checkCurrent();
        // A notification received during this physical read demands a fresh
        // trailing read, not publication of the held earlier snapshot.
        if (_gqsBool(() => rust_gqs.gqsPublishSnapshot(again: _again))) {
          setState(() => _queue = value);
        }
      } while (_gqsBool(
        () => rust_gqs.gqsReadLoop(again: _again, alive: _alive),
      ));
    } on _GqsPlanError {
      planFailed = true;
      if (mounted) setState(() => _reading = false);
      rethrow;
    } on WorkspaceException catch (e) {
      if (_gqsBool(() => rust_gqs.gqsApplyResult(alive: _alive))) {
        setState(() {
          _queue = null;
          _message = (l10n) =>
              l10n.release_core_gateway_queue_screen_gateway_queue_unavailable(
                workspaceFailureLabel(l10n, e.reason),
              );
        });
      }
    } finally {
      if (!planFailed) {
        try {
          if (_gqsBool(() => rust_gqs.gqsApplyResult(alive: _alive))) {
            setState(() => _reading = false);
          }
        } on _GqsPlanError {
          if (mounted) setState(() => _reading = false);
          rethrow;
        }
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
    )) {
      return false;
    }
    setState(() => _writing = true);
    var ok = false;
    var planFailed = false;
    try {
      await action();
      if (_gqsBool(() => rust_gqs.gqsReadBlocked(alive: _alive))) {
        return false;
      }
      _target!.checkCurrent();
      ok = true;
      setState(() => _message = success);
    } on _GqsPlanError {
      planFailed = true;
      if (mounted) setState(() => _writing = false);
      rethrow;
    } on WorkspaceException catch (e) {
      if (_gqsBool(() => rust_gqs.gqsApplyResult(alive: _alive))) {
        setState(
          () => _message = (l10n) => l10n
              .release_core_gateway_queue_screen_not_confirmed_nothing_was_resent(
                workspaceFailureLabel(l10n, e.reason),
              ),
        );
      }
    } finally {
      if (!planFailed) {
        try {
          if (_gqsBool(() => rust_gqs.gqsApplyResult(alive: _alive))) {
            setState(() => _writing = false);
            await _read();
          }
        } on _GqsPlanError {
          if (mounted) setState(() => _writing = false);
          rethrow;
        }
      }
    }
    return _gqsBool(() => rust_gqs.gqsPerformResult(ok: ok, alive: _alive));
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
    )) {
      return;
    }
    final request = _request;
    final ok = await _perform(
      () =>
          _gqsCode(() => rust_gqs.gqsSaveActionCode(editing: row != null), 1) ==
              1
          ? row!.replace(text, request)
          : q!.enqueue(text, request),
      (l10n) =>
          _gqsCode(() => rust_gqs.gqsSaveActionCode(editing: row != null), 1) ==
              1
          ? l10n.release_core_gateway_queue_screen_edited_entry_admitted_at_the_end_of_the
          : l10n.release_core_gateway_queue_screen_gateway_confirmed_admission,
    );
    final postBlocked = _gqsBool(
      () =>
          rust_gqs.gqsSavePostBlocked(ok: ok, requestSame: _request == request),
    );
    final admittedNotify = _gqsBool(
      () => rust_gqs.gqsAdmittedNotify(editing: row != null),
    );
    final finishEdit = _gqsBool(
      () => rust_gqs.gqsFinishEditBranch(editing: row != null),
    );
    if (postBlocked) {
      return;
    }
    if (admittedNotify) {
      widget.onAdmitted?.call(text);
    }
    setState(() {
      if (finishEdit) {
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
    );
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _gqsCode(() => rust_gqs.gqsConfirmActionCode(discard: discard), 1) ==
                  1
              ? context
                    .sharedL10n
                    .release_core_gateway_queue_screen_discard_unknown_outcome
              : context
                    .sharedL10n
                    .release_core_gateway_queue_screen_remove_this_entry,
        ),
        content: Text(
          _gqsCode(() => rust_gqs.gqsConfirmActionCode(discard: discard), 1) ==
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
              _gqsCode(
                        () => rust_gqs.gqsConfirmActionCode(discard: discard),
                        1,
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
    )) {
      await _perform(
        _gqsCode(() => rust_gqs.gqsConfirmActionCode(discard: discard), 1) == 1
            ? row.discardUnknown
            : row.remove,
        (l10n) =>
            _gqsCode(
                  () => rust_gqs.gqsConfirmActionCode(discard: discard),
                  1,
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
    );
    return PopScope<void>(
      onPopInvokedWithResult: (popped, _) {
        try {
          if (_gqsBool(() => rust_gqs.gqsRetireOnPop(popped: popped))) {
            _retire();
          }
        } on _GqsPlanError {
          _retire();
          rethrow;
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
              onPressed: _gqsBool(() => rust_gqs.gqsRefreshEnabled(busy: busy))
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
              if (_gqsBool(() => rust_gqs.gqsReadingShown(reading: _reading)))
                LinearProgressIndicator(
                  semanticsLabel: context.sharedL10n.loading,
                ),
              if (_gqsBool(
                () => rust_gqs.gqsMessageShown(present: _message != null),
              ))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_message!(context.sharedL10n)),
                  ),
                ),
              if (_gqsBool(
                () => rust_gqs.gqsQueueShown(present: q != null),
              )) ...[
                if (_gqsBool(() => rust_gqs.gqsPausedShown(paused: q!.paused)))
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
                              ))
                                TextButton(
                                  onPressed:
                                      _gqsBool(
                                        () => rust_gqs.gqsRowActionEnabled(
                                          busy: busy,
                                        ),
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
                              )) ...[
                                if (_gqsBool(
                                  () => rust_gqs.gqsReplaceShown(
                                    hasReplace: row.controls.contains(
                                      'replace',
                                    ),
                                  ),
                                ))
                                  TextButton(
                                    onPressed:
                                        _gqsBool(
                                          () => rust_gqs.gqsEditEnabled(
                                            busy: busy,
                                            editingPresent: _editing != null,
                                          ),
                                        )
                                        ? () => _edit(row)
                                        : null,
                                    child: Text(context.sharedL10n.edit),
                                  ),
                                if (_gqsBool(
                                  () => rust_gqs.gqsSteerShown(
                                    hasSteer: row.controls.contains('steer'),
                                  ),
                                ))
                                  TextButton(
                                    onPressed:
                                        _gqsBool(
                                          () => rust_gqs.gqsRowActionEnabled(
                                            busy: busy,
                                          ),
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
              if (_gqsBool(() => rust_gqs.gqsEditorShown(closed: _closed))) ...[
                TextField(
                  controller: _editor,
                  minLines: 1,
                  maxLines: 5,
                  onChanged: (_) => _request = const Uuid().v4(),
                  decoration: InputDecoration(
                    labelText:
                        _gqsCode(
                              () => rust_gqs.gqsEditorLabelCode(
                                editing: _editing != null,
                              ),
                              1,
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
                          )
                          ? _save
                          : null,
                      child: Text(
                        _gqsCode(
                                  () => rust_gqs.gqsSaveLabelCode(
                                    editing: _editing != null,
                                  ),
                                  1,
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
                    ))
                      TextButton(
                        onPressed:
                            _gqsBool(
                              () =>
                                  rust_gqs.gqsCancelEnabled(writing: _writing),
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
