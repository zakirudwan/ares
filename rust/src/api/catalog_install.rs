//! Pure decisions from `core/render/catalog_install.dart`. Only flags, codes
//! and counts cross; names, ids, repo, sha, env values, scan/detail/error
//! text and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn cinst_row_accept(eq_plugin: bool, eq_skill: bool, has_name: bool) -> bool {
    (eq_plugin || eq_skill) && has_name
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_string_present(is_string: bool, trim_nonempty: bool) -> bool {
    is_string && trim_nonempty
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_nested_string_present(parent_is_map: bool, is_string: bool, trim_nonempty: bool) -> bool {
    parent_is_map && is_string && trim_nonempty
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_named_entry_include(is_map: bool, has_name: bool) -> bool {
    is_map && has_name
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_enabled_code(is_bool: bool, value: bool) -> i64 {
    if !is_bool { -1 } else if value { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_env_required(eq_true: bool) -> bool {
    eq_true
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_env_secret(eq_false: bool) -> bool {
    !eq_false
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_approved_force(is_map: bool, force_true: bool) -> bool {
    is_map && force_true
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_approved_enable(is_map: bool, enable_false: bool) -> bool {
    !(is_map && enable_false)
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_id_present(is_string: bool, non_empty: bool) -> bool {
    is_string && non_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_op_accept(op_id_ok: bool, seq_is_num: bool, targets_is_list: bool) -> bool {
    op_id_ok && seq_is_num && targets_is_list
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_op_rows_ok(row_count: i64) -> bool {
    row_count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_settled(settled_true: bool, has_settled_at: bool) -> bool {
    settled_true || has_settled_at
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_merge_code(has_next: bool, has_current: bool, same_op_id: bool, opens: bool, next_seq: i64, current_seq: i64) -> i64 {
    if !has_next { 0 } else if !has_current || !same_op_id { if opens { 1 } else { 0 } } else if next_seq <= current_seq { 0 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_tool_call_fallback_code(has_next_tool: bool) -> i64 {
    if has_next_tool { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_unresolved(unresolved_count: i64) -> bool {
    unresolved_count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_answer_status_code(approve: bool) -> i64 {
    if approve { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_answer_env_include(approve: bool, has_env: bool, env_count: i64) -> bool {
    approve && has_env && env_count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_op_changed(eq_op_id: bool) -> bool {
    !eq_op_id
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_error_apply(mounted: bool, sent: bool) -> bool {
    mounted && !sent
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_held(sent_at_or_neg1: i64, seq: i64, retrying: bool) -> bool {
    sent_at_or_neg1 >= seq || retrying
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_can_answer(settled: bool, eq_pending: bool) -> bool {
    !settled && eq_pending
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_installing_shown(settled: bool, eq_initiated: bool) -> bool {
    !settled && eq_initiated
}
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_state_label_code(eq_connected: bool, enabled_false: bool, eq_skipped: bool, eq_failed: bool, eq_expired: bool, eq_not_connected: bool, settled: bool, eq_initiated: bool) -> i64 {
    if eq_connected { if enabled_false { 1 } else { 0 } } else if eq_skipped { 2 } else if eq_failed || eq_expired || eq_not_connected { 3 } else if settled { 3 } else if eq_initiated { 4 } else { 5 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_state_text_code(retried_ok: bool, label_code: i64) -> i64 {
    if retried_ok { 0 } else { label_code + 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_failed(eq_failed: bool, retried_ok: bool) -> bool {
    eq_failed && !retried_ok
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_retry_shown(can_answer: bool, failed: bool, settled: bool, eq_plugin: bool, has_retry: bool) -> bool {
    !can_answer && failed && (!settled || (eq_plugin && has_retry))
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_retry_action_code(settled: bool) -> i64 {
    if settled { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_detail_shown(has_detail: bool, has_retried: bool) -> bool {
    has_detail && !has_retried
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_scan_code(eq_passed: bool, eq_warnings: bool, eq_failed: bool) -> i64 {
    if eq_passed { 0 } else if eq_warnings { 1 } else if eq_failed { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_tier_code(eq_official: bool, eq_verified: bool) -> i64 {
    if eq_official { 0 } else if eq_verified { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_platform_code(eq_darwin: bool, eq_macos: bool, eq_linux: bool, eq_windows: bool) -> i64 {
    if eq_darwin || eq_macos { 0 } else if eq_linux { 1 } else if eq_windows { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_phase_code(eq_downloading: bool, eq_python_packages: bool, eq_loading_tools: bool) -> i64 {
    if eq_downloading { 0 } else if eq_python_packages { 1 } else if eq_loading_tools { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_title_code(display_trim_nonempty: bool) -> i64 {
    if display_trim_nonempty { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_sha_code(has_sha: bool, sha_len: i64) -> i64 {
    if !has_sha { 0 } else if sha_len > 7 { 2 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_tools_shown(eq_connected: bool, tool_count: i64) -> bool {
    eq_connected && tool_count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_continue_shown(settled: bool, unresolved_count: i64) -> bool {
    !settled && unresolved_count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_continue_held(continued_at_or_neg1: i64, seq: i64) -> bool {
    continued_at_or_neg1 >= seq
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_dismiss_shown(settled: bool, has_on_dismiss: bool) -> bool {
    settled && has_on_dismiss
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_kind_code(eq_plugin: bool) -> i64 {
    if eq_plugin { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cinst_present_code(has: bool) -> i64 {
    if has { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn catalog_install_decisions() {
        assert!(cinst_row_accept(true, false, true));
        assert!(!cinst_row_accept(false, false, true));
        assert!(!cinst_row_accept(true, false, false));
        assert!(cinst_string_present(true, true));
        assert!(!cinst_nested_string_present(false, true, true));
        assert!(cinst_named_entry_include(true, true));
        assert_eq!(cinst_enabled_code(false, true), -1);
        assert_eq!(cinst_enabled_code(true, false), 0);
        assert_eq!(cinst_enabled_code(true, true), 1);
        assert!(cinst_env_required(true));
        assert!(cinst_env_secret(false));
        assert!(!cinst_env_secret(true));
        assert!(cinst_approved_force(true, true));
        assert!(cinst_approved_enable(false, true));
        assert!(!cinst_approved_enable(true, true));
        assert!(cinst_id_present(true, true));
        assert!(cinst_op_accept(true, true, true));
        assert!(!cinst_op_rows_ok(0));
        assert!(cinst_settled(false, true));
        assert_eq!(cinst_merge_code(false, true, true, true, 2, 1), 0);
        assert_eq!(cinst_merge_code(true, false, false, true, 1, 0), 1);
        assert_eq!(cinst_merge_code(true, true, false, false, 1, 0), 0);
        assert_eq!(cinst_merge_code(true, true, true, false, 1, 1), 0);
        assert_eq!(cinst_merge_code(true, true, true, false, 2, 1), 2);
        assert_eq!(cinst_tool_call_fallback_code(false), 1);
        assert!(cinst_unresolved(1));
        assert_eq!(cinst_answer_status_code(true), 0);
        assert_eq!(cinst_answer_status_code(false), 1);
        assert!(cinst_answer_env_include(true, true, 1));
        assert!(!cinst_answer_env_include(false, true, 1));
        assert!(cinst_op_changed(false));
        assert!(cinst_error_apply(true, false));
        assert!(cinst_held(3, 3, false));
        assert!(!cinst_held(-1, 0, false));
        assert!(cinst_held(-1, 0, true));
        assert!(cinst_can_answer(false, true));
        assert!(cinst_installing_shown(false, true));
        assert_eq!(cinst_state_label_code(true, false, false, false, false, false, true, false), 0);
        assert_eq!(cinst_state_label_code(true, true, false, false, false, false, false, false), 1);
        assert_eq!(cinst_state_label_code(false, false, true, false, false, false, false, false), 2);
        assert_eq!(cinst_state_label_code(false, false, false, false, false, false, true, true), 3);
        assert_eq!(cinst_state_label_code(false, false, false, false, false, false, false, true), 4);
        assert_eq!(cinst_state_label_code(false, false, false, false, false, false, false, false), 5);
        assert_eq!(cinst_state_text_code(true, 5), 0);
        assert_eq!(cinst_state_text_code(false, 5), 6);
        assert!(cinst_failed(true, false));
        assert!(!cinst_failed(true, true));
        assert!(cinst_retry_shown(false, true, true, true, true));
        assert!(!cinst_retry_shown(false, true, true, false, true));
        assert!(cinst_retry_shown(false, true, false, false, false));
        assert_eq!(cinst_retry_action_code(true), 1);
        assert!(cinst_detail_shown(true, false));
        assert_eq!(cinst_scan_code(false, false, false), 3);
        assert_eq!(cinst_tier_code(false, false), 2);
        assert_eq!(cinst_platform_code(true, false, false, false), 0);
        assert_eq!(cinst_platform_code(false, false, false, false), 3);
        assert_eq!(cinst_phase_code(false, false, false), 3);
        assert_eq!(cinst_title_code(true), 0);
        assert_eq!(cinst_sha_code(true, 8), 2);
        assert_eq!(cinst_sha_code(true, 7), 1);
        assert_eq!(cinst_sha_code(false, 0), 0);
        assert!(cinst_tools_shown(true, 1));
        assert!(cinst_continue_shown(false, 1));
        assert!(cinst_continue_held(2, 2));
        assert!(cinst_dismiss_shown(true, true));
        assert_eq!(cinst_kind_code(true), 0);
        assert_eq!(cinst_present_code(true), 1);
    }
}
