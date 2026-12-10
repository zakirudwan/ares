//! Pure decisions from `core/widgets/gateway_activity_card.dart`.
//! Only flags/codes/counts cross; name/detail/l10n/time stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn gac_clock_pad(value: i64) -> bool { value < 10 }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_time_label_code(has_at: bool, stored_result: bool) -> i64 { if !has_at { 0 } else if stored_result { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_has_running(nonterminal_count: i64) -> bool { nonterminal_count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_auto_expanded(verbose: bool) -> bool { let _ = verbose; false }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_preview_code(has_running: bool, has_any: bool) -> i64 { if has_running { 1 } else if has_any { 2 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_initial_expanded(user_present: bool, user_value: bool, auto: bool) -> bool { if user_present { user_value } else { auto } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_expanded(user_present: bool, user_value: bool, auto: bool) -> bool { if user_present { user_value } else { auto } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_pin_changed(new_code: i64, old_code: i64) -> bool { new_code != old_code }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_sync_code(user_present: bool, auto: bool, tile_expanded: bool) -> i64 { if user_present { 0 } else if auto == tile_expanded { 1 } else if auto { 2 } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_handle_code(syncing: bool, same: bool) -> i64 { if syncing { 0 } else if same { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_subtitle_code(active: bool, count: i64, failures: i64) -> i64 { if active { if count == 1 { 0 } else { 1 } } else if failures > 0 { 2 } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_status_code(active: bool, failures: i64) -> i64 { if active { 0 } else if failures > 0 { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_leading_code(active: bool, failures: i64) -> i64 { if active { 0 } else if failures > 0 { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_preview_visible(expanded: bool, has_preview: bool) -> bool { !expanded && has_preview }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_row_color_code(failed: bool, terminal: bool) -> i64 { if failed { 0 } else if terminal { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_start_label_present(has_started: bool) -> bool { has_started }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_semantics_start_present(has_start_label: bool) -> bool { has_start_label }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_row_icon_code(terminal: bool, failed: bool) -> i64 { if !terminal { 0 } else if failed { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_detail_visible(has_detail: bool) -> bool { has_detail }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_detail_max_lines(expanded: bool) -> i64 { if expanded { -1 } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_detail_ellipsis(expanded: bool) -> bool { !expanded }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_inspected_visible(is_vision: bool, is_image_generate: bool) -> bool { is_vision || is_image_generate }
#[flutter_rust_bridge::frb(sync)]
pub fn gac_emoji_code(browser: bool, read: bool, write: bool, search: bool, execute: bool, think: bool) -> i64 {
    if browser { 0 } else if read { 1 } else if write { 2 } else if search { 3 } else if execute { 4 } else if think { 5 } else { 6 }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn gac_decisions() {
        assert!(gac_clock_pad(0)); assert!(gac_clock_pad(9)); assert!(!gac_clock_pad(10));
        assert_eq!(gac_time_label_code(false, true), 0); assert_eq!(gac_time_label_code(true, true), 1); assert_eq!(gac_time_label_code(true, false), 2);
        assert!(gac_has_running(1)); assert!(!gac_has_running(0));
        assert!(!gac_auto_expanded(true)); assert!(!gac_auto_expanded(false));
        assert_eq!(gac_preview_code(true, true), 1); assert_eq!(gac_preview_code(false, true), 2); assert_eq!(gac_preview_code(false, false), 0);
        assert!(gac_initial_expanded(true, true, false)); assert!(!gac_initial_expanded(true, false, true)); assert!(gac_initial_expanded(false, false, true));
        assert!(gac_expanded(true, true, false)); assert!(!gac_expanded(false, true, false));
        assert!(gac_pin_changed(1, 0)); assert!(!gac_pin_changed(-1, -1));
        assert_eq!(gac_sync_code(true, false, true), 0); assert_eq!(gac_sync_code(false, false, false), 1); assert_eq!(gac_sync_code(false, true, false), 2); assert_eq!(gac_sync_code(false, false, true), 3);
        assert_eq!(gac_handle_code(true, false), 0); assert_eq!(gac_handle_code(false, true), 1); assert_eq!(gac_handle_code(false, false), 2);
        assert_eq!(gac_subtitle_code(true, 1, 1), 0); assert_eq!(gac_subtitle_code(true, 2, 0), 1); assert_eq!(gac_subtitle_code(false, 2, 1), 2); assert_eq!(gac_subtitle_code(false, 2, 0), 3);
        assert_eq!(gac_status_code(true, 1), 0); assert_eq!(gac_status_code(false, 1), 1); assert_eq!(gac_status_code(false, 0), 2);
        assert_eq!(gac_leading_code(true, 1), 0); assert_eq!(gac_leading_code(false, 1), 1); assert_eq!(gac_leading_code(false, 0), 2);
        assert!(gac_preview_visible(false, true)); assert!(!gac_preview_visible(true, true)); assert!(!gac_preview_visible(false, false));
        assert_eq!(gac_row_color_code(true, true), 0); assert_eq!(gac_row_color_code(false, true), 1); assert_eq!(gac_row_color_code(false, false), 2);
        assert!(gac_start_label_present(true)); assert!(!gac_start_label_present(false));
        assert!(gac_semantics_start_present(true)); assert!(!gac_semantics_start_present(false));
        assert_eq!(gac_row_icon_code(false, true), 0); assert_eq!(gac_row_icon_code(true, true), 1); assert_eq!(gac_row_icon_code(true, false), 2);
        assert!(gac_detail_visible(true)); assert!(!gac_detail_visible(false));
        assert_eq!(gac_detail_max_lines(true), -1); assert_eq!(gac_detail_max_lines(false), 3);
        assert!(!gac_detail_ellipsis(true)); assert!(gac_detail_ellipsis(false));
        assert!(gac_inspected_visible(true, false)); assert!(gac_inspected_visible(false, true)); assert!(!gac_inspected_visible(false, false));
        assert_eq!(gac_emoji_code(true, true, false, false, false, false), 0);
        assert_eq!(gac_emoji_code(false, true, false, false, false, false), 1);
        assert_eq!(gac_emoji_code(false, false, true, false, false, false), 2);
        assert_eq!(gac_emoji_code(false, false, false, true, false, false), 3);
        assert_eq!(gac_emoji_code(false, false, false, false, true, false), 4);
        assert_eq!(gac_emoji_code(false, false, false, false, false, true), 5);
        assert_eq!(gac_emoji_code(false, false, false, false, false, false), 6);
    }
}
