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


/// Interactive event branch: bit0 record the input update, bit1
/// clarify settled empty (remove + withdraw), bit2 clarify
/// replace the pending questions, bit3 clarify notify and
/// return, bit4 cancel parked (settled false), bit5 cancel
/// withdrawn, bit6 store the pending input and notify
/// attention. Flags behind the clarify return and behind
/// earlier short-circuits are guarded false by Dart. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_interactive_mask(
    input_update: bool,
    clarify_remaining: bool,
    remaining_empty: bool,
    previous_present: bool,
    questions_list: bool,
    cancel_expire: bool,
    settled_false: bool,
    id_present: bool,
) -> i64 {
    if (remaining_empty && !clarify_remaining)
        || (previous_present && !(clarify_remaining && !remaining_empty))
        || (questions_list && !previous_present)
        || (cancel_expire && clarify_remaining)
        || (settled_false && !cancel_expire)
        || (id_present && (clarify_remaining || cancel_expire))
    {
        return -1;
    }
    let mut mask = 0;
    if input_update {
        mask |= 1;
    }
    if clarify_remaining && remaining_empty {
        mask |= 2;
    }
    if clarify_remaining && !remaining_empty && previous_present && questions_list {
        mask |= 4;
    }
    if clarify_remaining {
        mask |= 8;
    }
    if !clarify_remaining && cancel_expire && settled_false {
        mask |= 16;
    }
    if !clarify_remaining && cancel_expire && !settled_false {
        mask |= 32;
    }
    if !clarify_remaining && !cancel_expire && id_present {
        mask |= 64;
    }
    mask
}

/// Subagent event branch, judged after the observed/visible
/// merges Dart already applied: bit0 mark turn subagent
/// presentation, bit1 add the merged child, bit2 replace it,
/// bit3 status becomes the active subagent, bit4 status
/// cleared, bit5 notify with meaningful activity. The
/// active-after flag is Dart's exact prediction of the child
/// list after the add/replace. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_subagent_mask(
    update_present: bool,
    presentation: bool,
    current: bool,
    activity_index_negative: bool,
    merged_complete: bool,
    status_kind_subagent: bool,
    active_after: bool,
) -> i64 {
    let status_gate = current && (!merged_complete || status_kind_subagent);
    if ((presentation || current || activity_index_negative || merged_complete) && !update_present)
        || (activity_index_negative && !current)
        || (status_kind_subagent && !(current && merged_complete))
        || (active_after && !status_gate)
    {
        return -1;
    }
    let mut mask = 0;
    if update_present && presentation {
        mask |= 1;
    }
    if update_present && current && activity_index_negative {
        mask |= 2;
    }
    if update_present && current && !activity_index_negative {
        mask |= 4;
    }
    if update_present && status_gate && active_after {
        mask |= 8;
    }
    if update_present && status_gate && !active_after {
        mask |= 16;
    }
    if update_present {
        mask |= 32;
    }
    mask
}

/// Body dispatch after the body mask: 0 reasoning, 1 message
/// start, 2 delta, 3 interim, 4 complete, 5 tool, 6 status.
/// Type code: 0 other, 1 start, 2 delta, 3 interim, 4
/// complete, 5 tool prefix. Reasoning only arrives on
/// reasoning types (code 0), and every message branch needs
/// the assistant row; tool and status do not. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_event_body_dispatch_code(
    reasoning_present: bool,
    assistant_present: bool,
    type_code: i64,
) -> i64 {
    if !(0..=5).contains(&type_code) || (reasoning_present && type_code != 0) {
        return -1;
    }
    if reasoning_present && assistant_present {
        0
    } else if assistant_present && (1..=4).contains(&type_code) {
        type_code
    } else if type_code == 5 {
        5
    } else {
        6
    }
}

/// Completion receipt decisions for the selected target row:
/// bit0 proven completion, bit1 owned successful completion,
/// bit2 voice final known, bit3 voice public final text,
/// bit4 row marked chat-response-complete. Flags behind the
/// proven chain's short-circuits are guarded false by Dart;
/// the persisted-turn capture itself stays Dart. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_completion_mask(
    wire_turn_present: bool,
    completion_nonempty: bool,
    text_equal_observed: bool,
    captured_persisted: bool,
    trim_equal_observed: bool,
    owns_response: bool,
    receipt_success: bool,
    public_delivery: bool,
) -> i64 {
    let exact = completion_nonempty && text_equal_observed;
    if (text_equal_observed && (wire_turn_present || !completion_nonempty))
        || (captured_persisted && (wire_turn_present || exact))
        || (trim_equal_observed && !(captured_persisted && completion_nonempty))
        || (receipt_success && !owns_response)
        || (public_delivery && !(owns_response && receipt_success))
    {
        return -1;
    }
    let proven = wire_turn_present
        || exact
        || (captured_persisted && completion_nonempty && trim_equal_observed);
    let mut mask = 4;
    if proven {
        mask |= 1;
    }
    if proven && owns_response && receipt_success {
        mask |= 2;
    }
    if owns_response && receipt_success && public_delivery {
        mask |= 8;
    }
    if owns_response && receipt_success {
        mask |= 16;
    }
    mask
}

/// Tool event branch: bit0 add kanban cards, bit1 trim the
/// kanban dock, bit2 add the tool activity, bit3 merge it,
/// bit4 refresh the running-tool status, bit5 alias the tool
/// id, bit6 write the timeline run, bit7 cap the tool list.
/// Dart predicts the merged activity and the exact tool count
/// after add/merge and the timeline removal; flags behind
/// earlier branches are guarded false. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_event_tool_mask(
    tool_complete: bool,
    kanban_cards_nonempty: bool,
    kanban_over_cap: bool,
    update_present: bool,
    update_excluded: bool,
    index_negative: bool,
    activity_terminal: bool,
    status_kind_tool: bool,
    tool_id_present: bool,
    assistant_present: bool,
    tools_length_after: i64,
) -> i64 {
    let applied = update_present && !update_excluded;
    if (kanban_cards_nonempty && !tool_complete)
        || (kanban_over_cap && !kanban_cards_nonempty)
        || (update_excluded && !update_present)
        || ((index_negative || activity_terminal || tool_id_present || assistant_present)
            && !applied)
        || (status_kind_tool && !activity_terminal)
        || tools_length_after < 0
        || (applied && tools_length_after == 0)
        || (!applied && tools_length_after != 0)
    {
        return -1;
    }
    let mut mask = 0;
    if kanban_cards_nonempty {
        mask |= 1;
    }
    if kanban_over_cap {
        mask |= 2;
    }
    if applied && index_negative {
        mask |= 4;
    }
    if applied && !index_negative {
        mask |= 8;
    }
    if applied && (!activity_terminal || status_kind_tool) {
        mask |= 16;
    }
    if applied && tool_id_present {
        mask |= 32;
    }
    if applied && assistant_present {
        mask |= 64;
    }
    if applied && tools_length_after > 512 {
        mask |= 128;
    }
    mask
}

/// Transient-memory bound excess: mode 0 display rows over
/// 256 (rows to remove after the first), mode 1 a row value
/// over 262144 code units (substring start). 0 when within
/// the bound. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_event_bound_count(mode: i64, length: i64) -> i64 {
    if length < 0 {
        return -1;
    }
    match mode {
        0 => (length - 256).max(0),
        1 => (length - 262144).max(0),
        _ => -1,
    }
}

/// Completion target gate: 0 no assistant row (null), 1 the
/// pending row as-is, 2 scan earlier rows for the sealed
/// interim this completion settles. Flags behind earlier
/// short-circuits are guarded false by Dart. -1 decline.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn ng_completion_target_gate_code(
    pending_index_negative: bool,
    pending_response_true: bool,
    content_nonempty: bool,
    interim_boundary_true: bool,
    response_previewed: bool,
    response_transformed: bool,
    response_reused: bool,
    raw_text_empty: bool,
) -> i64 {
    let gate = pending_response_true && !content_nonempty && interim_boundary_true;
    let flagged = response_previewed || response_transformed || response_reused;
    if ((pending_response_true || content_nonempty || interim_boundary_true)
        && pending_index_negative)
        || (content_nonempty && !pending_response_true)
        || (interim_boundary_true && !(pending_response_true && !content_nonempty))
        || (flagged && !gate)
        || (raw_text_empty && !(gate && flagged))
    {
        return -1;
    }
    if pending_index_negative {
        0
    } else if !gate || !flagged || raw_text_empty {
        1
    } else {
        2
    }
}

/// One scanned candidate row: 0 break (a real user row), 1
/// continue, 2 match (the sealed interim). Flags behind
/// earlier short-circuits are guarded false by Dart. -1
/// decline.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_completion_candidate_code(
    role_user: bool,
    display_kind_steer: bool,
    role_assistant: bool,
    interim_true: bool,
    content_equal: bool,
) -> i64 {
    let break_row = role_user && !display_kind_steer;
    if (display_kind_steer && !role_user)
        || (role_assistant && break_row)
        || (role_user && role_assistant)
        || (interim_true && !role_assistant)
        || (content_equal && !(role_assistant && interim_true))
    {
        return -1;
    }
    if break_row {
        0
    } else if !role_assistant || !interim_true || !content_equal {
        1
    } else {
        2
    }
}

/// Pause hold for keep-awake reconcile: 0 return, 1 hold.
/// Flags behind earlier short-circuits are guarded false by
/// Dart. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn ng_hold_reconcile_code(
    redirect_present: bool,
    active: bool,
    wire_emitted: bool,
    terminal_receipt_present: bool,
    settling: bool,
) -> i64 {
    if (active && redirect_present)
        || ((wire_emitted || terminal_receipt_present) && !(active && !redirect_present))
        || (terminal_receipt_present && wire_emitted)
        || (settling && !(active && (wire_emitted || terminal_receipt_present)))
    {
        return -1;
    }
    if redirect_present || !active || (!wire_emitted && !terminal_receipt_present) || settling {
        0
    } else {
        1
    }
}

// ---- ng2_: normal_gateway_application_session.dart plans ----
// Flag/code/count only; ids, content and secrets stay Dart.
macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}
plan!(
    /// Phase 0 entry (0 return, 1 notify), phase 1 listener step
    /// (0 stop, 1 skip listener, 2 call listener), phase 2 final is
    /// ng2_notify_final. Guarded flags.
    ng2_notify_gate(phase: i64, closed: bool, redirected: bool, current: bool, revision_matches: bool, listener_same: bool) {
        match phase {
            0 => {
                if current || revision_matches || listener_same { return -1; }
                i64::from(!closed && !redirected)
            }
            1 => {
                if closed || redirected { return -1; }
                if listener_same && !(current && revision_matches) { return -1; }
                if !(current && revision_matches) { 0 }
                else if listener_same { 2 } else { 1 }
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 skip onActivityChanged, 1 call it.
    ng2_notify_final(current: bool, revision_matches: bool) {
        i64::from(current && revision_matches)
    }
);
plan!(
    /// Phase 0..=7 (idle..failed), decline outside. Returns activity
    /// state code: 0 none, 1 submitted, 2 running, 3 needsInput,
    /// 4 reconciling, 5 unknown, 6 completed, 7 failed. needsInput
    /// only for an active phase with pending input.
    ng2_activity_state(phase: i64, pending_input: bool) {
        if !(0..=7).contains(&phase) { return -1; }
        let base = match phase { 0 | 1 => 0, 2 => 1, 3 => 2, 4 => 4, 5 => 5, 6 => 6, _ => 7 };
        if pending_input && matches!(phase, 2..=4) { 3 } else { base }
    }
);
plan!(
    /// 0 changed, 1 unchanged activity record.
    ng2_activity_unchanged(has_previous: bool, turn_equal: bool, local_equal: bool, stored_equal: bool, lineage_equal: bool, state_equal: bool) {
        if (turn_equal || local_equal || stored_equal || lineage_equal || state_equal) && !has_previous { return -1; }
        i64::from(has_previous && turn_equal && local_equal && stored_equal && lineage_equal && state_equal)
    }
);
plan!(
    /// Mask bit0 heartbeat due, bit1 return early (unchanged without
    /// heartbeat), bit2 retry activity on that early return. Negative
    /// elapsed counts as 0.
    ng2_activity_heartbeat(unchanged: bool, active: bool, meaningful: bool, elapsed_ms: i64, interval_ms: i64) {
        if interval_ms < 0 { return -1; }
        let elapsed = elapsed_ms.max(0);
        let heartbeat = unchanged && active && meaningful && elapsed >= interval_ms;
        let early = unchanged && !heartbeat;
        i64::from(heartbeat) | (i64::from(early) << 1) | (i64::from(early && meaningful) << 2)
    }
);
plan!(
    /// 0 explicit updatedAt, 1 previous updatedAt, 2 now.
    ng2_activity_updated_pick(has_explicit: bool, unchanged: bool, heartbeat: bool) {
        if heartbeat && !unchanged { return -1; }
        if has_explicit { 0 } else if unchanged && !heartbeat { 1 } else { 2 }
    }
);
plan!(
    /// 0 delegate to root, 1 return false, 2 throw no steer support,
    /// 3 proceed. Redirect first, then canSteer/empty, then send null.
    ng2_steer_entry(redirected: bool, can_steer: bool, guidance_empty: bool, send_null: bool) {
        if (can_steer || guidance_empty || send_null) && redirected { return -1; }
        if send_null && (!can_steer || guidance_empty) { return -1; }
        if redirected { 0 } else if !can_steer || guidance_empty { 1 }
        else if send_null { 2 } else { 3 }
    }
);
plan!(
    /// Phase 0 pre-send (0 return false, 1 send), phase 1 accepted
    /// (0 return false, 1 confirm check), phase 2 confirm (0 throw
    /// unconfirmed, 1 insert guidance). Guarded flags.
    ng2_steer_confirm(phase: i64, current: bool, active: bool, accepted: bool, settling: bool, terminal_generation: bool) {
        match phase {
            0 => {
                if accepted || settling || terminal_generation { return -1; }
                i64::from(current && active)
            }
            1 => {
                if current || active || settling || terminal_generation { return -1; }
                i64::from(accepted)
            }
            2 => {
                if accepted { return -1; }
                i64::from(current && active && !settling && !terminal_generation)
            }
            _ => -1,
        }
    }
);
plan!(
    /// Insert index for guidance: assistant index, or len when -1.
    /// Declines index < -1 or >= len, and negative len.
    ng2_steer_insert(assistant_index: i64, len: i64) {
        if len < 0 || assistant_index < -1 || assistant_index >= len { return -1; }
        if assistant_index < 0 { len } else { assistant_index }
    }
);
plan!(
    /// 0 delegate to root, 1 return false, 2 interrupt via client
    /// (null client yields false in Dart).
    ng2_interrupt_gate(redirected: bool, active: bool, wire_emitted: bool, has_client: bool) {
        if (active || wire_emitted || has_client) && redirected { return -1; }
        if has_client && !(active && wire_emitted) { return -1; }
        if redirected { 0 } else if active && wire_emitted { 2 } else { 1 }
    }
);
plan!(
    /// 0 repost parked, 1 return (not background), 2 return (already
    /// notified), 3 post, 4 evict oldest then post. The add happens
    /// in Dart before the cap check; length_after_add is post-add.
    ng2_attention_entry(parked_present: bool, background: bool, already_notified: bool, length_after_add: i64) {
        if length_after_add < 0 { return -1; }
        if (background || already_notified) && parked_present { return -1; }
        if already_notified && !background { return -1; }
        if parked_present { 0 }
        else if !background { 1 }
        else if already_notified { 2 }
        else if length_after_add > 256 { 4 } else { 3 }
    }
);
plan!(
    /// Mask bit0 approval kind (else input), bit1 onlyAlertOnce
    /// (identity present), bit2 eventId is identity (else requestId).
    ng2_attention_kind(is_approval: bool, has_identity: bool) {
        i64::from(is_approval) | (i64::from(has_identity) << 1)
            | (i64::from(has_identity) << 2)
    }
);
plan!(
    /// 0 return, else kind code 1 credits, 2 plugin, 3 backgroundDone.
    /// Notification wins over notice. Guarded flags.
    ng2_aux_notify_kind(background: bool, is_notification_type: bool, has_notification: bool, credits_prefix: bool, has_notice: bool, notice_background: bool) {
        if (is_notification_type || has_notification || credits_prefix || has_notice || notice_background) && !background { return -1; }
        if has_notification && !is_notification_type { return -1; }
        if credits_prefix && !has_notification { return -1; }
        if notice_background && !has_notice { return -1; }
        if !background { 0 }
        else if has_notification { if credits_prefix { 1 } else { 2 } }
        else if has_notice { if notice_background { 3 } else { 2 } }
        else { 0 }
    }
);
plan!(
    /// Phase 0 entry (0 keep, 1 check pairs), phase 1 pair step
    /// (0 keep, 1 pair ok), phase 2 tail (0 keep, 1 clean). Rows
    /// empty or odd keep the scaffolds. Guarded flags.
    ng2_clean_empty_gate(phase: i64, completed: bool, floor_blocked: bool, has_presentation: bool, rows_len: i64, pair_ok: bool, fresh_ok: bool) {
        match phase {
            0 => {
                if pair_ok || fresh_ok { return -1; }
                if rows_len < 0 { return -1; }
                i64::from(completed && !floor_blocked && !has_presentation
                    && rows_len > 0 && rows_len % 2 == 0)
            }
            1 => {
                if completed || floor_blocked || has_presentation || fresh_ok || rows_len != 0 { return -1; }
                i64::from(pair_ok)
            }
            2 => {
                if completed || floor_blocked || has_presentation || pair_ok || rows_len != 0 { return -1; }
                i64::from(fresh_ok)
            }
            _ => -1,
        }
    }
);
plan!(
    /// Mask bit0 reject for handoff, bit1 restore draft, bit2 retire
    /// marker. Guarded flags.
    ng2_handoff_mask(active: bool, listeners_empty: bool, draft_allowed: bool, has_draft: bool, has_handle: bool, has_marker: bool) {
        if (listeners_empty || draft_allowed || has_draft || has_handle || has_marker) && !active { return -1; }
        if has_handle && !(listeners_empty && draft_allowed && has_draft) { return -1; }
        let restore = active && listeners_empty && draft_allowed && has_draft && has_handle;
        i64::from(active) | (i64::from(restore) << 1)
            | (i64::from(active && has_marker) << 2)
    }
);
plan!(
    /// Phase 0 attached (mask bit0 attached, bit1 superseded, bit2
    /// current), phase 1 observe entry (0 delegate root, 1 return
    /// false, 2 accept check). Guarded flags.
    ng2_history_read(phase: i64, closed: bool, redirected: bool, local_equal: bool, binding_equal: bool, stored_matches: bool, generation_equal: bool, superseded: bool, active: bool) {
        match phase {
            0 => {
                if active { return -1; }
                let attached = !closed && !redirected && local_equal && binding_equal && stored_matches;
                i64::from(attached) | (i64::from(superseded) << 1)
                    | (i64::from(attached && generation_equal && !superseded) << 2)
            }
            1 => {
                if local_equal || binding_equal || stored_matches || generation_equal || superseded { return -1; }
                if redirected { 0 } else if closed || active { 1 } else { 2 }
            }
            _ => -1,
        }
    }
);
plan!(
    /// 0 return, 1 accept+clean+notify. Guarded flags.
    ng2_refresh_settled_gate(has_stored: bool, current: bool, active: bool, accepted: bool) {
        if (current || active || accepted) && !has_stored { return -1; }
        if accepted && !(current && !active) { return -1; }
        i64::from(has_stored && current && !active && accepted)
    }
);
plan!(
    /// 0 no received presentation, 1 has received presentation.
    ng2_has_received_presentation(runs_nonempty: bool, tools_nonempty: bool, subagent_presentation: bool, assistant_content: bool) {
        i64::from(runs_nonempty || tools_nonempty || subagent_presentation || assistant_content)
    }
);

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

    // Brute force: every flag combination of the nine event
    // plans against the Dart originals, with -1 exactly for
    // combinations Dart's guarded flags cannot produce.
    fn flags(n: u32, bits: u32) -> Vec<bool> {
        (0..n).map(|i| bits >> i & 1 == 1).collect()
    }

    #[test]
    fn event_branch_plans_brute_force() {
        for bits in 0..256u32 {
            let f = flags(8, bits);
            let (iu, cr, re, pp, ql, ce, sf, id) =
                (f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7]);
            let possible = !(re && !cr)
                && !(pp && !(cr && !re))
                && !(ql && !pp)
                && !(ce && cr)
                && !(sf && !ce)
                && !(id && (cr || ce));
            let want = if !possible {
                -1
            } else {
                (iu as i64)
                    | if cr && re { 2 } else { 0 }
                    | if cr && !re && pp && ql { 4 } else { 0 }
                    | if cr { 8 } else { 0 }
                    | if !cr && ce && sf { 16 } else { 0 }
                    | if !cr && ce && !sf { 32 } else { 0 }
                    | if !cr && !ce && id { 64 } else { 0 }
            };
            assert_eq!(ng_event_interactive_mask(iu, cr, re, pp, ql, ce, sf, id), want, "{bits}");
        }
        for bits in 0..128u32 {
            let f = flags(7, bits);
            let (up, pr, cu, an, mc, ss, aa) = (f[0], f[1], f[2], f[3], f[4], f[5], f[6]);
            let gate = cu && (!mc || ss);
            let possible = !((pr || cu || an || mc) && !up)
                && !(an && !cu)
                && !(ss && !(cu && mc))
                && !(aa && !gate);
            let want = if !possible {
                -1
            } else {
                (if up && pr { 1 } else { 0 })
                    | if up && cu && an { 2 } else { 0 }
                    | if up && cu && !an { 4 } else { 0 }
                    | if up && gate && aa { 8 } else { 0 }
                    | if up && gate && !aa { 16 } else { 0 }
                    | if up { 32 } else { 0 }
            };
            assert_eq!(ng_event_subagent_mask(up, pr, cu, an, mc, ss, aa), want, "{bits}");
        }
        for bits in 0..4u32 {
            let f = flags(2, bits);
            for tc in -1..=6i64 {
                let want = if !(0..=5).contains(&tc) || (f[0] && tc != 0) {
                    -1
                } else if f[0] && f[1] {
                    0
                } else if f[1] && (1..=4).contains(&tc) {
                    tc
                } else if tc == 5 {
                    5
                } else {
                    6
                };
                assert_eq!(ng_event_body_dispatch_code(f[0], f[1], tc), want, "{bits} {tc}");
            }
        }
        for bits in 0..256u32 {
            let f = flags(8, bits);
            let (wt, ne, eq, cap, te, ow, rc, pd) =
                (f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7]);
            let exact = ne && eq;
            let possible = !(eq && (wt || !ne))
                && !(cap && (wt || exact))
                && !(te && !(cap && ne))
                && !(rc && !ow)
                && !(pd && !(ow && rc));
            let proven = wt || exact || (cap && ne && te);
            let want = if !possible {
                -1
            } else {
                4 | (if proven { 1 } else { 0 })
                    | if proven && ow && rc { 2 } else { 0 }
                    | if ow && rc && pd { 8 } else { 0 }
                    | if ow && rc { 16 } else { 0 }
            };
            assert_eq!(ng_event_completion_mask(wt, ne, eq, cap, te, ow, rc, pd), want, "{bits}");
        }
        for bits in 0..1024u32 {
            let f = flags(10, bits);
            for len in [-1i64, 0, 1, 512, 513] {
                let (tc, kc, ko, up, ue, an, at, st, ti, ap) =
                    (f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9]);
                let applied = up && !ue;
                let possible = !(kc && !tc)
                    && !(ko && !kc)
                    && !(ue && !up)
                    && !((an || at || ti || ap) && !applied)
                    && !(st && !at)
                    && len >= 0
                    && !(applied && len == 0)
                    && !(!applied && len != 0);
                let want = if !possible {
                    -1
                } else {
                    (if kc { 1 } else { 0 })
                        | if ko { 2 } else { 0 }
                        | if applied && an { 4 } else { 0 }
                        | if applied && !an { 8 } else { 0 }
                        | if applied && (!at || st) { 16 } else { 0 }
                        | if applied && ti { 32 } else { 0 }
                        | if applied && ap { 64 } else { 0 }
                        | if applied && len > 512 { 128 } else { 0 }
                };
                assert_eq!(
                    ng_event_tool_mask(tc, kc, ko, up, ue, an, at, st, ti, ap, len),
                    want,
                    "{bits} {len}"
                );
            }
        }
        for mode in -1..=2i64 {
            for len in [-1i64, 0, 255, 256, 257, 262144, 262145, 300000] {
                let want = match (mode, len) {
                    (_, l) if l < 0 => -1,
                    (0, l) => (l - 256).max(0),
                    (1, l) => (l - 262144).max(0),
                    _ => -1,
                };
                assert_eq!(ng_event_bound_count(mode, len), want, "{mode} {len}");
            }
        }
        for bits in 0..256u32 {
            let f = flags(8, bits);
            let (neg, pr, cn, ib, pv, tr, ru, re) =
                (f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7]);
            let gate = pr && !cn && ib;
            let flagged = pv || tr || ru;
            let possible = !((pr || cn || ib) && neg)
                && !(cn && !pr)
                && !(ib && !(pr && !cn))
                && !(flagged && !gate)
                && !(re && !(gate && flagged));
            let want = if !possible {
                -1
            } else if neg {
                0
            } else if !gate || !flagged || re {
                1
            } else {
                2
            };
            assert_eq!(
                ng_completion_target_gate_code(neg, pr, cn, ib, pv, tr, ru, re),
                want,
                "{bits}"
            );
        }
        for bits in 0..32u32 {
            let f = flags(5, bits);
            let (ru, ds, ra, it, ce) = (f[0], f[1], f[2], f[3], f[4]);
            let break_row = ru && !ds;
            let possible = !(ds && !ru)
                && !(ra && break_row)
                && !(ru && ra)
                && !(it && !ra)
                && !(ce && !(ra && it));
            let want = if !possible {
                -1
            } else if break_row {
                0
            } else if !ra || !it || !ce {
                1
            } else {
                2
            };
            assert_eq!(ng_completion_candidate_code(ru, ds, ra, it, ce), want, "{bits}");
        }
        for bits in 0..32u32 {
            let f = flags(5, bits);
            let (rp, ac, we, tp, se) = (f[0], f[1], f[2], f[3], f[4]);
            let possible = !(ac && rp)
                && !((we || tp) && !(ac && !rp))
                && !(tp && we)
                && !(se && !(ac && (we || tp)));
            let want = if !possible {
                -1
            } else if rp || !ac || (!we && !tp) || se {
                0
            } else {
                1
            };
            assert_eq!(ng_hold_reconcile_code(rp, ac, we, tp, se), want, "{bits}");
        }
    }
}
#[cfg(test)]
mod tests_ng2 {
    use super::*;
    fn b(m: u32, i: u32) -> bool { m >> i & 1 == 1 }
    #[test]
    fn ng2_truth_tables() {
        for phase in -1..9i64 { for pending in [false, true] {
            let exp = if !(0..=7).contains(&phase) { -1 }
                else if pending && matches!(phase, 2..=4) { 3 }
                else { match phase { 0 | 1 => 0, 2 => 1, 3 => 2, 4 => 4, 5 => 5, 6 => 6, _ => 7 } };
            assert_eq!(ng2_activity_state(phase, pending), exp);
        } }
        for m in 0..64u32 {
            let v: Vec<bool> = (0..6).map(|i| b(m, i)).collect();
            assert_eq!(ng2_activity_unchanged(v[0], v[1], v[2], v[3], v[4], v[5]),
                if v[1..].iter().any(|x| *x) && !v[0] { -1 }
                else { i64::from(v.iter().all(|x| *x)) }, "{m}");
            assert_eq!(ng2_aux_notify_kind(v[0], v[1], v[2], v[3], v[4], v[5]),
                if (v[1..].iter().any(|x| *x) && !v[0]) || (v[2] && !v[1])
                    || (v[3] && !v[2]) || (v[5] && !v[4]) { -1 }
                else if !v[0] { 0 }
                else if v[2] { if v[3] { 1 } else { 2 } }
                else if v[4] { if v[5] { 3 } else { 2 } } else { 0 }, "{m}");
            assert_eq!(ng2_handoff_mask(v[0], v[1], v[2], v[3], v[4], v[5]),
                if (v[1..].iter().any(|x| *x) && !v[0])
                    || (v[4] && !(v[1] && v[2] && v[3])) { -1 }
                else { i64::from(v[0])
                    | (i64::from(v[0] && v[1] && v[2] && v[3] && v[4]) << 1)
                    | (i64::from(v[0] && v[5]) << 2) }, "{m}");
        }
        for m in 0..16u32 {
            let v: Vec<bool> = (0..4).map(|i| b(m, i)).collect();
            assert_eq!(ng2_steer_entry(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && v[0]) || (v[3] && (!v[1] || v[2])) { -1 }
                else if v[0] { 0 } else if !v[1] || v[2] { 1 }
                else if v[3] { 2 } else { 3 });
            assert_eq!(ng2_interrupt_gate(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && v[0]) || (v[3] && !(v[1] && v[2])) { -1 }
                else if v[0] { 0 } else if v[1] && v[2] { 2 } else { 1 });
            assert_eq!(ng2_refresh_settled_gate(v[0], v[1], v[2], v[3]),
                if ((v[1] || v[2] || v[3]) && !v[0]) || (v[3] && !(v[1] && !v[2])) { -1 }
                else { i64::from(v[0] && v[1] && !v[2] && v[3]) });
            assert_eq!(ng2_has_received_presentation(v[0], v[1], v[2], v[3]),
                i64::from(v.iter().any(|x| *x)));
        }
        for m in 0..8u32 {
            let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
            for elapsed in [-5i64, 0, 9, 10, 11] {
                let hb = v[0] && v[1] && v[2] && elapsed.max(0) >= 10;
                let early = v[0] && !hb;
                assert_eq!(ng2_activity_heartbeat(v[0], v[1], v[2], elapsed, 10),
                    i64::from(hb) | (i64::from(early) << 1) | (i64::from(early && v[2]) << 2));
            }
            assert_eq!(ng2_activity_updated_pick(v[0], v[1], v[2]),
                if v[2] && !v[1] { -1 } else if v[0] { 0 }
                else if v[1] && !v[2] { 1 } else { 2 });
            assert_eq!(ng2_notify_final(v[0], v[1]), i64::from(v[0] && v[1]));
            assert_eq!(ng2_attention_kind(v[0], v[1]),
                i64::from(v[0]) | (i64::from(v[1]) << 1) | (i64::from(v[1]) << 2));
        }
        for idx in -2..5i64 { for len in -1..5i64 {
            assert_eq!(ng2_steer_insert(idx, len),
                if len < 0 || idx < -1 || idx >= len { -1 }
                else if idx < 0 { len } else { idx });
        } }
        for m in 0..8u32 { for len in [0i64, 256, 257] {
            let v: Vec<bool> = (0..3).map(|i| b(m, i)).collect();
            assert_eq!(ng2_attention_entry(v[0], v[1], v[2], len),
                if ((v[1] || v[2]) && v[0]) || (v[2] && !v[1]) { -1 }
                else if v[0] { 0 } else if !v[1] { 1 } else if v[2] { 2 }
                else if len > 256 { 4 } else { 3 });
        } }
        assert_eq!(ng2_notify_gate(0, false, false, false, false, false), 1);
        assert_eq!(ng2_notify_gate(1, false, false, true, true, false), 1);
        assert_eq!(ng2_notify_gate(1, false, false, false, true, false), 0);
        assert_eq!(ng2_steer_confirm(0, true, true, false, false, false), 1);
        assert_eq!(ng2_steer_confirm(2, true, true, false, true, false), 0);
        assert_eq!(ng2_clean_empty_gate(0, true, false, false, 3, false, false), 0);
        assert_eq!(ng2_clean_empty_gate(0, true, false, false, 0, false, false), 0);
        assert_eq!(ng2_clean_empty_gate(0, true, false, false, 2, false, false), 1);
        assert_eq!(ng2_history_read(0, false, false, true, true, true, true, false, false), 5);
        assert_eq!(ng2_history_read(1, false, true, false, false, false, false, false, false), 0);
    }
}

