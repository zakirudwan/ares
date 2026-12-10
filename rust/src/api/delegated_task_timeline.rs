//! Pure decisions from `core/widgets/delegated_task_timeline.dart`.
//! Only flags/codes/counts cross; ids/transcript text/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn dtt_route_code(width_ge_700: bool) -> i64 { if width_ge_700 { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_foreground_initial(lifecycle_null: bool, resumed: bool) -> bool { lifecycle_null || resumed }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_foreground_lifecycle(resumed: bool) -> bool { resumed }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_controller_swapped(identical: bool) -> bool { !identical }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_changed_apply(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_refresh_enabled(loading: bool, loading_older: bool, child_present: bool) -> bool { !loading && !loading_older && child_present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_progress_shown(loading: bool, loading_older: bool) -> bool { loading || loading_older }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_preview_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_preview_kind_fallback(present: bool) -> bool { !present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_limitation_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_unavailable_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_error_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_retry_shown(unavailable: bool, error: bool) -> bool { unavailable || error }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_retry_enabled(loading: bool) -> bool { !loading }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_loading_history_shown(has_read: bool, loading: bool) -> bool { !has_read && loading }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_empty_history_shown(has_read: bool, transcript_count: i64, limitation_present: bool) -> bool { has_read && transcript_count == 0 && !limitation_present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_load_older_shown(has_older: bool) -> bool { has_older }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_load_older_enabled(loading: bool, loading_older: bool) -> bool { !loading && !loading_older }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_row_branch_code(report_present: bool) -> i64 { if report_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_expansion_initial(present: bool, value: bool) -> bool { present && value }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_expansion_evict(count_after_insert: i64) -> bool { count_after_insert > 128 }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_model_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_detail_shown(present: bool, eq_live_preview: bool) -> bool { present && !eq_live_preview }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_child_session_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_canonical_fallback(present: bool) -> bool { !present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_delegation_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_row_text_shown(eq_tool: bool, trimmed_empty: bool) -> bool { !eq_tool && !trimmed_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_row_text_branch_code(has_table: bool) -> i64 { if has_table { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_image_alt_fallback(present: bool) -> bool { !present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_tool_result_shown(eq_tool: bool) -> bool { eq_tool }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_call_id_fallback(present: bool) -> bool { !present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_call_arguments_fallback(present: bool) -> bool { !present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_tool_id_fallback(present: bool) -> bool { !present }
#[flutter_rust_bridge::frb(sync)]
pub fn dtt_tool_name_fallback(present: bool) -> bool { !present }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn dtt_decisions() {
        assert_eq!(dtt_route_code(true), 0); assert_eq!(dtt_route_code(false), 1);
        assert!(dtt_foreground_initial(true, false));
        assert!(dtt_foreground_initial(false, true));
        assert!(!dtt_foreground_initial(false, false));
        assert!(dtt_foreground_lifecycle(true)); assert!(!dtt_foreground_lifecycle(false));
        assert!(!dtt_controller_swapped(true)); assert!(dtt_controller_swapped(false));
        assert!(dtt_changed_apply(true)); assert!(!dtt_changed_apply(false));
        assert!(dtt_refresh_enabled(false, false, true));
        assert!(!dtt_refresh_enabled(true, false, true));
        assert!(!dtt_refresh_enabled(false, true, true));
        assert!(!dtt_refresh_enabled(false, false, false));
        assert!(dtt_progress_shown(true, false)); assert!(dtt_progress_shown(false, true));
        assert!(!dtt_progress_shown(false, false));
        assert!(dtt_preview_shown(true)); assert!(!dtt_preview_shown(false));
        assert!(dtt_preview_kind_fallback(false)); assert!(!dtt_preview_kind_fallback(true));
        assert!(dtt_limitation_shown(true)); assert!(!dtt_limitation_shown(false));
        assert!(dtt_unavailable_shown(true)); assert!(!dtt_unavailable_shown(false));
        assert!(dtt_error_shown(true)); assert!(!dtt_error_shown(false));
        assert!(dtt_retry_shown(true, false)); assert!(dtt_retry_shown(false, true));
        assert!(!dtt_retry_shown(false, false));
        assert!(dtt_retry_enabled(false)); assert!(!dtt_retry_enabled(true));
        assert!(dtt_loading_history_shown(false, true));
        assert!(!dtt_loading_history_shown(true, true));
        assert!(!dtt_loading_history_shown(false, false));
        assert!(dtt_empty_history_shown(true, 0, false));
        assert!(!dtt_empty_history_shown(true, 0, true));
        assert!(!dtt_empty_history_shown(true, 1, false));
        assert!(!dtt_empty_history_shown(false, 0, false));
        assert!(dtt_load_older_shown(true)); assert!(!dtt_load_older_shown(false));
        assert!(dtt_load_older_enabled(false, false));
        assert!(!dtt_load_older_enabled(true, false));
        assert!(!dtt_load_older_enabled(false, true));
        assert_eq!(dtt_row_branch_code(true), 0); assert_eq!(dtt_row_branch_code(false), 1);
        assert!(dtt_expansion_initial(true, true));
        assert!(!dtt_expansion_initial(true, false));
        assert!(!dtt_expansion_initial(false, true));
        assert!(!dtt_expansion_evict(128)); assert!(dtt_expansion_evict(129));
        assert!(dtt_model_shown(true)); assert!(!dtt_model_shown(false));
        assert!(dtt_detail_shown(true, false));
        assert!(!dtt_detail_shown(true, true));
        assert!(!dtt_detail_shown(false, false));
        assert!(dtt_child_session_shown(true)); assert!(!dtt_child_session_shown(false));
        assert!(dtt_canonical_fallback(false)); assert!(!dtt_canonical_fallback(true));
        assert!(dtt_delegation_shown(true)); assert!(!dtt_delegation_shown(false));
        assert!(dtt_row_text_shown(false, false));
        assert!(!dtt_row_text_shown(true, false));
        assert!(!dtt_row_text_shown(false, true));
        assert_eq!(dtt_row_text_branch_code(false), 0);
        assert_eq!(dtt_row_text_branch_code(true), 1);
        assert!(dtt_image_alt_fallback(false)); assert!(!dtt_image_alt_fallback(true));
        assert!(dtt_tool_result_shown(true)); assert!(!dtt_tool_result_shown(false));
        assert!(dtt_call_id_fallback(false)); assert!(!dtt_call_id_fallback(true));
        assert!(dtt_call_arguments_fallback(false)); assert!(!dtt_call_arguments_fallback(true));
        assert!(dtt_tool_id_fallback(false)); assert!(!dtt_tool_id_fallback(true));
        assert!(dtt_tool_name_fallback(false)); assert!(!dtt_tool_name_fallback(true));
    }
}
