//! Kanban workflow decisions from `lib/core/services/remote_kanban.dart`.
//!
//! Board state, transport, and drag UI stay Dart; Dart keeps the
//! original constants and switch as fallback when the native library
//! is unavailable.

/// Dart `kanbanAllowedManualTargets`; unknown statuses use the
/// default triage/todo/ready targets, same as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn kanban_allowed_manual_targets(status: String) -> Vec<String> {
    let targets: &[&str] = match status.as_str() {
        "triage" => &["todo", "ready"],
        "todo" => &["triage", "scheduled", "ready"],
        "scheduled" => &["triage", "todo", "ready"],
        "ready" => &["triage", "todo", "scheduled", "blocked", "review", "done"],
        "running" => &[
            "triage",
            "todo",
            "scheduled",
            "ready",
            "blocked",
            "review",
            "done",
        ],
        "blocked" => &["triage", "todo", "scheduled", "ready", "done"],
        "review" => &["triage", "todo", "ready", "done"],
        _ => &["triage", "todo", "ready"],
    };
    targets.iter().map(|target| target.to_string()).collect()
}

/// Dart `kanbanLockedDragColumns.contains`.
#[flutter_rust_bridge::frb(sync)]
pub fn kanban_drag_locked(column: String) -> bool {
    matches!(column.as_str(), "scheduled" | "running" | "review")
}

/// Dart `kanbanColumnLabels` lookup; None keeps the raw column name.
#[flutter_rust_bridge::frb(sync)]
pub fn kanban_column_label(column: String) -> Option<String> {
    let label = match column.as_str() {
        "triage" => "Triage",
        "todo" => "Todo",
        "scheduled" => "Scheduled",
        "ready" => "Ready",
        "running" => "Running",
        "blocked" => "Blocked",
        "review" => "Review",
        "done" => "Done",
        _ => return None,
    };
    Some(label.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn manual_targets_match_dart_switch() {
        assert_eq!(kanban_allowed_manual_targets("triage".into()), ["todo", "ready"]);
        assert_eq!(
            kanban_allowed_manual_targets("running".into()).len(),
            7
        );
        assert_eq!(
            kanban_allowed_manual_targets("archived".into()),
            ["triage", "todo", "ready"]
        );
        assert_eq!(
            kanban_allowed_manual_targets("bogus".into()),
            ["triage", "todo", "ready"]
        );
    }

    #[test]
    fn locked_and_labels_match_dart() {
        assert!(kanban_drag_locked("running".into()));
        assert!(!kanban_drag_locked("ready".into()));
        assert_eq!(kanban_column_label("done".into()).as_deref(), Some("Done"));
        assert_eq!(kanban_column_label("custom".into()), None);
    }
}
