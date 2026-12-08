import '../../src/rust/api/delegated_labels.dart' as rust_labels;
import '../../src/rust/frb_generated.dart' show RustLib;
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

bool _rustLabelsInitStarted = false;

void _noteRustLabelsFailure() {
  if (!_rustLabelsInitStarted) {
    _rustLabelsInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

String delegatedTaskStatus(
  AppLocalizations l10n,
  GatewaySubagentActivity task,
) {
  final status = task.status ?? task.phase.name;
  try {
    return switch (rust_labels.delegatedStatusCode(status: status)) {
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
      _ => l10n.task_status_unknown(status),
    };
  } catch (_) {
    _noteRustLabelsFailure();
  }
  return _dartDelegatedTaskStatus(l10n, task);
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
  try {
    return switch (rust_labels.taskRoleCode(role: role)) {
      0 => l10n.task_role_assistant,
      1 => l10n.task_role_user,
      2 => l10n.task_role_tool,
      3 => l10n.system,
      _ => role,
    };
  } catch (_) {
    _noteRustLabelsFailure();
  }
  return _dartTaskTranscriptRole(l10n, role);
}

String _dartTaskTranscriptRole(AppLocalizations l10n, String role) =>
    switch (role) {
      'assistant' => l10n.task_role_assistant,
      'user' => l10n.task_role_user,
      'tool' => l10n.task_role_tool,
      'system' => l10n.system,
      _ => role,
    };
