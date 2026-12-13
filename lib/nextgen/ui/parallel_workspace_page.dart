import 'package:flutter/material.dart';

import '../../core/models/session.dart';
import '../../core/services/session_browser_loader.dart';
import '../../core/utils/session_sources.dart';
import '../../core/workspace/parallel_workspace.dart';
import '../data/nextgen_gateway.dart';
import 'parallel_chat_pane.dart';

import '../../src/rust/api/parallel_workspace_page.dart' as rust_ngpwp;

final class ParallelWorkspacePlanError extends StateError {
  ParallelWorkspacePlanError(super.message);
}

int _ngpwpInt(int Function() c, int min, int max) {
  final int v;
  try {
    v = c();
  } catch (e) {
    throw ParallelWorkspacePlanError(
      'parallel workspace plan native failure: $e',
    );
  }
  if (v < min || v > max) {
    throw ParallelWorkspacePlanError(
      'parallel workspace plan out of range: $v (min $min, max $max)',
    );
  }
  return v;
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
          0,
          1,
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
