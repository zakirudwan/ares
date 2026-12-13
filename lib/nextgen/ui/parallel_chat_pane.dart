import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/session.dart';
import '../../core/utils/session_sources.dart';
import '../../core/workspace/parallel_workspace.dart';
import '../data/chat_controller.dart';
import '../data/nextgen_gateway.dart';
import 'chat_view.dart';
import 'sessions_sidebar.dart';

import '../../src/rust/api/parallel_chat_pane.dart' as rust_ngpcp;

final class ParallelChatPanePlanError extends StateError {
  ParallelChatPanePlanError(super.message);
}

int _ngpcpInt(int Function() c, int min, int max) {
  final int v;
  try {
    v = c();
  } catch (e) {
    throw ParallelChatPanePlanError(
      'parallel chat pane plan native failure: $e',
    );
  }
  if (v < min || v > max) {
    throw ParallelChatPanePlanError(
      'parallel chat pane plan out of range: $v (min $min, max $max)',
    );
  }
  return v;
}

/// A stored chat on the workspace gateway. A new owner or stored ID gets a
/// fresh controller even when a layout reuses this pane's position.
///
/// `/resume` here lists the connection's chats (read when the picker opens)
/// and opens the pick the host's way: [onOpenSession] when given (a pop-out
/// window opens it in the window); inside a Parallel workspace, as another
/// pane of it (as a Classic pane does); anywhere else, in this pane.
class NgParallelChatPane extends StatefulWidget {
  NgParallelChatPane({
    required this.gateway,
    required this.session,
    required this.close,
    this.onOpenSession,
  }) : super(key: ValueKey((gateway, session.id)));
  final NextGenGateway gateway;
  final Session session;
  final VoidCallback close;
  final Future<void> Function(Session picked)? onOpenSession;

  @override
  State<NgParallelChatPane> createState() => _NgPaneState();
}

class _NgPaneState extends State<NgParallelChatPane>
    with WidgetsBindingObserver {
  late Session _session = widget.session;
  late NgChatController _chat = _controllerFor(_session);
  List<Session> _listed = const [];

  NgChatController _controllerFor(Session session) => NgChatController(
    widget.gateway,
    sessionId: session.id,
    title: ngSessionTitle(session),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_chat.open());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_ngpcpInt(
          () => rust_ngpcp.ngpcpLifecycleResyncCode(isResumed: resumed),
          0,
          1,
        ) ==
        1) {
      _chat.resync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _chat.dispose();
    super.dispose();
  }

  /// The connection's chats, as the workspace roster lists them: no
  /// archived, cron or internal rows.
  Future<List<Session>> _loadSessions() async {
    final api = widget.gateway.api;
    final showSubagents = await api.showSubagentSessions();
    final page = await api.getSessionsPage(
      limit: 100,
      excludeSources: kChatListingExcludedSources,
    );
    final rows = <Session>[];
    for (final row in page.sessions) {
      if (_rowEligible(row, showSubagents)) rows.add(row);
    }
    _listed = rows;
    return rows;
  }

  // Guards keep the original short-circuit: archived/draft rows never reach
  // isCronSession, cron rows never reach isInternalListingSession.
  bool _rowEligible(Session row, bool? showSubagents) {
    if (row.archived || row.isLocalDraft) return false;
    final cron = isCronSession(row);
    if (cron) return false;
    final internal = isInternalListingSession(
      row,
      showSubagents: showSubagents,
    );
    return _ngpcpInt(
          () => rust_ngpcp.ngpcpRowEligibleCode(
            archived: row.archived,
            isLocalDraft: row.isLocalDraft,
            isCron: cron,
            isInternal: internal,
          ),
          0,
          1,
        ) ==
        1;
  }

  Session _rowFor(String id, String title) {
    final match = _listed.where((row) => row.id == id).firstOrNull;
    if (_ngpcpInt(
          () => rust_ngpcp.ngpcpRowSourceCode(hasListedMatch: match != null),
          0,
          1,
        ) ==
        0) {
      return match!;
    }
    return Session(
      id: id,
      title: title,
      model: '',
      source: '',
      messageCount: 0,
      isActive: false,
      preview: '',
      startedAt: 0,
    );
  }

  Future<void> _resume(String id, String title) async {
    final picked = _rowFor(id, title);
    final open =
        widget.onOpenSession ?? ParallelWorkspace.openSessionOf(context);
    final route = _ngpcpInt(
      () => rust_ngpcp.ngpcpResumeRouteCode(
        hasOpen: open != null,
        mounted: mounted,
        sameSession: picked.id == _session.id,
      ),
      0,
      2,
    );
    if (route == 0) {
      await open!(picked);
      return;
    }
    // Nowhere else to open it: this pane shows the pick.
    if (route == 1) return;
    final previous = _chat;
    setState(() {
      _session = picked;
      _chat = _controllerFor(picked);
    });
    unawaited(_chat.open());
    // The old view lets go of its controller as this frame rebuilds.
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    // A swapped chat is a new view: nothing (a draft, an intake) carries over.
    key: ObjectKey(_chat),
    child: NgChatView(
      chat: _chat,
      onClose: widget.close,
      loadSessions: _loadSessions,
      onResume: (id, title) => unawaited(_resume(id, title)),
    ),
  );
}
