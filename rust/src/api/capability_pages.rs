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

// CP2 lifecycle plans: flag/count/code only across the bridge; text, ids,
// tokens, paths and doubles stay in Dart. -1 = decline (out-of-range code
// or count); the Dart wrapper latches native off and runs the verbatim
// HEAD fallback. Mounted is re-read in Dart after every await, exactly as
// HEAD, and only the flag crosses.

/// pushAndRelease: bit0 push the route, bit1 run release on completion.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_push_release_plan(has_release: bool) -> i32 {
    1 | if has_release { 2 } else { 0 }
}

/// Skills _load: 0 ignore (unmounted), 1 apply skills, 2 apply error.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_skills_load_plan(mounted: bool, failed: bool) -> i32 {
    if !mounted {
        0
    } else if failed {
        2
    } else {
        1
    }
}

/// Skills _run: 0 nothing, 1 reload after success, 2 show error.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_skills_run_plan(mounted: bool, failed: bool) -> i32 {
    if !mounted {
        0
    } else if failed {
        2
    } else {
        1
    }
}

/// Skill install: install_code 0..=3 (decline outside). 0 ignore
/// (unmounted), 1 caution/blocked/unconfirmed setState, 2 clear + reload,
/// 3 catch-branch error setState.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_skill_install_plan(mounted: bool, failed: bool, install_code: i64) -> i32 {
    if !(0..=3).contains(&install_code) {
        -1
    } else if !mounted {
        0
    } else if failed {
        3
    } else if install_code == 0 {
        2
    } else {
        1
    }
}

/// Skill dialogs: stage 0 edit content loaded, 1 edit dialog result,
/// 2 archive dialog result (decline stage > 2). Bit0 show dialog,
/// bit1 run the mutation. HEAD rechecks mounted only at stage 0; the
/// dialog-result stages run on confirm alone.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_skill_dialog_plan(stage: i64, mounted: bool, confirmed_true: bool) -> i32 {
    match stage {
        0 => i32::from(mounted),
        1 | 2 => {
            if confirmed_true {
                2
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Plugins _load/_guard: 0 ignore (unmounted), 1 apply plugins,
/// 2 apply notice. A successful guard action applies nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_plugins_load_guard_plan(mounted: bool, failed: bool, from_load: bool) -> i32 {
    if !mounted || (!failed && !from_load) {
        0
    } else if failed {
        2
    } else {
        1
    }
}

/// Plugin _show: bit0 apply setState, bit1 reload after (ok only; HEAD
/// does not recheck mounted before the reload).
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_plugin_show_plan(mounted: bool, ok: bool) -> i32 {
    if !mounted {
        0
    } else {
        1 | if ok { 2 } else { 0 }
    }
}

/// Plugin scan confirm: 1 run the forced update, 0 stop. HEAD requires
/// both confirm and mounted here.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_plugin_confirm_plan(confirmed_true: bool, mounted: bool) -> i32 {
    i32::from(confirmed_true && mounted)
}

/// Connectors _load: 0 ignore (unmounted), 1 apply servers, 2 apply error.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_connectors_load_plan(mounted: bool, failed: bool) -> i32 {
    if !mounted {
        0
    } else if failed {
        2
    } else {
        1
    }
}

/// MCP add: stage 0 added, 1 failed (decline stage > 1). Bit0 clear the
/// command/url fields (HEAD never clears the name), bit1 reload (HEAD
/// does not check mounted first), bit2 show error when mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_mcp_add_plan(stage: i64, mounted: bool) -> i32 {
    match stage {
        0 => 1 | 2,
        1 => {
            if mounted {
                4
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Connector actions: action 0 toggle, 1 probe/logs/connect/remove/tools
/// (apply on mounted), 2 save tool grants (nothing after). Decline
/// action > 2. Bit0 apply setState, bit1 reload (toggle, unchecked).
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_connector_action_plan(action: i64, mounted: bool) -> i32 {
    match action {
        0 => 2,
        1 => i32::from(mounted),
        2 => 0,
        _ => -1,
    }
}

/// Backends _load/_guard: 0 ignore (unmounted), 1 apply lists,
/// 2 apply error. A successful guard action applies nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_backends_load_plan(mounted: bool, failed: bool, from_load: bool) -> i32 {
    if !mounted || (!failed && !from_load) {
        0
    } else if failed {
        2
    } else {
        1
    }
}

/// Backend actions: action 0 toolset tap, 1 select provider (apply on
/// mounted), 2 run setup (nothing after), 3 terminal-backend confirm
/// (proceed on confirm; HEAD does not check mounted). Decline > 3.
/// Bit0 apply setState, bit1 run confirmed action.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_backend_action_plan(action: i64, mounted: bool, confirmed_true: bool) -> i32 {
    match action {
        0 | 1 => i32::from(mounted),
        2 => 0,
        3 => {
            if confirmed_true {
                2
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Vault _run entry: 0 refuse (busy), 1 enter and set busy.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_vault_run_entry_plan(busy: bool) -> i32 {
    i32::from(!busy)
}

/// Vault _run finish: bit0 reload inventory (attempted and mounted),
/// bit1 finish setState clearing busy and showing any failure. HEAD
/// returns before clearing busy when unmounted, so bit1 needs mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_vault_run_finish_plan(attempted: bool, mounted: bool, failure_present: bool) -> i32 {
    let _ = failure_present;
    (if attempted && mounted { 1 } else { 0 }) | if mounted { 2 } else { 0 }
}

/// Vault mutations: action 0 remove, 1 lock (confirm + mounted),
/// 2 unlock (secret + mounted), 3 toggle source, 4 add item. Decline
/// action > 4. Bit0 proceed with the mutation, bit1 clear secret fields
/// after adding.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_vault_mutation_plan(
    action: i64,
    confirmed_true: bool,
    mounted: bool,
    secret_present: bool,
) -> i32 {
    match action {
        0 | 1 => i32::from(confirmed_true && mounted),
        2 => i32::from(secret_present && mounted),
        3 => 1,
        4 => 1 | 2,
        _ => -1,
    }
}

/// Policy _load: stage 0 policy loaded, 1 policy failed, 2 metrics
/// loaded, 3 metrics failed (decline stage > 3). 0 stop (unmounted;
/// after a successful policy load HEAD returns before fetching metrics),
/// 1 apply policy, 2 show policy error then continue, 3 apply metrics,
/// 4 show metrics note, 5 continue to metrics with nothing shown
/// (policy failed while unmounted).
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_policy_load_plan(stage: i64, mounted: bool, method_missing: bool) -> i32 {
    let _ = method_missing;
    match stage {
        0 => i32::from(mounted),
        1 => {
            if mounted {
                2
            } else {
                5
            }
        }
        2 => {
            if mounted {
                3
            } else {
                0
            }
        }
        3 => {
            if mounted {
                4
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Policy save: stage 0 button (edited present), 1 after save,
/// 2 save failed (decline stage > 2). Bit0 proceed/apply, bit1 show error.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_policy_save_plan(stage: i64, edited_present: bool, mounted: bool) -> i32 {
    match stage {
        0 => i32::from(edited_present),
        1 => i32::from(mounted),
        2 => {
            if mounted {
                2
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Metrics toggles: action 0 enabled, 1 send (decline action > 1).
/// 1 apply the returned consent, 0 ignore (unmounted).
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_metrics_toggle_plan(action: i64, mounted: bool) -> i32 {
    match action {
        0 | 1 => i32::from(mounted),
        _ => -1,
    }
}

/// Dispose per state: 0 skills, 1 plugins, 2 connectors, 3 vault,
/// 4 unlock dialog, 5 policy, 6 backends (no controllers, no dispose
/// override in HEAD). Decline state > 6. Bit0 remove listener,
/// bit1 dispose controllers, bit2 super.dispose.
#[flutter_rust_bridge::frb(sync)]
pub fn cp2_dispose_plan(state: i64) -> i32 {
    match state {
        0 => 1 | 2 | 4,
        1..=5 => 2 | 4,
        6 => 4,
        _ => -1,
    }
}

#[cfg(test)]
mod cp2_tests {
    use super::*;

    #[test]
    fn cp2_truth_tables() {
        for bits in 0..4u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            assert_eq!(
                cp2_skills_load_plan(b(0), b(1)),
                if !b(0) {
                    0
                } else if b(1) {
                    2
                } else {
                    1
                }
            );
            assert_eq!(
                cp2_skills_run_plan(b(0), b(1)),
                if !b(0) {
                    0
                } else if b(1) {
                    2
                } else {
                    1
                }
            );
            assert_eq!(
                cp2_connectors_load_plan(b(0), b(1)),
                if !b(0) {
                    0
                } else if b(1) {
                    2
                } else {
                    1
                }
            );
            assert_eq!(
                cp2_plugin_show_plan(b(0), b(1)),
                if !b(0) { 0 } else { 1 | (i32::from(b(1)) * 2) }
            );
            assert_eq!(cp2_plugin_confirm_plan(b(0), b(1)), i32::from(b(0) && b(1)));
        }
        assert_eq!(cp2_push_release_plan(false), 1);
        assert_eq!(cp2_push_release_plan(true), 3);
        for code in -1..=5i64 {
            for bits in 0..4u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = if !(0..=3).contains(&code) {
                    -1
                } else if !b(0) {
                    0
                } else if b(1) {
                    3
                } else if code == 0 {
                    2
                } else {
                    1
                };
                assert_eq!(cp2_skill_install_plan(b(0), b(1), code), want);
            }
        }
        for stage in -1..=4i64 {
            for bits in 0..4u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = match stage {
                    0 => i32::from(b(0)),
                    1 | 2 => i32::from(b(1)) * 2,
                    _ => -1,
                };
                assert_eq!(cp2_skill_dialog_plan(stage, b(0), b(1)), want);
                let want_add = match stage {
                    0 => 3,
                    1 => i32::from(b(0)) * 4,
                    _ => -1,
                };
                assert_eq!(cp2_mcp_add_plan(stage, b(0)), want_add);
            }
        }
        for bits in 0..8u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            let want = if !b(0) || (!b(1) && !b(2)) {
                0
            } else if b(1) {
                2
            } else {
                1
            };
            assert_eq!(cp2_plugins_load_guard_plan(b(0), b(1), b(2)), want);
            assert_eq!(cp2_backends_load_plan(b(0), b(1), b(2)), want);
            let finish = (if b(0) && b(1) { 1 } else { 0 }) | if b(1) { 2 } else { 0 };
            assert_eq!(cp2_vault_run_finish_plan(b(0), b(1), b(2)), finish);
        }
        for action in -1..=6i64 {
            for bits in 0..8u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want_conn = match action {
                    0 => 2,
                    1 => i32::from(b(0)),
                    2 => 0,
                    _ => -1,
                };
                assert_eq!(cp2_connector_action_plan(action, b(0)), want_conn);
                let want_back = match action {
                    0 | 1 => i32::from(b(0)),
                    2 => 0,
                    3 => i32::from(b(1)) * 2,
                    _ => -1,
                };
                assert_eq!(cp2_backend_action_plan(action, b(0), b(1)), want_back);
                let want_vault = match action {
                    0 | 1 => i32::from(b(0) && b(1)),
                    2 => i32::from(b(2) && b(1)),
                    3 => 1,
                    4 => 3,
                    _ => -1,
                };
                assert_eq!(
                    cp2_vault_mutation_plan(action, b(0), b(1), b(2)),
                    want_vault
                );
                let want_metrics = match action {
                    0 | 1 => i32::from(b(0)),
                    _ => -1,
                };
                assert_eq!(cp2_metrics_toggle_plan(action, b(0)), want_metrics);
            }
        }
        assert_eq!(cp2_vault_run_entry_plan(true), 0);
        assert_eq!(cp2_vault_run_entry_plan(false), 1);
        for stage in -1..=5i64 {
            for bits in 0..4u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = match stage {
                    0 => i32::from(b(0)),
                    1 => {
                        if b(0) {
                            2
                        } else {
                            5
                        }
                    }
                    2 => i32::from(b(0)) * 3,
                    3 => i32::from(b(0)) * 4,
                    _ => -1,
                };
                assert_eq!(cp2_policy_load_plan(stage, b(0), b(1)), want);
                let want_save = match stage {
                    0 => i32::from(b(0)),
                    1 => i32::from(b(1)),
                    2 => i32::from(b(1)) * 2,
                    _ => -1,
                };
                assert_eq!(cp2_policy_save_plan(stage, b(0), b(1)), want_save);
            }
        }
        // Dispose boundary: state 6 (backends, super only) is valid
        // termination, 7 declines.
        assert_eq!(cp2_dispose_plan(0), 7);
        for state in 1..=5 {
            assert_eq!(cp2_dispose_plan(state), 6);
        }
        assert_eq!(cp2_dispose_plan(6), 4);
        assert_eq!(cp2_dispose_plan(7), -1);
        assert_eq!(cp2_dispose_plan(-1), -1);
    }
}
