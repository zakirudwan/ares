import '../../src/rust/api/companion_search.dart' as rust_search;
import '../models/session.dart';
import '../models/session_search_hit.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class SessionSearchProjectionPlanError extends StateError {
  SessionSearchProjectionPlanError(super.message);
}

T _searchProjectionPlan<T>(T Function() call) {
  try {
    return call();
  } on SessionSearchProjectionPlanError {
    rethrow;
  } catch (err) {
    throw SessionSearchProjectionPlanError('plan failed: $err');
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
  final want = _dartProject(localRows, hitRows, query);
  final plan = _searchProjectionPlan(
    () => rust_search.sessionSearchPlan(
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
    ),
  );
  // Decline sah: empty/non-ASCII id/root/field/query keeps Dart plain.
  if (plan.length == 1 && plan.first == -1) {
    final inputs = <String>[
      query,
      for (final row in localRows) ...[
        row.id,
        row.lineageRootId ?? '',
        row.title,
        row.preview,
        row.model,
      ],
      for (final hit in hitRows) ...[
        hit.session.id,
        hit.session.lineageRootId ?? '',
      ],
    ];
    final plain = inputs.every((v) => v.codeUnits.every((unit) => unit <= 127));
    final emptyId =
        localRows.any((r) => r.id.isEmpty) ||
        hitRows.any((h) => h.session.id.isEmpty);
    if (plain && !emptyId) {
      throw SessionSearchProjectionPlanError('search declined plain input');
    }
    return want;
  }
  if (plan.length.isOdd) {
    throw SessionSearchProjectionPlanError('search plan malformed: $plan');
  }
  final byId = <String, Session>{};
  for (final row in localRows) {
    byId[row.id] = row;
    if (row.lineageRootId case final root?) byId[root] = row;
  }
  final result = <SessionSearchHit>[];
  for (var i = 0; i < plan.length; i += 2) {
    final kind = plan[i];
    final index = plan[i + 1];
    if (kind == 0) {
      if (index < 0 || index >= localRows.length) {
        throw SessionSearchProjectionPlanError('search index: $plan');
      }
      result.add(SessionSearchHit(session: localRows[index]));
    } else if (kind == 1) {
      if (index < 0 || index >= hitRows.length) {
        throw SessionSearchProjectionPlanError('search index: $plan');
      }
      result.add(
        SessionSearchHit(
          session:
              byId[hitRows[index].session.id] ??
              byId[hitRows[index].session.lineageRootId] ??
              hitRows[index].session,
          snippet: hitRows[index].snippet,
          role: hitRows[index].role,
        ),
      );
    } else {
      throw SessionSearchProjectionPlanError('search kind: $plan');
    }
  }
  if (result.length != want.length ||
      result.asMap().entries.any(
        (e) =>
            e.value.session != want[e.key].session ||
            e.value.snippet != want[e.key].snippet ||
            e.value.role != want[e.key].role,
      )) {
    throw SessionSearchProjectionPlanError('search plan mismatch');
  }
  return result;
}

List<SessionSearchHit> _dartProject(
  List<Session> localRows,
  List<SessionSearchHit> hitRows,
  String query,
) {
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
