import '../../src/rust/api/delegated_labels.dart' as rust_labels;
import '../l10n/l10n.dart';
import '../models/gateway_insight.dart';
import '../services/delegated_task_history.dart';

String taskHistoryProblemLabel(
  AppLocalizations l10n,
  TaskHistoryProblem problem,
) => switch (problem) {
  TaskHistoryProblem.invalidReference => l10n.task_invalid_reference,
  TaskHistoryProblem.authRequired => l10n.task_auth_required,
  TaskHistoryProblem.authRejected => l10n.task_auth_rejected,
  TaskHistoryProblem.incompatible => l10n.task_incompatible_history,
  TaskHistoryProblem.identityUnproven => l10n.task_identity_unproven,
  TaskHistoryProblem.partialCompression => l10n.task_partial_compression,
  TaskHistoryProblem.partialAncestors => l10n.task_partial_ancestors,
  TaskHistoryProblem.missingReference => l10n.task_missing_reference,
  TaskHistoryProblem.missingRowIdentity => l10n.task_missing_row_identity,
  TaskHistoryProblem.notReady => l10n.task_history_not_ready,
  TaskHistoryProblem.refreshFailed => l10n.task_refresh_failed,
};

String delegatedTaskGoal(AppLocalizations l10n, GatewaySubagentActivity task) =>
    task.goal.isEmpty ? l10n.task_default_goal : task.goal;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class DelegatedLabelsPlanError extends StateError {
  DelegatedLabelsPlanError(super.message);
}

T _labelsPlan<T>(T Function() call) {
  try {
    return call();
  } on DelegatedLabelsPlanError {
    rethrow;
  } catch (err) {
    throw DelegatedLabelsPlanError('plan failed: $err');
  }
}

String delegatedTaskStatus(
  AppLocalizations l10n,
  GatewaySubagentActivity task,
) {
  final status = task.status ?? task.phase.name;
  final want = _dartDelegatedTaskStatus(l10n, task);
  final result = switch (_labelsPlan(
    () => rust_labels.delegatedStatusCode(status: status),
  )) {
    0 => l10n.status_completed,
    1 => l10n.status_failed,
    2 => l10n.task_status_interrupted,
    3 => l10n.task_status_cancelled,
    4 => l10n.task_status_requested,
    5 => l10n.task_status_thinking,
    6 => l10n.task_status_tool,
    7 => l10n.task_status_pending,
    8 => l10n.task_status_dispatched,
    9 => l10n.status_running,
    -1 => l10n.task_status_unknown(status),
    final code => throw DelegatedLabelsPlanError('status code: $code'),
  };
  if (result != want) {
    throw DelegatedLabelsPlanError('status plan mismatch');
  }
  return result;
}

String _dartDelegatedTaskStatus(
  AppLocalizations l10n,
  GatewaySubagentActivity task,
) => switch (task.status ?? task.phase.name) {
  'completed' => l10n.status_completed,
  'failed' || 'error' => l10n.status_failed,
  'interrupted' => l10n.task_status_interrupted,
  'cancelled' => l10n.task_status_cancelled,
  'requested' => l10n.task_status_requested,
  'thinking' => l10n.task_status_thinking,
  'tool' => l10n.task_status_tool,
  'pending' => l10n.task_status_pending,
  'dispatched' => l10n.task_status_dispatched,
  'running' => l10n.status_running,
  final status => l10n.task_status_unknown(status),
};

String taskTranscriptRole(AppLocalizations l10n, String role) {
  final want = _dartTaskTranscriptRole(l10n, role);
  final result = switch (_labelsPlan(
    () => rust_labels.taskRoleCode(role: role),
  )) {
    0 => l10n.task_role_assistant,
    1 => l10n.task_role_user,
    2 => l10n.task_role_tool,
    3 => l10n.system,
    -1 => role,
    final code => throw DelegatedLabelsPlanError('role code: $code'),
  };
  if (result != want) throw DelegatedLabelsPlanError('role plan mismatch');
  return result;
}

String _dartTaskTranscriptRole(AppLocalizations l10n, String role) =>
    switch (role) {
      'assistant' => l10n.task_role_assistant,
      'user' => l10n.task_role_user,
      'tool' => l10n.task_role_tool,
      'system' => l10n.system,
      _ => role,
    };
