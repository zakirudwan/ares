//! Pure decisions from `nextgen_home.dart`. Only flags and codes cross
//! the bridge; ids, names, content and secrets stay in Dart.

/// Foreground: resumed, or inactive off Windows.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_foreground(resumed: bool, inactive: bool, windows: bool) -> bool {
    resumed || (!windows && inactive)
}

/// Lifecycle transition: same, to background, to foreground.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_lifecycle_code(was_foreground: bool, foreground: bool) -> i64 {
    if was_foreground == foreground {
        0
    } else if foreground {
        2
    } else {
        1
    }
}

/// Pending provider restore is refused unless every gate passes.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_oauth_restore_refused(
    mounted: bool,
    foreground: bool,
    gateway_present: bool,
    disposed: bool,
    flow_present: bool,
    has_mounted_flow: bool,
    navigator_present: bool,
) -> bool {
    !mounted
        || !foreground
        || !gateway_present
        || disposed
        || !flow_present
        || has_mounted_flow
        || !navigator_present
}

/// Join the in-flight local recovery for the same gateway.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_recovery_join(flight_present: bool, identical: bool) -> bool {
    flight_present && identical
}

/// Local recovery ownership.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_recovery_owns(
    mounted: bool,
    generation_current: bool,
    identical: bool,
    disposed: bool,
) -> bool {
    mounted && generation_current && identical && !disposed
}

/// A healthy connected socket is left alone on implicit recovery.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_recovery_skip_healthy(explicit: bool, connected: bool, matches: bool) -> bool {
    !explicit && connected && matches
}

/// Healthy endpoint: unhealthy, healthy needs retry, healthy connected.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_recovery_healthy_code(healthy: bool, connected: bool) -> i64 {
    if !healthy {
        0
    } else if connected {
        2
    } else {
        1
    }
}

/// Recovery bind outcome: ok, stopped, failure text.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_recovery_failure_code(failure_present: bool, updated_present: bool) -> i64 {
    if failure_present {
        2
    } else if updated_present {
        0
    } else {
        1
    }
}

/// Any running chat holds turn-active.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_turn_active(current: bool, retained_any: bool) -> bool {
    current || retained_any
}

/// Local gateways are considered only for a running local build.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_local_bind(local_build: bool, running: bool) -> bool {
    local_build && running
}

/// Connection request: ignore, pop to first, switch.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_connection_request_code(
    id_present: bool,
    connections_present: bool,
    same_id: bool,
) -> i64 {
    if !id_present || !connections_present {
        0
    } else if same_id {
        1
    } else {
        2
    }
}

/// Open target scope: missing, scope rejected, scope resolved, no scope.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_open_scope_code(
    saved_present: bool,
    scope_present: bool,
    resolved_present: bool,
    fresh_resolved_present: bool,
) -> i64 {
    if !saved_present {
        0
    } else if scope_present {
        if resolved_present && fresh_resolved_present {
            2
        } else {
            1
        }
    } else {
        3
    }
}

/// Profile candidate: saved, copy with profile, rejected.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_profile_candidate_code(has_profile: bool, same_profile: bool, supports: bool) -> i64 {
    if !has_profile || same_profile {
        0
    } else if supports {
        1
    } else {
        2
    }
}

/// Origin binding check is needed when either binding is present.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_origin_check_needed(binding_present: bool, mutation_present: bool) -> bool {
    binding_present || mutation_present
}

/// Origin check rejects on any mismatch or missing fresh candidate.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_origin_rejected(
    candidate_matches: bool,
    fresh_present: bool,
    fresh_matches: bool,
) -> bool {
    !candidate_matches || !fresh_present || !fresh_matches
}

/// Pending target source: none, open request, notification answer.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_pending_target_code(request_present: bool, answer_present: bool) -> i64 {
    if request_present {
        1
    } else if answer_present {
        2
    } else {
        0
    }
}

/// Open request already shows the exact current gateway.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_open_current(current_present: bool, same_id: bool, same_access: bool) -> bool {
    current_present && same_id && same_access
}

/// A retained gateway owns a notification answer.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_retained_answer_match(disposed: bool, current_for: bool, contains: bool) -> bool {
    !disposed && current_for && contains
}

/// Answering a retained request is refused unless still owned.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_answer_retained_refused(
    mounted: bool,
    disposed: bool,
    current_for: bool,
    request_present: bool,
) -> bool {
    !mounted || disposed || !current_for || !request_present
}

/// Persist a profile switch before activating the target.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_activate_persist(saved_present: bool, supports: bool, profile_differs: bool) -> bool {
    saved_present && supports && profile_differs
}

/// Activation continuation refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_activate_refused(mounted: bool, generation_current: bool, reload_current: bool) -> bool {
    !mounted || !generation_current || !reload_current
}

/// A retained gateway stays valid.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_retained_valid(
    saved_present: bool,
    disposed: bool,
    draft_current: bool,
    supports: bool,
    same_access: bool,
) -> bool {
    saved_present && !disposed && draft_current && supports && same_access
}

/// Settled retained gateways to evict beyond the cap.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_evict_excess(settled_count: i64, max_settled: i64) -> i64 {
    if settled_count > max_settled {
        settled_count - max_settled
    } else {
        0
    }
}

/// Parked open-request notification refusal after revalidation.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_parked_notify_refused(
    mounted: bool,
    foreground: bool,
    turn_current: bool,
    disposed: bool,
    retained: bool,
) -> bool {
    !mounted || foreground || !turn_current || disposed || !retained
}

/// Parked request notification refusal.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn nh_parked_request_refused(
    foreground: bool,
    mounted: bool,
    disposed: bool,
    retained: bool,
    posted_present: bool,
    open_present: bool,
    input_present: bool,
    remembered: bool,
) -> bool {
    foreground
        || !mounted
        || disposed
        || !retained
        || posted_present
        || !open_present
        || !input_present
        || !remembered
}

/// Reply notification: send, foreground, interrupted, server push.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_reply_skip_code(foreground: bool, interrupted: bool, delivers: bool) -> i64 {
    if foreground {
        1
    } else if interrupted {
        2
    } else if delivers {
        3
    } else {
        0
    }
}

/// Tailnet start: proceed, already fine, refused.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_tailnet_start_code(enabled: bool, mounted: bool, generation_current: bool) -> i64 {
    if !enabled {
        1
    } else if !mounted || !generation_current {
        2
    } else {
        0
    }
}

/// Reload pick is the pending target only without an explicit select.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_reload_pending_pick(select_present: bool, pending_present: bool) -> bool {
    !select_present && pending_present
}

/// Automatic primary routing is not a last-used choice.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_automatic_primary(
    explicit_present: bool,
    pick_present: bool,
    pick_is_primary: bool,
    gateway_present: bool,
    started_on_primary: bool,
) -> bool {
    !explicit_present
        && pick_present
        && pick_is_primary
        && (!gateway_present || started_on_primary)
}

/// Local connection needs resume when its endpoint is not live.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_use_local_resume(is_local: bool, matches_live: bool) -> bool {
    is_local && !matches_live
}

/// Reusing the current gateway unchanged.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_use_same(
    force: bool,
    current_present: bool,
    same_id: bool,
    same_access: bool,
) -> bool {
    !force && current_present && same_id && same_access
}

/// A retained gateway can be reused.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_reused_valid(disposed: bool, draft_current: bool, same_access: bool) -> bool {
    !disposed && draft_current && same_access
}

/// Retain the current gateway as a sibling profile runtime.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_retain_current(
    revoke_siblings: bool,
    same_id: bool,
    slot_differs: bool,
    supports: bool,
    draft_current: bool,
    has_open_work: bool,
    same_server_access: bool,
) -> bool {
    !revoke_siblings
        && same_id
        && slot_differs
        && supports
        && draft_current
        && has_open_work
        && same_server_access
}

/// Profile switch refusal.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_switch_profile_refused(
    gateway_present: bool,
    supports: bool,
    same_profile: bool,
) -> bool {
    !gateway_present || !supports || same_profile
}

/// Root view: tailnet recovery, load error, loading, local resume,
/// connect, main.
#[flutter_rust_bridge::frb(sync)]
pub fn nh_build_view_code(
    tailnet_present: bool,
    load_error_present: bool,
    connections_present: bool,
    pending_local_present: bool,
    gateway_present: bool,
) -> i64 {
    if tailnet_present {
        0
    } else if load_error_present {
        1
    } else if !connections_present {
        2
    } else if pending_local_present {
        3
    } else if !gateway_present {
        4
    } else {
        5
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bools() {
        assert!(nh_foreground(false, true, false));
        assert!(!nh_foreground(false, true, true));
        assert!(nh_oauth_restore_refused(true, true, true, false, true, false, false));
        assert!(!nh_oauth_restore_refused(true, true, true, false, true, false, true));
        assert!(nh_recovery_join(true, true));
        assert!(nh_recovery_owns(true, true, true, false));
        assert!(nh_recovery_skip_healthy(false, true, true));
        assert!(nh_turn_active(false, true));
        assert!(nh_local_bind(true, true));
        assert!(nh_origin_check_needed(false, true));
        assert!(nh_origin_rejected(true, false, true));
        assert!(nh_open_current(true, true, true));
        assert!(nh_retained_answer_match(false, true, true));
        assert!(!nh_answer_retained_refused(true, false, true, true));
        assert!(nh_answer_retained_refused(true, false, true, false));
        assert!(nh_activate_persist(true, true, true));
        assert!(nh_activate_refused(true, true, false));
        assert!(nh_retained_valid(true, false, true, true, true));
        assert!(nh_parked_notify_refused(true, true, true, false, true));
        assert!(nh_parked_request_refused(
            false, true, false, true, false, true, true, false
        ));
        assert!(nh_reload_pending_pick(false, true));
        assert!(nh_automatic_primary(false, true, true, false, false));
        assert!(nh_use_local_resume(true, false));
        assert!(nh_use_same(false, true, true, true));
        assert!(nh_reused_valid(false, true, true));
        assert!(nh_retain_current(false, true, true, true, true, true, true));
        assert!(nh_switch_profile_refused(true, true, true));
    }

    #[test]
    fn codes() {
        assert_eq!(nh_lifecycle_code(true, true), 0);
        assert_eq!(nh_lifecycle_code(true, false), 1);
        assert_eq!(nh_lifecycle_code(false, true), 2);
        assert_eq!(nh_recovery_healthy_code(false, true), 0);
        assert_eq!(nh_recovery_healthy_code(true, false), 1);
        assert_eq!(nh_recovery_failure_code(false, false), 1);
        assert_eq!(nh_recovery_failure_code(true, false), 2);
        assert_eq!(nh_connection_request_code(true, true, true), 1);
        assert_eq!(nh_connection_request_code(true, true, false), 2);
        assert_eq!(nh_open_scope_code(true, true, true, false), 1);
        assert_eq!(nh_open_scope_code(true, false, false, false), 3);
        assert_eq!(nh_profile_candidate_code(true, false, true), 1);
        assert_eq!(nh_profile_candidate_code(true, false, false), 2);
        assert_eq!(nh_pending_target_code(false, true), 2);
        assert_eq!(nh_evict_excess(5, 2), 3);
        assert_eq!(nh_evict_excess(1, 2), 0);
        assert_eq!(nh_reply_skip_code(false, false, true), 3);
        assert_eq!(nh_reply_skip_code(false, false, false), 0);
        assert_eq!(nh_tailnet_start_code(false, false, false), 1);
        assert_eq!(nh_tailnet_start_code(true, true, true), 0);
        assert_eq!(nh_build_view_code(false, false, true, false, false), 4);
        assert_eq!(nh_build_view_code(false, false, true, false, true), 5);
    }
}

// NH2 lifecycle plans: flag/count/code only across the bridge;
// text, ids, tokens, paths and doubles stay in Dart. -1 = decline.
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_reload_plan(
    mounted: bool,
    generation_same: bool,
    has_pending_target: bool,
    tailnet_enabled: bool,
    tailnet_started: bool,
) -> i32 {
    if !mounted {
        0
    } else if !generation_same && tailnet_started {
        3
    } else if !generation_same {
        0
    } else if tailnet_enabled && !tailnet_started {
        2
    } else if has_pending_target {
        1
    } else {
        4
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_reload_error_plan(mounted: bool, generation_same: bool, has_list: bool) -> i32 {
    let _ = has_list;
    if mounted && generation_same {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_switch_plan(
    same_id: bool,
    retain_current: bool,
    has_current: bool,
    revoke_siblings: bool,
    remember: bool,
    is_local: bool,
) -> i32 {
    (if retain_current && has_current { 1 } else { 0 })
        | (if revoke_siblings { 2 } else { 0 })
        | (if remember { 4 } else { 0 })
        | (if is_local { 8 } else { 0 })
        | (if has_current && !same_id { 16 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_retained_prune_plan(
    valid: bool,
    settled: bool,
    has_open_work: bool,
    overflow_count: i64,
) -> i32 {
    if overflow_count < 0 {
        return -1;
    }
    (if valid { 0 } else { 1 })
        | (if valid && settled && !has_open_work && overflow_count > 0 {
            2
        } else {
            0
        })
        | (if has_open_work { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_parked_request_plan(
    has_open_work: bool,
    awaits_answer: bool,
    posted_present: bool,
    still_needed: bool,
) -> i32 {
    let _ = has_open_work;
    if still_needed && awaits_answer {
        0
    } else if posted_present && !still_needed {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_profile_switch_plan(
    has_target: bool,
    tailnet_enabled: bool,
    mounted: bool,
    generation_same: bool,
    updated_present: bool,
) -> i32 {
    let _ = tailnet_enabled;
    if !mounted || !generation_same || !updated_present {
        0
    } else if has_target {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_connect_flow_plan(has_existing: bool, saved_present: bool, mounted: bool) -> i32 {
    let _ = has_existing;
    if !mounted {
        2
    } else if saved_present {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_local_resume_plan(
    mounted: bool,
    generation_same: bool,
    updated_present: bool,
    list_present: bool,
) -> i32 {
    if !mounted || !generation_same {
        0
    } else if updated_present && list_present {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_sign_out_plan(
    is_local: bool,
    same_gateway: bool,
    has_headers: bool,
    delete_ok: bool,
) -> i32 {
    1 | 2
        | (if is_local { 4 } else { 0 })
        | (if !is_local && same_gateway && has_headers {
            8
        } else {
            0
        })
        | (if delete_ok { 16 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn nh2_lifecycle_plan(
    resumed: bool,
    paused: bool,
    has_gateway: bool,
    parked_count: i64,
) -> i32 {
    if parked_count < 0 {
        return -1;
    }
    let _ = paused;
    (if resumed { 1 } else { 0 })
        | (if resumed && has_gateway { 2 } else { 0 })
        | (if resumed { 4 } else { 0 })
}
#[cfg(test)]
mod nh2_batch_tests {
    use super::*;
    #[test]
    fn nh2_plans_match_spec() {
        assert_eq!(nh2_reload_plan(false, true, false, false, false), 0);
        assert_eq!(nh2_reload_plan(true, true, true, false, false), 1);
        assert_eq!(nh2_reload_plan(true, true, false, true, false), 2);
        assert_eq!(nh2_reload_plan(true, false, false, true, true), 3);
        assert_eq!(nh2_reload_plan(true, true, false, false, false), 4);
        assert_eq!(nh2_reload_error_plan(true, true, false), 1);
        assert_eq!(nh2_reload_error_plan(false, true, true), 0);
        assert_eq!(nh2_reload_error_plan(true, false, true), 0);
        assert_eq!(nh2_switch_plan(true, true, true, false, true, false), 5);
        assert_eq!(nh2_switch_plan(false, false, true, true, false, true), 26);
        assert_eq!(nh2_switch_plan(false, false, false, false, false, false), 0);
        assert_eq!(nh2_retained_prune_plan(false, false, true, 0), 5);
        assert_eq!(nh2_retained_prune_plan(true, true, false, 1), 2);
        assert_eq!(nh2_retained_prune_plan(true, false, true, 1), 4);
        assert_eq!(nh2_retained_prune_plan(true, true, false, -1), -1);
        assert_eq!(nh2_parked_request_plan(true, true, false, true), 0);
        assert_eq!(nh2_parked_request_plan(true, false, true, false), 1);
        assert_eq!(nh2_parked_request_plan(false, false, false, false), 2);
        assert_eq!(nh2_profile_switch_plan(true, false, false, true, true), 0);
        assert_eq!(nh2_profile_switch_plan(true, false, true, true, true), 1);
        assert_eq!(nh2_profile_switch_plan(false, true, true, true, true), 2);
        assert_eq!(nh2_connect_flow_plan(false, false, true), 0);
        assert_eq!(nh2_connect_flow_plan(true, true, true), 1);
        assert_eq!(nh2_connect_flow_plan(false, false, false), 2);
        assert_eq!(nh2_local_resume_plan(false, true, true, true), 0);
        assert_eq!(nh2_local_resume_plan(true, true, true, true), 1);
        assert_eq!(nh2_local_resume_plan(true, true, false, false), 2);
        assert_eq!(nh2_sign_out_plan(true, false, false, true), 23);
        assert_eq!(nh2_sign_out_plan(false, true, true, true), 27);
        assert_eq!(nh2_sign_out_plan(false, false, false, false), 3);
        assert_eq!(nh2_lifecycle_plan(true, false, true, 2), 7);
        assert_eq!(nh2_lifecycle_plan(false, true, true, 2), 0);
        assert_eq!(nh2_lifecycle_plan(true, false, false, -1), -1);
    }
}
