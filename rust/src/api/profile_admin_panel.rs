//! Pure decisions from `profile_admin_panel.dart`.
//! Only flags, codes and counts cross; labels, profile ids, env values,
//! secrets, hook urls, QR payloads and backup bytes stay in Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn pap_error_code(unsupported: bool, denied: bool, stale: bool, invalid: bool) -> i64 {
    if unsupported { 1 } else if denied { 2 } else if stale { 3 } else if invalid { 4 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_run_refused(busy: bool) -> bool { busy }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_step_continue(ok: bool, mounted: bool) -> bool { ok && mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_channel_field_secret(has_list_value: bool) -> bool { !has_list_value }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_yes_no_valid(is_yes: bool, is_no: bool) -> bool { is_yes || is_no }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_yes_selected(is_yes: bool) -> bool { is_yes }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_env_include(nonempty: bool, changed: bool, in_clear_list: bool) -> bool {
    nonempty && changed && !in_clear_list
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_hot_message_code(hot: bool) -> i64 { if hot { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_delivery_code(is_agent: bool, is_direct: bool) -> i64 {
    if is_agent { 1 } else if is_direct { 2 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn pap_choice_label_code(is_yes: bool, is_no: bool, is_generic: bool, is_log: bool, is_email: bool, is_github_comment: bool, is_agent: bool, is_direct: bool) -> i64 {
    if is_yes { 1 } else if is_no { 2 } else if is_generic { 3 } else if is_log { 4 }
    else if is_email { 5 } else if is_github_comment { 6 } else if is_agent { 7 }
    else if is_direct { 8 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn pap_channel_state_code(pending_restart: bool, unknown: bool, connected: bool, disconnected: bool, disabled: bool, enabled: bool, running: bool, stopped: bool, error: bool, not_configured: bool, configured: bool, startup_failed: bool, gateway_stopped: bool, connecting: bool, retrying: bool, fatal: bool) -> i64 {
    if pending_restart { 1 } else if unknown { 2 } else if connected { 3 }
    else if disconnected { 4 } else if disabled { 5 } else if enabled { 6 }
    else if running { 7 } else if stopped { 8 } else if error { 9 }
    else if not_configured { 10 } else if configured { 11 }
    else if startup_failed { 12 } else if gateway_stopped { 13 }
    else if connecting { 14 } else if retrying { 15 } else if fatal { 16 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_secret_row_code(has_secret: bool, show: bool) -> i64 {
    if !has_secret { 0 } else if show { 2 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_editor_field_code(has_choices: bool) -> i64 { if has_choices { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_field_max_length(lines: i64) -> i64 { if lines > 1 { 131072 } else { 8192 } }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_rename_code(is_default: bool) -> i64 { if is_default { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_delete_shown(is_default: bool) -> bool { !is_default }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_delete_confirm_ok(matches: bool) -> bool { matches }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_pair_row_code(pending: bool, request_valid: bool) -> i64 {
    if pending && !request_valid { 0 } else if pending { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_pairs_empty(count: i64) -> bool { count == 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_telegram_code(has_setup: bool) -> i64 { if has_setup { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_telegram_apply_code(ready: bool, needs_restart: bool) -> i64 {
    if !ready { 0 } else if needs_restart { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_hooks_code(has_hooks: bool, enabled: bool) -> i64 {
    if !has_hooks { 0 } else if !enabled { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_hook_action_code(delete: bool, route_enabled: bool) -> i64 {
    if delete { 1 } else if route_enabled { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_backup_code(has_backup: bool, has_completed: bool) -> i64 {
    if has_completed { 2 } else if has_backup { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn pap_backup_done_code(done: bool) -> i64 { if done { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_save_result_code(saved: bool) -> i64 { if saved { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_qr_side(module_count: i64) -> i64 { module_count + 8 }
#[flutter_rust_bridge::frb(sync)]
pub fn pap_qr_repaint(same_image: bool) -> bool { !same_image }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn precedence() {
        assert_eq!(pap_error_code(true, true, true, true), 1);
        assert_eq!(pap_error_code(false, false, false, false), 0);
        assert!(!pap_env_include(true, true, true));
        assert!(pap_env_include(true, true, false));
        assert_eq!(pap_secret_row_code(true, false), 1);
        assert_eq!(pap_secret_row_code(false, true), 0);
        assert_eq!(pap_pair_row_code(true, false), 0);
        assert_eq!(pap_field_max_length(7), 131072);
        assert_eq!(pap_field_max_length(1), 8192);
        assert!(!pap_delete_shown(true));
        assert_eq!(pap_qr_side(25), 33);
    }
}
