//! Delegated task label classification plans.
//!
//! Dart keeps the localized strings and the original switches
//! as fallback. Only the string-to-code decisions move.

/// Dart `delegatedTaskStatus` switch as a code: 0 completed,
/// 1 failed or error, 2 interrupted, 3 cancelled, 4 requested,
/// 5 thinking, 6 tool, 7 pending, 8 dispatched, 9 running,
/// -1 unknown (Dart shows the raw status).
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_status_code(status: String) -> i32 {
    match status.as_str() {
        "completed" => 0,
        "failed" | "error" => 1,
        "interrupted" => 2,
        "cancelled" => 3,
        "requested" => 4,
        "thinking" => 5,
        "tool" => 6,
        "pending" => 7,
        "dispatched" => 8,
        "running" => 9,
        _ => -1,
    }
}

/// Dart `taskTranscriptRole` switch as a code: 0 assistant,
/// 1 user, 2 tool, 3 system, -1 unknown (Dart shows the raw
/// role).
#[flutter_rust_bridge::frb(sync)]
pub fn task_role_code(role: String) -> i32 {
    match role.as_str() {
        "assistant" => 0,
        "user" => 1,
        "tool" => 2,
        "system" => 3,
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn delegated_labels_match_dart() {
        assert_eq!(delegated_status_code("completed".into()), 0);
        assert_eq!(delegated_status_code("error".into()), 1);
        assert_eq!(delegated_status_code("failed".into()), 1);
        assert_eq!(delegated_status_code("running".into()), 9);
        assert_eq!(delegated_status_code("mystery".into()), -1);
        assert_eq!(delegated_status_code("Completed".into()), -1);
        assert_eq!(task_role_code("assistant".into()), 0);
        assert_eq!(task_role_code("system".into()), 3);
        assert_eq!(task_role_code("narrator".into()), -1);
    }
}
