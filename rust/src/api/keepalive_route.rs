//! Keepalive and hands-free route decisions.
//!
//! Dart keeps the platform channel, lifecycle objects, route
//! identity checks and the original logic as fallback. Only the
//! decision codes move.

/// AppLifecycleState index to action: 0 foreground (stop),
/// 1 backgrounded (follow work), -1 decline unknown index.
/// detached=0, resumed=1, inactive=2, hidden=3, paused=4
/// (dart:ui declaration order; verified against the live enum).
#[flutter_rust_bridge::frb(sync)]
pub fn keepalive_lifecycle_code(state_index: i32) -> i32 {
    match state_index {
        0 | 1 => 0,
        2 | 3 | 4 => 1,
        _ => -1,
    }
}

/// Follow-work decision: 1 start, 0 stop, -1 do nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn keepalive_follow_code(
    enabled: bool,
    has_active_turn: bool,
    active: bool,
    starting: bool,
    desired_active: bool,
) -> i32 {
    if enabled && has_active_turn {
        1
    } else if active || starting || desired_active {
        0
    } else {
        -1
    }
}

/// Policy-change decision: 0 stop, 1 follow work, -1 nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn keepalive_policy_code(enabled_before: bool, enabled_after: bool, backgrounded: bool) -> i32 {
    if enabled_before == enabled_after {
        -1
    } else if !enabled_after {
        0
    } else if backgrounded {
        1
    } else {
        -1
    }
}

/// Route-change slot: event 0 push, 1 pop, 2 remove, 3 replace.
/// Returns 0 for the incoming route (push route / replace new
/// route), 1 for the previous route (pop / remove previous),
/// -1 for no change. Dart supplies the identity match fact.
#[flutter_rust_bridge::frb(sync)]
pub fn route_change_code(event: i32, matches_top: bool) -> i32 {
    match event {
        0 => 0,
        1 => 1,
        2 => {
            if matches_top {
                1
            } else {
                -1
            }
        }
        3 => {
            if matches_top {
                0
            } else {
                -1
            }
        }
        _ => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decisions() {
        assert_eq!(keepalive_lifecycle_code(0), 0);
        assert_eq!(keepalive_lifecycle_code(1), 0);
        assert_eq!(keepalive_lifecycle_code(2), 1);
        assert_eq!(keepalive_lifecycle_code(3), 1);
        assert_eq!(keepalive_lifecycle_code(4), 1);
        assert_eq!(keepalive_lifecycle_code(9), -1);
        assert_eq!(keepalive_follow_code(true, true, false, false, false), 1);
        assert_eq!(keepalive_follow_code(true, false, true, false, false), 0);
        assert_eq!(keepalive_follow_code(false, true, false, true, false), 0);
        assert_eq!(keepalive_follow_code(true, false, false, false, false), -1);
        assert_eq!(keepalive_policy_code(true, true, true), -1);
        assert_eq!(keepalive_policy_code(true, false, false), 0);
        assert_eq!(keepalive_policy_code(false, true, true), 1);
        assert_eq!(keepalive_policy_code(false, true, false), -1);
        assert_eq!(route_change_code(0, false), 0);
        assert_eq!(route_change_code(1, false), 1);
        assert_eq!(route_change_code(2, true), 1);
        assert_eq!(route_change_code(2, false), -1);
        assert_eq!(route_change_code(3, true), 0);
        assert_eq!(route_change_code(3, false), -1);
        assert_eq!(power_event_code("lock".into()), 2);
        assert_eq!(power_event_code("bogus".into()), -1);
        assert_eq!(paints_navigation_code(0, 24.0, 0.0, 0.0), 1);
        assert_eq!(paints_navigation_code(0, 24.0, 1.0, 0.0), 0);
        assert_eq!(paints_navigation_code(2, 24.0, 0.0, 0.0), 0);
        assert_eq!(paints_navigation_code(0, f64::NAN, 0.0, 0.0), 0);
    }
}

/// PowerEvent wire name to enum index, -1 unknown or decline
/// non-ASCII so Dart keeps exact string equality.
#[flutter_rust_bridge::frb(sync)]
pub fn power_event_code(name: String) -> i32 {
    if !name.is_ascii() {
        return -1;
    }
    match name.as_str() {
        "suspend" => 0,
        "resume" => 1,
        "lock" => 2,
        "unlock" => 3,
        _ => -1,
    }
}

/// Whether the app paints the navigation surface itself:
/// Android (TargetPlatform index 0), bottom view padding, and
/// no side system-gesture insets. NaN compares false, as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn paints_navigation_code(
    platform_index: i32,
    view_padding_bottom: f64,
    gesture_inset_left: f64,
    gesture_inset_right: f64,
) -> i32 {
    i32::from(
        platform_index == 0
            && view_padding_bottom > 0.0
            && gesture_inset_left == 0.0
            && gesture_inset_right == 0.0,
    )
}
