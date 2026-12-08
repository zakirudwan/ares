//! Background report classification decisions.
//!
//! Dart keeps message maps, legacy heuristics, body text and the
//! original logic as fallback. Only kind, hidden, merged, preview
//! and issue decisions move.

/// 1 task, 2 process, 0 no explicit kind, exactly as Dart.
/// Non-string display kind or role arrives as empty text.
#[flutter_rust_bridge::frb(sync)]
pub fn report_kind_code(display_kind: String, role: String) -> i32 {
    match display_kind.as_str() {
        "async_delegation_complete" => 1,
        "process_complete" => 2,
        "model_switch" | "personality_switch" | "auto_continue"
        | "internal_notification"
            if role == "user" =>
        {
            1
        }
        _ => 0,
    }
}

/// 1 when the row must stay hidden.
#[flutter_rust_bridge::frb(sync)]
pub fn report_hidden_code(model_only: bool, display_kind: String) -> i32 {
    if model_only || display_kind == "hidden" {
        1
    } else {
        0
    }
}

/// 1 when merged-message witnesses are present. A witness string is
/// empty when the witness was not a string.
#[flutter_rust_bridge::frb(sync)]
pub fn report_merged_code(
    prefix: String,
    first_list_nonempty: bool,
    first_string: String,
    second_list_nonempty: bool,
    second_string: String,
) -> i32 {
    let witness = |list_nonempty: bool, text: &str| {
        list_nonempty || (!text.is_empty() && text != "[]")
    };
    if !prefix.is_empty()
        || witness(first_list_nonempty, &first_string)
        || witness(second_list_nonempty, &second_string)
    {
        1
    } else {
        0
    }
}

/// Preview of at most 240 runes, trimmed. Empty vec declines
/// non-ASCII text so Dart rune and Unicode trim rules stay exact.
#[flutter_rust_bridge::frb(sync)]
pub fn report_preview_plan(display_text: String) -> Vec<String> {
    if !display_text.is_ascii() {
        return Vec::new();
    }
    let head: String = display_text.chars().take(240).collect();
    vec![head.trim().to_string()]
}

/// 1 issues, 0 none, -1 decline counts too large for exact f64.
#[flutter_rust_bridge::frb(sync)]
pub fn report_has_issues_code(
    has_issues: bool,
    failed: f64,
    has_failed: bool,
    total: f64,
    has_total: bool,
    completed: f64,
    has_completed: bool,
) -> i32 {
    let counts = [
        (failed, has_failed),
        (total, has_total),
        (completed, has_completed),
    ];
    if counts
        .iter()
        .any(|(value, present)| *present && value.abs() > 9_007_199_254_740_992.0)
    {
        return -1;
    }
    if has_issues
        || (has_failed && failed > 0.0)
        || (has_total
            && total > 0.0
            && has_completed
            && completed >= 0.0
            && completed < total)
    {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn report_decisions() {
        assert_eq!(report_kind_code("async_delegation_complete".into(), "".into()), 1);
        assert_eq!(report_kind_code("process_complete".into(), "".into()), 2);
        assert_eq!(report_kind_code("model_switch".into(), "user".into()), 1);
        assert_eq!(report_kind_code("model_switch".into(), "assistant".into()), 0);
        assert_eq!(report_kind_code("other".into(), "user".into()), 0);
        assert_eq!(report_hidden_code(true, "".into()), 1);
        assert_eq!(report_hidden_code(false, "hidden".into()), 1);
        assert_eq!(report_hidden_code(false, "task".into()), 0);
        assert_eq!(
            report_merged_code("".into(), false, "[]".into(), false, "".into()),
            0
        );
        assert_eq!(
            report_merged_code("".into(), false, "[1]".into(), false, "".into()),
            1
        );
        assert_eq!(
            report_merged_code("x".into(), false, "".into(), false, "".into()),
            1
        );
        assert_eq!(report_preview_plan("  hi  ".into()), vec!["hi".to_string()]);
        assert!(report_preview_plan("hé".into()).is_empty());
        assert_eq!(
            report_preview_plan("a".repeat(300)).first().map(String::len),
            Some(240)
        );
        assert_eq!(
            report_has_issues_code(false, 1.0, true, 0.0, false, 0.0, false),
            1
        );
        assert_eq!(
            report_has_issues_code(false, 0.0, true, 3.0, true, 2.0, true),
            1
        );
        assert_eq!(
            report_has_issues_code(false, 0.0, true, 3.0, true, 3.0, true),
            0
        );
        assert_eq!(
            report_has_issues_code(false, 1e20, true, 0.0, false, 0.0, false),
            -1
        );
    }
}
