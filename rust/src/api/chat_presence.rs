//! Pure decisions from `core/widgets/chat_presence.dart`.
//! Only flags/codes/counts cross; session/cue/socket/callback/payload stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn cprs_on_screen_code(mounted: bool, ticking: bool, route_current: bool, pane_visible: bool) -> i64 {
    if mounted && ticking && route_current && pane_visible { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_route_current_code(is_current_is_false: bool) -> i64 { if is_current_is_false { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_visibility_changed_code(ticking_changed: bool, route_changed: bool, pane_changed: bool) -> i64 {
    if ticking_changed || route_changed || pane_changed { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_note_input_route(on: bool, on_screen: bool, foreground: bool) -> i64 {
    if on && on_screen && foreground { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_composer_focus_route(focused: bool) -> i64 { if focused { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_on_foreground_code(on: bool, foreground: bool) -> i64 { if on && foreground { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_holds_pane_code(has_input: bool, age_us: i64, active_us: i64, on_screen: bool, cue_matches: bool) -> i64 {
    if has_input && age_us < active_us && on_screen && cue_matches { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_attach_code(pane_count_before: i64) -> i64 { if pane_count_before == 0 { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_detach_code(pane_count_after: i64) -> i64 { if pane_count_after == 0 { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_key_route(is_key_down: bool, has_focus: bool) -> i64 { if is_key_down && has_focus { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_policy_mask(on: bool, pane_count: i64) -> i64 {
    let mut mask = 0;
    if on && pane_count > 0 { mask |= 1; }
    if !on { mask |= 2; }
    mask
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_schedule_route(already_scheduled: bool) -> i64 { if already_scheduled { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_lifecycle_clear_code(paused: bool, hidden: bool, detached: bool) -> i64 {
    if paused || hidden || detached { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_told_prune_code(accepts_window_activity: bool) -> i64 { if accepts_window_activity { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_view_pane_route(has_input: bool, on_screen: bool, has_target: bool, accepts: bool) -> i64 {
    if has_input && on_screen && has_target && accepts { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_best_view_code(has_best: bool, input_us: i64, best_us: i64) -> i64 {
    if !has_best || input_us > best_us { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_withdraw_missing_code(in_views: bool, has_told_session: bool) -> i64 {
    if !in_views && has_told_session { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_can_alert_code(kind_enabled: bool, permission_granted: bool) -> i64 {
    if kind_enabled && permission_granted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cprs_evaluate_view_code(
    age_us: i64, active_us: i64, no_last: bool, session_changed: bool,
    can_alert_changed: bool, heard_null: bool, heard_age_us: i64,
    last_age_us: i64, refresh_us: i64, has_last_session: bool,
    last_can_alert: bool, can_alert: bool,
) -> i64 {
    if age_us < active_us {
        if no_last || session_changed || can_alert_changed || heard_null
            || heard_age_us >= active_us || last_age_us >= refresh_us { 1 } else { 0 }
    } else if has_last_session && (session_changed || (last_can_alert && !can_alert)) { 2 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_idle_seconds(age_us: i64) -> i64 { age_us / 1_000_000 }
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_withdraw_idle_seconds(has_input: bool, age_us: i64, active_seconds: i64) -> i64 {
    if has_input { age_us / 1_000_000 } else { active_seconds }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cprs_send_error_forget_code(is_identical_statement: bool) -> i64 {
    if is_identical_statement { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    const ACTIVE: i64 = 60_000_000;
    const REFRESH: i64 = 45_000_000;
    #[test]
    fn chat_presence_match_dart() {
        assert_eq!(cprs_on_screen_code(true, true, true, true), 1);
        assert_eq!(cprs_on_screen_code(true, true, true, false), 0);
        assert_eq!(cprs_route_current_code(false), 1);
        assert_eq!(cprs_route_current_code(true), 0);
        assert_eq!(cprs_visibility_changed_code(false, false, true), 1);
        assert_eq!(cprs_visibility_changed_code(false, false, false), 0);
        assert_eq!(cprs_note_input_route(true, true, true), 1);
        assert_eq!(cprs_note_input_route(true, false, true), 0);
        assert_eq!(cprs_composer_focus_route(true), 1);
        assert_eq!(cprs_composer_focus_route(false), 0);
        assert_eq!(cprs_on_foreground_code(true, true), 1);
        assert_eq!(cprs_on_foreground_code(true, false), 0);
        assert_eq!(cprs_holds_pane_code(true, ACTIVE - 1, ACTIVE, true, true), 1);
        assert_eq!(cprs_holds_pane_code(true, ACTIVE, ACTIVE, true, true), 0);
        assert_eq!(cprs_holds_pane_code(false, 0, ACTIVE, true, true), 0);
        assert_eq!(cprs_attach_code(0), 1);
        assert_eq!(cprs_attach_code(2), 0);
        assert_eq!(cprs_detach_code(0), 1);
        assert_eq!(cprs_detach_code(1), 0);
        assert_eq!(cprs_key_route(true, true), 1);
        assert_eq!(cprs_key_route(false, true), 0);
        assert_eq!(cprs_policy_mask(true, 1), 1);
        assert_eq!(cprs_policy_mask(true, 0), 0);
        assert_eq!(cprs_policy_mask(false, 3), 2);
        assert_eq!(cprs_schedule_route(true), 1);
        assert_eq!(cprs_schedule_route(false), 0);
        assert_eq!(cprs_lifecycle_clear_code(false, true, false), 1);
        assert_eq!(cprs_lifecycle_clear_code(false, false, false), 0);
        assert_eq!(cprs_told_prune_code(true), 0);
        assert_eq!(cprs_told_prune_code(false), 1);
        assert_eq!(cprs_view_pane_route(true, true, true, true), 1);
        assert_eq!(cprs_view_pane_route(true, true, false, true), 0);
        assert_eq!(cprs_best_view_code(false, 0, 0), 1);
        assert_eq!(cprs_best_view_code(true, 5, 5), 0);
        assert_eq!(cprs_best_view_code(true, 6, 5), 1);
        assert_eq!(cprs_withdraw_missing_code(false, true), 1);
        assert_eq!(cprs_withdraw_missing_code(true, true), 0);
        assert_eq!(cprs_can_alert_code(true, true), 1);
        assert_eq!(cprs_can_alert_code(true, false), 0);
        // fresh + no last -> claim; fresh unchanged -> silent
        assert_eq!(cprs_evaluate_view_code(0, ACTIVE, true, false, false, true, 0, 0, REFRESH, false, false, false), 1);
        assert_eq!(cprs_evaluate_view_code(0, ACTIVE, false, false, false, false, 0, REFRESH - 1, REFRESH, true, false, false), 0);
        assert_eq!(cprs_evaluate_view_code(0, ACTIVE, false, false, false, false, ACTIVE, 0, REFRESH, true, false, false), 1);
        assert_eq!(cprs_evaluate_view_code(0, ACTIVE, false, false, false, false, 0, REFRESH, REFRESH, true, false, false), 1);
        // exactly active = stale; session changed -> withdraw
        assert_eq!(cprs_evaluate_view_code(ACTIVE, ACTIVE, false, true, false, false, 0, 0, REFRESH, true, false, false), 2);
        // stale canAlert false->true: silent; true->false: withdraw
        assert_eq!(cprs_evaluate_view_code(ACTIVE, ACTIVE, false, false, true, false, 0, 0, REFRESH, true, false, true), 0);
        assert_eq!(cprs_evaluate_view_code(ACTIVE, ACTIVE, false, false, true, false, 0, 0, REFRESH, true, true, false), 2);
        assert_eq!(cprs_idle_seconds(59_999_999), 59);
        assert_eq!(cprs_idle_seconds(-1_500_000), -1);
        assert_eq!(cprs_withdraw_idle_seconds(false, 0, 60), 60);
        assert_eq!(cprs_withdraw_idle_seconds(true, 61_000_000, 60), 61);
        assert_eq!(cprs_send_error_forget_code(true), 1);
        assert_eq!(cprs_send_error_forget_code(false), 0);
    }
}
