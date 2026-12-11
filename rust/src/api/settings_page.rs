//! Pure decisions from `settings_page.dart`. Only flags, codes and
//! counts cross the bridge; ids, labels, URLs and secrets stay in Dart.

/// Refresh the local runtime controller.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_refresh_local(build: bool, has_runtime: bool, initialized: bool) -> bool {
    (build || has_runtime) && !initialized
}

/// Load the local background controller.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_load_background(build: bool, has_runtime: bool, loaded: bool, busy: bool) -> bool {
    (build || has_runtime) && !loaded && !busy
}

/// Still mounted and still the same owner or generation.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_mounted_same(mounted: bool, same: bool) -> bool {
    mounted && same
}

/// Refresh mask: bit0 voice, bit1 wake word.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_refresh_mask(parked: bool, connected: bool) -> i64 {
    if parked {
        0
    } else if connected {
        3
    } else {
        1
    }
}

/// Adopt the auth response.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_adopt_auth(status_code: i64, mounted: bool, generation: i64, current: i64) -> bool {
    status_code == 200 && mounted && generation == current
}

/// Abort a stale check.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_abort_stale(mounted: bool, generation: i64, current: i64) -> bool {
    !mounted || generation != current
}

/// Wheel picker preference, defaulting on.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_wheel_default(has_value: bool, value: bool) -> bool {
    if has_value { value } else { true }
}

/// Item mask: bit0 voice, bit1 phone use.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_item_mask(parked: bool, supported: bool) -> i64 {
    if parked {
        0
    } else if supported {
        3
    } else {
        1
    }
}

/// Signed-in line code: local 0, classic 1, browser 2, browser-as 3,
/// not-required 4, signed-in 5, username 6, password 7.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn sp_signed_in_code(
    is_local: bool,
    single_login: bool,
    browser: bool,
    signed_in_null: bool,
    method_none: bool,
    username_null: bool,
) -> i64 {
    if is_local {
        0
    } else if !single_login {
        1
    } else if browser {
        if signed_in_null { 2 } else { 3 }
    } else if method_none {
        4
    } else if !signed_in_null {
        5
    } else if !username_null {
        6
    } else {
        7
    }
}

/// Profile row code: switching 0, plain 1, none 2.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_profile_row_code(supports_switching: bool, profile_null: bool) -> i64 {
    if supports_switching {
        0
    } else if !profile_null {
        1
    } else {
        2
    }
}

/// Check button code: enabled/test 0, disabled/testing 1.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_check_button_code(checking: bool) -> i64 {
    i64::from(checking)
}

/// Show the tailnet card.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_show_tailnet(
    is_local: bool,
    build_enabled: bool,
    native_present: bool,
    tailnet_enabled: bool,
) -> bool {
    !is_local && (build_enabled || native_present || tailnet_enabled)
}

/// Gateway subtitle code: single-url 0, base 1, classic 2.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_gateway_subtitle_code(single_login: bool, single_url_null: bool) -> i64 {
    if single_login {
        i64::from(single_url_null)
    } else {
        2
    }
}

/// Abort sign-out.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_abort_sign_out(ok: bool, mounted: bool, generation: i64, current: i64) -> bool {
    !ok || !mounted || generation != current
}

/// Abort a profile switch.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_abort_switch(
    selection_null: bool,
    mounted: bool,
    generation: i64,
    current: i64,
    gateway_identical: bool,
) -> bool {
    selection_null || !mounted || generation != current || !gateway_identical
}

/// Local status code: running 0, ready 1, text-only 2, full 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_local_status_code(running: bool, model_installed: bool, text_only: bool) -> i64 {
    if running {
        0
    } else if model_installed {
        1
    } else if text_only {
        2
    } else {
        3
    }
}

/// Local pill code: running 0, experimental 1, on-device 2.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_local_pill_code(running: bool, text_only: bool) -> i64 {
    if running {
        0
    } else if text_only {
        1
    } else {
        2
    }
}

/// Cloud device code: none 0, device with dashboard 1, device alone 2.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_cloud_device_code(
    current_is_local: bool,
    has_local_in_list: bool,
    device_identical_current: bool,
) -> i64 {
    if !current_is_local && !has_local_in_list {
        0
    } else if device_identical_current {
        1
    } else {
        2
    }
}

/// Background mask: bit0 show issue, bit1 switch enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_background_mask(issue_present: bool, busy: bool) -> i64 {
    i64::from(issue_present) | (i64::from(!busy) << 1)
}

/// Stage outcome display code. Enum order checking 0, passed 1,
/// failed 2, skipped 3 maps to passed 0, failed 1, checking 2, skipped 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_stage_code(outcome_code: i64) -> i64 {
    match outcome_code {
        1 => 0,
        2 => 1,
        0 => 2,
        _ => 3,
    }
}

/// Kind switch mask: bit0 value, bit1 enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_kind_mask(on: bool, enabled_count: i64, kind_count: i64) -> i64 {
    i64::from(on && enabled_count == kind_count) | (i64::from(on) << 1)
}

/// Test notification toast code: none 0, sent 1, windows 2, blocked 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_test_toast_code(mounted: bool, ok: bool, is_windows: bool) -> i64 {
    if !mounted {
        0
    } else if ok {
        1
    } else if is_windows {
        2
    } else {
        3
    }
}

/// Server push mask: bit0 section, bit1 connector card.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_server_push_mask(is_local: bool, is_android: bool) -> i64 {
    if is_local {
        0
    } else if is_android {
        3
    } else {
        1
    }
}

/// Recent header mask: bit0 permission, bit1 master, bit2 empty.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_recent_mask(permission: bool, master_on: bool, attempt_count: i64) -> i64 {
    i64::from(permission)
        | (i64::from(master_on) << 1)
        | (i64::from(attempt_count == 0) << 2)
}

/// Attempt icon code: succeeded 0, skipped 1, unknown 2, other 3.
/// Outcome codes from Dart: skipped 0, unknown 1, failed 2, other 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_attempt_code(succeeded: bool, outcome_code: i64) -> i64 {
    if succeeded {
        0
    } else {
        match outcome_code {
            0 => 1,
            1 => 2,
            _ => 3,
        }
    }
}

/// Classic attempt icon tone: succeeded 0 primary, failed 1 error,
/// everything else 2 onSurfaceVariant. Unlike the NextGen colour
/// (which reuses the icon code), only `failed` is an error here.
/// Outcome codes from Dart: skipped 0, unknown 1, failed 2, other 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_attempt_tone_code(succeeded: bool, outcome_code: i64) -> i64 {
    if succeeded {
        0
    } else if outcome_code == 2 {
        1
    } else {
        2
    }
}

/// Classic attempt subtitle mask: bit0 title, bit1 reference,
/// bit2 detail. Subtitle shows when the mask is non-zero; the
/// lines themselves are composed in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn sp_attempt_subtitle_mask(
    title_nonempty: bool,
    reference_nonempty: bool,
    detail_present: bool,
) -> i64 {
    i64::from(title_nonempty)
        | (i64::from(reference_nonempty) << 1)
        | (i64::from(detail_present) << 2)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(sp_refresh_local(true, false, false));
        assert!(!sp_refresh_local(false, false, false));
        assert!(sp_load_background(false, true, false, false));
        assert!(!sp_load_background(true, false, false, true));
        assert!(sp_mounted_same(true, true));
        assert_eq!(sp_refresh_mask(true, true), 0);
        assert_eq!(sp_refresh_mask(false, true), 3);
        assert_eq!(sp_refresh_mask(false, false), 1);
        assert!(sp_adopt_auth(200, true, 2, 2));
        assert!(!sp_adopt_auth(404, true, 2, 2));
        assert!(sp_abort_stale(true, 1, 2));
        assert!(sp_wheel_default(false, false));
        assert!(!sp_wheel_default(true, false));
        assert_eq!(sp_item_mask(false, true), 3);
        assert!(sp_show_tailnet(false, false, false, true));
        assert!(!sp_show_tailnet(true, true, true, true));
        assert!(sp_abort_sign_out(false, true, 1, 1));
        assert!(sp_abort_switch(false, true, 1, 1, false));
    }

    #[test]
    fn codes() {
        assert_eq!(sp_signed_in_code(true, false, false, true, false, true), 0);
        assert_eq!(sp_signed_in_code(false, false, false, true, false, true), 1);
        assert_eq!(sp_signed_in_code(false, true, true, true, false, true), 2);
        assert_eq!(sp_signed_in_code(false, true, true, false, false, true), 3);
        assert_eq!(sp_signed_in_code(false, true, false, true, true, true), 4);
        assert_eq!(sp_signed_in_code(false, true, false, false, false, true), 5);
        assert_eq!(sp_signed_in_code(false, true, false, true, false, false), 6);
        assert_eq!(sp_signed_in_code(false, true, false, true, false, true), 7);
        assert_eq!(sp_profile_row_code(true, true), 0);
        assert_eq!(sp_profile_row_code(false, false), 1);
        assert_eq!(sp_profile_row_code(false, true), 2);
        assert_eq!(sp_check_button_code(true), 1);
        assert_eq!(sp_gateway_subtitle_code(true, false), 0);
        assert_eq!(sp_gateway_subtitle_code(true, true), 1);
        assert_eq!(sp_gateway_subtitle_code(false, false), 2);
        assert_eq!(sp_local_status_code(false, false, true), 2);
        assert_eq!(sp_local_pill_code(false, true), 1);
        assert_eq!(sp_cloud_device_code(false, false, false), 0);
        assert_eq!(sp_cloud_device_code(true, false, true), 1);
        assert_eq!(sp_cloud_device_code(false, true, false), 2);
        assert_eq!(sp_background_mask(true, true), 1);
        assert_eq!(sp_stage_code(1), 0);
        assert_eq!(sp_stage_code(0), 2);
        assert_eq!(sp_kind_mask(true, 2, 2), 3);
        assert_eq!(sp_kind_mask(true, 0, 0), 3);
        assert_eq!(sp_kind_mask(false, 2, 2), 0);
        assert_eq!(sp_test_toast_code(true, false, true), 2);
        assert_eq!(sp_server_push_mask(false, true), 3);
        assert_eq!(sp_recent_mask(true, false, 0), 5);
        assert_eq!(sp_attempt_code(false, 0), 1);
        assert_eq!(sp_attempt_code(true, 2), 0);
        assert_eq!(sp_attempt_tone_code(true, 2), 0);
        assert_eq!(sp_attempt_tone_code(false, 2), 1);
        assert_eq!(sp_attempt_tone_code(false, 0), 2);
        assert_eq!(sp_attempt_tone_code(false, 1), 2);
        assert_eq!(sp_attempt_tone_code(false, 3), 2);
        assert_eq!(sp_attempt_subtitle_mask(false, false, false), 0);
        assert_eq!(sp_attempt_subtitle_mask(true, false, true), 5);
        assert_eq!(sp_attempt_subtitle_mask(true, true, true), 7);
    }
}
