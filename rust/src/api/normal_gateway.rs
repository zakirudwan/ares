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

/// Event routing gate at the head of the owner event handler:
/// 0 drop (closed), 1 auxiliary, 2 interactive, 3 subagent,
/// 4 detached failure frame, 5 drop (main gate), 6 continue to
/// the body. Flags behind earlier branches are guarded false by
/// Dart, mirroring the original short-circuits. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_gate_code(
    closed: bool,
    auxiliary: bool,
    interactive: bool,
    subagent: bool,
    failure_frame: bool,
    active: bool,
    preparing: bool,
    wire_emitted: bool,
    settling: bool,
    terminal_receipt_present: bool,
) -> i64 {
    let routes = auxiliary as i64 + interactive as i64 + subagent as i64;
    if routes > 1 || (failure_frame && routes > 0) || (preparing && !active) {
        return -1;
    }
    if closed {
        0
    } else if auxiliary {
        1
    } else if interactive {
        2
    } else if subagent {
        3
    } else if failure_frame && !active {
        4
    } else if !active || preparing || !wire_emitted || settling || terminal_receipt_present {
        5
    } else {
        6
    }
}

/// Wire-turn ownership for a live event: bit0 adopt the wire id,
/// bit1 keep the failure frame, bit2 owns the response, bit3
/// ambiguous completion (request recovery, return), bit4 drop
/// (settled or foreign wire id). A terminal never adopts, and
/// ownership is judged after adoption. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_wire_mask(
    wire_turn_present: bool,
    settled_contains: bool,
    wire_id_present: bool,
    wire_id_equal: bool,
    terminal: bool,
    failure_frame: bool,
    message_complete: bool,
    saw_response_activity: bool,
) -> i64 {
    if (settled_contains && !wire_turn_present)
        || (wire_id_equal && !(wire_turn_present && wire_id_present))
        || (settled_contains && wire_id_equal)
        || (message_complete && !terminal)
        || (failure_frame && !terminal)
    {
        return -1;
    }
    if settled_contains || (wire_turn_present && wire_id_present && !wire_id_equal) {
        return 16;
    }
    let adopt = wire_turn_present && !wire_id_present && !terminal;
    let owns = if wire_turn_present {
        wire_id_equal || adopt
    } else {
        saw_response_activity
    };
    let mut mask = 0;
    if adopt {
        mask |= 1;
    }
    if failure_frame {
        mask |= 2;
    }
    if owns {
        mask |= 4;
    }
    if message_complete && !owns {
        mask |= 8;
    }
    mask
}

/// Body mutations before projection: bit0 revoke persistence
/// proof and voice state, bit1 reconciling back to running,
/// bit2 add the assistant scaffold, bit3 stamp the received
/// observation. A terminal body never revokes. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_body_mask(
    terminal: bool,
    body: bool,
    phase: i64,
    reconciling_resume: bool,
    has_assistant_row: bool,
    reasoning_present: bool,
    observation: bool,
) -> i64 {
    if !(2..=4).contains(&phase)
        || (reconciling_resume && !body)
        || (observation && !body)
    {
        return -1;
    }
    let mut mask = 0;
    if !terminal && body {
        mask |= 1;
    }
    if phase == 4 && reconciling_resume {
        mask |= 2;
    }
    if !has_assistant_row && body {
        mask |= 4;
    }
    if reasoning_present || observation {
        mask |= 8;
    }
    mask
}

/// Event tail: bit0 settle failed, bit1 settle completed, bit2
/// mark the assistant row response-complete (before bit1), bit3
/// request recovery, bit4 notify with meaningful activity. Only
/// an owned lifecycle terminal settles here. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_terminal_mask(
    wire_turn_present: bool,
    wire_id_equal: bool,
    markers_empty: bool,
    lifecycle_terminal: bool,
    turn_error: bool,
    failure_present: bool,
    terminal: bool,
    success_receipt: bool,
    assistant_present: bool,
    assistant_complete_not_false: bool,
    assistant_interim: bool,
    meaningful: bool,
) -> i64 {
    if (turn_error && !lifecycle_terminal)
        || (lifecycle_terminal && !terminal)
        || ((assistant_complete_not_false || assistant_interim) && !assistant_present)
    {
        return -1;
    }
    let owned = wire_turn_present && wire_id_equal && markers_empty && lifecycle_terminal;
    let mut mask = 0;
    if owned && (turn_error || failure_present) {
        mask |= 1;
    } else if owned {
        if success_receipt && assistant_present && assistant_complete_not_false && !assistant_interim {
            mask |= 4;
        }
        mask |= 2;
    } else if terminal {
        mask |= 8;
    }
    if meaningful {
        mask |= 16;
    }
    mask
}

/// Settle entry: 0 return quietly, bit0 proceed, bit1 derive
/// the public final from the display, bit2 owned-failure prep
/// before the tombstone awaits. Completed is tri-state
/// (-1 null, 0 false, 1 true). -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_settle_entry_mask(
    current: bool,
    settling: bool,
    active: bool,
    completed_tri: i64,
    voice_final_known: bool,
    voice_completion_seen: bool,
    wire_emitted: bool,
    assistant_complete: bool,
    assistant_interim: bool,
    assistant_public: bool,
) -> i64 {
    if !(-1..=1).contains(&completed_tri) {
        return -1;
    }
    let derive_chain = !voice_final_known && !voice_completion_seen && completed_tri == 1;
    if (wire_emitted && !derive_chain)
        || ((assistant_complete || assistant_interim || assistant_public)
            && !(derive_chain && wire_emitted))
    {
        return -1;
    }
    if !current || settling || !active {
        return 0;
    }
    let mut mask = 1;
    if derive_chain && wire_emitted && assistant_complete && !assistant_interim && assistant_public {
        mask |= 2;
    }
    if completed_tri == 0 {
        mask |= 4;
    }
    mask
}

/// Settle late stage, computed after the tombstone and draft
/// awaits: bit0 voice terminal, bit1 record settled wire id,
/// bit2 clear display, bit3 received outcome, bit4 forget
/// settled server requests, bit5 claim as settled, bit6 refresh
/// history, bit7 completion cue, bit8 background notification,
/// bit9 try the conversation reply first. Live wire and the
/// settled snapshot are separate flags on purpose. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_settle_late_mask(
    completed_tri: i64,
    settled_turn_id_present: bool,
    turn_id_present: bool,
    wire_id_present: bool,
    wire_emitted: bool,
    display_nonempty: bool,
    claim_present: bool,
    floor_present: bool,
    has_response_row: bool,
    settled_wire_emitted: bool,
    background: bool,
    kind_enabled: bool,
    public_final_nonempty: bool,
    has_current_account: bool,
) -> i64 {
    if !(-1..=1).contains(&completed_tri)
        || (has_response_row && !floor_present)
        || (claim_present && completed_tri == 0)
    {
        return -1;
    }
    let notify = settled_wire_emitted && completed_tri != -1 && background && settled_turn_id_present;
    if (kind_enabled && !notify)
        || ((public_final_nonempty || has_current_account)
            && !(notify && kind_enabled && completed_tri == 1))
    {
        return -1;
    }
    let mut mask = 0;
    if settled_turn_id_present {
        mask |= 1;
    }
    if wire_id_present {
        mask |= 2;
    }
    if !wire_emitted {
        mask |= 4;
    }
    if wire_emitted && turn_id_present && display_nonempty {
        mask |= 8;
    }
    if wire_emitted {
        mask |= 16;
    }
    if claim_present {
        mask |= 32;
    }
    if wire_emitted && !(floor_present && has_response_row) {
        mask |= 64;
    }
    if settled_wire_emitted && completed_tri == 1 && !background {
        mask |= 128;
    }
    if notify && kind_enabled {
        mask |= 256;
        if completed_tri == 1 && public_final_nonempty && has_current_account {
            mask |= 512;
        }
    }
    mask
}

/// Settle exit, stage 0 catch and stage 1 finally: bit0 phase
/// back to reconciling with notify, bit1 clear settling, bit2
/// request recovery, bit3 release reconcile. The release bit
/// is independent of current. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_settle_exit_mask(stage: i64, current: bool, active: bool, recovering: bool) -> i64 {
    if !(0..=1).contains(&stage) || (stage == 1 && recovering && !(current && active)) {
        return -1;
    }
    let mut mask = 0;
    if stage == 0 {
        if current && active {
            mask |= 1;
        }
    } else {
        if current {
            mask |= 2;
            if active && !recovering {
                mask |= 4;
            }
        }
        if !active {
            mask |= 8;
        }
    }
    mask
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

    #[test]
    fn event_plans() {
        // gate: closed wins, routes, detached failure, main gate.
        assert_eq!(ng_event_gate_code(true, true, false, false, false, false, false, false, false, false), 0);
        assert_eq!(ng_event_gate_code(false, true, false, false, false, false, false, false, false, false), 1);
        assert_eq!(ng_event_gate_code(false, false, true, false, false, false, false, false, false, false), 2);
        assert_eq!(ng_event_gate_code(false, false, false, true, false, false, false, false, false, false), 3);
        assert_eq!(ng_event_gate_code(false, false, false, false, true, false, false, false, false, false), 4);
        assert_eq!(ng_event_gate_code(false, false, false, false, true, true, false, true, false, false), 6);
        assert_eq!(ng_event_gate_code(false, false, false, false, false, true, true, false, false, false), 5);
        assert_eq!(ng_event_gate_code(false, false, false, false, false, true, false, true, false, true), 5);
        assert_eq!(ng_event_gate_code(false, true, true, false, false, false, false, false, false, false), -1);
        assert_eq!(ng_event_gate_code(false, false, false, false, false, false, true, false, false, false), -1);
        // wire: drop bit, adoption, terminal never adopts.
        assert_eq!(ng_event_wire_mask(true, true, false, false, false, false, false, false), 16);
        assert_eq!(ng_event_wire_mask(true, false, true, false, false, false, false, false), 16);
        assert_eq!(ng_event_wire_mask(true, false, false, false, false, false, false, false), 1 | 4);
        assert_eq!(ng_event_wire_mask(true, false, true, true, true, false, false, false), 4);
        assert_eq!(ng_event_wire_mask(true, false, false, false, true, false, false, false), 0);
        assert_eq!(ng_event_wire_mask(false, false, false, false, true, false, true, true), 4);
        assert_eq!(ng_event_wire_mask(false, false, false, false, true, false, true, false), 8);
        assert_eq!(ng_event_wire_mask(true, false, false, false, true, true, false, false), 2);
        assert_eq!(ng_event_wire_mask(false, true, false, false, false, false, false, false), -1);
        assert_eq!(ng_event_wire_mask(false, false, false, false, false, false, true, false), -1);
        // body: terminal body never revokes, scaffold still allowed.
        assert_eq!(ng_event_body_mask(true, true, 3, false, false, false, false), 4);
        assert_eq!(ng_event_body_mask(false, true, 4, true, true, false, true), 1 | 2 | 8);
        assert_eq!(ng_event_body_mask(false, true, 3, false, false, false, true), 1 | 4 | 8);
        assert_eq!(ng_event_body_mask(false, false, 3, false, true, true, false), 8);
        assert_eq!(ng_event_body_mask(false, true, 1, false, false, false, false), -1);
        assert_eq!(ng_event_body_mask(false, false, 3, true, false, false, false), -1);
        // terminal tail: owned settle, failure payload, recovery only.
        assert_eq!(ng_event_terminal_mask(true, true, true, true, true, false, true, false, false, false, false, false), 1);
        assert_eq!(ng_event_terminal_mask(true, true, true, true, false, true, true, false, false, false, false, false), 1);
        assert_eq!(ng_event_terminal_mask(true, true, true, true, false, false, true, true, true, true, false, true), 2 | 4 | 16);
        assert_eq!(ng_event_terminal_mask(true, true, true, true, false, false, true, true, true, true, true, false), 2);
        assert_eq!(ng_event_terminal_mask(false, false, false, false, false, false, true, false, false, false, false, true), 8 | 16);
        assert_eq!(ng_event_terminal_mask(true, true, false, true, false, false, true, false, false, false, false, false), 8);
        assert_eq!(ng_event_terminal_mask(false, false, false, false, false, false, false, false, false, false, false, true), 16);
        assert_eq!(ng_event_terminal_mask(false, false, false, false, true, false, true, false, false, false, false, false), -1);
    }

    #[test]
    fn settle_plans() {
        assert_eq!(ng_settle_entry_mask(false, false, false, 1, false, false, false, false, false, false), 0);
        assert_eq!(ng_settle_entry_mask(true, true, false, 1, false, false, false, false, false, false), 0);
        assert_eq!(ng_settle_entry_mask(true, false, true, 1, false, false, true, true, false, true), 1 | 2);
        assert_eq!(ng_settle_entry_mask(true, false, true, 1, false, false, true, true, true, false), 1);
        assert_eq!(ng_settle_entry_mask(true, false, true, 0, false, false, false, false, false, false), 1 | 4);
        assert_eq!(ng_settle_entry_mask(true, false, true, -1, false, false, false, false, false, false), 1);
        assert_eq!(ng_settle_entry_mask(true, false, true, 2, false, false, false, false, false, false), -1);
        assert_eq!(ng_settle_entry_mask(true, false, true, 0, false, false, true, false, false, false), -1);
        // late: background unknown notifies without cue; no-wire clears.
        assert_eq!(ng_settle_late_mask(-1, true, true, true, true, true, true, false, false, true, true, false, false, false), 1 | 2 | 8 | 16 | 32 | 64);
        assert_eq!(ng_settle_late_mask(1, true, true, false, false, true, false, false, false, false, false, false, false, false), 1 | 4);
        assert_eq!(ng_settle_late_mask(1, true, true, true, true, true, true, true, true, true, false, false, false, false), 1 | 2 | 8 | 16 | 32 | 128);
        assert_eq!(ng_settle_late_mask(0, true, true, true, true, true, true, false, false, true, true, true, false, false), -1);
        assert_eq!(ng_settle_late_mask(1, true, true, true, true, true, false, true, true, true, true, true, true, true), 1 | 2 | 8 | 16 | 256 | 512);
        assert_eq!(ng_settle_late_mask(1, true, true, true, true, true, false, false, true, true, false, false, false, false), -1);
        // exit: catch, finally independent release.
        assert_eq!(ng_settle_exit_mask(0, true, true, false), 1);
        assert_eq!(ng_settle_exit_mask(0, false, false, false), 0);
        assert_eq!(ng_settle_exit_mask(1, true, true, false), 2 | 4);
        assert_eq!(ng_settle_exit_mask(1, true, false, false), 2 | 8);
        assert_eq!(ng_settle_exit_mask(1, false, false, false), 8);
        assert_eq!(ng_settle_exit_mask(2, true, true, false), -1);
    }
}
