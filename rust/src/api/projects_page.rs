//! Pure decisions from `nextgen/ui/projects_page.dart`.
//! Only flags/codes/counts cross; gateway/repository/project text/id/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_current_code(mounted: bool, gateway_identical: bool) -> i64 {
    if mounted && gateway_identical { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_open_session_code(current: bool) -> i64 {
    if current { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_new_chat_gate_code(current: bool, has_new_project_chat: bool) -> i64 {
    if current && has_new_project_chat { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_new_chat_folder_code(has_working_dir: bool) -> i64 {
    if has_working_dir { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_no_folder_snackbar_seconds() -> i64 {
    6
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_open_project_gate_code(current: bool) -> i64 {
    if current { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_project_found_code(project_present: bool) -> i64 {
    if project_present { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_detail_callbacks_code(has_new_project_chat: bool) -> i64 {
    if has_new_project_chat { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpp_pop_code(has_navigator_state: bool) -> i64 {
    if has_navigator_state { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn projects_page_match_dart() {
        // Current needs mounted AND identical gateway; Dart short-circuits
        // the scope lookup when unmounted, so (false, true) is unreachable
        // there but still 0 here.
        assert_eq!(ngpp_current_code(true, true), 1);
        assert_eq!(ngpp_current_code(true, false), 0);
        assert_eq!(ngpp_current_code(false, true), 0);
        assert_eq!(ngpp_current_code(false, false), 0);
        assert_eq!(ngpp_open_session_code(true), 1);
        assert_eq!(ngpp_open_session_code(false), 0);
        // New chat drops silently unless current AND handler present;
        // the folder snackbar is a later, separate branch.
        assert_eq!(ngpp_new_chat_gate_code(true, true), 1);
        assert_eq!(ngpp_new_chat_gate_code(true, false), 0);
        assert_eq!(ngpp_new_chat_gate_code(false, true), 0);
        assert_eq!(ngpp_new_chat_gate_code(false, false), 0);
        // Dart computes trim().isNotEmpty == true: null/empty/whitespace
        // working directory all arrive as false and show the snackbar.
        assert_eq!(ngpp_new_chat_folder_code(true), 1);
        assert_eq!(ngpp_new_chat_folder_code(false), 0);
        assert_eq!(ngpp_no_folder_snackbar_seconds(), 6);
        assert_eq!(ngpp_open_project_gate_code(true), 1);
        assert_eq!(ngpp_open_project_gate_code(false), 0);
        assert_eq!(ngpp_project_found_code(true), 1);
        assert_eq!(ngpp_project_found_code(false), 0);
        // Both detail callbacks share one code: both null or both closures.
        assert_eq!(ngpp_detail_callbacks_code(true), 1);
        assert_eq!(ngpp_detail_callbacks_code(false), 0);
        // Pop is null-safe noop; push stays force-unwrapped in Dart.
        assert_eq!(ngpp_pop_code(true), 1);
        assert_eq!(ngpp_pop_code(false), 0);
    }
}
