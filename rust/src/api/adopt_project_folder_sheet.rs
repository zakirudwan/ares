//! Pure decisions from `core/widgets/adopt_project_folder_sheet.dart`.
//! Only flags/codes/counts cross; path/name/l10n/design tokens stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn apf_body_code(loading: bool, result_present: bool) -> i64 { if loading { 0 } else if result_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_status_branch_code(eq_unsupported: bool, eq_failed: bool) -> i64 { if eq_unsupported { 0 } else if eq_failed { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_manual_form_shown(loading: bool, result_present: bool) -> bool { !loading && result_present }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_none_notice(unregistered_count: i64) -> bool { unregistered_count == 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_tile_enabled(adopting: bool, registered: bool) -> bool { !adopting && !registered }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_tile_tap_code(enabled: bool) -> i64 { if enabled { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_submit_enabled(adopting: bool) -> bool { !adopting }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_validate_code(trimmed_empty: bool, starts_with_slash: bool) -> i64 { if trimmed_empty { 1 } else if !starts_with_slash { 2 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_manual_proceed(validation_present: bool) -> bool { !validation_present }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_name_source_code(typed_empty: bool, has_segment: bool) -> i64 { if !typed_empty { 0 } else if has_segment { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_generation_next(current: i64) -> i64 { current + 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_generation_apply(mounted: bool, generation: i64, current: i64) -> bool { mounted && generation == current }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_failure_shown(failure_present: bool) -> bool { failure_present }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_tile_icon_code(registered: bool) -> i64 { if registered { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_tile_icon_color_code(registered: bool) -> i64 { if registered { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_tile_name_color_code(registered: bool) -> i64 { if registered { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_tile_subtitle_code(registered: bool) -> i64 { if registered { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_subtitle_name_fallback(name_present: bool) -> bool { !name_present }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_root_fallback(root_present: bool) -> bool { !root_present }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_error_fallback(error_present: bool) -> bool { !error_present }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_skeleton_rows() -> i64 { 3 }
#[flutter_rust_bridge::frb(sync)]
pub fn apf_name_max_length() -> i64 { 80 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn apf_decisions() {
        assert_eq!(apf_body_code(true, true), 0); assert_eq!(apf_body_code(true, false), 0);
        assert_eq!(apf_body_code(false, true), 1); assert_eq!(apf_body_code(false, false), 2);
        assert_eq!(apf_status_branch_code(true, true), 0);
        assert_eq!(apf_status_branch_code(false, true), 1);
        assert_eq!(apf_status_branch_code(false, false), 2);
        assert!(apf_manual_form_shown(false, true));
        assert!(!apf_manual_form_shown(true, true));
        assert!(!apf_manual_form_shown(false, false));
        assert!(apf_none_notice(0)); assert!(!apf_none_notice(2));
        assert!(apf_tile_enabled(false, false));
        assert!(!apf_tile_enabled(true, false)); assert!(!apf_tile_enabled(false, true));
        assert_eq!(apf_tile_tap_code(true), 1); assert_eq!(apf_tile_tap_code(false), 0);
        assert!(apf_submit_enabled(false)); assert!(!apf_submit_enabled(true));
        assert_eq!(apf_validate_code(true, false), 1);
        assert_eq!(apf_validate_code(false, false), 2);
        assert_eq!(apf_validate_code(false, true), 0);
        assert!(apf_manual_proceed(false)); assert!(!apf_manual_proceed(true));
        assert_eq!(apf_name_source_code(false, false), 0);
        assert_eq!(apf_name_source_code(true, true), 1);
        assert_eq!(apf_name_source_code(true, false), 2);
        assert_eq!(apf_generation_next(0), 1); assert_eq!(apf_generation_next(41), 42);
        assert!(apf_generation_apply(true, 3, 3));
        assert!(!apf_generation_apply(false, 3, 3));
        assert!(!apf_generation_apply(true, 2, 3));
        assert!(apf_failure_shown(true)); assert!(!apf_failure_shown(false));
        assert_eq!(apf_tile_icon_code(true), 0); assert_eq!(apf_tile_icon_code(false), 1);
        assert_eq!(apf_tile_icon_color_code(true), 0);
        assert_eq!(apf_tile_icon_color_code(false), 1);
        assert_eq!(apf_tile_name_color_code(true), 0);
        assert_eq!(apf_tile_name_color_code(false), 1);
        assert_eq!(apf_tile_subtitle_code(true), 0);
        assert_eq!(apf_tile_subtitle_code(false), 1);
        assert!(apf_subtitle_name_fallback(false));
        assert!(!apf_subtitle_name_fallback(true));
        assert!(apf_root_fallback(false)); assert!(!apf_root_fallback(true));
        assert!(apf_error_fallback(false)); assert!(!apf_error_fallback(true));
        assert_eq!(apf_skeleton_rows(), 3);
        assert_eq!(apf_name_max_length(), 80);
    }
}
