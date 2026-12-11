//! Pure decisions from `normal_gateway_application_session.dart`. Only
//! flags, codes and counts cross the bridge; ids, content and secrets
//! stay in Dart. Phase codes follow the Dart enum order: idle 0,
//! preparing 1, submitting 2, running 3, reconciling 4,
//! reconciledUnknown 5, completed 6, failed 7.

/// Snapshot has an active turn (preparing..reconciling).
#[flutter_rust_bridge::frb(sync)]
pub fn ng_active_turn(phase: i64) -> bool {
    (1..=4).contains(&phase)
}

/// Snapshot is reconciling.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_reconciling(phase: i64) -> bool {
    phase == 4
}

/// Inbound event is accepted (session open).
#[flutter_rust_bridge::frb(sync)]
pub fn ng_receive_accepted(closed: bool) -> bool {
    !closed
}

/// Connection change plan mask: bit0 retry retirements, bit1 clear and
/// park per chat, bit2 move chat to reconciling, bit3 reset retry and
/// request recovery. Connected state code is 2.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_connection_mask(
    state: i64,
    changed: bool,
    wire_emitted: bool,
    active: bool,
) -> i64 {
    let connected = state == 2;
    let mut mask = 0;
    if connected {
        mask |= 1;
    } else {
        mask |= 2;
        if wire_emitted && active {
            mask |= 4;
        }
    }
    if connected && changed {
        mask |= 8;
    }
    mask
}

/// Lifecycle return revalidates server requests.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_lifecycle_revalidate(was_background: bool, background: bool, sleeping: bool) -> bool {
    was_background && !background && !sleeping
}

/// System sleep plan: 0 hold reconcile, 1 revalidate.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_sleep_code(closed: bool, sleeping: bool) -> i64 {
    if closed {
        -1
    } else if sleeping {
        0
    } else {
        1
    }
}

/// Recovery is allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_can_recover(
    closed: bool,
    sleeping: bool,
    background: bool,
    background_work: bool,
) -> bool {
    !closed && !sleeping && (!background || background_work)
}

/// Retirement retry may start.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_retry_retirements(can_recover: bool, retiring: bool, markers: i64) -> bool {
    can_recover && !retiring && markers > 0
}

/// Retirement drain finally mask: bit0 reset retry, bit1 schedule timer.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_drain_mask(can_recover: bool, markers: i64) -> i64 {
    let mut mask = 0;
    if markers == 0 {
        mask |= 1;
    }
    if can_recover && markers > 0 {
        mask |= 2;
    }
    mask
}

/// Retirement backoff delay in milliseconds.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_drain_delay_ms(retry_before: i64) -> i64 {
    let shift = retry_before.clamp(0, 6);
    (500 * (1i64 << shift)).clamp(500, 30000)
}

/// Pending activity write is due for retry.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_activity_due(flights: i64, has_not_before: bool, now: i64, not_before: i64) -> bool {
    flights == 0 && (!has_not_before || now >= not_before)
}

/// Stored session id observation: 0 reject, 1 accept, 2 accept and evict.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_observe_stored(
    is_string: bool,
    trim_empty: bool,
    same_as_stored: bool,
    already_known: bool,
    count_before: i64,
) -> i64 {
    if !is_string || trim_empty || same_as_stored || already_known {
        0
    } else if count_before + 1 > 16 {
        2
    } else {
        1
    }
}

/// Snapshot failure visibility mask: bit0 response failure, bit1 draft.
/// Completed tri-state: -1 null, 0 false, 1 true.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_snapshot_mask(
    completed_tri: i64,
    phase: i64,
    wire_emitted: bool,
    draft_allowed: bool,
) -> i64 {
    let mut mask = 0;
    if completed_tri == 0 {
        mask |= 1;
    }
    if phase == 7 && !wire_emitted && draft_allowed {
        mask |= 2;
    }
    mask
}

/// Uncovered outcome fact: 0 drop, 1 keep whole, 2 rebuild remainder.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_outcome_code(scope_count: i64, uncovered_count: i64) -> i64 {
    if uncovered_count <= 0 {
        0
    } else if uncovered_count >= scope_count {
        1
    } else {
        2
    }
}

/// Pre-wire history adoption is allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_adopt_pre_wire(
    wire_emitted: bool,
    has_marker: bool,
    stored_equal: bool,
    history_known: bool,
    observation_cmp: i64,
) -> bool {
    !wire_emitted && !has_marker && stored_equal && history_known && observation_cmp > 0
}

/// Generation is current.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_current(closed: bool, redirected: bool, generation_equal: bool) -> bool {
    !closed && !redirected && generation_equal
}

/// Turn reservation is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_reserve_refused(
    closed: bool,
    initialized: bool,
    active: bool,
    steer_flight: bool,
) -> bool {
    closed || !initialized || active || steer_flight
}

/// Preparation cancel is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_cancel_refused(identical: bool, phase: i64) -> bool {
    !identical || phase != 1
}

/// Steering is allowed. Terminal generation: 0 none, 1 same, 2 other.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_can_steer(
    has_account: bool,
    phase: i64,
    wire_emitted: bool,
    settling: bool,
    terminal_generation: i64,
    steer_flight: bool,
) -> bool {
    has_account
        && phase == 3
        && wire_emitted
        && !settling
        && terminal_generation != 1
        && !steer_flight
}

/// Restored marker plan: 0 initialize owner, 1 ignore same, 2 additional.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_restore_code(has_marker: bool, same_key: bool) -> i64 {
    if !has_marker {
        0
    } else if same_key {
        1
    } else {
        2
    }
}


/// Recover prefetch plan before the history read: 0 read history,
/// 1 settle false, 2 settle null (restored markers cannot be
/// attributed), -1 decline. Running code is -1 false, 0 null, 1 true;
/// status code 1 is the running set.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_recover_prefetch_code(
    running_code: i64,
    status_code: i64,
    failure_present: bool,
    markers_empty: bool,
) -> i64 {
    if !(-1..=1).contains(&running_code) || !(0..=3).contains(&status_code) {
        return -1;
    }
    let running = running_code == 1 || status_code == 1;
    if running || !failure_present {
        0
    } else if markers_empty {
        1
    } else {
        2
    }
}

/// Submit finish plan: 1 enter reconciling and request recovery.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_submit_finish_code(current: bool, active: bool, settling: bool) -> i64 {
    i64::from(current && active && !settling)
}

/// Submit catch plan: 0 throw handoff, 1 return, 2 reconciling with
/// error text, 3 reconciling without (stream terminal is not
/// attributed), 4 settle false and rethrow. Handoff wins over all;
/// an emitted wire never settles false from the catch.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_submit_catch_code(
    handoff_present: bool,
    current: bool,
    active: bool,
    settling: bool,
    wire_emitted: bool,
    stream_terminal_error: bool,
) -> i64 {
    if handoff_present {
        0
    } else if !current || !active || settling {
        1
    } else if wire_emitted {
        if stream_terminal_error { 3 } else { 2 }
    } else {
        4
    }
}

/// Settled-presentation budget mask: bit per exceeded budget
/// (rows 256, tools 512, then caller caps), 0 within budget,
/// -1 decline on a negative count.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_bound_settled_mask(
    rows: i64,
    tools: i64,
    runs: i64,
    text_units: i64,
    evicted: i64,
    max_runs: i64,
    max_text: i64,
    max_evicted: i64,
) -> i64 {
    let counts = [rows, tools, runs, text_units, evicted, max_runs, max_text, max_evicted];
    if counts.iter().any(|count| *count < 0) {
        return -1;
    }
    let mut mask = 0;
    if rows > 256 { mask |= 1; }
    if tools > 512 { mask |= 2; }
    if runs > max_runs { mask |= 4; }
    if text_units > max_text { mask |= 8; }
    if evicted > max_evicted { mask |= 16; }
    mask
}

/// Observed-child merge mask: bit0 merge incoming into previous,
/// bit1 merge previous into incoming, bit2 observation is incoming,
/// bit3 anchor is incoming, bit4 first child is incoming (a tie is
/// won by incoming). -1 decline on impossible flag combinations.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_child_merge_mask(
    has_previous: bool,
    incoming_newer: bool,
    prev_anchor_present: bool,
    incoming_anchor_present: bool,
    incoming_anchor_less: bool,
    anchors_equal: bool,
) -> i64 {
    if (incoming_anchor_less && !incoming_anchor_present)
        || (incoming_anchor_less && anchors_equal)
        || (anchors_equal && !(prev_anchor_present && incoming_anchor_present))
        || (!has_previous && !incoming_newer)
    {
        return -1;
    }
    let mut mask = 0;
    if has_previous && incoming_newer { mask |= 1; }
    if has_previous && !incoming_newer { mask |= 2; }
    if incoming_newer { mask |= 4; }
    let anchor_incoming =
        !prev_anchor_present || (incoming_anchor_present && incoming_anchor_less);
    if anchor_incoming { mask |= 8; }
    if anchor_incoming || anchors_equal { mask |= 16; }
    mask
}

/// Recovery request gate: 0 delegate to root, 1 release reconcile,
/// 2 return quietly (settling or cannot recover), 3 queue recovery.
/// Flags behind the redirect/inactive branches are guarded false by
/// Dart, mirroring the original short-circuits.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_recovery_gate_code(
    redirect_present: bool,
    active: bool,
    wire_emitted: bool,
    terminal_receipt_present: bool,
    settling: bool,
    can_recover: bool,
) -> i64 {
    if redirect_present {
        0
    } else if !active || (!wire_emitted && !terminal_receipt_present) {
        1
    } else if settling || !can_recover {
        2
    } else {
        3
    }
}

/// Recovery guard after an awaited read. Stage 0 is after resume,
/// stage 1 after the history read (submission flags ignored there,
/// exactly as the original does not check them). 0 proceed,
/// 1 return quietly, 2 queue a fresh recovery (an owned terminal
/// arrived during the read and outranks it), -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_recover_guard_code(
    stage: i64,
    current: bool,
    active: bool,
    settling: bool,
    terminal_receipt_present: bool,
    can_recover: bool,
    submission_was_pending: bool,
    submission_pending: bool,
) -> i64 {
    if !(0..=1).contains(&stage) {
        return -1;
    }
    if !current || !active || settling {
        1
    } else if terminal_receipt_present {
        2
    } else if !can_recover {
        1
    } else if stage == 0 && (submission_was_pending || submission_pending) {
        1
    } else {
        0
    }
}

/// Recovery outcome after the history read: bit0 phase running,
/// bit1 settle null (restored markers released unattributed),
/// bit2 settle true (receipt plus fresh response row), bit3 settle
/// null (idle release without inventing an outcome). Running and
/// inactive may both hold; every settle branch requires not
/// running, and markers win over the receipt. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_recover_outcome_mask(
    running: bool,
    inactive: bool,
    completed_status: bool,
    owned_completion: bool,
    markers_nonempty: bool,
    floor_present: bool,
    has_response_row: bool,
) -> i64 {
    if (completed_status && !inactive) || (has_response_row && !floor_present) {
        return -1;
    }
    let settled_by_receipt = completed_status || owned_completion;
    let mut mask = 0;
    if running {
        mask |= 1;
    }
    if inactive && !running && markers_nonempty {
        mask |= 2;
    } else if settled_by_receipt && !running && floor_present && has_response_row {
        mask |= 4;
    } else if inactive
        && !running
        && (!settled_by_receipt || (owned_completion && !completed_status && !floor_present))
    {
        mask |= 8;
    }
    mask
}

/// Recovery finally mask: bit0 clear queued (retired owner),
/// bit1 request recovery now, bit2 schedule the retry timer,
/// bit3 release reconcile. The release bit is independent.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_recover_finally_mask(
    redirect_present: bool,
    closed: bool,
    queued: bool,
    can_recover: bool,
    active: bool,
    wire_emitted: bool,
    terminal_receipt_present: bool,
    settling: bool,
    observed: bool,
    sleep_gate_value: bool,
) -> i64 {
    let mut mask = 0;
    if observed && !sleep_gate_value {
        mask |= 8;
    }
    if redirect_present {
        mask |= 1;
    } else if !closed && queued && can_recover {
        mask |= 2;
    } else if active && (wire_emitted || terminal_receipt_present) && !settling && can_recover {
        mask |= 4;
    }
    mask
}

/// Recovery retry delay in milliseconds for the pre-increment
/// retry count; -1 decline on a negative count.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_recover_retry_delay_ms(retry_count: i64) -> i64 {
    if retry_count < 0 {
        return -1;
    }
    let shift = retry_count.clamp(0, 6);
    (500 * (1i64 << shift)).clamp(500, 30000)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(ng_active_turn(1) && ng_active_turn(4));
        assert!(!ng_active_turn(0) && !ng_active_turn(5));
        assert!(ng_reconciling(4) && !ng_reconciling(3));
        assert!(ng_receive_accepted(false) && !ng_receive_accepted(true));
        assert!(ng_can_recover(false, false, true, true));
        assert!(!ng_can_recover(false, true, false, true));
        assert!(!ng_can_recover(false, false, true, false));
        assert!(ng_adopt_pre_wire(false, false, true, true, 1));
        assert!(!ng_adopt_pre_wire(false, false, true, true, 0));
        assert!(ng_current(false, false, true));
        assert!(!ng_current(false, true, true));
    }

    #[test]
    fn codes() {
        assert_eq!(ng_connection_mask(2, true, false, false), 9);
        assert_eq!(ng_connection_mask(0, true, true, true), 6);
        assert_eq!(ng_connection_mask(0, false, false, true), 2);
        assert_eq!(ng_sleep_code(true, true), -1);
        assert_eq!(ng_sleep_code(false, true), 0);
        assert_eq!(ng_sleep_code(false, false), 1);
        assert_eq!(ng_drain_mask(true, 0), 1);
        assert_eq!(ng_drain_mask(true, 2), 2);
        assert_eq!(ng_drain_delay_ms(0), 500);
        assert_eq!(ng_drain_delay_ms(6), 30000);
        assert_eq!(ng_drain_delay_ms(99), 30000);
        assert_eq!(ng_observe_stored(true, false, false, false, 16), 2);
        assert_eq!(ng_observe_stored(true, false, false, false, 3), 1);
        assert_eq!(ng_observe_stored(false, false, false, false, 3), 0);
        assert_eq!(ng_snapshot_mask(0, 7, false, true), 3);
        assert_eq!(ng_snapshot_mask(-1, 3, false, true), 0);
        assert_eq!(ng_outcome_code(3, 0), 0);
        assert_eq!(ng_outcome_code(3, 3), 1);
        assert_eq!(ng_outcome_code(3, 1), 2);
        assert_eq!(ng_restore_code(false, false), 0);
        assert_eq!(ng_restore_code(true, true), 1);
        assert_eq!(ng_restore_code(true, false), 2);
        assert!(ng_activity_due(0, false, 5, 9));
        assert!(!ng_activity_due(1, false, 5, 9));
        assert!(ng_reserve_refused(false, false, false, false));
        assert!(!ng_reserve_refused(false, true, false, false));
        assert!(ng_cancel_refused(true, 3));
        assert!(!ng_cancel_refused(true, 1));
        assert!(ng_can_steer(true, 3, true, false, 0, false));
        assert!(!ng_can_steer(true, 3, true, false, 1, false));
        assert!(ng_lifecycle_revalidate(true, false, false));
        assert!(!ng_lifecycle_revalidate(true, false, true));
        assert!(ng_retry_retirements(true, false, 1));
        assert!(!ng_retry_retirements(true, false, 0));
    }

    #[test]
    fn turn_lifecycle_plans() {
        assert_eq!(ng_recover_prefetch_code(1, 0, true, true), 0);
        assert_eq!(ng_recover_prefetch_code(0, 1, true, true), 0);
        assert_eq!(ng_recover_prefetch_code(-1, 2, true, true), 1);
        assert_eq!(ng_recover_prefetch_code(-1, 3, true, false), 2);
        assert_eq!(ng_recover_prefetch_code(-1, 2, false, true), 0);
        assert_eq!(ng_recover_prefetch_code(2, 0, true, true), -1);
        assert_eq!(ng_submit_finish_code(true, true, false), 1);
        assert_eq!(ng_submit_finish_code(true, true, true), 0);
        assert_eq!(ng_submit_catch_code(true, false, false, true, false, false), 0);
        assert_eq!(ng_submit_catch_code(false, false, true, false, true, false), 1);
        assert_eq!(ng_submit_catch_code(false, true, true, false, true, false), 2);
        assert_eq!(ng_submit_catch_code(false, true, true, false, true, true), 3);
        assert_eq!(ng_submit_catch_code(false, true, true, false, false, false), 4);
        assert_eq!(ng_bound_settled_mask(256, 512, 1, 1, 1, 1, 1, 1), 0);
        assert_eq!(ng_bound_settled_mask(257, 513, 2, 2, 2, 1, 1, 1), 31);
        assert_eq!(ng_bound_settled_mask(-1, 0, 0, 0, 0, 1, 1, 1), -1);
        assert_eq!(ng_child_merge_mask(false, true, false, false, false, false), 4 | 8 | 16);
        assert_eq!(ng_child_merge_mask(true, true, true, true, true, false), 1 | 4 | 8 | 16);
        assert_eq!(ng_child_merge_mask(true, false, true, true, false, true), 2 | 16);
        assert_eq!(ng_child_merge_mask(true, false, true, false, false, false), 2);
        assert_eq!(ng_child_merge_mask(true, true, true, false, true, false), -1);
        assert_eq!(ng_child_merge_mask(false, false, false, false, false, false), -1);
    }
    #[test]
    fn recovery_plans() {
        assert_eq!(ng_recovery_gate_code(true, false, false, false, false, false), 0);
        assert_eq!(ng_recovery_gate_code(false, false, true, false, false, true), 1);
        assert_eq!(ng_recovery_gate_code(false, true, false, false, false, true), 1);
        assert_eq!(ng_recovery_gate_code(false, true, false, true, true, true), 2);
        assert_eq!(ng_recovery_gate_code(false, true, true, false, false, false), 2);
        assert_eq!(ng_recovery_gate_code(false, true, true, false, false, true), 3);
        assert_eq!(ng_recover_guard_code(0, true, true, false, false, true, false, false), 0);
        assert_eq!(ng_recover_guard_code(0, false, true, false, true, true, false, false), 1);
        assert_eq!(ng_recover_guard_code(0, true, true, false, true, false, false, false), 2);
        assert_eq!(ng_recover_guard_code(0, true, true, false, false, false, false, false), 1);
        assert_eq!(ng_recover_guard_code(0, true, true, false, false, true, true, false), 1);
        assert_eq!(ng_recover_guard_code(1, true, true, false, false, true, true, true), 0);
        assert_eq!(ng_recover_guard_code(2, true, true, false, false, true, false, false), -1);
        // running and inactive together: phase only, never settle.
        assert_eq!(ng_recover_outcome_mask(true, true, false, false, true, true, true), 1);
        // markers win over receipt.
        assert_eq!(ng_recover_outcome_mask(false, true, true, false, true, true, true), 2);
        assert_eq!(ng_recover_outcome_mask(false, true, true, false, false, true, true), 4);
        assert_eq!(ng_recover_outcome_mask(false, true, false, true, false, true, true), 4);
        // completed with unknown floor stays retained; owned receipt releases null.
        assert_eq!(ng_recover_outcome_mask(false, true, true, false, false, false, false), 0);
        assert_eq!(ng_recover_outcome_mask(false, true, false, true, false, false, false), 8);
        assert_eq!(ng_recover_outcome_mask(false, true, false, false, false, false, false), 8);
        assert_eq!(ng_recover_outcome_mask(false, false, true, false, false, false, false), -1);
        assert_eq!(ng_recover_outcome_mask(false, true, false, false, false, false, true), -1);
        assert_eq!(ng_recover_finally_mask(true, false, true, true, true, true, false, false, true, false), 1 | 8);
        assert_eq!(ng_recover_finally_mask(false, false, true, true, true, true, false, false, false, false), 2);
        assert_eq!(ng_recover_finally_mask(false, false, false, true, true, false, true, false, true, true), 4);
        assert_eq!(ng_recover_finally_mask(false, true, true, false, false, false, false, false, false, false), 0);
        assert_eq!(ng_recover_retry_delay_ms(0), 500);
        assert_eq!(ng_recover_retry_delay_ms(3), 4000);
        assert_eq!(ng_recover_retry_delay_ms(99), 30000);
        assert_eq!(ng_recover_retry_delay_ms(-1), -1);
    }
}
