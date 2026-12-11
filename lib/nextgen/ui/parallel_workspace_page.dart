import 'package:flutter/material.dart';

import '../../core/models/session.dart';
import '../../core/services/session_browser_loader.dart';
import '../../core/utils/session_sources.dart';
import '../../core/workspace/parallel_workspace.dart';
import '../data/nextgen_gateway.dart';
import 'parallel_chat_pane.dart';

import '../../src/rust/api/parallel_workspace_page.dart' as rust_ngpwp;
import '../../src/rust/frb_generated.dart' show RustLib;

int _ngpwpInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteNgpwp();
    return f();
  }
}

bool _ngpwpInit = false;
void _noteNgpwp() {
  if (!_ngpwpInit) {
    _ngpwpInit = true;
    RustLib.init().catchError((_) {});
  }
}

class NgParallelWorkspacePage extends StatefulWidget {
  const NgParallelWorkspacePage({required this.gateway, super.key});
  final NextGenGateway gateway;

  @override
  State<NgParallelWorkspacePage> createState() => _NgParallelState();
}

class _NgParallelState extends State<NgParallelWorkspacePage> {
  late final _api = widget.gateway.api;
  late final _roster = SessionBrowserLoader(
    api: _api,
    readPage: ({required limit, offset = 0}) => _api.getSessionsPage(
      limit: limit,
      offset: offset,
      excludeSources: kChatListingExcludedSources,
    ),
  );

  Future<List<Session>> _load() async {
    final showSubagents = await _api.showSubagentSessions();
    if (!mounted) return const [];
    final rows = await _roster.load();
    return [
      for (final row in rows)
        if (_rowEligible(row, showSubagents)) row,
    ];
  }

  // Short-circuit order archived -> cron -> internal, as the collection-if
  // did; no isLocalDraft term, so drafts stay in this roster (unlike pane).
  bool _rowEligible(Session row, bool? showSubagents) {
    if (row.archived) return false;
    final cron = isCronSession(row);
    if (cron) return false;
    final internal = isInternalListingSession(
      row,
      showSubagents: showSubagents,
    );
    return _ngpwpInt(
          () => rust_ngpwp.ngpwpRowEligibleCode(
            archived: row.archived,
            isCron: cron,
            isInternal: internal,
          ),
          () => internal ? 0 : 1,
        ) ==
        1;
  }

  @override
  void dispose() {
    _roster.close(); // The socket and HTTP client belong to NgScope.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ParallelWorkspace(
    connection: widget.gateway.connection,
    nextGen: true,
    loadSessions: _load,
    buildChat: (_, session, close) => NgParallelChatPane(
      gateway: widget.gateway,
      session: session,
      close: close,
    ),
  );
}
