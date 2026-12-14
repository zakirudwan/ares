/// View-layer narrowing of a project's already-loaded chats.
///
/// The per-Project search field filters what the server already returned via
/// `projects.project_sessions`. The gateway remains the source of truth for
/// membership; this helper only decides what the user sees. Matching is
/// case-insensitive across the fields a user can actually remember (title,
/// preview, id, model) and must never throw on a sparse row.
library;

import '../models/session.dart';
import '../../src/rust/api/session_sources.dart' as rust_sources;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class ProjectFilterPlanError extends StateError {
  ProjectFilterPlanError(super.message);
}

T _projectFilterPlan<T>(T Function() call) {
  try {
    return call();
  } on ProjectFilterPlanError {
    rethrow;
  } catch (err) {
    throw ProjectFilterPlanError('plan failed: $err');
  }
}

/// Returns the sessions whose title, preview, id, or model contains [query]
/// (case-insensitive), preserving server order.
///
/// Empty untitled cron scaffolds are hidden regardless of the query. No match
/// returns an empty list; a blank query preserves all other rows in server order.
List<Session> filterProjectSessions(List<Session> sessions, String query) {
  final plan = _projectFilterPlan(
    () => rust_sources.projectSessionFilterPlan(
      query: query,
      titles: [for (final session in sessions) session.title],
      previews: [for (final session in sessions) session.preview],
      ids: [for (final session in sessions) session.id],
      models: [for (final session in sessions) session.model],
      shells: [for (final session in sessions) session.isUntitledCronShell],
    ),
  );
  final want = _dartFilterProjectSessions(sessions, query);
  // Decline sah: non-ASCII query/field keeps Dart plain matching.
  if (plan.length == 1 && plan.single == -1) {
    final plain = [
      query,
      for (final s in sessions) ...[s.title, s.preview, s.id, s.model],
    ].every((v) => v.codeUnits.every((unit) => unit <= 127));
    if (plain) throw ProjectFilterPlanError('filter declined plain input');
    return want;
  }
  if (plan.length != want.length ||
      plan.any((i) => i < 0 || i >= sessions.length) ||
      plan.asMap().entries.any((e) => sessions[e.value] != want[e.key])) {
    throw ProjectFilterPlanError('filter plan mismatch: $plan');
  }
  return [for (final index in plan) sessions[index]];
}

List<Session> _dartFilterProjectSessions(List<Session> sessions, String query) {
  final needle = query.trim().toLowerCase();

  return sessions
      .where(
        (session) =>
            !session.isUntitledCronShell &&
            (needle.isEmpty ||
                session.title.toLowerCase().contains(needle) ||
                session.preview.toLowerCase().contains(needle) ||
                session.id.toLowerCase().contains(needle) ||
                session.model.toLowerCase().contains(needle)),
      )
      .toList(growable: false);
}
