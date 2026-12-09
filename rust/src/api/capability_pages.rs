//! Pure decisions from `capability_pages.dart`. Only flags and codes cross
//! the bridge; ids, names, content and secrets stay in Dart.

/// Vault source subtitle: not detected, locked, unlocked.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_vault_source_code(installed: bool, unlocked: bool) -> i64 {
    if !installed {
        0
    } else if unlocked {
        2
    } else {
        1
    }
}

/// A vault source toggles only when installed and not busy.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_vault_toggle_enabled(installed: bool, busy: bool) -> bool {
    installed && !busy
}

/// Vault item trailing: none, disabled remove, enabled remove.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_vault_item_code(removable: bool, busy: bool) -> i64 {
    if !removable {
        0
    } else if busy {
        1
    } else {
        2
    }
}

/// Lock/unlock button: none, lock, unlock, lock disabled, unlock disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_vault_lock_code(needs_unlock: bool, unlocked: bool, busy: bool) -> i64 {
    if !needs_unlock {
        0
    } else if busy {
        if unlocked { 3 } else { 4 }
    } else if unlocked {
        1
    } else {
        2
    }
}

/// Plugin notice: none, consent, scan blocked, message, default.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_plugin_notice_code(
    ok: bool,
    consent_required: bool,
    scan_blocked: bool,
    message_present: bool,
) -> i64 {
    if ok {
        0
    } else if consent_required {
        1
    } else if scan_blocked {
        2
    } else if message_present {
        3
    } else {
        4
    }
}

/// A pending plugin is kept for consent or a blocked scan.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_plugin_pending(consent_required: bool, scan_blocked: bool) -> bool {
    consent_required || scan_blocked
}

/// Skill install outcome: installed, blocked, caution, unconfirmed.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_install_outcome_code(installed: bool, blocked: bool, caution: bool) -> i64 {
    if installed {
        0
    } else if blocked {
        1
    } else if caution {
        2
    } else {
        3
    }
}

/// MCP probe result: tools, error, generic failure.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_probe_code(ok: bool, error_present: bool) -> i64 {
    if ok {
        0
    } else if error_present {
        1
    } else {
        2
    }
}

/// Tool grant state: no grant, no revision, editable.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_grant_code(grant_present: bool, revision_present: bool) -> i64 {
    if !grant_present {
        0
    } else if revision_present {
        2
    } else {
        1
    }
}

/// Tool checkbox toggle: disabled, allow, disable.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_tool_toggle_code(revision_present: bool, allowed_is_true: bool) -> i64 {
    if !revision_present {
        0
    } else if allowed_is_true {
        1
    } else {
        2
    }
}

/// Provider actions bitmask: active, setup available.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_provider_mask(active: bool, setup_key_present: bool) -> i64 {
    (active as i64) | ((setup_key_present as i64) << 1)
}

/// Terminal backend bitmask: active, detail empty.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_terminal_mask(active: bool, detail_empty: bool) -> i64 {
    (active as i64) | ((detail_empty as i64) << 1)
}

/// Skill row bitmask: locked, editable.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_skill_row_mask(locked: bool, editable: bool) -> i64 {
    (locked as i64) | ((editable as i64) << 1)
}

/// Account title source: alias, connector.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_account_title_code(alias_empty: bool) -> i64 {
    if alias_empty { 1 } else { 0 }
}

/// MCP spec kind: stdio, http.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_mcp_spec_code(url_trim_empty: bool) -> i64 {
    if url_trim_empty { 0 } else { 1 }
}

/// Force install shows only for the cautioned identifier.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_force_install_shown(caution_present: bool, trim_equals_caution: bool) -> bool {
    caution_present && trim_equals_caution
}

/// Plugin accept bitmask: accept shown, scan review shown, accept proceeds.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_plugin_accept_mask(pending_present: bool, consent: bool, scan_blocked: bool) -> i64 {
    (pending_present as i64)
        | (((pending_present && scan_blocked) as i64) << 1)
        | (((pending_present && consent) as i64) << 2)
}

/// Vault kind: login, address, payment, other.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_vault_kind_code(is_login: bool, is_address: bool, is_payment: bool) -> i64 {
    if is_login {
        0
    } else if is_address {
        1
    } else if is_payment {
        2
    } else {
        3
    }
}

/// A confirmed dialog proceeds only while mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_dialog_refused(confirmed_is_true: bool, mounted: bool) -> bool {
    !confirmed_is_true || !mounted
}

/// Unlock proceeds only with a secret while mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_unlock_refused(secret_present: bool, mounted: bool) -> bool {
    !secret_present || !mounted
}

/// Saving tool grants needs connector and revision.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_grant_save_refused(connector_present: bool, revision_present: bool) -> bool {
    !connector_present || !revision_present
}

/// Metrics send follows the enabled toggle.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_metrics_send(enabled: bool, current_send: bool) -> bool {
    enabled && current_send
}

/// Vault reload after an attempted change while mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_vault_reload(attempted: bool, mounted: bool) -> bool {
    attempted && mounted
}

/// Policy number fallback when parsing fails.
#[flutter_rust_bridge::frb(sync)]
pub fn cp_policy_number(parse_ok: bool, value: i64) -> i64 {
    if parse_ok { value } else { -1 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(cp_vault_toggle_enabled(true, false));
        assert!(!cp_vault_toggle_enabled(true, true));
        assert!(cp_plugin_pending(false, true));
        assert!(cp_force_install_shown(true, true));
        assert!(!cp_force_install_shown(true, false));
        assert!(cp_dialog_refused(false, true));
        assert!(!cp_dialog_refused(true, true));
        assert!(cp_unlock_refused(false, true));
        assert!(cp_grant_save_refused(true, false));
        assert!(cp_metrics_send(true, true));
        assert!(cp_vault_reload(true, true));
        assert!(!cp_vault_reload(false, true));
    }

    #[test]
    fn codes() {
        assert_eq!(cp_vault_source_code(false, true), 0);
        assert_eq!(cp_vault_source_code(true, false), 1);
        assert_eq!(cp_vault_source_code(true, true), 2);
        assert_eq!(cp_vault_item_code(false, false), 0);
        assert_eq!(cp_vault_item_code(true, true), 1);
        assert_eq!(cp_vault_lock_code(false, true, false), 0);
        assert_eq!(cp_vault_lock_code(true, true, true), 3);
        assert_eq!(cp_vault_lock_code(true, false, false), 2);
        assert_eq!(cp_plugin_notice_code(true, true, true, true), 0);
        assert_eq!(cp_plugin_notice_code(false, false, true, true), 2);
        assert_eq!(cp_plugin_notice_code(false, false, false, false), 4);
        assert_eq!(cp_install_outcome_code(false, false, true), 2);
        assert_eq!(cp_probe_code(false, false), 2);
        assert_eq!(cp_grant_code(true, false), 1);
        assert_eq!(cp_tool_toggle_code(true, false), 2);
        assert_eq!(cp_provider_mask(true, true), 3);
        assert_eq!(cp_terminal_mask(false, true), 2);
        assert_eq!(cp_skill_row_mask(true, false), 1);
        assert_eq!(cp_account_title_code(true), 1);
        assert_eq!(cp_mcp_spec_code(true), 0);
        assert_eq!(cp_plugin_accept_mask(true, true, true), 7);
        assert_eq!(cp_plugin_accept_mask(true, false, false), 1);
        assert_eq!(cp_vault_kind_code(false, false, false), 3);
        assert_eq!(cp_policy_number(false, 9), -1);
        assert_eq!(cp_policy_number(true, 9), 9);
    }
}
