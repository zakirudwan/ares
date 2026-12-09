//! Pure decisions from `connect_screen.dart`. Only flags and codes
//! cross the bridge; ids, names, content and secrets stay in Dart.

/// Refresh the local runtime controller.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_refresh_local(is_local_build: bool, has_local_ctrl: bool) -> bool {
    is_local_build || has_local_ctrl
}

/// Initially shown sections: bit0 headers, bit1 token, bit2 certificate.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_show_mask(
    headers_non_empty: bool,
    method_is_token: bool,
    token_non_empty: bool,
    cert_present: bool,
) -> i64 {
    (if headers_non_empty { 1 } else { 0 })
        + (if method_is_token || token_non_empty { 2 } else { 0 })
        + (if cert_present { 4 } else { 0 })
}

/// Access token entry: error, store, none.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_access_code(id_empty: bool, secret_empty: bool) -> i64 {
    if id_empty != secret_empty {
        0
    } else if !id_empty {
        1
    } else {
        2
    }
}

/// Custom headers block the probe.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_headers_blocked(problem_count: i64) -> bool {
    problem_count > 0
}

/// Probe result mask: bit0 show access, bit1 show certificate,
/// bit2 clear the chosen profile.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_probe_mask(
    access_blocked: bool,
    cert_required: bool,
    profile_present: bool,
    profiles_non_empty: bool,
    contains_profile: bool,
) -> i64 {
    (if access_blocked { 1 } else { 0 })
        + (if cert_required { 2 } else { 0 })
        + (if profile_present && profiles_non_empty && !contains_profile {
            4
        } else {
            0
        })
}

/// Use the probed profile list instead of fetching it.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_use_probed(probed_count: i64) -> bool {
    probed_count > 0
}

/// Count visible chats to find the owning profile.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_count_chats(profile_count: i64, count_flag: bool) -> bool {
    profile_count >= 2 && count_flag
}

/// Fleet kind: none, direct, cloud.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_fleet_code(fleet_enrollment: bool, initial_null: bool) -> i64 {
    if !fleet_enrollment {
        0
    } else if initial_null {
        1
    } else {
        2
    }
}

/// Label source: existing, initial, none.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_label_source(existing_present: bool, url_eq_initial: bool) -> i64 {
    if existing_present {
        0
    } else if url_eq_initial {
        1
    } else {
        2
    }
}

/// Save mask: bit0 keep username and password, bit1 keep token,
/// bit2 clear token, bit3 clear headers, bit4 clear certificate.
/// Method code: password, token, other.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_save_mask(method_code: i64, headers_empty: bool, cert_cleared: bool) -> i64 {
    (if method_code == 0 { 1 } else { 0 })
        + (if method_code == 1 { 2 } else { 0 })
        + (if method_code != 1 { 4 } else { 0 })
        + (if headers_empty { 8 } else { 0 })
        + (if cert_cleared { 16 } else { 0 })
}

/// Adopt the profile holding the visible chats.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_adopt_owner(profile_null: bool, owner_present: bool) -> bool {
    profile_null && owner_present
}

/// Offer the profile chooser after sign-in.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_offer_chooser(probed_empty: bool, profile_count: i64) -> bool {
    probed_empty && profile_count > 1
}

/// Reuse the saved connection instead of persisting again.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_reuse_saved(profiles_equal: bool) -> bool {
    profiles_equal
}

/// Password sign-in is missing credentials.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_password_error(user_empty: bool, pass_empty: bool) -> bool {
    user_empty || pass_empty
}

/// Token sign-in is missing the token.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_token_error(token_empty: bool) -> bool {
    token_empty
}

/// The connect screen may pop.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_can_pop(sign_in_step: bool, pending_present: bool) -> bool {
    !sign_in_step || pending_present
}

/// Intercept a back press on the sign-in step.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_intercept_back(did_pop: bool, sign_in_step: bool) -> bool {
    !did_pop && sign_in_step
}

/// Leading button: back, none, close.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_leading_code(sign_in_step: bool, on_cancel_present: bool) -> i64 {
    if sign_in_step {
        0
    } else if on_cancel_present {
        2
    } else {
        1
    }
}

/// Show the appearance entry.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_show_appearance(first_run: bool, sign_in_step: bool) -> bool {
    first_run && !sign_in_step
}

/// Success tone mask: bit0 certificate, bit1 custom headers.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_tone_mask(cert_present: bool, headers_non_empty: bool) -> i64 {
    (if cert_present { 1 } else { 0 }) + (if headers_non_empty { 2 } else { 0 })
}

/// Continue is enabled once a status is known.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_continue_enabled(status_present: bool) -> bool {
    status_present
}

/// Show the local runtime option.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_local_option(existing_present: bool) -> bool {
    !existing_present
}

/// Show the profile chooser.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_chooser_shown(profile_count: i64) -> bool {
    profile_count > 1
}

/// Custom discovery port: none, valid, error.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_port_code(raw_empty: bool, parse_ok: bool, value: i64) -> i64 {
    if raw_empty {
        0
    } else if parse_ok && (1..=65535).contains(&value) {
        1
    } else {
        2
    }
}

/// Discovery body: error, loading, empty, list.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_discovery_body(error_present: bool, found_present: bool, found_count: i64) -> i64 {
    if error_present {
        0
    } else if !found_present {
        1
    } else if found_count == 0 {
        2
    } else {
        3
    }
}

/// Show search again.
#[flutter_rust_bridge::frb(sync)]
pub fn cs_search_again(found_present: bool, error_present: bool) -> bool {
    found_present || error_present
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bools() {
        assert!(cs_refresh_local(true, false));
        assert!(cs_headers_blocked(1));
        assert!(!cs_headers_blocked(0));
        assert!(cs_use_probed(2));
        assert!(cs_count_chats(2, true));
        assert!(!cs_count_chats(1, true));
        assert!(cs_adopt_owner(true, true));
        assert!(cs_offer_chooser(true, 2));
        assert!(cs_reuse_saved(true));
        assert!(cs_password_error(true, false));
        assert!(cs_token_error(true));
        assert!(cs_can_pop(false, false));
        assert!(cs_can_pop(true, true));
        assert!(!cs_can_pop(true, false));
        assert!(cs_intercept_back(false, true));
        assert!(cs_show_appearance(true, false));
        assert!(cs_continue_enabled(true));
        assert!(cs_local_option(false));
        assert!(cs_chooser_shown(2));
        assert!(cs_search_again(false, true));
    }

    #[test]
    fn codes() {
        assert_eq!(cs_show_mask(true, false, true, true), 7);
        assert_eq!(cs_access_code(true, false), 0);
        assert_eq!(cs_access_code(false, false), 1);
        assert_eq!(cs_access_code(true, true), 2);
        assert_eq!(cs_probe_mask(true, true, true, true, false), 7);
        assert_eq!(cs_fleet_code(true, true), 1);
        assert_eq!(cs_fleet_code(true, false), 2);
        assert_eq!(cs_fleet_code(false, true), 0);
        assert_eq!(cs_label_source(false, true), 1);
        assert_eq!(cs_save_mask(0, true, true), 29);
        assert_eq!(cs_save_mask(1, false, false), 2);
        assert_eq!(cs_leading_code(true, true), 0);
        assert_eq!(cs_leading_code(false, false), 1);
        assert_eq!(cs_leading_code(false, true), 2);
        assert_eq!(cs_tone_mask(true, true), 3);
        assert_eq!(cs_port_code(true, false, 0), 0);
        assert_eq!(cs_port_code(false, true, 8080), 1);
        assert_eq!(cs_port_code(false, true, 70000), 2);
        assert_eq!(cs_discovery_body(false, true, 0), 2);
        assert_eq!(cs_discovery_body(false, false, 0), 1);
    }
}
