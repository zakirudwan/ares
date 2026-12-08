import '../../src/rust/api/companion_search.dart' as rust_search;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../models/session.dart';
import '../models/session_search_hit.dart';

bool _rustSearchInitStarted = false;

void _noteRustSearchFailure() {
  if (!_rustSearchInitStarted) {
    _rustSearchInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// A full-text hit adds a reason to show a row; it never replaces a richer
/// list row's title, routing ID, source, archive state or pin authority.
List<SessionSearchHit> projectSessionSearch(
  Iterable<Session> local,
  Iterable<SessionSearchHit> hits,
  String query,
) {
  final localRows = local.toList();
  final hitRows = hits.toList();
  try {
    final plan = rust_search.sessionSearchPlan(
      query: query,
      localIds: [for (final row in localRows) row.id],
      localLineageRoots: [for (final row in localRows) row.lineageRootId ?? ''],
      localFields: [
        for (final row in localRows) ...[
          row.title,
          row.id,
          row.preview,
          row.model,
        ],
      ],
      hitIds: [for (final hit in hitRows) hit.session.id],
      hitLineageRoots: [
        for (final hit in hitRows) hit.session.lineageRootId ?? '',
      ],
    );
    if (plan.length == 1 && plan.first == -1) {
      // Declined: fall through to the Dart original below.
    } else if (plan.length.isEven) {
      final byId = <String, Session>{};
      for (final row in localRows) {
        byId[row.id] = row;
        if (row.lineageRootId case final root?) byId[root] = row;
      }
      return [
        for (var i = 0; i < plan.length; i += 2)
          if (plan[i] == 0)
            SessionSearchHit(session: localRows[plan[i + 1]])
          else
            SessionSearchHit(
              session:
                  byId[hitRows[plan[i + 1]].session.id] ??
                  byId[hitRows[plan[i + 1]].session.lineageRootId] ??
                  hitRows[plan[i + 1]].session,
              snippet: hitRows[plan[i + 1]].snippet,
              role: hitRows[plan[i + 1]].role,
            ),
      ];
    }
  } catch (_) {
    _noteRustSearchFailure();
  }
  final term = query.trim().toLowerCase();
  final byId = <String, Session>{};
  final matched = <String, SessionSearchHit>{};
  for (final row in localRows) {
    byId[row.id] = row;
    if (row.lineageRootId case final root?) byId[root] = row;
    if ([
      row.title,
      row.id,
      row.preview,
      row.model,
    ].any((s) => s.toLowerCase().contains(term))) {
      matched[row.id] = SessionSearchHit(session: row);
    }
  }
  for (final hit in hitRows) {
    final row =
        byId[hit.session.id] ?? byId[hit.session.lineageRootId] ?? hit.session;
    matched[row.id] = SessionSearchHit(
      session: row,
      snippet: hit.snippet,
      role: hit.role,
    );
  }
  return matched.values.toList();
}
