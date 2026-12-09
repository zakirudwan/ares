//! Pure decisions from `connection_editor_dialogs.dart`. Only flags, codes
//! and counts cross the bridge; secrets, tokens, ids, names, urls, headers
//! and certificate bytes stay in Dart.

/// Health message: 0 healthy, 1 key rejected, 2 key required, 3 not found,
/// 4 http error, 5 unreachable.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_health_code(
    healthy: bool,
    status_present: bool,
    status_code: i64,
    api_key_provided: bool,
) -> i64 {
    if healthy {
        0
    } else if status_present && (status_code == 401 || status_code == 403) {
        if api_key_provided {
            1
        } else {
            2
        }
    } else if status_present && status_code == 404 {
        3
    } else if status_present {
        4
    } else {
        5
    }
}

/// Deployment token is cleared exactly when none was supplied.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_clear_deployment_token(token_missing: bool) -> bool {
    token_missing
}

/// Custom headers are cleared exactly when the map is empty.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_clear_custom_headers(headers_empty: bool) -> bool {
    headers_empty
}

/// Saved pick: 0 first new connection, 1 last connection fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_saved_pick_code(has_new: bool) -> i64 {
    if has_new {
        0
    } else {
        1
    }
}

/// An empty trimmed api key refuses submission.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_api_key_refused(key_empty: bool) -> bool {
    key_empty
}

/// Dashboard port text is invalid when non-empty and unparseable or <= 0.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_dashboard_port_invalid(text_nonempty: bool, port_missing: bool, port: i64) -> bool {
    text_nonempty && (port_missing || port <= 0)
}

/// Gateway prefix changed when it differs from the stored one.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_prefix_changed(prefix_equal: bool) -> bool {
    !prefix_equal
}

/// Editing exactly when an initial connection exists.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_is_editing(has_initial: bool) -> bool {
    has_initial
}

/// Certificate work is busy while picking or importing.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_certificate_busy(picking: bool, importing: bool) -> bool {
    picking || importing
}

/// Default label applies once, with no initial label or connection.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_default_label_needed(already_done: bool, label_missing: bool, conn_missing: bool) -> bool {
    !already_done && label_missing && conn_missing
}

/// Picker filters by extension except on android (0) and ios (1).
#[flutter_rust_bridge::frb(sync)]
pub fn ce_picker_filters(platform_code: i64) -> bool {
    platform_code >= 2
}

/// Certificate file exceeds the byte cap.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_file_too_large(size: i64, cap: i64) -> bool {
    size > cap
}

/// Selection is current while mounted, enabled and unchanged.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_current_selection(mounted: bool, use_cert: bool, selection: i64, current: i64) -> bool {
    mounted && use_cert && selection == current
}

/// Picking is refused when unmounted, disabled, busy or validating.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_pick_refused(mounted: bool, use_cert: bool, busy: bool, validating: bool) -> bool {
    !mounted || !use_cert || busy || validating
}

/// Picked files abort when stale or empty.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_pick_abort(current: bool, files_empty: bool) -> bool {
    !current || files_empty
}

/// Pending bytes are kept only for password-protected picks.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_pending_keep(pending_password: bool) -> bool {
    pending_password
}

/// Password changes are ignored with nothing pending.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_password_change_ignored(pending_password: bool, pending_missing: bool) -> bool {
    !pending_password && pending_missing
}

/// Retry is refused without pending bytes, password, mount or enablement.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_retry_refused(
    bytes_missing: bool,
    name_missing: bool,
    password_empty: bool,
    mounted: bool,
    use_cert: bool,
    busy: bool,
    validating: bool,
) -> bool {
    bytes_missing
        || name_missing
        || password_empty
        || !mounted
        || !use_cert
        || busy
        || validating
}

/// Bytes look like a private key when the marker is present.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_looks_private_key(marker_present: bool) -> bool {
    marker_present
}

/// Removing discards an unsaved previous certificate.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_remove_discard(previous_present: bool, saved: bool) -> bool {
    previous_present && !saved
}

/// Validation refuses empty label/host or a non-positive port.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_validate_refused(
    label_empty: bool,
    host_empty: bool,
    port_present: bool,
    port: i64,
) -> bool {
    label_empty || host_empty || (port_present && port <= 0)
}

/// Certificate gate: 0 proceed, 1 password pending, 2 certificate required.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_certificate_gate_code(use_cert: bool, cert_missing: bool, pending_password: bool) -> i64 {
    if use_cert && cert_missing {
        if pending_password {
            1
        } else {
            2
        }
    } else {
        0
    }
}

/// Header problems exist when their count is positive.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_headers_problem(problem_count: i64) -> bool {
    problem_count > 0
}

/// Profile names must not contain a slash or whitespace.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_profile_invalid(has_slash: bool, has_whitespace: bool) -> bool {
    has_slash || has_whitespace
}

/// Dashboard check runs when any dashboard field mask bit is set.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_dashboard_check_needed(mask: i64) -> bool {
    mask != 0
}

/// Optional text becomes null exactly when empty.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_optional_null(text_empty: bool) -> bool {
    text_empty
}

/// Dashboard section starts open when any stored-field mask bit is set.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_show_dashboard(mask: i64) -> bool {
    mask != 0
}

/// Certificate section shows for https input or when already enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_certificate_section(https_input: bool, use_cert: bool) -> bool {
    https_input || use_cert
}

/// Actions mask: bit0 cancel, bit1 save, bit2 certificate controls.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_actions_mask(validating: bool, busy: bool) -> i64 {
    let mut mask = 0;
    if !validating {
        mask |= 1;
    }
    if !validating && !busy {
        mask |= 2 | 4;
    }
    mask
}

/// Title: 0 add, 1 edit.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_title_code(editing: bool) -> i64 {
    if editing {
        1
    } else {
        0
    }
}

/// Save label: 0 connect, 1 save changes.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_save_label_code(editing: bool) -> i64 {
    if editing {
        1
    } else {
        0
    }
}

/// Fields stay enabled while not validating.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_field_enabled(validating: bool) -> bool {
    !validating
}

/// Error banner shows when an error is present.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_error_shown(error_present: bool) -> bool {
    error_present
}

/// Import outcome: 0 proceed, 1 no config, 2 stale discard.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_import_outcome_code(config_missing: bool, current: bool) -> i64 {
    if config_missing {
        1
    } else if !current {
        2
    } else {
        0
    }
}

/// Clear-certificate flag is set when no certificate is saved.
#[flutter_rust_bridge::frb(sync)]
pub fn ce_clear_certificate(cert_missing: bool) -> bool {
    cert_missing
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn health_and_gates() {
        assert_eq!(ce_health_code(true, false, 0, false), 0);
        assert_eq!(ce_health_code(false, true, 401, true), 1);
        assert_eq!(ce_health_code(false, true, 403, false), 2);
        assert_eq!(ce_health_code(false, true, 404, false), 3);
        assert_eq!(ce_health_code(false, true, 500, false), 4);
        assert_eq!(ce_health_code(false, false, 0, false), 5);
        assert_eq!(ce_certificate_gate_code(true, true, true), 1);
        assert_eq!(ce_certificate_gate_code(true, true, false), 2);
        assert_eq!(ce_certificate_gate_code(false, true, false), 0);
        assert!(ce_dashboard_port_invalid(true, false, 0));
        assert!(!ce_dashboard_port_invalid(false, true, 0));
        assert!(ce_validate_refused(false, false, true, -1));
        assert!(!ce_validate_refused(false, false, false, 0));
    }

    #[test]
    fn masks_and_selection() {
        assert_eq!(ce_actions_mask(false, false), 7);
        assert_eq!(ce_actions_mask(false, true), 1);
        assert_eq!(ce_actions_mask(true, false), 0);
        assert!(ce_current_selection(true, true, 3, 3));
        assert!(!ce_current_selection(true, true, 3, 4));
        assert!(ce_show_dashboard(512));
        assert!(!ce_dashboard_check_needed(0));
        assert!(!ce_picker_filters(0));
        assert!(ce_picker_filters(2));
        assert_eq!(ce_import_outcome_code(false, false), 2);
    }
}
