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
}
