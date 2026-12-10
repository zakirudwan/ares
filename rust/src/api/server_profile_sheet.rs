//! Pure decisions from `core/widgets/server_profile_sheet.dart`.
//! Only flags/codes/counts cross; profile text/names/l10n/colors stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn spsh_sheet_code(use_nextgen: bool) -> i64 { if use_nextgen { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_theme_code(use_nextgen: bool) -> i64 { if use_nextgen { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_next_generation(generation: i64) -> i64 { generation + 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_current(mounted: bool, generation_equal: bool) -> bool {
    mounted && generation_equal
}
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_dashboard_code(borrowed_present: bool, owned_present: bool) -> i64 {
    if borrowed_present { 0 } else if owned_present { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_loader_code(loader_present: bool) -> i64 { if loader_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_load_error_code(typed: bool) -> i64 { if typed { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_failure_code(unsupported: bool, auth: bool, malformed: bool) -> i64 {
    if unsupported { 0 } else if auth { 1 } else if malformed { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_subtitle_code(model_len: i64, description_len: i64) -> i64 {
    match (model_len > 0, description_len > 0) {
        (true, true) => 3,
        (true, false) => 1,
        (false, true) => 2,
        (false, false) => 0,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_select_code(equal_current: bool) -> i64 { if equal_current { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_content_code(loading: bool, failure_present: bool) -> i64 {
    if loading { 0 } else if failure_present { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_missing_visible(current_present: bool, has_current_in_list: bool) -> bool {
    current_present && !has_current_in_list
}
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_default_subtitle_code(server_current_present: bool) -> i64 {
    if server_current_present { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn spsh_radio_code(selected: bool) -> i64 { if selected { 0 } else { 1 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn server_profile_sheet_decisions() {
        assert_eq!(spsh_sheet_code(true), 0); assert_eq!(spsh_sheet_code(false), 1);
        assert_eq!(spsh_theme_code(true), 0); assert_eq!(spsh_theme_code(false), 1);
        assert_eq!(spsh_next_generation(0), 1); assert_eq!(spsh_next_generation(41), 42);
        assert!(spsh_current(true, true)); assert!(!spsh_current(false, true));
        assert!(!spsh_current(true, false)); assert!(!spsh_current(false, false));
        assert_eq!(spsh_dashboard_code(true, true), 0);
        assert_eq!(spsh_dashboard_code(true, false), 0);
        assert_eq!(spsh_dashboard_code(false, true), 1);
        assert_eq!(spsh_dashboard_code(false, false), 2);
        assert_eq!(spsh_loader_code(true), 0); assert_eq!(spsh_loader_code(false), 1);
        assert_eq!(spsh_load_error_code(true), 0); assert_eq!(spsh_load_error_code(false), 1);
        assert_eq!(spsh_failure_code(true, false, false), 0);
        assert_eq!(spsh_failure_code(false, true, false), 1);
        assert_eq!(spsh_failure_code(false, false, true), 2);
        assert_eq!(spsh_failure_code(false, false, false), 3);
        assert_eq!(spsh_subtitle_code(-1, -1), 0); assert_eq!(spsh_subtitle_code(0, 0), 0);
        assert_eq!(spsh_subtitle_code(1, 0), 1); assert_eq!(spsh_subtitle_code(1, -1), 1);
        assert_eq!(spsh_subtitle_code(0, 3), 2); assert_eq!(spsh_subtitle_code(-1, 3), 2);
        assert_eq!(spsh_subtitle_code(1, 1), 3);
        assert_eq!(spsh_select_code(true), 0); assert_eq!(spsh_select_code(false), 1);
        assert_eq!(spsh_content_code(true, true), 0);
        assert_eq!(spsh_content_code(true, false), 0);
        assert_eq!(spsh_content_code(false, true), 1);
        assert_eq!(spsh_content_code(false, false), 2);
        assert!(spsh_missing_visible(true, false));
        assert!(!spsh_missing_visible(true, true));
        assert!(!spsh_missing_visible(false, false));
        assert!(!spsh_missing_visible(false, true));
        assert_eq!(spsh_default_subtitle_code(true), 0);
        assert_eq!(spsh_default_subtitle_code(false), 1);
        assert_eq!(spsh_radio_code(true), 0); assert_eq!(spsh_radio_code(false), 1);
    }
}
