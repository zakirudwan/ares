//! Pure decisions from `core/widgets/command_palette.dart`.
//! Only flags/codes/counts cross; id/label/icon/hint/keywords/query/l10n and
//! geometry stay Dart. Double comparisons are computed in Dart, bools cross.

#[flutter_rust_bridge::frb(sync)]
pub fn cpal_route_code(is_narrow: bool) -> i64 { if is_narrow { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_shell_code(is_narrow: bool) -> i64 { if is_narrow { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_narrow_body(is_narrow: bool) -> bool { is_narrow }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_filter_mode_code(query_empty: bool) -> i64 { if query_empty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_hint_included(hint_present: bool) -> bool { hint_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_clamped_index(selected: i64, count: i64) -> i64 { if count <= 0 { 0 } else { selected.clamp(0, count - 1) } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_select_current_allowed(count: i64) -> bool { count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_move_allowed(count: i64) -> bool { count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_moved_index(selected: i64, delta: i64, count: i64) -> i64 { (selected + delta).rem_euclid(count) }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_reveal_branch_code(mounted: bool, has_clients: bool, item_present: bool) -> i64 { if !mounted || !has_clients { 0 } else if item_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_reveal_fraction_code(count: i64) -> i64 { if count <= 1 { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_post_frame_align(mounted: bool, built_present: bool) -> bool { mounted && built_present }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_key_action_code(is_down: bool, is_repeat: bool, eq_arrow_down: bool, eq_arrow_up: bool, eq_enter: bool, eq_escape: bool) -> i64 { if !is_down && !is_repeat { 0 } else if eq_arrow_down { 1 } else if eq_arrow_up { 2 } else if eq_enter { 3 } else if eq_escape { 4 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_key_handled(action_code: i64) -> bool { (1..=4).contains(&action_code) }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_list_code(count: i64) -> i64 { if count <= 0 { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_item_selected(index: i64, selected: i64) -> bool { index == selected }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_item_key_code(selected: bool) -> i64 { if selected { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_item_color_code(selected: bool) -> i64 { if selected { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_hover_select(hovered: bool) -> bool { hovered }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_subtitle_code(hint_present: bool) -> i64 { if hint_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_trailing_code(selected: bool) -> i64 { if selected { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_close_shown(is_narrow: bool) -> bool { is_narrow }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_layout_code(is_narrow: bool, height_finite: bool, height_lt_120: bool) -> i64 { if is_narrow { 0 } else if height_finite && height_lt_120 { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpal_footer_shown(height_finite: bool, height_ge_240: bool) -> bool { !height_finite || height_ge_240 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cpal_decisions() {
        assert_eq!(cpal_route_code(true), 1); assert_eq!(cpal_route_code(false), 0);
        assert_eq!(cpal_shell_code(true), 1); assert_eq!(cpal_shell_code(false), 0);
        assert!(cpal_narrow_body(true)); assert!(!cpal_narrow_body(false));
        assert_eq!(cpal_filter_mode_code(true), 0); assert_eq!(cpal_filter_mode_code(false), 1);
        assert!(cpal_hint_included(true)); assert!(!cpal_hint_included(false));
        assert_eq!(cpal_clamped_index(5, 0), 0); assert_eq!(cpal_clamped_index(5, 3), 2);
        assert_eq!(cpal_clamped_index(1, 3), 1); assert_eq!(cpal_clamped_index(-2, 3), 0);
        assert!(cpal_select_current_allowed(1)); assert!(!cpal_select_current_allowed(0));
        assert!(cpal_move_allowed(2)); assert!(!cpal_move_allowed(0));
        assert_eq!(cpal_moved_index(0, -1, 3), 2); assert_eq!(cpal_moved_index(2, 1, 3), 0);
        assert_eq!(cpal_moved_index(1, 1, 3), 2); assert_eq!(cpal_moved_index(0, -1, 1), 0);
        assert_eq!(cpal_reveal_branch_code(false, true, true), 0);
        assert_eq!(cpal_reveal_branch_code(true, false, true), 0);
        assert_eq!(cpal_reveal_branch_code(true, true, true), 1);
        assert_eq!(cpal_reveal_branch_code(true, true, false), 2);
        assert_eq!(cpal_reveal_fraction_code(0), 0); assert_eq!(cpal_reveal_fraction_code(1), 0);
        assert_eq!(cpal_reveal_fraction_code(2), 1);
        assert!(cpal_post_frame_align(true, true)); assert!(!cpal_post_frame_align(true, false));
        assert!(!cpal_post_frame_align(false, true));
        assert_eq!(cpal_key_action_code(false, false, true, false, false, false), 0);
        assert_eq!(cpal_key_action_code(true, false, true, false, false, false), 1);
        assert_eq!(cpal_key_action_code(false, true, false, true, false, false), 2);
        assert_eq!(cpal_key_action_code(true, false, false, false, true, false), 3);
        assert_eq!(cpal_key_action_code(false, true, false, false, false, true), 4);
        assert_eq!(cpal_key_action_code(true, false, false, false, false, false), 0);
        assert!(cpal_key_handled(1)); assert!(cpal_key_handled(4)); assert!(!cpal_key_handled(0));
        assert_eq!(cpal_list_code(0), 0); assert_eq!(cpal_list_code(1), 1);
        assert!(cpal_item_selected(2, 2)); assert!(!cpal_item_selected(1, 2));
        assert_eq!(cpal_item_key_code(true), 0); assert_eq!(cpal_item_key_code(false), 1);
        assert_eq!(cpal_item_color_code(true), 0); assert_eq!(cpal_item_color_code(false), 1);
        assert!(cpal_hover_select(true)); assert!(!cpal_hover_select(false));
        assert_eq!(cpal_subtitle_code(true), 0); assert_eq!(cpal_subtitle_code(false), 1);
        assert_eq!(cpal_trailing_code(true), 0); assert_eq!(cpal_trailing_code(false), 1);
        assert!(cpal_close_shown(true)); assert!(!cpal_close_shown(false));
        assert_eq!(cpal_layout_code(true, true, true), 0);
        assert_eq!(cpal_layout_code(false, true, true), 1);
        assert_eq!(cpal_layout_code(false, true, false), 2);
        assert_eq!(cpal_layout_code(false, false, true), 2);
        assert!(cpal_footer_shown(false, false)); assert!(cpal_footer_shown(true, true));
        assert!(!cpal_footer_shown(true, false));
    }
}
