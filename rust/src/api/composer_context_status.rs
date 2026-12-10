//! Pure decisions from `core/widgets/composer_context_status.dart`. Only
//! flags, codes and the usage percent cross; ids, labels, l10n, timestamps,
//! colours, icons and geometry stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ccst_context_reported(breakdown_present: bool, breakdown_usable: bool, summary_nonempty: bool, percent_present: bool) -> bool { (breakdown_present && breakdown_usable) || summary_nonempty || percent_present }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_cache_reported(label_nonempty: bool) -> bool { label_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_tps_reported(label_nonempty: bool) -> bool { label_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_running_reported(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_session_item_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_not_reported_shown(reported: bool) -> bool { !reported }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_check_shown(visible: bool) -> bool { visible }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_checkbox_value(visible: bool) -> bool { visible }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_toggle_value(visible: bool) -> bool { !visible }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_reset_selected(is_reset: bool) -> bool { is_reset }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_now_from_widget(now_present: bool) -> bool { now_present }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_expanded_reset(old_visible: bool, new_visible: bool) -> bool { old_visible != new_visible }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_timer_live(now_null: bool, running_visible: bool, running_present: bool, session_visible: bool, session_present: bool) -> bool { now_null && ((running_visible && running_present) || (session_visible && session_present)) }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_timer_cancel(live: bool) -> bool { !live }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_tick_apply(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_warning(percent_present: bool, percent: i64) -> bool { percent_present && percent >= 65 }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_meter_color_code(percent_present: bool, percent: i64) -> i64 { if !percent_present { 0 } else if percent >= 90 { 1 } else if percent >= 65 { 2 } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_percent_text_code(percent_present: bool, estimated: bool) -> i64 { if !percent_present { 0 } else if estimated { 2 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_percent_color_code(percent_present: bool) -> i64 { if percent_present { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_cache_chip_shown(visible: bool, label_nonempty: bool) -> bool { visible && label_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_tps_chip_shown(visible: bool, label_nonempty: bool) -> bool { visible && label_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_running_chip_shown(visible: bool, present: bool) -> bool { visible && present }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_session_chip_shown(visible: bool, present: bool) -> bool { visible && present }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_expanded(expanded_present: bool, expanded_value: bool, context_visible: bool, compact: bool) -> bool { if expanded_present { expanded_value } else { context_visible && !compact } }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_toggle_expanded(expanded: bool) -> bool { !expanded }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_chevron_code(expanded: bool) -> i64 { if expanded { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_wrap_shown(chips_empty: bool, show_menu: bool) -> bool { !chips_empty || show_menu }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_menu_shown(show_menu: bool) -> bool { show_menu }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_breakdown_section_shown(expanded: bool) -> bool { expanded }
#[flutter_rust_bridge::frb(sync)]
pub fn ccst_breakdown_code(loading: bool, breakdown_present: bool, usable: bool, categories_empty: bool) -> i64 { if loading && (!breakdown_present || !usable) { 0 } else if !breakdown_present || !usable || categories_empty { 1 } else { 2 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn composer_context_status_decisions() {
        assert!(ccst_context_reported(true, true, false, false));
        assert!(ccst_context_reported(false, false, true, false));
        assert!(ccst_context_reported(true, false, false, true));
        assert!(!ccst_context_reported(true, false, false, false));
        assert!(ccst_cache_reported(true));
        assert!(!ccst_tps_reported(false));
        assert!(ccst_running_reported(true));
        assert!(!ccst_session_item_shown(false));
        assert!(ccst_not_reported_shown(false));
        assert!(!ccst_not_reported_shown(true));
        assert!(ccst_check_shown(true));
        assert!(!ccst_checkbox_value(false));
        assert!(ccst_toggle_value(false));
        assert!(!ccst_toggle_value(true));
        assert!(ccst_reset_selected(true));
        assert!(ccst_now_from_widget(true));
        assert!(ccst_expanded_reset(true, false));
        assert!(!ccst_expanded_reset(true, true));
        assert!(ccst_timer_live(true, true, true, false, false));
        assert!(ccst_timer_live(true, false, false, true, true));
        assert!(!ccst_timer_live(false, true, true, true, true));
        assert!(!ccst_timer_live(true, true, false, true, false));
        assert!(ccst_timer_cancel(false));
        assert!(!ccst_timer_cancel(true));
        assert!(ccst_tick_apply(true));
        assert!(!ccst_warning(false, 100));
        assert!(!ccst_warning(true, 64));
        assert!(ccst_warning(true, 65));
        assert_eq!(ccst_meter_color_code(false, 100), 0);
        assert_eq!(ccst_meter_color_code(true, 90), 1);
        assert_eq!(ccst_meter_color_code(true, 89), 2);
        assert_eq!(ccst_meter_color_code(true, 65), 2);
        assert_eq!(ccst_meter_color_code(true, 64), 3);
        assert_eq!(ccst_percent_text_code(false, true), 0);
        assert_eq!(ccst_percent_text_code(true, false), 1);
        assert_eq!(ccst_percent_text_code(true, true), 2);
        assert_eq!(ccst_percent_color_code(false), 0);
        assert_eq!(ccst_percent_color_code(true), 1);
        assert!(ccst_cache_chip_shown(true, true));
        assert!(!ccst_tps_chip_shown(true, false));
        assert!(!ccst_running_chip_shown(false, true));
        assert!(ccst_session_chip_shown(true, true));
        assert!(ccst_expanded(true, true, false, true));
        assert!(!ccst_expanded(true, false, true, false));
        assert!(ccst_expanded(false, false, true, false));
        assert!(!ccst_expanded(false, true, true, true));
        assert!(!ccst_toggle_expanded(true));
        assert_eq!(ccst_chevron_code(true), 0);
        assert_eq!(ccst_chevron_code(false), 1);
        assert!(ccst_wrap_shown(false, false));
        assert!(ccst_wrap_shown(true, true));
        assert!(!ccst_wrap_shown(true, false));
        assert!(ccst_menu_shown(true));
        assert!(ccst_breakdown_section_shown(true));
        assert_eq!(ccst_breakdown_code(true, false, false, true), 0);
        assert_eq!(ccst_breakdown_code(true, true, false, false), 0);
        assert_eq!(ccst_breakdown_code(true, true, true, true), 1);
        assert_eq!(ccst_breakdown_code(true, true, true, false), 2);
        assert_eq!(ccst_breakdown_code(false, false, false, true), 1);
        assert_eq!(ccst_breakdown_code(false, true, true, false), 2);
    }
}
