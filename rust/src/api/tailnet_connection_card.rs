//! Tailnet connection card decisions from
//! `lib/core/widgets/tailnet_connection_card.dart`.
//!
//! Widget tree, l10n text, connection ids, control URL,
//! hostname, status text and the auth key (including its
//! masked form) stay Dart; only flags cross. The Dart side
//! computes each flag behind the original short-circuit
//! guards, so getters and equality checks run exactly when
//! the original ran them.

/// Current status: 0 unavailable, 1 the active service
/// status, 2 stopped.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_current_status_code(
    native_present: bool,
    has_service: bool,
    active_matches: bool,
) -> i64 {
    if !native_present || !has_service {
        0
    } else if active_matches {
        1
    } else {
        2
    }
}

/// Enable/disable guard: 0 proceed, 1 block silently.
/// Disabling is allowed without native support; enabling
/// is not.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_set_enabled_guard_code(busy: bool, enabled: bool, native_present: bool) -> i64 {
    i64::from(busy || (enabled && !native_present))
}

/// Start result: 0 disabled (no start attempted),
/// 1 running (clear the auth key through the manager),
/// 2 not running (re-read the connection).
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_start_result_code(enabled: bool, is_running: bool) -> i64 {
    if !enabled {
        0
    } else if is_running {
        1
    } else {
        2
    }
}

/// Post-await completion: 0 drop (no setState/notify),
/// 1 apply + clear the auth-key field + notify,
/// 2 apply + notify, 3 apply without notify. The enable
/// flow notifies even when not running; retry does not.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_completion_code(
    mounted: bool,
    is_running: bool,
    notify_when_not_running: bool,
) -> i64 {
    if !mounted {
        0
    } else if is_running {
        1
    } else if notify_when_not_running {
        2
    } else {
        3
    }
}

/// Forget guard after the dialog: 0 proceed, 1 abort.
/// A dismissed dialog (confirmed not true) aborts.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_forget_guard_code(confirmed_true: bool, mounted: bool, busy: bool) -> i64 {
    i64::from(!confirmed_true || !mounted || busy)
}

/// Enable toggle: 0 onChanged null, 1 _setEnabled. An
/// unsupported reason blocks even turning off, but absent
/// native support still allows turning an enabled
/// connection off.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_toggle_code(
    has_unsupported_reason: bool,
    busy: bool,
    supported: bool,
    enabled: bool,
) -> i64 {
    i64::from(!(has_unsupported_reason || busy || (!supported && !enabled)))
}

/// Credential/settings fields: 0 disabled, 1 editable.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_fields_editable_code(supported: bool, enabled: bool, busy: bool) -> i64 {
    i64::from(supported && !enabled && !busy)
}

/// Retry button: 0 hidden, 1 shown disabled,
/// 2 shown pressable.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_retry_build_code(
    enabled: bool,
    is_running: bool,
    supported: bool,
    busy: bool,
) -> i64 {
    if !enabled || is_running {
        0
    } else if supported && !busy {
        2
    } else {
        1
    }
}

/// Forget button: 0 hidden, 1 shown disabled,
/// 2 shown pressable. Shown when enabled or an auth key
/// is stored.
#[flutter_rust_bridge::frb(sync)]
pub fn tcc_forget_build_code(
    enabled: bool,
    has_auth_key: bool,
    supported: bool,
    busy: bool,
) -> i64 {
    if !enabled && !has_auth_key {
        0
    } else if supported && !busy {
        2
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tcc_codes() {
        // Unavailable wins over an active match.
        assert_eq!(tcc_current_status_code(false, true, true), 0);
        assert_eq!(tcc_current_status_code(true, false, true), 0);
        assert_eq!(tcc_current_status_code(false, false, false), 0);
        assert_eq!(tcc_current_status_code(true, true, true), 1);
        assert_eq!(tcc_current_status_code(true, true, false), 2);

        // Busy blocks both ways; absent native blocks only enable.
        assert_eq!(tcc_set_enabled_guard_code(true, false, true), 1);
        assert_eq!(tcc_set_enabled_guard_code(true, true, false), 1);
        assert_eq!(tcc_set_enabled_guard_code(false, true, false), 1);
        assert_eq!(tcc_set_enabled_guard_code(false, false, false), 0);
        assert_eq!(tcc_set_enabled_guard_code(false, true, true), 0);
        assert_eq!(tcc_set_enabled_guard_code(false, false, true), 0);

        // Disabled never starts, even if a stale running flag leaks.
        assert_eq!(tcc_start_result_code(false, true), 0);
        assert_eq!(tcc_start_result_code(false, false), 0);
        assert_eq!(tcc_start_result_code(true, true), 1);
        assert_eq!(tcc_start_result_code(true, false), 2);

        // Unmounted drops; running clears+notifies in both flows.
        assert_eq!(tcc_completion_code(false, true, true), 0);
        assert_eq!(tcc_completion_code(false, false, false), 0);
        assert_eq!(tcc_completion_code(true, true, true), 1);
        assert_eq!(tcc_completion_code(true, true, false), 1);
        assert_eq!(tcc_completion_code(true, false, true), 2);
        assert_eq!(tcc_completion_code(true, false, false), 3);

        // Forget needs confirmed + mounted + not busy.
        assert_eq!(tcc_forget_guard_code(false, true, false), 1);
        assert_eq!(tcc_forget_guard_code(true, false, false), 1);
        assert_eq!(tcc_forget_guard_code(true, true, true), 1);
        assert_eq!(tcc_forget_guard_code(true, true, false), 0);

        // Unsupported reason blocks even turning off; absent
        // native still allows turning off.
        assert_eq!(tcc_toggle_code(true, false, true, true), 0);
        assert_eq!(tcc_toggle_code(false, true, true, false), 0);
        assert_eq!(tcc_toggle_code(false, false, false, false), 0);
        assert_eq!(tcc_toggle_code(false, false, false, true), 1);
        assert_eq!(tcc_toggle_code(false, false, true, false), 1);
        assert_eq!(tcc_toggle_code(false, false, true, true), 1);

        // Fields editable only supported + disabled + idle.
        assert_eq!(tcc_fields_editable_code(true, false, false), 1);
        assert_eq!(tcc_fields_editable_code(false, false, false), 0);
        assert_eq!(tcc_fields_editable_code(true, true, false), 0);
        assert_eq!(tcc_fields_editable_code(true, false, true), 0);

        // Retry only for enabled + not running.
        assert_eq!(tcc_retry_build_code(false, false, true, false), 0);
        assert_eq!(tcc_retry_build_code(true, true, true, false), 0);
        assert_eq!(tcc_retry_build_code(true, false, true, false), 2);
        assert_eq!(tcc_retry_build_code(true, false, false, false), 1);
        assert_eq!(tcc_retry_build_code(true, false, true, true), 1);

        // Forget shown when enabled or a key is stored.
        assert_eq!(tcc_forget_build_code(false, false, true, false), 0);
        assert_eq!(tcc_forget_build_code(true, false, true, false), 2);
        assert_eq!(tcc_forget_build_code(false, true, true, false), 2);
        assert_eq!(tcc_forget_build_code(true, true, false, false), 1);
        assert_eq!(tcc_forget_build_code(false, true, true, true), 1);
    }
}
