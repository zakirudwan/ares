//! Gateway turn coordinator decisions. Dart keeps the reducer, socket,
//! journal, maps, callbacks and originals as fallback. No string crosses:
//! identity equality, identical checks, error types and prefix markers are
//! computed in Dart into flags; only flags, codes, counts and byte lengths
//! cross. Secrets and content never cross.

/// Listener removable: current present and token identical.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_listener_removable(current_present: bool, token_identical: bool) -> bool {
    current_present && token_identical
}

/// Coordinator has an active turn: states retained and transport live.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_coordinator_active(state_count: i64, client_connected: bool) -> bool {
    state_count > 0 && client_connected
}

/// Any coordinator active.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_any_active(active_flags: Vec<bool>) -> bool {
    active_flags.iter().any(|flag| *flag)
}

/// Open generation still current and registry not closed.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_open_generation_ok(
    closed: bool,
    registry_generation: i64,
    requested_registry_generation: i64,
    session_generation: i64,
    requested_session_generation: i64,
) -> bool {
    !closed
        && registry_generation == requested_registry_generation
        && session_generation == requested_session_generation
}

/// Next generation, declining on overflow to the Dart original.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_next_generation(current: i64) -> Option<i64> {
    current.checked_add(1)
}

/// Fresh socket was already leased.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_socket_reused(already_leased: bool) -> bool {
    already_leased
}

/// Admission revoked: code -1 absent, 0 false, 1 true; only 0 revokes.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_admission_revoked(may_submit_code: i32) -> bool {
    may_submit_code == 0
}

/// stateFor source: 0 local, 1 poisoned, 2 null.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_state_for_source(local_present: bool, poisoned_id_equal: bool) -> i32 {
    if local_present {
        0
    } else if poisoned_id_equal {
        1
    } else {
        2
    }
}

/// Retained event count, declining on overflow.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_retained_event_count(event_counts: Vec<i64>) -> Option<i64> {
    event_counts
        .iter()
        .try_fold(0i64, |total, count| total.checked_add(*count))
}

/// Retained snapshot count from present flags.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_retained_snapshot_count(present_flags: Vec<bool>) -> i64 {
    present_flags.iter().filter(|flag| **flag).count() as i64
}

/// Transport gate: 0 ready, 1 open fresh transport, 2 attachments rejected
/// because the transport is not ready.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_transport_gate(
    client_connected: bool,
    runtime_present: bool,
    attachments_present: bool,
) -> i32 {
    let ready = client_connected && runtime_present;
    if ready {
        0
    } else if attachments_present {
        2
    } else {
        1
    }
}

/// Prompt byte length within the negotiated limit.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_prompt_within_limit(prompt_bytes: i64, max_prompt_bytes: i64) -> bool {
    prompt_bytes <= max_prompt_bytes
}

/// New client turn id canonical and unused.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_new_client_turn_id_ok(
    canonical_ok: bool,
    in_active: bool,
    in_tombstones: bool,
) -> bool {
    canonical_ok && !in_active && !in_tombstones
}

/// Same client still connected, so reconcile is possible.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_can_reconcile_same_client(same_client: bool, connected: bool) -> bool {
    same_client && connected
}

/// Submit error action: 0 rejected-detach, 1 uncertain-reconcile,
/// 2 uncertain-rethrow, 3 protocol violation.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_submit_error_action(
    is_json_rpc: bool,
    ambiguous: bool,
    is_coordinator_exception: bool,
    is_io: bool,
    is_timeout: bool,
    can_reconcile: bool,
) -> i32 {
    if is_json_rpc && !ambiguous {
        0
    } else if (is_json_rpc && ambiguous) || is_coordinator_exception || is_io || is_timeout {
        if can_reconcile {
            1
        } else {
            2
        }
    } else {
        3
    }
}

/// Ack action: 0 apply, 1 reconcile uncertain, 2 throw invalid,
/// 3 protocol violation.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_ack_action(ack_present: bool, ack_id_equal: bool, can_reconcile: bool) -> i32 {
    if !ack_present {
        if can_reconcile {
            1
        } else {
            2
        }
    } else if !ack_id_equal {
        3
    } else {
        0
    }
}

/// Required action code is reconcile (none 0, reconcile 1, stop 2).
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_action_is_reconcile(required_action_code: i32) -> bool {
    required_action_code == 1
}

/// Announce an uncertain submission to its observer.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_should_announce_uncertain(
    current_present: bool,
    ack_uncertain: bool,
) -> bool {
    current_present && ack_uncertain
}

/// Stage input valid; data URL prefix and marker are Dart flags.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_stage_input_ok(
    client_id_ok: bool,
    name_ok: bool,
    byte_length: i64,
    media_type_ok: bool,
    data_url_prefix_ok: bool,
    data_url_base64_marker_ok: bool,
) -> bool {
    client_id_ok
        && name_ok
        && byte_length > 0
        && media_type_ok
        && data_url_prefix_ok
        && data_url_base64_marker_ok
}

/// Attachment method code: image 0, file 1.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_attachment_method_code(kind_code: i32) -> i32 {
    kind_code
}

/// Stage limits; a null limit declines to the Dart original so its deref
/// throw surface is unchanged.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_stage_within_limits(
    byte_length: i64,
    item_limit: i64,
    staged_count: i64,
    max_attachments: Option<i64>,
    staged_bytes: i64,
    max_registry_bytes: Option<i64>,
) -> Option<bool> {
    if byte_length > item_limit {
        return Some(false);
    }
    let max_attachments = max_attachments?;
    if staged_count >= max_attachments {
        return Some(false);
    }
    let max_registry_bytes = max_registry_bytes?;
    Some(i128::from(staged_bytes) + i128::from(byte_length) <= i128::from(max_registry_bytes))
}

/// Staged receipt already present.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_staged_receipt_conflict(already_staged: bool) -> bool {
    already_staged
}

/// Detach result accepted.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_detach_result_ok(detached_true: bool, attachment_id_equal: bool) -> bool {
    detached_true && attachment_id_equal
}

/// Interrupt allowed on a live, non-terminal, non-fail-closed state.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_interrupt_allowed(
    client_present: bool,
    connected: bool,
    runtime_present: bool,
    state_present: bool,
    is_terminal: bool,
    is_fail_closed: bool,
) -> bool {
    client_present
        && connected
        && runtime_present
        && state_present
        && !is_terminal
        && !is_fail_closed
}

/// Interrupt id kind: 0 turn id, 1 client turn id.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_interrupt_id_kind(turn_id_present: bool) -> i32 {
    if turn_id_present {
        0
    } else {
        1
    }
}

/// Selected mobile UUID check passed.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_mobile_uuid_ok(generated: bool, selected_check_ok: bool) -> bool {
    let _ = generated;
    selected_check_ok
}

/// Clean absence of the recovery contract. Failure codes follow the Dart
/// enum order; unsupportedCapability is 2.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_clean_absence(failure_code: i32, lacks_cleanly: bool) -> bool {
    failure_code == 2 && lacks_cleanly
}

/// Minimum binding version after a previous binding; None when there is no
/// previous binding or on overflow (the wrapper knows which).
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_minimum_binding_version(
    previous_present: bool,
    previous_version: i64,
) -> Option<i64> {
    if previous_present {
        previous_version.checked_add(1)
    } else {
        None
    }
}

/// Binding present and capability supported.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_binding_ok(binding_present: bool, capability_supported: bool) -> bool {
    binding_present && capability_supported
}

/// Unsupported ready failure code: 2 unsupportedCapability,
/// 3 unsupportedCapabilityWithPendingTurns.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_unsupported_ready_failure_code(
    previous_present: bool,
    non_terminal_count: i64,
    ack_uncertain_count: i64,
    failure_count: i64,
) -> i32 {
    if previous_present && (non_terminal_count > 0 || ack_uncertain_count > 0 || failure_count > 0)
    {
        3
    } else {
        2
    }
}

/// Recovery observer registered for a live, unfailed entry.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_recovery_observer_registered(
    on_state_present: bool,
    failure_present: bool,
    is_terminal: bool,
) -> bool {
    on_state_present && !failure_present && !is_terminal
}

/// Reconcile error action: 0 rethrow, 1 turn unknown, 2 replay pruned,
/// 3 protocol violation.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_reconcile_error_action(
    is_connection_closed: bool,
    is_timeout_message: bool,
    is_turn_unknown: bool,
    is_replay_pruned: bool,
) -> i32 {
    if is_connection_closed || is_timeout_message {
        0
    } else if is_turn_unknown {
        1
    } else if is_replay_pruned {
        2
    } else {
        3
    }
}

/// Reconcile page byte length within the negotiated limit.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_reconcile_page_bytes_ok(page_bytes: i64, max_page_bytes: i64) -> bool {
    page_bytes <= max_page_bytes
}

/// Reconcile page shape valid; a null event limit declines to Dart.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_reconcile_page_ok(
    page_present: bool,
    event_count: i64,
    max_events: Option<i64>,
    has_more: bool,
    next_after_seq: i64,
    cursor: i64,
) -> Option<bool> {
    if !page_present {
        return Some(false);
    }
    let max_events = max_events?;
    Some(event_count <= max_events && !(has_more && next_after_seq <= cursor))
}

/// Persist after reconcile when the durable cursor advanced.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_reconcile_should_persist(
    durable_cursor_present: bool,
    last_seq: i64,
    durable_last_seq: i64,
) -> bool {
    !durable_cursor_present || last_seq >= durable_last_seq
}

/// Live event action: 0 ignore, 1 fail protocol, 2 process.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_live_event_action(
    same_client: bool,
    runtime_present: bool,
    session_id_equal: bool,
    parsed_present: bool,
    type_allowed: bool,
    client_turn_found: bool,
    state_present: bool,
) -> i32 {
    if !same_client || !runtime_present || !session_id_equal {
        0
    } else if !parsed_present {
        if type_allowed {
            1
        } else {
            0
        }
    } else if !client_turn_found || !state_present {
        1
    } else {
        2
    }
}

/// Observe a live message event.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_should_observe_live_message(
    last_seq: i64,
    previous_seq: i64,
    is_fail_closed: bool,
    is_message_type: bool,
) -> bool {
    last_seq > previous_seq && !is_fail_closed && is_message_type
}

/// Disconnect action: 0 settle, 1 skip unchanged, 2 persist.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_disconnect_action(
    is_terminal: bool,
    is_fail_closed: bool,
    ack_uncertain_changed: bool,
    reconcile_pending_changed: bool,
) -> i32 {
    if is_terminal || is_fail_closed {
        0
    } else if !ack_uncertain_changed && !reconcile_pending_changed {
        1
    } else {
        2
    }
}

/// Quarantine states when the source is owned, or was owned at dispatch
/// and no client remains.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_quarantine_states(
    owns_source: bool,
    source_owned_at_dispatch: bool,
    client_present: bool,
) -> bool {
    owns_source || (source_owned_at_dispatch && !client_present)
}

/// Socket error action: 0 mark transport lost, 1 close source.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_socket_error_action(same_client: bool) -> i32 {
    if same_client {
        0
    } else {
        1
    }
}

/// Record process poison for a fail-closed state once.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_should_record_poison(is_fail_closed: bool, already_poisoned: bool) -> bool {
    is_fail_closed && !already_poisoned
}

/// Epoch milliseconds value usable.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_epoch_ms_ok(value: i64) -> bool {
    value > 0
}

/// Causal timestamp never moves backwards past a durable prior.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_causal_timestamp(durable_prior: Option<i64>, current: i64) -> i64 {
    match durable_prior {
        Some(prior) if prior > current => prior,
        _ => current,
    }
}

/// Result action: 0 use result, 1 JSON-RPC error, 2 invalid response.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_result_action(
    error_present: bool,
    error_is_map: bool,
    result_is_map: bool,
) -> i32 {
    if error_present {
        if error_is_map {
            1
        } else {
            2
        }
    } else if result_is_map {
        0
    } else {
        2
    }
}

/// Operational action: 0 ok, 1 closed, 2 poisoned invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_operational_action(closed: bool, poisoned: bool) -> i32 {
    if closed {
        1
    } else if poisoned {
        2
    } else {
        0
    }
}

/// State healthy: not fail-closed.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_healthy_ok(is_fail_closed: bool) -> bool {
    !is_fail_closed
}

/// Submission definitely rejected: JSON-RPC and not ambiguous.
#[flutter_rust_bridge::frb(sync)]
pub fn gateway_turn_definitely_rejected(is_json_rpc: bool, ambiguous: bool) -> bool {
    is_json_rpc && !ambiguous
}

/// Registry listener gate: 0 argument error (identity wins), 1 closed,
/// 2 register. Identity is checked before the closed flag, as in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gt_registry_listener_gate(identity_ok: bool, closed: bool) -> i32 {
    if !identity_ok {
        0
    } else if closed {
        1
    } else {
        2
    }
}

/// Registry open-error plan: 0 poisoned (stay registered, rethrow),
/// 1 remove then close swallowing its error, 2 close swallowing its
/// error without removing (a replacement owns the slot).
#[flutter_rust_bridge::frb(sync)]
pub fn gt_registry_open_error_plan(poisoned: bool, identical: bool) -> i32 {
    if poisoned {
        0
    } else if identical {
        1
    } else {
        2
    }
}

/// Registry close-all plan, called at entry and again after the loop:
/// 0 already closed (return the tail), 1 throw the first error,
/// 2 proceed/finish. At entry Dart passes (closed, 0, false); code 2
/// runs the synchronous listener clear before the serialized close.
/// After the loop Dart passes the captured not-closed flag with the
/// error count; the first error wins. Declines impossible counts.
#[flutter_rust_bridge::frb(sync)]
pub fn gt_registry_close_all_plan(
    closed_already: bool,
    error_count: i32,
    has_first_error: bool,
) -> i32 {
    if error_count < 0 || (has_first_error && error_count == 0) {
        -1
    } else if closed_already {
        0
    } else if has_first_error {
        1
    } else {
        2
    }
}

/// Settle/discard cleanup mask: bit0 remove the turn-id mapping.
/// `mapping_matches_guarded` is computed in Dart only when a turn id is
/// present; the guarded flag without a turn declines. Each caller keeps
/// its own removal order around this bit.
#[flutter_rust_bridge::frb(sync)]
pub fn gt_settle_cleanup_mask(turn_present: bool, mapping_matches_guarded: bool) -> i32 {
    if mapping_matches_guarded && !turn_present {
        -1
    } else if mapping_matches_guarded {
        1
    } else {
        0
    }
}

/// Release-all mask: bit0 notify activity after invalidating staged
/// attachments, when any state was retained before the clear.
#[flutter_rust_bridge::frb(sync)]
pub fn gt_release_all_mask(states_nonempty: bool) -> i32 {
    i32::from(states_nonempty)
}

/// Persist-and-notify plan: 0 no durable binding (poison + throw before
/// persisting), 1 persist, notify observer, settle; 2 persist, settle.
#[flutter_rust_bridge::frb(sync)]
pub fn gt_persist_notify_plan(durable_present: bool, observer_present: bool) -> i32 {
    if !durable_present {
        0
    } else if observer_present {
        1
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gateway_turn_gates_match_dart() {
        assert!(gateway_turn_listener_removable(true, true));
        assert!(!gateway_turn_listener_removable(true, false));
        assert!(gateway_turn_coordinator_active(1, true));
        assert!(!gateway_turn_coordinator_active(0, true));
        assert!(gateway_turn_any_active(vec![false, true]));
        assert!(gateway_turn_open_generation_ok(false, 2, 2, 3, 3));
        assert!(!gateway_turn_open_generation_ok(true, 2, 2, 3, 3));
        assert_eq!(gateway_turn_next_generation(4), Some(5));
        assert_eq!(gateway_turn_next_generation(i64::MAX), None);
        assert!(gateway_turn_admission_revoked(0));
        assert!(!gateway_turn_admission_revoked(-1));
        assert_eq!(gateway_turn_state_for_source(false, true), 1);
        assert_eq!(gateway_turn_retained_event_count(vec![2, 3]), Some(5));
        assert_eq!(gateway_turn_transport_gate(true, true, true), 0);
        assert_eq!(gateway_turn_transport_gate(false, true, true), 2);
        assert_eq!(gateway_turn_transport_gate(false, true, false), 1);
        assert!(gateway_turn_prompt_within_limit(10, 10));
        assert!(gateway_turn_new_client_turn_id_ok(true, false, false));
    }

    #[test]
    fn gateway_turn_actions_match_dart() {
        assert_eq!(
            gateway_turn_submit_error_action(true, false, false, false, false, true),
            0
        );
        assert_eq!(
            gateway_turn_submit_error_action(true, true, false, false, false, true),
            1
        );
        assert_eq!(
            gateway_turn_submit_error_action(false, false, false, true, false, false),
            2
        );
        assert_eq!(
            gateway_turn_submit_error_action(false, false, false, false, false, true),
            3
        );
        assert_eq!(gateway_turn_ack_action(false, false, true), 1);
        assert_eq!(gateway_turn_ack_action(true, false, true), 3);
        assert_eq!(gateway_turn_ack_action(true, true, false), 0);
        assert!(gateway_turn_stage_input_ok(true, true, 1, true, true, true));
        assert_eq!(
            gateway_turn_stage_within_limits(5, 10, 1, Some(2), 5, Some(10)),
            Some(true)
        );
        assert_eq!(
            gateway_turn_stage_within_limits(5, 10, 1, None, 5, Some(10)),
            None
        );
        assert!(gateway_turn_interrupt_allowed(
            true, true, true, true, false, false
        ));
        assert_eq!(gateway_turn_interrupt_id_kind(false), 1);
        assert_eq!(gateway_turn_unsupported_ready_failure_code(true, 0, 1, 0), 3);
        assert_eq!(gateway_turn_reconcile_error_action(true, false, true, false), 0);
        assert_eq!(gateway_turn_reconcile_error_action(false, false, false, true), 2);
        assert_eq!(
            gateway_turn_live_event_action(true, true, true, false, true, false, false),
            1
        );
        assert_eq!(
            gateway_turn_live_event_action(true, true, true, true, true, true, true),
            2
        );
        assert_eq!(gateway_turn_disconnect_action(false, false, false, false), 1);
        assert!(gateway_turn_quarantine_states(false, true, false));
        assert_eq!(gateway_turn_causal_timestamp(Some(9), 4), 9);
        assert_eq!(gateway_turn_result_action(true, true, false), 1);
        assert_eq!(gateway_turn_operational_action(true, true), 1);
        assert!(gateway_turn_definitely_rejected(true, false));
    }

    #[test]
    fn registry_and_cleanup_plans_brute_force() {
        for bits in 0..4u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            // Dart: if (!identity) argerr; else if (closed) closed; else ok.
            let want = if !b(0) { 0 } else if b(1) { 1 } else { 2 };
            assert_eq!(gt_registry_listener_gate(b(0), b(1)), want);
            // Dart: if (poisoned) rethrow; else if (identical) remove; close.
            let want = if b(0) { 0 } else if b(1) { 1 } else { 2 };
            assert_eq!(gt_registry_open_error_plan(b(0), b(1)), want);
            // Dart: mapping removed only when turnId != null && matches.
            let want = if b(1) && !b(0) {
                -1
            } else if b(0) && b(1) {
                1
            } else {
                0
            };
            assert_eq!(gt_settle_cleanup_mask(b(0), b(1)), want);
            assert_eq!(gt_release_all_mask(b(0)), i32::from(b(0)));
            // Dart: durable null throws; else persist, observer?, settle.
            let want = if !b(0) { 0 } else if b(1) { 1 } else { 2 };
            assert_eq!(gt_persist_notify_plan(b(0), b(1)), want);
        }
        for bits in 0..4u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            for errors in [-2, -1, 0, 1, 2, 256, i32::MAX] {
                // Dart: already closed returns tail; else first error throws.
                let want = if errors < 0 || (b(1) && errors == 0) {
                    -1
                } else if b(0) {
                    0
                } else if b(1) {
                    1
                } else {
                    2
                };
                assert_eq!(gt_registry_close_all_plan(b(0), errors, b(1)), want);
            }
        }
    }
}

// GTC2 lifecycle plans: flag/count/code only across the bridge;
// text, ids, tokens, paths and doubles stay in Dart. -1 = decline.
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_open_plan(
    identity_bounded: bool,
    registered: bool,
    identical_existing: bool,
    closed: bool,
) -> i32 {
    if !identity_bounded {
        0
    } else if closed {
        3
    } else if registered && identical_existing {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_open_error_plan(
    poisoned_unpersisted: bool,
    close_ok: bool,
    registered_same: bool,
) -> i32 {
    let _ = registered_same;
    if poisoned_unpersisted {
        2
    } else if close_ok {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_submit_admission_plan(
    revoked_before: bool,
    revoked_after_open: bool,
    closed: bool,
) -> i32 {
    if revoked_before || revoked_after_open {
        1
    } else if closed {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_registry_close_plan(found: bool, identical_registered: bool, close_threw: bool) -> i32 {
    (if found { 1 } else { 0 })
        | (if found && identical_registered { 2 } else { 0 })
        | (if close_threw { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_close_all_plan(
    closed_already: bool,
    coordinator_count: i64,
    first_error_present: bool,
) -> i32 {
    if coordinator_count < 0 {
        -1
    } else if closed_already {
        0
    } else if first_error_present {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_lease_socket_plan(reused_transport: bool, closed: bool, connected: bool) -> i32 {
    let _ = connected;
    if reused_transport {
        1
    } else if closed {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_require_open_plan(closed: bool, generation_same: bool, poisoned: bool) -> i32 {
    if poisoned {
        2
    } else if closed || !generation_same {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_ensure_open_plan(
    has_client: bool,
    identical_client: bool,
    connected: bool,
    closed: bool,
) -> i32 {
    if closed {
        3
    } else if has_client && identical_client && connected {
        0
    } else if has_client && connected {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_transport_lost_plan(source_identical: bool, has_pending: bool, closed: bool) -> i32 {
    let _ = closed;
    (if source_identical { 1 } else { 0 })
        | (if source_identical && has_pending {
            2
        } else {
            0
        })
        | (if source_identical { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_settle_plan(
    done: bool,
    has_listener: bool,
    already_settled: bool,
    persisted: bool,
) -> i32 {
    (if done && !already_settled { 1 } else { 0 })
        | (if done && has_listener && !already_settled {
            2
        } else {
            0
        })
        | (if already_settled && persisted { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_discard_plan(submitted: bool, persisted: bool, poisoned: bool) -> i32 {
    if poisoned {
        2
    } else if !submitted {
        1
    } else if !persisted {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_remember_plan(known: bool, retention_full: bool, settled: bool) -> i32 {
    let _ = known;
    if retention_full && settled {
        1
    } else if retention_full {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_attachment_plan(duplicate: bool, consumed: bool, staged_count: i64) -> i32 {
    if staged_count < 0 {
        -1
    } else if duplicate && consumed {
        3
    } else if consumed {
        2
    } else if duplicate {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_interrupt_plan(found: bool, settled: bool, closed: bool) -> i32 {
    if !found {
        2
    } else if settled {
        1
    } else if closed {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_recover_plan(has_pending: bool, closed: bool, client_connected: bool) -> i32 {
    if closed {
        2
    } else if has_pending || client_connected {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn gtc2_listener_plan(registered: bool, same_token: bool, closed: bool) -> i32 {
    if registered && same_token {
        1
    } else if closed {
        3
    } else if registered {
        2
    } else {
        0
    }
}
#[cfg(test)]
mod gtc2_batch_tests {
    use super::*;
    #[test]
    fn gtc2_plans_match_spec() {
        assert_eq!(gtc2_open_plan(false, false, false, false), 0);
        assert_eq!(gtc2_open_plan(true, true, true, false), 1);
        assert_eq!(gtc2_open_plan(true, false, false, false), 2);
        assert_eq!(gtc2_open_plan(true, true, true, true), 3);
        assert_eq!(gtc2_open_error_plan(false, false, true), 0);
        assert_eq!(gtc2_open_error_plan(false, true, true), 1);
        assert_eq!(gtc2_open_error_plan(true, true, true), 2);
        assert_eq!(gtc2_submit_admission_plan(false, false, false), 0);
        assert_eq!(gtc2_submit_admission_plan(true, false, false), 1);
        assert_eq!(gtc2_submit_admission_plan(false, true, false), 1);
        assert_eq!(gtc2_submit_admission_plan(false, false, true), 2);
        assert_eq!(gtc2_registry_close_plan(true, true, false), 3);
        assert_eq!(gtc2_registry_close_plan(true, false, true), 5);
        assert_eq!(gtc2_registry_close_plan(false, false, false), 0);
        assert_eq!(gtc2_close_all_plan(true, 2, false), 0);
        assert_eq!(gtc2_close_all_plan(false, 2, false), 1);
        assert_eq!(gtc2_close_all_plan(false, 2, true), 2);
        assert_eq!(gtc2_close_all_plan(false, -1, false), -1);
        assert_eq!(gtc2_lease_socket_plan(false, false, false), 0);
        assert_eq!(gtc2_lease_socket_plan(true, false, true), 1);
        assert_eq!(gtc2_lease_socket_plan(false, true, false), 2);
        assert_eq!(gtc2_require_open_plan(false, true, false), 0);
        assert_eq!(gtc2_require_open_plan(true, true, false), 1);
        assert_eq!(gtc2_require_open_plan(false, false, false), 1);
        assert_eq!(gtc2_require_open_plan(false, true, true), 2);
        assert_eq!(gtc2_ensure_open_plan(true, true, true, false), 0);
        assert_eq!(gtc2_ensure_open_plan(false, false, false, false), 1);
        assert_eq!(gtc2_ensure_open_plan(true, false, true, false), 2);
        assert_eq!(gtc2_ensure_open_plan(true, true, true, true), 3);
        assert_eq!(gtc2_transport_lost_plan(true, true, false), 7);
        assert_eq!(gtc2_transport_lost_plan(true, false, false), 5);
        assert_eq!(gtc2_transport_lost_plan(false, true, false), 0);
        assert_eq!(gtc2_settle_plan(true, true, false, true), 3);
        assert_eq!(gtc2_settle_plan(true, false, false, true), 1);
        assert_eq!(gtc2_settle_plan(true, true, true, true), 4);
        assert_eq!(gtc2_settle_plan(false, true, false, true), 0);
        assert_eq!(gtc2_discard_plan(true, true, false), 0);
        assert_eq!(gtc2_discard_plan(false, false, false), 1);
        assert_eq!(gtc2_discard_plan(true, false, false), 2);
        assert_eq!(gtc2_discard_plan(false, false, true), 2);
        assert_eq!(gtc2_remember_plan(false, false, false), 0);
        assert_eq!(gtc2_remember_plan(true, true, true), 1);
        assert_eq!(gtc2_remember_plan(false, true, false), 2);
        assert_eq!(gtc2_attachment_plan(false, false, 0), 0);
        assert_eq!(gtc2_attachment_plan(true, false, 1), 1);
        assert_eq!(gtc2_attachment_plan(false, true, 1), 2);
        assert_eq!(gtc2_attachment_plan(true, true, 1), 3);
        assert_eq!(gtc2_attachment_plan(false, false, -1), -1);
        assert_eq!(gtc2_interrupt_plan(true, false, false), 0);
        assert_eq!(gtc2_interrupt_plan(true, true, false), 1);
        assert_eq!(gtc2_interrupt_plan(false, false, false), 2);
        assert_eq!(gtc2_interrupt_plan(true, false, true), 2);
        assert_eq!(gtc2_recover_plan(true, false, false), 0);
        assert_eq!(gtc2_recover_plan(false, false, false), 1);
        assert_eq!(gtc2_recover_plan(true, true, true), 2);
        assert_eq!(gtc2_listener_plan(false, false, false), 0);
        assert_eq!(gtc2_listener_plan(true, true, false), 1);
        assert_eq!(gtc2_listener_plan(true, false, false), 2);
        assert_eq!(gtc2_listener_plan(false, false, true), 3);
    }
}
