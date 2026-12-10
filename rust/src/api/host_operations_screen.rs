//! Pure decisions from `core/screens/host_operations_screen.dart`. Only
//! flags, codes and counts cross; profile/route/label, log file/level/search,
//! refusal/output/diagnostic text, action id and URLs stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn hos_bound_reuse(has_target: bool, is_current: bool) -> bool {
    has_target && is_current
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_search_code(empty: bool) -> i64 {
    if empty { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_error_code(is_workspace: bool) -> i64 {
    if is_workspace { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_refusal_code(eq_unknown: bool, eq_busy: bool, eq_refused: bool) -> i64 {
    if eq_unknown {
        0
    } else if eq_busy {
        1
    } else if eq_refused {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_confirm_proceed(answer_true: bool, mounted: bool) -> bool {
    answer_true && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_update_proceed(has_eligibility: bool, may_start: bool) -> bool {
    has_eligibility && may_start
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_present_code(has: bool) -> i64 {
    if has { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_unmatched(has_receipt: bool, id_eq: bool) -> bool {
    !has_receipt || !id_eq
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_update_output_code(unmatched: bool, running: bool, verdict_code: i64) -> i64 {
    if unmatched && running {
        0
    } else {
        verdict_code + 1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_restart_shared_code(shared_count: i64) -> i64 {
    if shared_count > 1 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_action_output_code(running: bool, exit_zero: bool) -> i64 {
    if running {
        0
    } else if exit_zero {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_curator_output_code(paused: bool) -> i64 {
    if paused { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_share_proceed(consent: bool) -> bool {
    consent
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_share_code(redacted: bool) -> i64 {
    if redacted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_busy_disabled(busy: bool) -> bool {
    busy
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_update_disabled(busy: bool, may_update: bool) -> bool {
    busy || !may_update
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_running_code(running: bool) -> i64 {
    if running { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_selected(eq: bool) -> bool {
    eq
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_level_next_code(selected: bool) -> i64 {
    if selected { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_ready_code(has_ready: bool, ready: bool) -> i64 {
    if !has_ready {
        2
    } else if ready {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_paused_code(paused: bool) -> i64 {
    if paused { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_consent_value(has_value: bool, value: bool) -> bool {
    has_value && value
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_share_disabled(busy: bool, consent: bool) -> bool {
    busy || !consent
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_profile_fallback(has_profile: bool) -> bool {
    !has_profile
}
#[flutter_rust_bridge::frb(sync)]
pub fn hos_may_update(has_eligibility: bool, may_start: bool) -> bool {
    has_eligibility && may_start
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn hos_decisions() {
        assert!(hos_bound_reuse(true, true));
        assert!(!hos_bound_reuse(true, false));
        assert!(!hos_bound_reuse(false, true));
        assert_eq!(hos_search_code(true), 0);
        assert_eq!(hos_search_code(false), 1);
        assert_eq!(hos_error_code(true), 0);
        assert_eq!(hos_error_code(false), 1);
        assert_eq!(hos_refusal_code(true, true, true), 0);
        assert_eq!(hos_refusal_code(false, true, true), 1);
        assert_eq!(hos_refusal_code(false, false, true), 2);
        assert_eq!(hos_refusal_code(false, false, false), 3);
        assert!(hos_confirm_proceed(true, true));
        assert!(!hos_confirm_proceed(true, false));
        assert!(!hos_confirm_proceed(false, true));
        assert!(hos_update_proceed(true, true));
        assert!(!hos_update_proceed(false, true));
        assert!(!hos_update_proceed(true, false));
        assert_eq!(hos_present_code(true), 1);
        assert_eq!(hos_present_code(false), 0);
        assert!(hos_unmatched(false, true));
        assert!(hos_unmatched(true, false));
        assert!(!hos_unmatched(true, true));
        assert_eq!(hos_update_output_code(true, true, 4), 0);
        assert_eq!(hos_update_output_code(true, false, 4), 5);
        assert_eq!(hos_update_output_code(false, true, 0), 1);
        assert_eq!(hos_restart_shared_code(2), 1);
        assert_eq!(hos_restart_shared_code(1), 0);
        assert_eq!(hos_restart_shared_code(0), 0);
        assert_eq!(hos_action_output_code(true, true), 0);
        assert_eq!(hos_action_output_code(false, true), 1);
        assert_eq!(hos_action_output_code(false, false), 2);
        assert_eq!(hos_curator_output_code(true), 0);
        assert_eq!(hos_curator_output_code(false), 1);
        assert!(hos_share_proceed(true));
        assert!(!hos_share_proceed(false));
        assert_eq!(hos_share_code(true), 1);
        assert_eq!(hos_share_code(false), 0);
        assert!(hos_busy_disabled(true));
        assert!(!hos_busy_disabled(false));
        assert!(hos_update_disabled(true, true));
        assert!(hos_update_disabled(false, false));
        assert!(!hos_update_disabled(false, true));
        assert_eq!(hos_running_code(true), 1);
        assert_eq!(hos_running_code(false), 0);
        assert!(hos_selected(true));
        assert_eq!(hos_level_next_code(true), 1);
        assert_eq!(hos_level_next_code(false), 0);
        assert_eq!(hos_ready_code(true, true), 0);
        assert_eq!(hos_ready_code(true, false), 1);
        assert_eq!(hos_ready_code(false, true), 2);
        assert_eq!(hos_paused_code(true), 1);
        assert_eq!(hos_paused_code(false), 0);
        assert!(hos_consent_value(true, true));
        assert!(!hos_consent_value(false, true));
        assert!(!hos_consent_value(true, false));
        assert!(hos_share_disabled(true, true));
        assert!(hos_share_disabled(false, false));
        assert!(!hos_share_disabled(false, true));
        assert!(hos_profile_fallback(false));
        assert!(!hos_profile_fallback(true));
        assert!(hos_may_update(true, true));
        assert!(!hos_may_update(false, true));
    }
}
