//! Pure decisions from `capability_admin.dart`. Only flags and codes
//! cross the bridge; ids, names, content and secrets stay in Dart.

/// JSON-RPC method-not-found code.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_method_missing(has_code: bool, code: i64) -> bool {
    has_code && code == -32601
}

/// Learned or externally mounted skills can be rewritten.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_skill_editable(is_agent: bool, is_external: bool) -> bool {
    is_agent || is_external
}

/// Plugin status counts as enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_plugin_enabled(is_enabled: bool, is_active: bool) -> bool {
    is_enabled || is_active
}

/// MCP spec shape: http, stdio with cwd, stdio without cwd.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_spec_code(url_present: bool, cwd_present: bool) -> i64 {
    if url_present {
        0
    } else if cwd_present {
        1
    } else {
        2
    }
}

/// Vault draft refusal: label, origin, kind fields, or ok.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_draft_code(label_empty: bool, origin_valid: bool, fields_bad: bool) -> i64 {
    if label_empty {
        0
    } else if !origin_valid {
        1
    } else if fields_bad {
        2
    } else {
        3
    }
}

/// Login identifier type is email.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_identifier_email(contains_at: bool) -> bool {
    contains_at
}

/// Optional vault fields mask: bit0 otp, bit1 line2, bit2 state.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_optional_mask(otp_present: bool, line2_present: bool, state_present: bool) -> i64 {
    (if otp_present { 1 } else { 0 })
        + (if line2_present { 2 } else { 0 })
        + (if state_present { 4 } else { 0 })
}

/// Add the selected profile to the query.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_query_profile(selected_present: bool, already_present: bool) -> bool {
    selected_present && !already_present
}

/// HTTP status is a refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_send_refused(status: i64) -> bool {
    !(200..300).contains(&status)
}

/// Add the selected profile to RPC params.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_call_add_profile(selected_present: bool, params_has_profile: bool) -> bool {
    selected_present && !params_has_profile
}

/// A name is refused: empty or containing a path separator or dots.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_name_refused(empty: bool, slash: bool, backslash: bool, dotdot: bool) -> bool {
    empty || slash || backslash || dotdot
}

/// Row enabled flag defaults to true unless explicitly false.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_row_enabled(is_false: bool) -> bool {
    !is_false
}

/// Learning content refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_content_refused(is_map: bool, ok_false: bool, content_string: bool) -> bool {
    !is_map || ok_false || !content_string
}

/// Hub install may proceed past the scan gate.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_install_proceed(blocked: bool, caution: bool, force: bool) -> bool {
    !blocked && (!caution || force)
}

/// Hub install is confirmed installed.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_install_confirmed(
    is_map: bool,
    ok_false: bool,
    installed_true: bool,
    status_ok: bool,
) -> bool {
    is_map && !ok_false && (installed_true || status_ok)
}

/// Scan policy gate: blocked, caution.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_scan_code(policy_allow: bool, policy_ask: bool) -> i64 {
    if policy_allow {
        0
    } else if policy_ask {
        1
    } else {
        2
    }
}

/// Scan verdict fallback: given, blocked, clean.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_verdict_code(verdict_empty: bool, blocked: bool) -> i64 {
    if !verdict_empty {
        0
    } else if blocked {
        1
    } else {
        2
    }
}

/// Identifier refusal: empty or containing a line break.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_identifier_refused(empty: bool, newline: bool, carriage: bool) -> bool {
    empty || newline || carriage
}

/// A decoded result must be treated as not ok.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_require_refused(is_map: bool, ok_false: bool) -> bool {
    is_map && ok_false
}

/// Plugin mutation counts as ok.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_mutation_ok(ok_false: bool, consent_required: bool, scan_blocked: bool) -> bool {
    !ok_false && !consent_required && !scan_blocked
}

/// MCP server spec refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_mcp_refused(command_null: bool, url_null: bool, url_valid: bool) -> bool {
    command_null && (url_null || !url_valid)
}

/// Setup key is present.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_setup_present(is_string: bool, non_empty: bool) -> bool {
    is_string && non_empty
}

/// Connector rows source: accounts, connections, none.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_rows_code(accounts_list: bool, connections_list: bool) -> i64 {
    if accounts_list {
        0
    } else if connections_list {
        1
    } else {
        2
    }
}

/// Grant write refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_grant_refused(slug_empty: bool, revision_empty: bool) -> bool {
    slug_empty || revision_empty
}

/// Vault backend is local.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_vault_local(empty: bool, is_local: bool, is_hermes: bool, is_builtin: bool) -> bool {
    empty || is_local || is_hermes || is_builtin
}

/// Vault item is removable.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_vault_removable(local: bool, id_present: bool) -> bool {
    local && id_present
}

/// Approval mode source: off, manual default, given, manual fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_mode_code(raw_false: bool, raw_null: bool, mode_known: bool) -> i64 {
    if raw_false {
        0
    } else if raw_null {
        1
    } else if mode_known {
        2
    } else {
        3
    }
}

/// Policy save refusal: mode, limit, ok.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_policy_code(mode_known: bool, timeout: i64, limit: i64) -> i64 {
    if !mode_known {
        0
    } else if timeout < 1 || limit < 1 {
        1
    } else {
        2
    }
}

/// Shared metrics send flag.
#[flutter_rust_bridge::frb(sync)]
pub fn ca_metrics_send(enabled: bool, send: bool) -> bool {
    enabled && send
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bools() {
        assert!(ca_method_missing(true, -32601));
        assert!(!ca_method_missing(false, -32601));
        assert!(ca_skill_editable(true, false));
        assert!(ca_plugin_enabled(false, true));
        assert!(ca_identifier_email(true));
        assert!(ca_query_profile(true, false));
        assert!(!ca_query_profile(true, true));
        assert!(ca_send_refused(404));
        assert!(!ca_send_refused(204));
        assert!(ca_call_add_profile(true, false));
        assert!(ca_name_refused(false, true, false, false));
        assert!(ca_row_enabled(false));
        assert!(ca_content_refused(true, false, false));
        assert!(ca_install_proceed(false, true, true));
        assert!(!ca_install_proceed(true, false, true));
        assert!(ca_install_confirmed(true, false, false, true));
        assert!(ca_identifier_refused(false, true, false));
        assert!(ca_require_refused(true, true));
        assert!(ca_mutation_ok(false, false, false));
        assert!(ca_mcp_refused(true, false, false));
        assert!(!ca_mcp_refused(false, true, false));
        assert!(ca_setup_present(true, true));
        assert!(ca_grant_refused(true, false));
        assert!(ca_vault_local(false, false, true, false));
        assert!(ca_vault_removable(true, true));
        assert!(ca_metrics_send(true, true));
        assert!(!ca_metrics_send(true, false));
    }

    #[test]
    fn codes() {
        assert_eq!(ca_spec_code(true, true), 0);
        assert_eq!(ca_spec_code(false, true), 1);
        assert_eq!(ca_spec_code(false, false), 2);
        assert_eq!(ca_draft_code(true, false, true), 0);
        assert_eq!(ca_draft_code(false, false, true), 1);
        assert_eq!(ca_draft_code(false, true, true), 2);
        assert_eq!(ca_draft_code(false, true, false), 3);
        assert_eq!(ca_optional_mask(true, false, true), 5);
        assert_eq!(ca_scan_code(true, false), 0);
        assert_eq!(ca_scan_code(false, true), 1);
        assert_eq!(ca_scan_code(false, false), 2);
        assert_eq!(ca_verdict_code(false, true), 0);
        assert_eq!(ca_verdict_code(true, true), 1);
        assert_eq!(ca_verdict_code(true, false), 2);
        assert_eq!(ca_rows_code(false, true), 1);
        assert_eq!(ca_rows_code(false, false), 2);
        assert_eq!(ca_mode_code(true, false, false), 0);
        assert_eq!(ca_mode_code(false, true, false), 1);
        assert_eq!(ca_mode_code(false, false, true), 2);
        assert_eq!(ca_mode_code(false, false, false), 3);
        assert_eq!(ca_policy_code(false, 0, 0), 0);
        assert_eq!(ca_policy_code(true, 0, 5), 1);
        assert_eq!(ca_policy_code(true, 5, 5), 2);
    }
}
