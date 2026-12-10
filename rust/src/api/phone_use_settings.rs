//! Pure decisions from `phone_use_settings.dart`.
//! Only flags and counts cross; category and disclosure keys, localized
//! text, audit contents, permissions and settings sets stay in Dart.
//! Rust never widens permission: it only picks the branch Dart computed.

/// Category code: 1 screen read, 2 screen control, 3 apps, 4 calendar,
/// 5 contacts, 6 messaging, 7 alarms, 8 location, 9 notifications,
/// 10 clipboard, 0 unknown (Dart shows the raw key).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn pus_category_code(
    screen_read: bool,
    screen_control: bool,
    apps: bool,
    calendar: bool,
    contacts: bool,
    messaging: bool,
    alarms: bool,
    location: bool,
    notifications: bool,
    clipboard: bool,
) -> i64 {
    if screen_read {
        1
    } else if screen_control {
        2
    } else if apps {
        3
    } else if calendar {
        4
    } else if contacts {
        5
    } else if messaging {
        6
    } else if alarms {
        7
    } else if location {
        8
    } else if notifications {
        9
    } else if clipboard {
        10
    } else {
        0
    }
}
/// iOS description variant only for apps and location.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_category_ios_desc(is_ios: bool, is_apps: bool, is_location: bool) -> bool {
    is_ios && (is_apps || is_location)
}
/// Disclosure code: 1 accessibility, 2 notifications, 3 calendar,
/// 4 contacts, 5 location, 0 no copy (dialog skipped in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn pus_disclosure_code(
    accessibility: bool,
    notifications: bool,
    calendar: bool,
    contacts: bool,
    location: bool,
) -> i64 {
    if accessibility {
        1
    } else if notifications {
        2
    } else if calendar {
        3
    } else if contacts {
        4
    } else if location {
        5
    } else {
        0
    }
}
/// iOS disclosure body variant only for location.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_disclosure_ios_body(is_ios: bool, is_location: bool) -> bool {
    is_ios && is_location
}
/// Open-access code: 0 blocked while saving, 1 disclosure first,
/// 2 straight to the action.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_open_access_code(saving: bool, disclosure_accepted: bool) -> i64 {
    if saving {
        0
    } else if disclosure_accepted {
        2
    } else {
        1
    }
}
/// Toggle code: 0 blocked while saving, 1 turn off and save,
/// 2 disclosure then turn on, 3 turn on and save.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_toggle_code(
    saving: bool,
    enabled: bool,
    has_disclosure: bool,
    disclosure_accepted: bool,
) -> i64 {
    if saving {
        0
    } else if !enabled {
        1
    } else if has_disclosure && !disclosure_accepted {
        2
    } else {
        3
    }
}
/// Runtime permission requested only for calendar, contacts or location
/// when not already granted; Dart keeps it after a successful save.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_request_permission(
    is_calendar: bool,
    is_contacts: bool,
    is_location: bool,
    permission_granted: bool,
) -> bool {
    (is_calendar || is_contacts || is_location) && !permission_granted
}
/// A step continues only when it succeeded and the page is mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_step_continue(ok: bool, mounted: bool) -> bool {
    ok && mounted
}
/// Refresh result applies only while mounted and generation is current.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_refresh_apply(mounted: bool, generation_current: bool) -> bool {
    mounted && generation_current
}
/// Location precision: 0 fix text (not granted beats fine),
/// 1 approximate, 2 precise.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_location_precision_code(location_ok: bool, fine: bool) -> i64 {
    if !location_ok {
        0
    } else if fine {
        2
    } else {
        1
    }
}
/// Audit row bitmask: bit0 allowed icon, bit1 show result,
/// bit2 show target. The strings stay in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_audit_row_code(allowed: bool, result_is_ok: bool, has_target: bool) -> i64 {
    (if allowed { 1 } else { 0 })
        + (if result_is_ok { 0 } else { 2 })
        + (if has_target { 4 } else { 0 })
}
/// Access section shown when any access category is supported.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn pus_has_access_rows(
    screen_read: bool,
    screen_control: bool,
    notifications: bool,
    calendar: bool,
    contacts: bool,
    location: bool,
) -> bool {
    screen_read || screen_control || notifications || calendar || contacts || location
}
/// Unavailable card when unsupported or no visible category.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_unavailable(supported: bool, visible_count: i64) -> bool {
    !supported || visible_count == 0
}
/// Non-empty count gate reused by reset, clear and audit rows.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_nonempty(count: i64) -> bool {
    count > 0
}
/// Accessibility row shown for screen read or control.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_a11y_row_shown(screen_read: bool, screen_control: bool) -> bool {
    screen_read || screen_control
}
/// Allow-without-asking row only for enabled action categories.
#[flutter_rust_bridge::frb(sync)]
pub fn pus_allow_row_shown(category_enabled: bool, has_actions: bool) -> bool {
    category_enabled && has_actions
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes() {
        assert_eq!(
            pus_category_code(false, false, true, false, false, false, false, false, false, false),
            3
        );
        assert_eq!(
            pus_category_code(false, false, false, false, false, false, false, false, false, false),
            0
        );
        assert_eq!(pus_disclosure_code(false, false, false, false, true), 5);
        assert_eq!(pus_disclosure_code(false, false, false, false, false), 0);
        assert!(pus_category_ios_desc(true, false, true));
        assert!(!pus_category_ios_desc(true, false, false));
        assert!(pus_disclosure_ios_body(true, true));
    }

    #[test]
    fn fail_closed_flow() {
        assert_eq!(pus_open_access_code(true, true), 0);
        assert_eq!(pus_open_access_code(false, false), 1);
        assert_eq!(pus_open_access_code(false, true), 2);
        assert_eq!(pus_toggle_code(true, false, true, false), 0);
        assert_eq!(pus_toggle_code(false, false, true, false), 1);
        assert_eq!(pus_toggle_code(false, true, true, false), 2);
        assert_eq!(pus_toggle_code(false, true, true, true), 3);
        assert!(pus_request_permission(false, false, true, false));
        assert!(!pus_request_permission(false, false, true, true));
        assert!(!pus_step_continue(true, false));
        assert!(!pus_refresh_apply(true, false));
    }

    #[test]
    fn rows() {
        assert_eq!(pus_location_precision_code(false, true), 0);
        assert_eq!(pus_location_precision_code(true, false), 1);
        assert_eq!(pus_location_precision_code(true, true), 2);
        assert_eq!(pus_audit_row_code(true, true, false), 1);
        assert_eq!(pus_audit_row_code(false, false, true), 6);
        assert!(pus_has_access_rows(false, false, false, false, false, true));
        assert!(pus_unavailable(true, 0));
        assert!(!pus_unavailable(true, 2));
        assert!(pus_nonempty(1));
        assert!(pus_a11y_row_shown(false, true));
        assert!(!pus_allow_row_shown(true, false));
    }
}
