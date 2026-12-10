//! Pure decisions from `core/screens/fleet_webapp_screen.dart`.
//! Only flags/codes/counts cross; id/label/address/profile/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn fwa_changed_code(is_current: bool, mounted: bool) -> i64 { if is_current { 0 } else if !mounted { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_run_start_code(busy: bool, fresh: bool) -> i64 { if busy { 0 } else if fresh { 2 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_needs_bind(has_target: bool) -> bool { !has_target }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_run_error_code(mounted: bool, target_current: bool) -> i64 { if !mounted { 0 } else if target_current { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_run_finish_code(mounted: bool) -> i64 { if mounted { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_confirm_code(yes_is_true: bool, mounted: bool) -> i64 { if !yes_is_true { 0 } else if !mounted { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_enroll_code(org_equal: bool, agent_contained: bool, context_mounted: bool) -> i64 { if !(org_equal && agent_contained) { 0 } else if !context_mounted { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_profile_code(has_profile: bool) -> i64 { if has_profile { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_action_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_cloud_visible(has: bool) -> bool { has }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_org_visible(has: bool) -> bool { has }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_registry_visible(has: bool) -> bool { has }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_direction_visible(has: bool) -> bool { has }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_message_visible(has: bool) -> bool { has }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_agent_address_code(has_address: bool) -> i64 { if has_address { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_agent_tap_enabled(busy: bool, has_address: bool) -> bool { has_address && !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_cloud_empty(agents_count: i64, choices_count: i64) -> bool { agents_count == 0 && choices_count == 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_entry_badge_code(is_last_used: bool, is_primary: bool) -> i64 { (if is_last_used { 1 } else { 0 }) + (if is_primary { 2 } else { 0 }) }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_entry_star(is_primary: bool) -> bool { is_primary }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_primary_enabled(busy: bool, is_primary: bool) -> bool { !busy && !is_primary }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_direction_label_code(is_auto: bool) -> i64 { if is_auto { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_direction_selected(value_index: i64, chip_index: i64) -> bool { value_index == chip_index }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_direction_chip_enabled(busy: bool, is_selected: bool) -> bool { !busy && !is_selected }
#[flutter_rust_bridge::frb(sync)]
pub fn fwa_busy_indicator_visible(busy: bool) -> bool { busy }
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn fwa_decisions() {
        assert_eq!(fwa_changed_code(true, false), 0); assert_eq!(fwa_changed_code(false, false), 1); assert_eq!(fwa_changed_code(false, true), 2);
        assert_eq!(fwa_run_start_code(true, true), 0); assert_eq!(fwa_run_start_code(false, false), 1); assert_eq!(fwa_run_start_code(false, true), 2);
        assert!(fwa_needs_bind(false)); assert!(!fwa_needs_bind(true));
        assert_eq!(fwa_run_error_code(false, true), 0); assert_eq!(fwa_run_error_code(true, true), 1); assert_eq!(fwa_run_error_code(true, false), 2);
        assert_eq!(fwa_run_finish_code(true), 1); assert_eq!(fwa_run_finish_code(false), 0);
        assert_eq!(fwa_confirm_code(false, true), 0); assert_eq!(fwa_confirm_code(true, false), 1); assert_eq!(fwa_confirm_code(true, true), 2);
        assert_eq!(fwa_enroll_code(false, true, true), 0); assert_eq!(fwa_enroll_code(true, false, true), 0); assert_eq!(fwa_enroll_code(true, true, false), 1); assert_eq!(fwa_enroll_code(true, true, true), 2);
        assert_eq!(fwa_profile_code(true), 1); assert_eq!(fwa_profile_code(false), 0);
        assert!(fwa_action_enabled(false)); assert!(!fwa_action_enabled(true));
        assert!(fwa_cloud_visible(true)); assert!(!fwa_cloud_visible(false));
        assert!(fwa_org_visible(true)); assert!(!fwa_org_visible(false));
        assert!(fwa_registry_visible(true)); assert!(!fwa_registry_visible(false));
        assert!(fwa_direction_visible(true)); assert!(!fwa_direction_visible(false));
        assert!(fwa_message_visible(true)); assert!(!fwa_message_visible(false));
        assert_eq!(fwa_agent_address_code(true), 1); assert_eq!(fwa_agent_address_code(false), 0);
        assert!(fwa_agent_tap_enabled(false, true)); assert!(!fwa_agent_tap_enabled(true, true)); assert!(!fwa_agent_tap_enabled(false, false));
        assert!(fwa_cloud_empty(0, 0)); assert!(!fwa_cloud_empty(1, 0)); assert!(!fwa_cloud_empty(0, 1));
        assert_eq!(fwa_entry_badge_code(false, false), 0); assert_eq!(fwa_entry_badge_code(true, false), 1); assert_eq!(fwa_entry_badge_code(false, true), 2); assert_eq!(fwa_entry_badge_code(true, true), 3);
        assert!(fwa_entry_star(true)); assert!(!fwa_entry_star(false));
        assert!(fwa_primary_enabled(false, false)); assert!(!fwa_primary_enabled(true, false)); assert!(!fwa_primary_enabled(false, true));
        assert_eq!(fwa_direction_label_code(true), 1); assert_eq!(fwa_direction_label_code(false), 0);
        assert!(fwa_direction_selected(1, 1)); assert!(!fwa_direction_selected(0, 2));
        assert!(fwa_direction_chip_enabled(false, false)); assert!(!fwa_direction_chip_enabled(true, false)); assert!(!fwa_direction_chip_enabled(false, true));
        assert!(fwa_busy_indicator_visible(true)); assert!(!fwa_busy_indicator_visible(false));
    }
}
