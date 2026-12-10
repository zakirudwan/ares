//! Pure decisions from `core/screens/fleet_screen.dart`. Only flags, codes
//! and counts cross; ids, labels, profiles, titles, text and callbacks stay
//! Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn flt_error_code(
    unsupported: bool,
    denied: bool,
    insecure: bool,
    stale_or_mismatch: bool,
) -> i64 {
    // 0 unsupported, 1 denied, 2 insecure, 3 stale/mismatch, 4 generic.
    if unsupported {
        0
    } else if denied {
        1
    } else if insecure {
        2
    } else if stale_or_mismatch {
        3
    } else {
        4
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_scope_notify(fleet_changed: bool) -> bool {
    fleet_changed
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_enroll_setstate(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_connect_enabled(has_dashboard_auth: bool) -> bool {
    has_dashboard_auth
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_attach_notice(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_refresh_enabled(loading: bool) -> bool {
    !loading
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_disconnect_visible(child_profile: bool) -> bool {
    !child_profile
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_primary_code(loading: bool, child_profile: bool) -> i64 {
    // 0 progress, 1 primary checkbox, 2 neither.
    if loading {
        0
    } else if !child_profile {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_reconnect_visible(child_profile: bool) -> bool {
    !child_profile
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_roster_code(loading: bool, has_failure: bool, has_target: bool) -> i64 {
    // 0 shrink, 1 failure, 2 target roster, 3 neither. Order preserved.
    if loading {
        0
    } else if has_failure {
        1
    } else if has_target {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_profile_header_code(child_profile: bool) -> i64 {
    // 0 chips, 1 plain profile text.
    if child_profile {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_chip_enabled(is_current: bool) -> bool {
    !is_current
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_session_open_code(has_gateway_profile: bool) -> i64 {
    // 0 attach named profile first, 1 open session.
    if has_gateway_profile {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_open_nav(mounted: bool, current: bool) -> bool {
    mounted && current
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_sessions_empty_visible(sessions_empty: bool) -> bool {
    sessions_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_more_visible(has_more: bool) -> bool {
    has_more
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_attached_visible(child_profile: bool) -> bool {
    !child_profile
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_send_refused(sending: bool, text_empty: bool) -> bool {
    sending || text_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_send_clear(mounted: bool, text_same: bool) -> bool {
    mounted && text_same
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_send_notice(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_send_settle(mounted: bool) -> bool {
    mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_chat_current(current: bool) -> bool {
    current
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_item_visible(is_user: bool, is_assistant: bool) -> bool {
    is_user || is_assistant
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_item_role_code(is_user: bool) -> i64 {
    // 0 assistant, 1 user.
    if is_user {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_history_error_visible(has_history_error: bool, has_error: bool) -> bool {
    has_history_error || has_error
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_running_visible(running: bool) -> bool {
    running
}
#[flutter_rust_bridge::frb(sync)]
pub fn flt_send_enabled(has_target: bool, has_runtime: bool, running: bool, sending: bool) -> bool {
    has_target && has_runtime && !running && !sending
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fleet_screen_decisions() {
        assert_eq!(flt_error_code(true, true, true, true), 0);
        assert_eq!(flt_error_code(false, false, false, true), 3);
        assert_eq!(flt_error_code(false, false, false, false), 4);
        assert!(flt_scope_notify(true) && !flt_scope_notify(false));
        assert!(flt_enroll_setstate(true));
        assert!(!flt_connect_enabled(false));
        assert!(flt_attach_notice(true));
        assert!(flt_refresh_enabled(false) && !flt_refresh_enabled(true));
        assert!(flt_disconnect_visible(false));
        assert_eq!(flt_primary_code(true, false), 0);
        assert_eq!(flt_primary_code(false, false), 1);
        assert_eq!(flt_primary_code(false, true), 2);
        assert!(flt_reconnect_visible(false));
        assert_eq!(flt_roster_code(true, true, true), 0);
        assert_eq!(flt_roster_code(false, true, true), 1);
        assert_eq!(flt_roster_code(false, false, true), 2);
        assert_eq!(flt_roster_code(false, false, false), 3);
        assert_eq!(flt_profile_header_code(true), 1);
        assert_eq!(flt_profile_header_code(false), 0);
        assert!(flt_chip_enabled(false) && !flt_chip_enabled(true));
        assert_eq!(flt_session_open_code(false), 0);
        assert_eq!(flt_session_open_code(true), 1);
        assert!(flt_open_nav(true, true) && !flt_open_nav(true, false));
        assert!(flt_sessions_empty_visible(true));
        assert!(flt_more_visible(true));
        assert!(flt_attached_visible(false));
        assert!(flt_send_refused(true, false));
        assert!(flt_send_refused(false, true));
        assert!(!flt_send_refused(false, false));
        assert!(flt_send_clear(true, true) && !flt_send_clear(true, false));
        assert!(flt_send_notice(true));
        assert!(flt_send_settle(true));
        assert!(flt_chat_current(true));
        assert!(flt_item_visible(true, false));
        assert!(flt_item_visible(false, true));
        assert!(!flt_item_visible(false, false));
        assert_eq!(flt_item_role_code(true), 1);
        assert_eq!(flt_item_role_code(false), 0);
        assert!(flt_history_error_visible(false, true));
        assert!(flt_running_visible(true));
        assert!(flt_send_enabled(true, true, false, false));
        assert!(!flt_send_enabled(true, true, true, false));
        assert!(!flt_send_enabled(false, true, false, false));
    }
}
