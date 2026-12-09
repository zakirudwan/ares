//! Pure decisions from `git_review_pane.dart`. Only flags, codes and counts
//! cross the bridge; ids, names, paths, diffs and content stay in Dart.

/// Changed-files card hidden when empty.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_card_hidden(count: i64) -> bool { count <= 0 }

/// Epoch ownership.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_owns(mounted: bool, epoch: i64, current: i64) -> bool { mounted && epoch == current }

/// Owner or route switched.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_switched(same_owner: bool, same_route: bool) -> bool { !same_owner || !same_route }

/// Baseline value changed.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_baseline_changed(same: bool) -> bool { !same }

/// Reload after baseline change only in last-turn scope (code 2).
#[flutter_rust_bridge::frb(sync)]
pub fn gr_baseline_reload(scope_code: i64) -> bool { scope_code == 2 }

/// Pinned expected cwd present.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_expected_present(present: bool) -> bool { present }

/// Scope base applies only in last-turn scope.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_scope_base_applies(scope_code: i64) -> bool { scope_code == 2 }

/// Reviewed list kept only in uncommitted scope (code 0).
#[flutter_rust_bridge::frb(sync)]
pub fn gr_reviewed_kept(scope_code: i64) -> bool { scope_code == 0 }

/// Total omitted entries.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_omitted_total(a: i64, b: i64, c: i64, d: i64) -> i64 { a + b + c + d }

/// Omitted notice shown.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_omitted_shown(omitted: i64) -> bool { omitted > 0 }

/// New PR url replaces old only when present.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_pr_url_kept_new(present: bool) -> bool { present }

/// Matched selection replaces old only when present.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_selected_kept_new(present: bool) -> bool { present }

/// Diff can load with target and path.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_diff_can_load(has_target: bool, has_path: bool) -> bool { has_target && has_path }

/// Diff staged flag only in uncommitted scope.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_diff_staged(scope_code: i64, staged: bool) -> bool { scope_code == 0 && staged }

/// Action blocked without target or while busy.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_act_blocked(has_target: bool, busy: bool) -> bool { !has_target || busy }

/// Confirm dialog accepted only on true.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_confirm_yes(code: i64) -> bool { code == 1 }

/// Shipping actions shown.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_shipping(scope_code: i64, file_count: i64, has_reviewed: bool) -> bool {
    scope_code == 0 && file_count > 0 && has_reviewed
}

/// Busy disables controls.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_busy_disabled(busy: bool) -> bool { busy }

/// Read-only notice outside uncommitted scope.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_readonly_shown(scope_code: i64) -> bool { scope_code != 0 }

/// Mark-head button in last-turn scope without baseline.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_mark_head_shown(scope_code: i64, has_baseline: bool) -> bool {
    scope_code == 2 && !has_baseline
}

/// Mark-head invalid when any required value missing.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_mark_invalid(has_sha: bool, has_cwd: bool, has_session: bool) -> bool {
    !has_sha || !has_cwd || !has_session
}

/// Stage toggle code: 1 unstage, 0 stage.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_stage_code(staged: bool) -> i64 { if staged { 1 } else { 0 } }

/// Diff truncated over limit.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_diff_truncated(len: i64) -> bool { len > 20000 }

/// Generated draft empty.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_draft_empty(empty: bool) -> bool { empty }

/// PR action: 0 disabled, 1 open existing, 2 create.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_pr_action(busy: bool, has_pr_url: bool, gh_ready: bool) -> i64 {
    if busy { 0 } else if has_pr_url { 1 } else if gh_ready { 2 } else { 0 }
}

/// PR label code: 0 create, 1 ready.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_pr_label_code(has_pr_url: bool) -> i64 { if has_pr_url { 1 } else { 0 } }

/// Follow disabled while busy or pinned.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_follow_disabled(busy: bool, pinned: bool) -> bool { busy || pinned }

/// Follow aborted when not confirmed or pinned.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_follow_abort(yes: bool, pinned: bool) -> bool { !yes || pinned }

/// Remove aborted when not confirmed.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_remove_abort(yes: bool) -> bool { !yes }

/// Dropdown shown when rows exist.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_rows_shown(count: i64) -> bool { count > 0 }

/// Dropdown value valid only when a row matches.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_dropdown_valid(any_match: bool) -> bool { any_match }

/// Optional text present after trim.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_optional_text_present(trimmed_empty: bool) -> bool { !trimmed_empty }

/// Convert disabled while busy or without selection.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_convert_disabled(busy: bool, has_selection: bool) -> bool { busy || !has_selection }

/// Baseline source: 0 none, 1 recorded, 2 current, 3 turn baseline.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_baseline_source(
    has_recorded: bool,
    cwd_matches_baseline: bool,
    has_turn_baseline: bool,
    expected_ok: bool,
) -> i64 {
    if has_recorded { 1 } else if cwd_matches_baseline { 2 } else if has_turn_baseline && expected_ok { 3 } else { 0 }
}

/// File match by equality or path suffix flags computed in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_file_matches(equal: bool, slash_suffix: bool, backslash_suffix: bool) -> bool {
    equal || slash_suffix || backslash_suffix
}

/// Requested file present.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_match_requested(present: bool) -> bool { present }

/// Failure reason code passthrough mapping is identity by index.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_why_code(reason_code: i64) -> i64 { reason_code }

/// Scope failure code passthrough mapping is identity by index.
#[flutter_rust_bridge::frb(sync)]
pub fn gr_scope_why_code(reason_code: i64) -> i64 { reason_code }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn flags_and_codes() {
        assert!(gr_card_hidden(0));
        assert!(gr_owns(true, 2, 2));
        assert!(gr_switched(true, false));
        assert_eq!(gr_omitted_total(1, 2, 3, 4), 10);
        assert!(gr_shipping(0, 1, true));
        assert!(!gr_shipping(1, 1, true));
        assert_eq!(gr_pr_action(false, false, true), 2);
        assert_eq!(gr_pr_action(true, true, true), 0);
        assert_eq!(gr_baseline_source(false, false, true, true), 3);
        assert_eq!(gr_baseline_source(true, true, true, true), 1);
        assert!(gr_diff_truncated(20001));
        assert!(!gr_diff_truncated(20000));
    }
}
