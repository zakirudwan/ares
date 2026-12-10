//! Pure decisions from `core/settings/settings_browser.dart`.
//! Only flags/codes/counts cross; path/id/title/query/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn setb_category_code(segment_index: i64) -> i64 {
    match segment_index {
        0..=3 => 6,
        4..=7 => 5,
        8..=10 => 7,
        11 => 1,
        12 => 4,
        13 => 3,
        14..=15 => 2,
        16..=17 => 0,
        18..=19 => 8,
        _ => -1,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn setb_init_open_target(target_present: bool) -> bool { target_present }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_update_code(category_neq: bool, target_neq: bool, target_present: bool) -> i64 {
    if category_neq || target_neq { if target_present { 2 } else { 1 } } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn setb_lookup_nested(control_null: bool, matches_not_empty: bool) -> bool { control_null && matches_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_assign_nested(nested_not_empty: bool) -> bool { nested_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_open_abort(mounted: bool, matches_empty: bool) -> bool { !mounted || matches_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_visit_needed(target_present: bool, control_present: bool) -> bool { target_present && control_present }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_visit_match(key_eq: bool) -> bool { key_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_ensure_visible(target_present: bool) -> bool { target_present }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_back_jump(has_clients: bool) -> bool { has_clients }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_item_match(contains: bool) -> bool { contains }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_target_match(contains: bool) -> bool { contains }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_can_pop(category_null: bool) -> bool { category_null }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_pop_back(did_pop: bool, category_present: bool) -> bool { !did_pop && category_present }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_leading_code(category_null: bool) -> i64 { if category_null { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_title_code(category_present: bool) -> i64 { if category_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_list_key_code(category_present: bool) -> i64 { if category_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_section_code(category_present: bool) -> i64 { if category_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_search_mode(query_trim_not_empty: bool) -> bool { query_trim_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_no_match_visible(results_empty: bool) -> bool { results_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_group_visible(any: bool) -> bool { any }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_summary_code(summary_present: bool) -> i64 { if summary_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn setb_subtitle_take(count: i64) -> i64 { if count < 3 { count } else { 3 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn settings_browser_decisions() {
        for i in 0..=3 { assert_eq!(setb_category_code(i), 6); }
        for i in 4..=7 { assert_eq!(setb_category_code(i), 5); }
        for i in 8..=10 { assert_eq!(setb_category_code(i), 7); }
        assert_eq!(setb_category_code(11), 1); assert_eq!(setb_category_code(12), 4);
        assert_eq!(setb_category_code(13), 3);
        assert_eq!(setb_category_code(14), 2); assert_eq!(setb_category_code(15), 2);
        assert_eq!(setb_category_code(16), 0); assert_eq!(setb_category_code(17), 0);
        assert_eq!(setb_category_code(18), 8); assert_eq!(setb_category_code(19), 8);
        assert_eq!(setb_category_code(-1), -1); assert_eq!(setb_category_code(20), -1);
        assert!(setb_init_open_target(true)); assert!(!setb_init_open_target(false));
        assert_eq!(setb_update_code(false, false, true), 0);
        assert_eq!(setb_update_code(true, false, false), 1);
        assert_eq!(setb_update_code(false, true, false), 1);
        assert_eq!(setb_update_code(true, false, true), 2);
        assert_eq!(setb_update_code(false, true, true), 2);
        assert!(setb_lookup_nested(true, true)); assert!(!setb_lookup_nested(false, true));
        assert!(!setb_lookup_nested(true, false));
        assert!(setb_assign_nested(true)); assert!(!setb_assign_nested(false));
        assert!(setb_open_abort(false, false)); assert!(setb_open_abort(true, true));
        assert!(!setb_open_abort(true, false));
        assert!(setb_visit_needed(true, true)); assert!(!setb_visit_needed(true, false));
        assert!(!setb_visit_needed(false, true));
        assert!(setb_visit_match(true)); assert!(!setb_visit_match(false));
        assert!(setb_ensure_visible(true)); assert!(!setb_ensure_visible(false));
        assert!(setb_back_jump(true)); assert!(!setb_back_jump(false));
        assert!(setb_item_match(true)); assert!(!setb_item_match(false));
        assert!(setb_target_match(true)); assert!(!setb_target_match(false));
        assert!(setb_can_pop(true)); assert!(!setb_can_pop(false));
        assert!(setb_pop_back(false, true)); assert!(!setb_pop_back(true, true));
        assert!(!setb_pop_back(false, false));
        assert_eq!(setb_leading_code(true), 0); assert_eq!(setb_leading_code(false), 1);
        assert_eq!(setb_title_code(true), 0); assert_eq!(setb_title_code(false), 1);
        assert_eq!(setb_list_key_code(true), 0); assert_eq!(setb_list_key_code(false), 1);
        assert_eq!(setb_section_code(true), 0); assert_eq!(setb_section_code(false), 1);
        assert!(setb_search_mode(true)); assert!(!setb_search_mode(false));
        assert!(setb_no_match_visible(true)); assert!(!setb_no_match_visible(false));
        assert!(setb_group_visible(true)); assert!(!setb_group_visible(false));
        assert_eq!(setb_summary_code(true), 0); assert_eq!(setb_summary_code(false), 1);
        assert_eq!(setb_subtitle_take(0), 0); assert_eq!(setb_subtitle_take(2), 2);
        assert_eq!(setb_subtitle_take(3), 3); assert_eq!(setb_subtitle_take(9), 3);
    }
}
