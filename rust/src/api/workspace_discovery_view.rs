//! Pure decisions from `core/widgets/workspace_discovery_view.dart`. Only
//! flags, codes and counts cross; paths, roots, labels, filters, targets,
//! snapshots, failures and l10n stay Dart. `DiscoveryFilterPreferences`
//! (path/hash/JSON/prefs) is untouched.

#[flutter_rust_bridge::frb(sync)]
pub fn wdv_account_stale(is_current: bool) -> bool { !is_current }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_load_blocked(mounted: bool, busy: bool, scan_present: bool, scan_mismatch: bool) -> bool { !mounted || busy || (scan_present && scan_mismatch) }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_load_clears(scan_present: bool) -> bool { !scan_present }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_scan_flag(scan_present: bool) -> bool { scan_present }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_apply_mounted(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_error_apply(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_load_busy_clear(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_edit_busy_clear(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_edit_blocked(mounted: bool, busy: bool, target_mismatch: bool, displayed_mismatch: bool) -> bool { !mounted || busy || target_mismatch || displayed_mismatch }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_edit_show_fields(update_fields: bool, roots_same: bool, exclusions_same: bool) -> bool { update_fields || !roots_same || !exclusions_same }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_edit_failure_clears(is_invalid: bool) -> bool { !is_invalid }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_stale(target_null: bool, is_current: bool) -> bool { !target_null && !is_current }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_snapshot_shown(stale: bool) -> bool { !stale }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_failure_code(stale: bool, failure_null: bool) -> i64 { if stale { 0 } else if failure_null { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_refresh_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_busy_shown(busy: bool) -> bool { busy }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_failure_shown(failure_null: bool) -> bool { !failure_null }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_failure_message_code(is_invalid: bool, is_unsupported: bool, is_denied: bool, is_stale: bool, is_mismatch: bool) -> i64 { if is_invalid { 0 } else if is_unsupported { 1 } else if is_denied { 2 } else if is_stale { 3 } else if is_mismatch { 4 } else { 5 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_content_shown(snapshot_null: bool, target_null: bool, filters_null: bool) -> bool { !snapshot_null && !target_null && !filters_null }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_empty_code(repos_empty: bool, shown_empty: bool) -> i64 { if repos_empty { 0 } else if shown_empty { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_item_count(repos_count: i64) -> i64 { 1 + repos_count }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_repo_row(index: i64) -> bool { index > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_repo_index(index: i64) -> i64 { index - 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_label_code(label_empty: bool) -> i64 { if label_empty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_hide_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_policy_code(policy_null: bool) -> i64 { if policy_null { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_policy_enabled_code(enabled: bool) -> i64 { if enabled { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_roots_code(roots_empty: bool) -> i64 { if roots_empty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_excluded_code(excluded_empty: bool) -> i64 { if excluded_empty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_configure_hint(roots_empty: bool, enabled: bool) -> bool { roots_empty || !enabled }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_scan_enabled(busy: bool, policy_null: bool, enabled: bool, roots_empty: bool) -> bool { !busy && !policy_null && enabled && !roots_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_scan_tap_proceed(snapshot_same: bool) -> bool { snapshot_same }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_apply_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_hidden_shown(hidden_empty: bool) -> bool { !hidden_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_undo_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_path_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn wdv_line_kept(line_empty: bool) -> bool { !line_empty }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn workspace_discovery_view_decisions() {
        assert!(wdv_account_stale(false));
        assert!(!wdv_account_stale(true));
        assert!(wdv_load_blocked(false, false, false, false));
        assert!(wdv_load_blocked(true, true, false, false));
        assert!(wdv_load_blocked(true, false, true, true));
        assert!(!wdv_load_blocked(true, false, true, false));
        assert!(!wdv_load_blocked(true, false, false, true));
        assert!(wdv_load_clears(false));
        assert!(!wdv_load_clears(true));
        assert!(wdv_scan_flag(true));
        assert!(wdv_apply_mounted(true));
        assert!(!wdv_error_apply(false));
        assert!(wdv_load_busy_clear(true));
        assert!(!wdv_edit_busy_clear(false));
        assert!(wdv_edit_blocked(true, false, true, false));
        assert!(wdv_edit_blocked(true, false, false, true));
        assert!(!wdv_edit_blocked(true, false, false, false));
        assert!(wdv_edit_show_fields(true, true, true));
        assert!(wdv_edit_show_fields(false, false, true));
        assert!(wdv_edit_show_fields(false, true, false));
        assert!(!wdv_edit_show_fields(false, true, true));
        assert!(wdv_edit_failure_clears(false));
        assert!(!wdv_edit_failure_clears(true));
        assert!(wdv_stale(false, false));
        assert!(!wdv_stale(true, false));
        assert!(!wdv_stale(false, true));
        assert!(wdv_snapshot_shown(false));
        assert!(!wdv_snapshot_shown(true));
        assert_eq!(wdv_failure_code(true, true), 0);
        assert_eq!(wdv_failure_code(false, true), 1);
        assert_eq!(wdv_failure_code(false, false), 2);
        assert!(wdv_refresh_enabled(false));
        assert!(wdv_busy_shown(true));
        assert!(wdv_failure_shown(false));
        assert_eq!(wdv_failure_message_code(true, false, false, false, false), 0);
        assert_eq!(wdv_failure_message_code(false, true, false, false, false), 1);
        assert_eq!(wdv_failure_message_code(false, false, true, false, false), 2);
        assert_eq!(wdv_failure_message_code(false, false, false, true, false), 3);
        assert_eq!(wdv_failure_message_code(false, false, false, false, true), 4);
        assert_eq!(wdv_failure_message_code(false, false, false, false, false), 5);
        assert!(wdv_content_shown(false, false, false));
        assert!(!wdv_content_shown(true, false, false));
        assert!(!wdv_content_shown(false, true, false));
        assert!(!wdv_content_shown(false, false, true));
        assert_eq!(wdv_empty_code(true, true), 0);
        assert_eq!(wdv_empty_code(false, true), 1);
        assert_eq!(wdv_empty_code(false, false), 2);
        assert_eq!(wdv_item_count(0), 1);
        assert_eq!(wdv_item_count(3), 4);
        assert!(wdv_repo_row(1));
        assert!(!wdv_repo_row(0));
        assert_eq!(wdv_repo_index(1), 0);
        assert_eq!(wdv_label_code(true), 0);
        assert_eq!(wdv_label_code(false), 1);
        assert!(wdv_hide_enabled(false));
        assert_eq!(wdv_policy_code(true), 0);
        assert_eq!(wdv_policy_code(false), 1);
        assert_eq!(wdv_policy_enabled_code(true), 0);
        assert_eq!(wdv_policy_enabled_code(false), 1);
        assert_eq!(wdv_roots_code(true), 0);
        assert_eq!(wdv_excluded_code(false), 1);
        assert!(wdv_configure_hint(true, true));
        assert!(wdv_configure_hint(false, false));
        assert!(!wdv_configure_hint(false, true));
        assert!(wdv_scan_enabled(false, false, true, false));
        assert!(!wdv_scan_enabled(true, false, true, false));
        assert!(!wdv_scan_enabled(false, true, true, false));
        assert!(!wdv_scan_enabled(false, false, false, false));
        assert!(!wdv_scan_enabled(false, false, true, true));
        assert!(wdv_scan_tap_proceed(true));
        assert!(wdv_apply_enabled(false));
        assert!(wdv_hidden_shown(false));
        assert!(!wdv_hidden_shown(true));
        assert!(wdv_undo_enabled(false));
        assert!(wdv_path_enabled(false));
        assert!(wdv_line_kept(false));
        assert!(!wdv_line_kept(true));
    }
}
