//! Pure decisions from `core/screens/memory_screen.dart`.
//! Only flags/codes/counts cross; connection/facts/content/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mscr_rebind(connection_neq: bool, client_neq: bool) -> bool { connection_neq || client_neq }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_load_blocked(in_flight_present: bool) -> bool { in_flight_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_clear_load_flight(identical: bool) -> bool { identical }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_owns(mounted: bool, generation_current: bool) -> bool { mounted && generation_current }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_unavailable(is_format: bool, is_dashboard: bool, status_code: i64) -> bool {
    is_format || (is_dashboard && matches!(status_code, 404 | 405 | 501))
}
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_title_code(gateway_profile_present: bool) -> i64 { if gateway_profile_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_refresh_enabled(loading: bool) -> bool { !loading }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_body_code(loading: bool, has_error: bool) -> i64 {
    if loading { 0 } else if has_error { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_error_text_code(unavailable: bool) -> i64 { if unavailable { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_source_matches(equal: bool) -> bool { equal }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_item_count(facts_len: i64) -> i64 { facts_len + 2 }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_item_kind(index: i64, facts_len: i64) -> i64 {
    if index == 0 { 0 } else if index == facts_len + 1 { 2 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_footer_shrink(facts_not_empty: bool) -> bool { facts_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_fact_index(index: i64) -> i64 { index - 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_card_load_blocked(loading: bool) -> bool { loading }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_card_continue_after_load(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_card_continue_after_error(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_content_code(full_present: bool) -> i64 { if full_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_truncated_visible(may_be_truncated: bool, full_present: bool) -> bool {
    may_be_truncated && !full_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_stable_hint_visible(has_stable_identity: bool) -> bool { !has_stable_identity }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_detail_controls_visible(has_stable_identity: bool) -> bool { has_stable_identity }
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_failed_visible(has_stable_identity: bool, failed: bool) -> bool {
    has_stable_identity && failed
}
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_detail_loading_visible(has_stable_identity: bool, loading: bool) -> bool {
    has_stable_identity && loading
}
#[flutter_rust_bridge::frb(sync)]
pub fn mscr_read_button_visible(has_stable_identity: bool, loading: bool) -> bool {
    has_stable_identity && !loading
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn memory_screen_decisions() {
        assert!(!mscr_rebind(false, false));
        assert!(mscr_rebind(true, false)); assert!(mscr_rebind(false, true));
        assert!(mscr_load_blocked(true)); assert!(!mscr_load_blocked(false));
        assert!(mscr_clear_load_flight(true)); assert!(!mscr_clear_load_flight(false));
        assert!(mscr_owns(true, true)); assert!(!mscr_owns(false, true));
        assert!(!mscr_owns(true, false)); assert!(!mscr_owns(false, false));
        assert!(mscr_unavailable(true, false, -1));
        for code in [404, 405, 501] { assert!(mscr_unavailable(false, true, code)); }
        assert!(!mscr_unavailable(false, true, 500));
        assert!(!mscr_unavailable(false, false, 404));
        assert_eq!(mscr_title_code(true), 0); assert_eq!(mscr_title_code(false), 1);
        assert!(mscr_refresh_enabled(false)); assert!(!mscr_refresh_enabled(true));
        assert_eq!(mscr_body_code(true, true), 0);
        assert_eq!(mscr_body_code(false, true), 1);
        assert_eq!(mscr_body_code(false, false), 2);
        assert_eq!(mscr_error_text_code(true), 0);
        assert_eq!(mscr_error_text_code(false), 1);
        assert!(mscr_source_matches(true)); assert!(!mscr_source_matches(false));
        assert_eq!(mscr_item_count(0), 2); assert_eq!(mscr_item_count(3), 5);
        assert_eq!(mscr_item_kind(0, 0), 0); assert_eq!(mscr_item_kind(1, 0), 2);
        assert_eq!(mscr_item_kind(1, 3), 1); assert_eq!(mscr_item_kind(4, 3), 2);
        assert!(mscr_footer_shrink(true)); assert!(!mscr_footer_shrink(false));
        assert_eq!(mscr_fact_index(1), 0); assert_eq!(mscr_fact_index(4), 3);
        assert!(mscr_card_load_blocked(true)); assert!(!mscr_card_load_blocked(false));
        assert!(mscr_card_continue_after_load(true));
        assert!(!mscr_card_continue_after_load(false));
        assert!(mscr_card_continue_after_error(true));
        assert!(!mscr_card_continue_after_error(false));
        assert_eq!(mscr_content_code(true), 0); assert_eq!(mscr_content_code(false), 1);
        assert!(mscr_truncated_visible(true, false));
        assert!(!mscr_truncated_visible(true, true));
        assert!(!mscr_truncated_visible(false, false));
        assert!(mscr_stable_hint_visible(false)); assert!(!mscr_stable_hint_visible(true));
        assert!(mscr_detail_controls_visible(true));
        assert!(!mscr_detail_controls_visible(false));
        assert!(mscr_failed_visible(true, true));
        assert!(!mscr_failed_visible(false, true));
        assert!(!mscr_failed_visible(true, false));
        assert!(mscr_detail_loading_visible(true, true));
        assert!(!mscr_detail_loading_visible(false, true));
        assert!(mscr_read_button_visible(true, false));
        assert!(!mscr_read_button_visible(true, true));
        assert!(!mscr_read_button_visible(false, false));
    }
}
