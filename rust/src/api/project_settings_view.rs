//! Pure decisions from `core/widgets/project_settings_view.dart`.
//! Only flags/codes/counts cross; owner/route/project id, name, icon/colour keys,
//! folder paths/labels, entered paths and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn psv_glyph_code(eq_folder_library: bool, eq_repo: bool, eq_rocket: bool, eq_star_full: bool, eq_book: bool, eq_terminal: bool, picker_context: bool) -> i64 { if eq_folder_library { 0 } else if eq_repo { 1 } else if eq_rocket { 2 } else if eq_star_full { 3 } else if eq_book { 4 } else if eq_terminal { 5 } else if picker_context { 7 } else { 6 } }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_swatch_code(eq_blue210: bool, eq_green120: bool, eq_orange30: bool, eq_purple270: bool) -> i64 { if eq_blue210 { 0 } else if eq_green120 { 1 } else if eq_orange30 { 2 } else if eq_purple270 { 3 } else { 4 } }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_rebind_needed(owner_equal: bool, route_equal: bool, project_id_equal: bool) -> bool { !owner_equal || !route_equal || !project_id_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_account_stale(is_current: bool) -> bool { !is_current }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_refresh_blocked(mounted: bool, pane_equal: bool, busy: bool) -> bool { !mounted || !pane_equal || busy }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_refresh_stale(mounted: bool, pane_equal: bool) -> bool { !mounted || !pane_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_change_blocked(mounted: bool, busy: bool, target_equal: bool, displayed_equal: bool) -> bool { !mounted || busy || !target_equal || !displayed_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_change_stale(mounted: bool, target_equal: bool) -> bool { !mounted || !target_equal }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_reconcile_allowed(target_current: bool) -> bool { target_current }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_reconciled_settings_kept(target_current: bool, observed_present: bool) -> bool { target_current && observed_present }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_reconciled_failure_code(target_current: bool) -> i64 { if target_current { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_clear_paths(clear_paths: bool) -> bool { clear_paths }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_settings_visible(target_present: bool, target_current: bool, settings_present: bool) -> bool { target_present && target_current && settings_present }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_failure_forced_stale(target_present: bool, target_current: bool) -> bool { target_present && !target_current }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_failure_shown(forced_stale: bool, failure_present: bool) -> bool { forced_stale || failure_present }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_failure_text_code(is_stale: bool, is_denied: bool, is_unsupported: bool, is_mismatch: bool, is_invalid: bool) -> i64 { if is_stale { 0 } else if is_denied { 1 } else if is_unsupported { 2 } else if is_mismatch { 3 } else if is_invalid { 4 } else { 5 } }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_progress_shown(busy: bool) -> bool { busy }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_refresh_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_set_active_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_picker_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_paths_field_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_content_shown(target_present: bool, settings_visible: bool) -> bool { target_present && settings_visible }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_active_trailing_code(is_active: bool) -> i64 { if is_active { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_picker_selected_default(current_present: bool, current_empty: bool) -> bool { !current_present || current_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_picker_subtitle_code(selected_known: bool) -> i64 { if selected_known { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_picker_check_shown(selected_equal_choice: bool) -> bool { selected_equal_choice }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_folder_icon_code(is_primary: bool) -> i64 { if is_primary { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_folder_semantic_shown(is_primary: bool) -> bool { is_primary }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_folder_label_shown(label_present: bool) -> bool { label_present }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_add_folders_enabled(busy: bool, trimmed_empty: bool) -> bool { !busy && !trimmed_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn psv_path_line_included(line_empty: bool) -> bool { !line_empty }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn psv_decisions() {
        assert_eq!(psv_glyph_code(true,false,false,false,false,false,false),0);
        assert_eq!(psv_glyph_code(false,true,false,false,false,false,true),1);
        assert_eq!(psv_glyph_code(false,false,true,false,false,false,false),2);
        assert_eq!(psv_glyph_code(false,false,false,true,false,false,false),3);
        assert_eq!(psv_glyph_code(false,false,false,false,true,false,false),4);
        assert_eq!(psv_glyph_code(false,false,false,false,false,true,false),5);
        assert_eq!(psv_glyph_code(false,false,false,false,false,false,false),6);
        assert_eq!(psv_glyph_code(false,false,false,false,false,false,true),7);
        assert_eq!(psv_swatch_code(true,false,false,false),0); assert_eq!(psv_swatch_code(false,true,false,false),1);
        assert_eq!(psv_swatch_code(false,false,true,false),2); assert_eq!(psv_swatch_code(false,false,false,true),3);
        assert_eq!(psv_swatch_code(false,false,false,false),4);
        assert!(psv_rebind_needed(false,true,true)); assert!(!psv_rebind_needed(true,true,true));
        assert!(psv_account_stale(false)); assert!(!psv_account_stale(true));
        assert!(psv_refresh_blocked(true,true,true)); assert!(!psv_refresh_blocked(true,true,false));
        assert!(psv_refresh_stale(false,true)); assert!(!psv_refresh_stale(true,true));
        assert!(psv_change_blocked(true,false,true,false)); assert!(!psv_change_blocked(true,false,true,true));
        assert!(psv_change_stale(true,false)); assert!(!psv_change_stale(true,true));
        assert!(psv_reconcile_allowed(true)); assert!(psv_reconciled_settings_kept(true,true));
        assert!(!psv_reconciled_settings_kept(true,false)); assert!(!psv_reconciled_settings_kept(false,true));
        assert_eq!(psv_reconciled_failure_code(true),0); assert_eq!(psv_reconciled_failure_code(false),1);
        assert!(psv_clear_paths(true));
        assert!(psv_settings_visible(true,true,true)); assert!(!psv_settings_visible(true,false,true)); assert!(!psv_settings_visible(false,false,true));
        assert!(psv_failure_forced_stale(true,false)); assert!(!psv_failure_forced_stale(false,false));
        assert!(psv_failure_shown(true,false)); assert!(psv_failure_shown(false,true)); assert!(!psv_failure_shown(false,false));
        assert_eq!(psv_failure_text_code(true,false,false,false,false),0);
        assert_eq!(psv_failure_text_code(false,true,false,false,false),1);
        assert_eq!(psv_failure_text_code(false,false,true,false,false),2);
        assert_eq!(psv_failure_text_code(false,false,false,true,false),3);
        assert_eq!(psv_failure_text_code(false,false,false,false,true),4);
        assert_eq!(psv_failure_text_code(false,false,false,false,false),5);
        assert!(psv_progress_shown(true)); assert!(psv_refresh_enabled(false)); assert!(!psv_set_active_enabled(true));
        assert!(psv_picker_enabled(false)); assert!(psv_paths_field_enabled(false)); assert!(!psv_paths_field_enabled(true));
        assert!(psv_content_shown(true,true)); assert!(!psv_content_shown(true,false));
        assert_eq!(psv_active_trailing_code(true),0); assert_eq!(psv_active_trailing_code(false),1);
        assert!(psv_picker_selected_default(false,true)); assert!(psv_picker_selected_default(true,true)); assert!(!psv_picker_selected_default(true,false));
        assert_eq!(psv_picker_subtitle_code(true),0); assert_eq!(psv_picker_subtitle_code(false),1);
        assert!(psv_picker_check_shown(true)); assert_eq!(psv_folder_icon_code(true),0); assert_eq!(psv_folder_icon_code(false),1);
        assert!(psv_folder_semantic_shown(true)); assert!(psv_folder_label_shown(true)); assert!(!psv_folder_label_shown(false));
        assert!(psv_add_folders_enabled(false,false)); assert!(!psv_add_folders_enabled(false,true)); assert!(!psv_add_folders_enabled(true,false));
        assert!(psv_path_line_included(false)); assert!(!psv_path_line_included(true));
    }
}
