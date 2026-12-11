//! Pure decisions from `chat_controller.dart`. Only flags, codes and
//! counts cross the bridge; ids, content and secrets stay in Dart.

/// Bounded tool JSON plan: 0 text, 1 null, 2 compact, 3 pretty.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_bounded_json_code(has_text: bool, has_value: bool, compact_len: i64) -> i64 {
    if has_text {
        0
    } else if !has_value {
        1
    } else if compact_len > 16000 {
        2
    } else {
        3
    }
}

/// System kind code: task 0, process 1, note 2, summary 3.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_system_kind_code(is_lcm: bool, is_process: bool) -> i64 {
    if is_lcm {
        3
    } else if is_process {
        1
    } else {
        0
    }
}

/// Command outcome keeps the draft. Result codes follow the Dart enum
/// order: done 0, sentAsPrompt 1, prefill 2, refused 3, failed 4,
/// deliveryUnknown 5, unsupported 6.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_command_keeps_draft(result_code: i64) -> bool {
    (3..=6).contains(&result_code)
}

/// Approval choices mask: bit0 add session, bit1 add always.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_approval_choices_mask(
    offered_empty: bool,
    smart_denied_true: bool,
    allow_session_false: bool,
    allow_permanent_false: bool,
) -> i64 {
    if !offered_empty || smart_denied_true || allow_session_false {
        0
    } else if allow_permanent_false {
        1
    } else {
        3
    }
}

/// A project folder may be picked.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_can_pick_project(
    disposed: bool,
    creating_session: bool,
    create_uncertain: bool,
    runtime_null: bool,
    stored_null: bool,
    items_empty: bool,
    running: bool,
) -> bool {
    !disposed
        && !creating_session
        && !create_uncertain
        && runtime_null
        && stored_null
        && items_empty
        && !running
}

/// Catalog response is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_respond_catalog_refused(
    disposed: bool,
    runtime_null: bool,
    current_null: bool,
    op_id_mismatch: bool,
    settled: bool,
) -> bool {
    disposed || runtime_null || current_null || op_id_mismatch || settled
}

/// Revision is adopted.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_adopt_revision(authoritative: bool, has_revision: bool, next: i64, current: i64) -> bool {
    authoritative || !has_revision || next > current
}

/// Persisted-id adoption stops.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_adopt_persisted_stop(cut: i64, row_count: i64) -> bool {
    cut > 0 || row_count < 60
}

/// History row is hidden.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_history_row_hidden(
    display_hidden: bool,
    metadata_is_map: bool,
    model_only_true: bool,
) -> bool {
    display_hidden || (metadata_is_map && model_only_true)
}

/// Snapshot missed frames.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_snapshot_missed(
    has_previous: bool,
    sequence: i64,
    epoch_differs: bool,
    previous_sequence: i64,
) -> bool {
    if has_previous {
        epoch_differs || previous_sequence < sequence
    } else {
        sequence > 0
    }
}

/// Resync is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_resync_refused(
    disposed: bool,
    runtime_null: bool,
    stored_null: bool,
    held_present: bool,
    attaching: bool,
    connected: bool,
) -> bool {
    disposed || runtime_null || stored_null || held_present || attaching || !connected
}

/// History window limit.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_history_limit(row_count: i64) -> i64 {
    row_count.max(60).clamp(1, 500)
}

/// Reconcile must fetch rows.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_reconcile_fetch_rows(
    canonical: bool,
    snapshot_null: bool,
    generation_equal: bool,
    foreground: bool,
    was_running: bool,
    now_running: bool,
) -> bool {
    let same_turn = !canonical || snapshot_null || generation_equal;
    !(foreground && was_running && now_running && same_turn)
}

/// Local queue drain is blocked.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_local_drain_blocked(
    drain_scheduled: bool,
    queue_paused: bool,
    running: bool,
    has_next: bool,
) -> bool {
    drain_scheduled || queue_paused || running || !has_next
}

/// Create failure marks the session uncertain.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_create_mark_uncertain(error_code: i64) -> bool {
    !matches!(error_code, -32601 | -32602 | 4000)
}

/// Upload route: 0 staged, 1 image inline, 2 file inline.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_upload_route_code(byte_count: i64, is_image: bool) -> i64 {
    if byte_count > 12_000_000 {
        0
    } else if is_image {
        1
    } else {
        2
    }
}

/// Staged listing plan: 0 ok, 1 too large, 2 upload failed.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_staged_listing_code(status_code: i64, home_empty: bool) -> i64 {
    if status_code == 404 || status_code == 405 {
        1
    } else if status_code != 200 || home_empty {
        2
    } else {
        0
    }
}

/// Fleet send is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_fleet_send_refused(
    has_fleet: bool,
    attachments_nonempty: bool,
    has_composer_image: bool,
    route_mismatch: bool,
    runtime_null: bool,
    runtime_mismatch: bool,
    fleet_current: bool,
) -> bool {
    has_fleet
        && (attachments_nonempty
            || has_composer_image
            || route_mismatch
            || runtime_null
            || runtime_mismatch
            || !fleet_current)
}

/// Steer acknowledgement is a rejection.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_steer_rejected(status_queued: bool, voice_stopped_true: bool) -> bool {
    !status_queued && !voice_stopped_true
}

/// Live session plan: 0 live, 1 null, 2 ensure session.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_live_session_code(has_live: bool, has_stored: bool, create: bool) -> i64 {
    if has_live {
        0
    } else if !has_stored && !create {
        1
    } else {
        2
    }
}

/// Phone tool answer is refused. Kind codes follow the Dart enum order:
/// approval 0, clarify 1, secret 2, saveLogin 3, setupBeat 4.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_phone_tool_answer_refused(
    disposed: bool,
    draft_owner_current: bool,
    kind_code: i64,
    has_expected: bool,
    expected_identical: bool,
    raw_identical: bool,
) -> bool {
    disposed
        || !draft_owner_current
        || kind_code != 0
        || (has_expected && !expected_identical)
        || !raw_identical
}

/// Model confirmation clear plan: 0 none, 1 clear both, 2 clear
/// confirmation only.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_model_confirmation_clear_code(
    has_retained: bool,
    retained_key_equal: bool,
    confirm: bool,
    confirmation_key_equal: bool,
    confirmation_sent: bool,
) -> i64 {
    if has_retained && !retained_key_equal {
        1
    } else if !confirm && (!confirmation_key_equal || !confirmation_sent) {
        2
    } else {
        0
    }
}

/// Model confirmation token is used.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_model_use_token(
    key_equal: bool,
    has_token: bool,
    token_nonempty: bool,
    confirm: bool,
    confirmation_sent: bool,
) -> bool {
    key_equal && has_token && token_nonempty && (confirm || confirmation_sent)
}

/// Model fence retry plan: 0 no fence or retried, 1 fence without
/// continue, 2 continue retry.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_model_fence_retry_code(
    revision_conflict: bool,
    stale_generation: bool,
    retried: bool,
    has_revision: bool,
    has_generation: bool,
    revision_changed: bool,
    generation_changed: bool,
) -> i64 {
    if !(revision_conflict || stale_generation) || retried {
        0
    } else if has_revision && has_generation && (revision_changed || generation_changed) {
        2
    } else {
        1
    }
}

/// Canonical replay header is rejected.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_canonical_replay_header_rejected(
    snapshot_required_false: bool,
    truncated_false: bool,
    epoch_equal: bool,
    latest_is_int: bool,
    events_is_list: bool,
    latest: i64,
    from: i64,
) -> bool {
    !snapshot_required_false
        || !truncated_false
        || !epoch_equal
        || !latest_is_int
        || !events_is_list
        || latest < from
}

/// Transcript reload is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_reload_refused(id_null: bool, disposed: bool) -> bool {
    id_null || disposed
}

/// History page is full.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_history_page_full(page_len: i64, limit: i64) -> bool {
    page_len >= limit
}

/// Loading older history is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_load_older_refused(
    id_null: bool,
    has_older: bool,
    loading_older: bool,
    loading_history: bool,
) -> bool {
    id_null || !has_older || loading_older || loading_history
}

/// Older-history fetch offset.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_load_older_offset(row_len: i64, shift: i64) -> i64 {
    row_len + shift
}

/// Older-history guard moved during the fetch.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_load_older_guard_moved(
    row_len: i64,
    guard_len: i64,
    shift: i64,
    guard_shift: i64,
) -> bool {
    row_len != guard_len || shift != guard_shift
}

/// Older-history shift after a page.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_older_shift_after(shift: i64, page_len: i64, unknown_len: i64) -> i64 {
    shift + page_len - unknown_len
}

/// Persisted-id adoption is refused.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_adopt_refused(id_null: bool, disposed: bool, adopting: bool, row_empty: bool) -> bool {
    id_null || disposed || adopting || row_empty
}

/// Persisted-id adoption page offset.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_adopt_page_offset(page: i64, page_size: i64) -> i64 {
    page * page_size
}

/// Persisted-id adoption fetch is aborted.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_adopt_fetch_aborted(
    disposed: bool,
    stored_mismatch: bool,
    row_len: i64,
    baseline: i64,
) -> bool {
    disposed || stored_mismatch || row_len != baseline
}

/// Older-history shift after adoption.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_adopt_shift_after(shift: i64, adopted: i64) -> i64 {
    (shift - adopted).max(0)
}

/// Snapshot header is rejected.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_snapshot_header_rejected(
    epoch_valid: bool,
    sequence_is_int: bool,
    sequence: i64,
) -> bool {
    !epoch_valid || !sequence_is_int || sequence < 0
}

/// Settled-turn frame plan: 0 apply, 1 clear drop flag then apply, 2 drop.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_settled_frame_code(
    draining: bool,
    drop_settled: bool,
    is_start: bool,
    is_settled: bool,
) -> i64 {
    if draining && drop_settled && is_start {
        1
    } else if draining && drop_settled && is_settled {
        2
    } else {
        0
    }
}

/// Legacy sequence plan: 0 apply, 1 drop, 2 catch up.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_legacy_seq_code(
    has_seq: bool,
    has_last: bool,
    epoch_mismatch: bool,
    seq: i64,
    last: i64,
) -> i64 {
    if !has_seq || !has_last {
        0
    } else if epoch_mismatch || seq > last + 1 {
        2
    } else if seq <= last {
        1
    } else {
        0
    }
}

/// Canonical sequence plan: 0 apply, 1 drop, 2 catch up, 3 gap apply.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_canonical_seq_code(
    missing: bool,
    epoch_same: bool,
    draining: bool,
    retired: bool,
    seq: i64,
    cursor_seq: i64,
) -> i64 {
    if missing {
        0
    } else if !epoch_same {
        if draining || retired {
            1
        } else {
            2
        }
    } else if seq <= cursor_seq {
        1
    } else if seq > cursor_seq + 1 {
        if draining {
            3
        } else {
            2
        }
    } else {
        0
    }
}

/// Reattach plan: 0 nothing, 1 attach, 2 catch up resubscribe, 3 attach then catch up.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_reattach_code(
    disposed: bool,
    attached_once: bool,
    canonical: bool,
    has_cursor: bool,
) -> i64 {
    if disposed {
        0
    } else if !attached_once {
        1
    } else if canonical && has_cursor {
        2
    } else {
        3
    }
}

/// Catch-up source: 0 none, 1 canonical replay, 2 legacy replay.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_catchup_source_code(
    has_runtime: bool,
    canonical: bool,
    has_cursor: bool,
    has_last_seq: bool,
    epoch_equal: bool,
) -> i64 {
    if has_runtime && canonical && has_cursor {
        1
    } else if has_runtime && !canonical && has_last_seq && epoch_equal {
        2
    } else {
        0
    }
}

/// Legacy replay header is rejected.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_legacy_replay_header_rejected(
    latest_is_num: bool,
    events_is_list: bool,
    truncated_false: bool,
    has_epoch: bool,
    epoch_equal: bool,
    latest_below_from: bool,
) -> bool {
    !latest_is_num
        || !events_is_list
        || !truncated_false
        || (has_epoch && !epoch_equal)
        || latest_below_from
}

/// Replay frame plan: 0 accept, 1 skip duplicate, 2 reject replay.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_replay_frame_code(
    is_map: bool,
    session_equal: bool,
    epoch_equal: bool,
    seq_is_int: bool,
    seq: i64,
    cursor: i64,
) -> i64 {
    if !is_map || !session_equal || !epoch_equal || !seq_is_int {
        2
    } else if seq <= cursor {
        1
    } else if seq != cursor + 1 {
        2
    } else {
        0
    }
}

/// Message-complete mask: bit0 replace text, bit1 adopt usage,
/// bit2 last failed, bit3 last interrupted, bit4 live cue,
/// -1 decline. Outcome code is 0 other, 1 error, 2 interrupted.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_message_complete_mask(
    text_present: bool,
    reply_empty: bool,
    reply_gap: bool,
    text_trim_nonempty: bool,
    usage_present: bool,
    outcome_code: i64,
    live: bool,
) -> i64 {
    if !(0..=2).contains(&outcome_code) {
        return -1;
    }
    let mut mask = 0;
    if text_present && (reply_empty || (reply_gap && text_trim_nonempty)) {
        mask |= 1;
    }
    if usage_present {
        mask |= 2;
    }
    if outcome_code == 1 {
        mask |= 4;
    }
    if outcome_code == 2 {
        mask |= 8;
    }
    if live && outcome_code == 0 {
        mask |= 16;
    }
    mask
}

/// Tool-complete mask: bit0 early return (no id), bit1 create tool,
/// bit2 failed, bit3 adopt duration, bit4 adopt summary, -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_tool_complete_mask(
    id_present: bool,
    tool_found: bool,
    result_is_map: bool,
    success_false: bool,
    error_present: bool,
    duration_is_num: bool,
    summary_present: bool,
) -> i64 {
    if !result_is_map && (success_false || error_present) {
        return -1;
    }
    if !id_present {
        return 1;
    }
    let mut mask = 0;
    if !tool_found {
        mask |= 2;
    }
    if result_is_map && (success_false || error_present) {
        mask |= 4;
    }
    if duration_is_num {
        mask |= 8;
    }
    if summary_present {
        mask |= 16;
    }
    mask
}

/// Session-updated plan: 0 info branch, 1 model confirmation,
/// 2 confirmation with token stored, 3 model refused, -1 decline.
/// Status code is 0 other, 1 confirmation_required, 2 refused.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_session_updated_code(
    operation_model: bool,
    status_code: i64,
    token_present: bool,
    target_model_present: bool,
) -> i64 {
    if !(0..=2).contains(&status_code) {
        return -1;
    }
    if !operation_model {
        return 0;
    }
    match status_code {
        1 => {
            if token_present && target_model_present {
                2
            } else {
                1
            }
        }
        2 => 3,
        _ => 0,
    }
}

/// Send gate plan: 0 proceed, 1 fleet with prompt params, 2 empty,
/// 3 hidden refused, 4 composer mismatch, -1 decline. The existing
/// fleet-refused check still runs in Dart between codes 1 and 2.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cc_send_gate_code(
    fleet_present: bool,
    prompt_params_nonempty: bool,
    trimmed_empty: bool,
    attachments_empty: bool,
    hidden: bool,
    running: bool,
    composer_present: bool,
    composer_trim_equal: bool,
    shown_nonempty: bool,
) -> i64 {
    if !composer_present && !composer_trim_equal {
        return -1;
    }
    if fleet_present && prompt_params_nonempty {
        1
    } else if trimmed_empty && attachments_empty {
        2
    } else if hidden && (running || !attachments_empty || composer_present || fleet_present) {
        3
    } else if composer_present && (!composer_trim_equal || shown_nonempty) {
        4
    } else {
        0
    }
}

/// Send-failure mask: bit0 detach queued uploads and reset queued
/// images, bit1 remove attachments (recover in composer), bit2
/// failure text onto the item, bit3 failure text onto the error
/// field (hidden send, no item). Same-owner code: -1 closure not
/// yet assigned or not evaluated, 0 false, 1 true. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_send_catch_mask(
    item_present: bool,
    may_have_submitted: bool,
    same_owner_code: i64,
    recover_in_composer: bool,
) -> i64 {
    if !(-1..=1).contains(&same_owner_code) || (recover_in_composer && !item_present) {
        return -1;
    }
    let mut mask = 0;
    if item_present && !may_have_submitted && same_owner_code == 1 {
        mask |= 1;
    }
    if item_present && recover_in_composer {
        mask |= 2;
    }
    if item_present {
        mask |= 4;
    } else {
        mask |= 8;
    }
    mask
}

/// Send-receipt mask: bit0 item text becomes the trimmed prompt
/// (queued without sent text), bit1 remove attachments. Flags
/// behind a missing item are guarded false by Dart. -1 decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_send_receipt_mask(
    item_present: bool,
    status_queued: bool,
    sent_text_present: bool,
    attachments_nonempty: bool,
) -> i64 {
    if !item_present && (sent_text_present || attachments_nonempty) {
        return -1;
    }
    let mut mask = 0;
    if item_present && status_queued && !sent_text_present {
        mask |= 1;
    }
    if item_present && attachments_nonempty {
        mask |= 2;
    }
    mask
}

/// History rows batch plan: one FFI for a whole page instead of a
/// per-row hidden check. Role codes: user 0, assistant 1, agent 2,
/// tool 3, other/null 4. Flag bits: 0 display_hidden, 1 metadata_is_map,
/// 2 model_only_true, 3 system_present, 4 envelope_present,
/// 5 display_kind_other, 6 display_kind_steer, 7 text_system_prefix,
/// 8 reasoning_trim_nonempty, 9 text_trim_nonempty, 10 calls_is_list,
/// 11 row_id_valid, 12 tool_id_present, 13 is_lcm, 14 is_process.
/// Output per row is `route | mask << 8`: 0 hidden-skip, 1 system-card
/// (mask = kind index), 2 envelope+user-tail, 3 envelope+assistant-tail,
/// 4 user-notice, 5 user system-prefix skip, 6 user item (mask bit0
/// steered, bit1 row_id_valid), 7 assistant merge (mask bit0 reasoning,
/// bit1 text, bit2 calls), 8 tool attach-or-drop, 9 drop other.
/// Decline is `vec![-1]` for ragged inputs or flag combinations the
/// guarded Dart pre-pass can never produce.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_history_row_plan(role_codes: Vec<i64>, flags: Vec<i64>) -> Vec<i64> {
    if role_codes.len() != flags.len() {
        return vec![-1];
    }
    let mut out = Vec::with_capacity(role_codes.len());
    for (role, f) in role_codes.iter().zip(flags.iter()) {
        let (role, f) = (*role, *f);
        if !(0..=4).contains(&role) || f < 0 || f >> 15 != 0 {
            return vec![-1];
        }
        let bit = |b: i64| f & (1 << b) != 0;
        if bit(2) && !bit(1) {
            return vec![-1];
        }
        if bit(5) && bit(6) {
            return vec![-1];
        }
        if (bit(13) || bit(14)) && !bit(3) {
            return vec![-1];
        }
        if bit(13) && bit(14) {
            return vec![-1];
        }
        let hidden = bit(0) || (bit(1) && bit(2));
        let route_mask: i64 = if hidden {
            if bit(3) || bit(4) {
                return vec![-1];
            }
            0
        } else if bit(3) {
            if bit(4) {
                return vec![-1];
            }
            let kind = if bit(13) {
                3
            } else if bit(14) {
                1
            } else {
                0
            };
            1 | (kind << 8)
        } else if bit(4) {
            match role {
                0 => 2,
                1 | 2 => 3,
                _ => return vec![-1],
            }
        } else {
            match role {
                0 => {
                    if bit(5) {
                        4
                    } else if bit(7) {
                        5
                    } else {
                        6 | (((bit(6) as i64) | ((bit(11) as i64) << 1)) << 8)
                    }
                }
                1 => {
                    7 | (((bit(8) as i64) | ((bit(9) as i64) << 1) | ((bit(10) as i64) << 2)) << 8)
                }
                3 => 8,
                _ => 9,
            }
        };
        out.push(route_mask);
    }
    out
}

/// Live-event cursor: 0 ignore, 1 cursor authority, 2 legacy last seq.
/// Epoch is only read in the authority branch.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_event_cursor_code(
    seq_present: bool,
    session_authority: bool,
    epoch_present: bool,
) -> i64 {
    if epoch_present && !(seq_present && session_authority) {
        return -1;
    }
    if !seq_present {
        0
    } else if session_authority {
        1
    } else {
        2
    }
}

/// Delta kinds: message.delta 0, interim 1, reasoning 2, thinking 3.
/// Bit0 append plain, bit1 append with blank line, bit2 running on and
/// thinking frame cleared, bit3 set thinking frame.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_delta_mask(
    kind_code: i64,
    text_present: bool,
    text_nonempty: bool,
    already_streamed_true: bool,
    trim_nonempty: bool,
) -> i64 {
    if (text_nonempty || trim_nonempty) && !text_present {
        return -1;
    }
    match kind_code {
        0 => {
            if already_streamed_true || trim_nonempty {
                -1
            } else if text_present && text_nonempty {
                1 | 4
            } else {
                0
            }
        }
        1 => {
            if trim_nonempty {
                -1
            } else if !already_streamed_true && text_present && text_nonempty {
                2
            } else {
                0
            }
        }
        2 => {
            if already_streamed_true || trim_nonempty {
                -1
            } else if text_present {
                1
            } else {
                0
            }
        }
        3 => {
            if already_streamed_true {
                -1
            } else if trim_nonempty {
                8
            } else {
                0
            }
        }
        _ => -1,
    }
}

/// Tool start: bit0 return without notify, bit1 detail from context,
/// bit2 detail from preview, bit3 detail from args preview.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_tool_start_mask(id_present: bool, context_present: bool, preview_present: bool) -> i64 {
    if !id_present {
        if context_present || preview_present {
            -1
        } else {
            1
        }
    } else if context_present {
        2
    } else if preview_present {
        4
    } else {
        8
    }
}

/// Subagent batch start: bit0 stamp the batch start.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_subagent_batch_mask(was_live: bool, agent_present: bool, agent_live: bool) -> i64 {
    if agent_live && !agent_present {
        -1
    } else if !was_live && agent_present && agent_live {
        1
    } else {
        0
    }
}

/// Request cancel: bit0 forget the request, bit1 clear the open request.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_request_cancel_mask(id_present: bool, request_present: bool, id_equal: bool) -> i64 {
    if id_equal && !(id_present && request_present) {
        -1
    } else if !id_present {
        0
    } else if id_equal {
        1 | 2
    } else {
        1
    }
}

/// Side answer: 0 return without notify, 1 add the card.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_side_answer_code(answer_present: bool, identity_new: bool) -> i64 {
    if identity_new && !answer_present {
        -1
    } else if answer_present && identity_new {
        1
    } else {
        0
    }
}

/// Catalog merge: 0 return without notify, 1 assign the merged catalog.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_catalog_merge_code(opens: bool, identical_result: bool) -> i64 {
    let _ = opens;
    if identical_result {
        0
    } else {
        1
    }
}

/// Todos: 0 ignore, 1 clear, 2 take; bit2 (4) carries todosLive=running
/// on codes 1 and 2 only.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_todos_code(
    list_present: bool,
    current_present: bool,
    revision_less: bool,
    items_empty: bool,
    running: bool,
) -> i64 {
    if revision_less && !(list_present && current_present) {
        return -1;
    }
    if !list_present || revision_less {
        return 0;
    }
    let code = if items_empty { 1 } else { 2 };
    if running {
        code | 4
    } else {
        code
    }
}

/// Control snapshot: 0 ignore (same revision), 1 assign (null assigns).
#[flutter_rust_bridge::frb(sync)]
pub fn cc_control_code(
    next_present: bool,
    current_present: bool,
    revision_nonempty: bool,
    revision_equal: bool,
) -> i64 {
    if revision_equal && !(next_present && current_present && revision_nonempty) {
        -1
    } else if revision_equal {
        0
    } else {
        1
    }
}

/// Finish turn: bit0 drop trailing empty reply, bit1 refresh control,
/// bit2 pause the local queue.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_finish_turn_mask(
    failed: bool,
    queued_nonempty: bool,
    last_is_assistant: bool,
    last_empty: bool,
    goal_present: bool,
) -> i64 {
    if last_empty && !last_is_assistant {
        return -1;
    }
    let mut mask = 0;
    if last_is_assistant && last_empty {
        mask |= 1;
    }
    if goal_present {
        mask |= 2;
    }
    if failed && queued_nonempty {
        mask |= 4;
    }
    mask
}

/// Finished subagents to drop: keep the newest 100 finished.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_trim_subagents_count(finished_count: i64) -> i64 {
    if finished_count < 0 {
        -1
    } else if finished_count > 100 {
        finished_count - 100
    } else {
        0
    }
}

/// Event notify: type codes 0..13 are the immediate-notify types in
/// Dart switch order, 14 is any other known type (coalesce). Unknown
/// codes decline so Dart's own switch decides.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_event_notify_code(type_code: i64) -> i64 {
    match type_code {
        0..=13 => 1,
        14 => 0,
        _ => -1,
    }
}

/// Execution generation adoption: 0 keep, 1 adopt. The first generation
/// always adopts; later ones only when strictly greater. No
/// authoritative path, unlike revision adoption.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_execution_generation_code(has_generation: bool, next_greater: bool) -> i64 {
    if next_greater && !has_generation {
        -1
    } else if !has_generation || next_greater {
        1
    } else {
        0
    }
}

/// Open reply: 0 reuse the last non-command item, 1 create a new reply.
/// `last_open` is guarded by the assistant check in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_open_reply_code(has_last: bool, last_is_assistant: bool, last_open: bool) -> i64 {
    if last_is_assistant && !has_last {
        -1
    } else if last_open && !(has_last && last_is_assistant) {
        -1
    } else if last_is_assistant && last_open {
        0
    } else {
        1
    }
}

/// Message start: bit0 starting (capture baseline), bit1 todosLive
/// stays live, bit2 stamp turnStartedAt. All flag combinations are
/// reachable, so there is no decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_message_start_mask(running: bool, todos_live: bool, turn_started_present: bool) -> i64 {
    let mut mask = 0;
    if !running {
        mask |= 1;
        if !turn_started_present {
            mask |= 4;
        }
    }
    if todos_live && running {
        mask |= 2;
    }
    mask
}

/// Text gate: kind 0 status, 1 title, 2 notice event, 3 add-notice.
/// 0 closed, 1 open. The closed-path meaning differs per kind and
/// stays in Dart; text itself never crosses.
#[flutter_rust_bridge::frb(sync)]
pub fn cc_text_gate_code(kind_code: i64, text_present: bool, trim_nonempty: bool) -> i64 {
    if !(0..=3).contains(&kind_code) {
        return -1;
    }
    if trim_nonempty && !text_present {
        return -1;
    }
    if kind_code == 3 && !text_present {
        return -1;
    }
    if text_present && trim_nonempty {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(cc_command_keeps_draft(3) && cc_command_keeps_draft(6));
        assert!(!cc_command_keeps_draft(0) && !cc_command_keeps_draft(2));
        assert!(cc_can_pick_project(
            false, false, false, true, true, true, false
        ));
        assert!(!cc_can_pick_project(
            false, false, false, false, true, true, false
        ));
        assert!(cc_adopt_revision(false, true, 5, 4));
        assert!(!cc_adopt_revision(false, true, 4, 4));
        assert!(cc_snapshot_missed(false, 1, false, 0));
        assert!(!cc_snapshot_missed(true, 5, false, 5));
        assert!(cc_create_mark_uncertain(-32000));
        assert!(!cc_create_mark_uncertain(4000));
        assert!(cc_steer_rejected(false, false));
        assert!(!cc_steer_rejected(false, true));
        assert!(cc_reload_refused(true, false) && !cc_reload_refused(false, false));
        assert!(cc_history_page_full(60, 60) && !cc_history_page_full(59, 60));
        assert!(cc_load_older_refused(false, false, false, false));
        assert!(!cc_load_older_refused(false, true, false, false));
        assert_eq!(cc_load_older_offset(60, 3), 63);
        assert!(cc_load_older_guard_moved(61, 60, 0, 0));
        assert_eq!(cc_older_shift_after(2, 60, 55), 7);
        assert!(cc_adopt_refused(false, false, false, true));
        assert_eq!(cc_adopt_page_offset(2, 60), 120);
        assert!(cc_adopt_fetch_aborted(false, false, 61, 60));
        assert_eq!(cc_adopt_shift_after(2, 5), 0);
        assert!(cc_snapshot_header_rejected(true, true, -1));
        assert!(!cc_snapshot_header_rejected(true, true, 0));
        assert_eq!(cc_settled_frame_code(true, true, true, false), 1);
        assert_eq!(cc_settled_frame_code(true, true, false, true), 2);
        assert_eq!(cc_settled_frame_code(false, true, false, true), 0);
        assert_eq!(cc_legacy_seq_code(true, true, true, 5, 4), 2);
        assert_eq!(cc_legacy_seq_code(true, true, false, 4, 4), 1);
        assert_eq!(cc_legacy_seq_code(true, true, false, 7, 4), 2);
        assert_eq!(cc_legacy_seq_code(false, true, true, 0, 4), 0);
        assert_eq!(cc_canonical_seq_code(false, false, true, false, 5, 4), 1);
        assert_eq!(cc_canonical_seq_code(false, false, false, false, 5, 4), 2);
        assert_eq!(cc_canonical_seq_code(false, true, true, false, 7, 4), 3);
        assert_eq!(cc_canonical_seq_code(false, true, false, false, 7, 4), 2);
        assert_eq!(cc_canonical_seq_code(true, false, false, false, 0, 0), 0);
        assert_eq!(cc_reattach_code(true, true, true, true), 0);
        assert_eq!(cc_reattach_code(false, false, true, true), 1);
        assert_eq!(cc_reattach_code(false, true, true, true), 2);
        assert_eq!(cc_reattach_code(false, true, false, true), 3);
        assert_eq!(cc_catchup_source_code(true, true, true, false, false), 1);
        assert_eq!(cc_catchup_source_code(true, false, false, true, true), 2);
        assert_eq!(cc_catchup_source_code(true, false, false, true, false), 0);
        assert!(cc_legacy_replay_header_rejected(
            true, true, true, true, false, false
        ));
        assert!(!cc_legacy_replay_header_rejected(
            true, true, true, false, false, false
        ));
        assert_eq!(cc_replay_frame_code(true, true, true, true, 5, 4), 0);
        assert_eq!(cc_replay_frame_code(true, true, true, true, 4, 4), 1);
        assert_eq!(cc_replay_frame_code(true, true, true, true, 6, 4), 2);
        assert_eq!(cc_replay_frame_code(false, true, true, true, 5, 4), 2);
        assert!(cc_model_use_token(true, true, true, false, true));
        assert!(!cc_model_use_token(true, true, false, true, true));
    }

    #[test]
    fn codes() {
        assert_eq!(cc_bounded_json_code(true, false, 0), 0);
        assert_eq!(cc_bounded_json_code(false, false, 0), 1);
        assert_eq!(cc_bounded_json_code(false, true, 16001), 2);
        assert_eq!(cc_bounded_json_code(false, true, 16000), 3);
        assert_eq!(cc_system_kind_code(true, true), 3);
        assert_eq!(cc_system_kind_code(false, true), 1);
        assert_eq!(cc_system_kind_code(false, false), 0);
        assert_eq!(cc_approval_choices_mask(false, false, false, false), 0);
        assert_eq!(cc_approval_choices_mask(true, false, false, true), 1);
        assert_eq!(cc_approval_choices_mask(true, false, false, false), 3);
        assert_eq!(cc_history_limit(10), 60);
        assert_eq!(cc_history_limit(900), 500);
        assert_eq!(cc_upload_route_code(12_000_001, true), 0);
        assert_eq!(cc_upload_route_code(5, true), 1);
        assert_eq!(cc_upload_route_code(5, false), 2);
        assert_eq!(cc_staged_listing_code(404, true), 1);
        assert_eq!(cc_staged_listing_code(500, false), 2);
        assert_eq!(cc_staged_listing_code(200, false), 0);
        assert_eq!(cc_live_session_code(true, false, false), 0);
        assert_eq!(cc_live_session_code(false, false, false), 1);
        assert_eq!(cc_live_session_code(false, false, true), 2);
        assert_eq!(
            cc_model_confirmation_clear_code(true, false, true, true, true),
            1
        );
        assert_eq!(
            cc_model_confirmation_clear_code(false, true, false, true, false),
            2
        );
        assert_eq!(
            cc_model_confirmation_clear_code(false, true, true, false, false),
            0
        );
        assert_eq!(
            cc_model_fence_retry_code(true, false, false, true, true, true, false),
            2
        );
        assert_eq!(
            cc_model_fence_retry_code(true, false, false, true, true, false, false),
            1
        );
        assert_eq!(
            cc_model_fence_retry_code(false, false, false, true, true, true, true),
            0
        );
        assert!(cc_respond_catalog_refused(false, false, false, true, false));
        assert!(!cc_respond_catalog_refused(
            false, false, false, false, false
        ));
        assert!(cc_adopt_persisted_stop(0, 59));
        assert!(!cc_adopt_persisted_stop(0, 60));
        assert!(cc_history_row_hidden(false, true, true));
        assert!(!cc_history_row_hidden(false, false, true));
        assert!(cc_resync_refused(false, false, false, false, false, false));
        assert!(!cc_resync_refused(false, false, false, false, false, true));
        assert!(cc_reconcile_fetch_rows(
            true, false, false, true, true, true
        ));
        assert!(!cc_reconcile_fetch_rows(
            false, false, false, true, true, true
        ));
        assert!(cc_local_drain_blocked(false, false, false, false));
        assert!(!cc_local_drain_blocked(false, false, false, true));
        assert!(cc_fleet_send_refused(
            true, false, false, false, false, false, false
        ));
        assert!(!cc_fleet_send_refused(
            false, true, true, true, true, true, false
        ));
        assert!(cc_phone_tool_answer_refused(
            false, true, 1, false, true, true
        ));
        assert!(!cc_phone_tool_answer_refused(
            false, true, 0, true, true, true
        ));
        assert!(cc_canonical_replay_header_rejected(
            true, true, true, true, true, 3, 5
        ));
        assert!(!cc_canonical_replay_header_rejected(
            true, true, true, true, true, 5, 5
        ));
    }

    #[test]
    fn turn_lifecycle_plans() {
        assert_eq!(
            cc_message_complete_mask(true, true, false, false, true, 0, true),
            1 | 2 | 16
        );
        assert_eq!(
            cc_message_complete_mask(true, false, true, true, false, 1, true),
            1 | 4
        );
        assert_eq!(
            cc_message_complete_mask(true, false, true, false, false, 2, true),
            8
        );
        assert_eq!(
            cc_message_complete_mask(false, true, true, true, false, 3, true),
            -1
        );
        assert_eq!(
            cc_tool_complete_mask(false, false, false, false, false, false, false),
            1
        );
        assert_eq!(
            cc_tool_complete_mask(true, false, true, true, false, true, true),
            2 | 4 | 8 | 16
        );
        assert_eq!(
            cc_tool_complete_mask(true, true, false, false, false, false, false),
            0
        );
        assert_eq!(
            cc_tool_complete_mask(true, true, false, true, false, false, false),
            -1
        );
        assert_eq!(cc_session_updated_code(false, 1, true, true), 0);
        assert_eq!(cc_session_updated_code(true, 1, false, true), 1);
        assert_eq!(cc_session_updated_code(true, 1, true, true), 2);
        assert_eq!(cc_session_updated_code(true, 2, false, false), 3);
        assert_eq!(cc_session_updated_code(true, 3, false, false), -1);
        assert_eq!(
            cc_send_gate_code(true, true, true, true, false, false, false, true, false),
            1
        );
        assert_eq!(
            cc_send_gate_code(false, false, true, true, false, false, false, true, false),
            2
        );
        assert_eq!(
            cc_send_gate_code(false, false, false, true, true, true, false, true, false),
            3
        );
        assert_eq!(
            cc_send_gate_code(false, false, false, true, false, false, true, false, false),
            4
        );
        assert_eq!(
            cc_send_gate_code(false, false, false, true, false, false, false, true, false),
            0
        );
        assert_eq!(
            cc_send_gate_code(false, false, false, true, false, false, false, false, false),
            -1
        );
        assert_eq!(cc_send_catch_mask(true, false, 1, true), 1 | 2 | 4);
        assert_eq!(cc_send_catch_mask(true, true, 1, false), 4);
        assert_eq!(cc_send_catch_mask(true, false, -1, false), 4);
        assert_eq!(cc_send_catch_mask(true, false, 0, true), 2 | 4);
        assert_eq!(cc_send_catch_mask(false, true, -1, false), 8);
        assert_eq!(cc_send_catch_mask(false, false, -1, true), -1);
        assert_eq!(cc_send_catch_mask(true, false, 2, false), -1);
        assert_eq!(cc_send_receipt_mask(true, true, false, true), 1 | 2);
        assert_eq!(cc_send_receipt_mask(true, true, true, false), 0);
        assert_eq!(cc_send_receipt_mask(true, false, false, true), 2);
        assert_eq!(cc_send_receipt_mask(false, true, false, false), 0);
        assert_eq!(cc_send_receipt_mask(false, false, true, false), -1);
    }

    #[test]
    fn history_row_plan_routes() {
        // hidden, system task, system lcm, envelope user, envelope asst,
        // notice, system-prefix skip, user item steered+rowid,
        // assistant merge all, tool, agent drop, other drop
        let roles = vec![0, 0, 1, 0, 2, 0, 0, 0, 1, 3, 2, 4];
        let flags = vec![
            1,
            1 << 3,
            (1 << 3) | (1 << 13),
            1 << 4,
            1 << 4,
            1 << 5,
            1 << 7,
            (1 << 6) | (1 << 11),
            (1 << 8) | (1 << 9) | (1 << 10),
            1 << 12,
            0,
            0,
        ];
        assert_eq!(
            cc_history_row_plan(roles, flags),
            vec![
                0,
                1,
                1 | (3 << 8),
                2,
                3,
                4,
                5,
                6 | (3 << 8),
                7 | (7 << 8),
                8,
                9,
                9
            ]
        );
        assert_eq!(cc_history_row_plan(vec![0], vec![1, 2]), vec![-1]);
        assert_eq!(cc_history_row_plan(vec![5], vec![0]), vec![-1]);
        assert_eq!(cc_history_row_plan(vec![0], vec![1 << 15]), vec![-1]);
        assert_eq!(cc_history_row_plan(vec![0], vec![1 << 2]), vec![-1]);
        assert_eq!(cc_history_row_plan(vec![0], vec![1 | (1 << 3)]), vec![-1]);
        assert_eq!(cc_history_row_plan(vec![3], vec![1 << 4]), vec![-1]);
        assert_eq!(
            cc_history_row_plan(vec![0], vec![(1 << 13) | (1 << 14) | (1 << 3)]),
            vec![-1]
        );
        assert_eq!(cc_history_row_plan(vec![], vec![]), Vec::<i64>::new());
        // model-only hidden via metadata
        assert_eq!(
            cc_history_row_plan(vec![1], vec![(1 << 1) | (1 << 2)]),
            vec![0]
        );
    }

    #[test]
    fn live_event_plans() {
        assert_eq!(cc_event_cursor_code(false, true, false), 0);
        assert_eq!(cc_event_cursor_code(true, true, true), 1);
        assert_eq!(cc_event_cursor_code(true, true, false), 1);
        assert_eq!(cc_event_cursor_code(true, false, false), 2);
        assert_eq!(cc_event_cursor_code(true, false, true), -1);
        assert_eq!(cc_delta_mask(0, true, true, false, false), 1 | 4);
        assert_eq!(cc_delta_mask(0, true, false, false, false), 0);
        assert_eq!(cc_delta_mask(1, true, true, false, false), 2);
        assert_eq!(cc_delta_mask(1, true, true, true, false), 0);
        assert_eq!(cc_delta_mask(2, true, false, false, false), 1);
        assert_eq!(cc_delta_mask(3, true, true, false, true), 8);
        assert_eq!(cc_delta_mask(3, false, false, false, true), -1);
        assert_eq!(cc_delta_mask(4, true, true, false, false), -1);
        assert_eq!(cc_tool_start_mask(false, false, false), 1);
        assert_eq!(cc_tool_start_mask(false, true, false), -1);
        assert_eq!(cc_tool_start_mask(true, true, true), 2);
        assert_eq!(cc_tool_start_mask(true, false, true), 4);
        assert_eq!(cc_tool_start_mask(true, false, false), 8);
        assert_eq!(cc_subagent_batch_mask(false, true, true), 1);
        assert_eq!(cc_subagent_batch_mask(true, true, true), 0);
        assert_eq!(cc_subagent_batch_mask(false, false, true), -1);
        assert_eq!(cc_request_cancel_mask(true, true, true), 3);
        assert_eq!(cc_request_cancel_mask(true, true, false), 1);
        assert_eq!(cc_request_cancel_mask(false, false, false), 0);
        assert_eq!(cc_request_cancel_mask(false, true, true), -1);
        assert_eq!(cc_side_answer_code(true, true), 1);
        assert_eq!(cc_side_answer_code(true, false), 0);
        assert_eq!(cc_side_answer_code(false, true), -1);
        assert_eq!(cc_catalog_merge_code(true, true), 0);
        assert_eq!(cc_catalog_merge_code(false, false), 1);
        assert_eq!(cc_todos_code(false, true, false, false, true), 0);
        assert_eq!(cc_todos_code(true, true, true, false, true), 0);
        assert_eq!(cc_todos_code(true, false, false, true, true), 1 | 4);
        assert_eq!(cc_todos_code(true, false, false, false, false), 2);
        assert_eq!(cc_todos_code(true, false, true, false, false), -1);
        assert_eq!(cc_control_code(true, true, true, true), 0);
        assert_eq!(cc_control_code(false, true, false, false), 1);
        assert_eq!(cc_control_code(true, true, false, true), -1);
        assert_eq!(cc_finish_turn_mask(true, true, true, true, true), 7);
        assert_eq!(cc_finish_turn_mask(false, true, true, false, false), 0);
        assert_eq!(cc_finish_turn_mask(true, false, false, true, false), -1);
        assert_eq!(cc_trim_subagents_count(100), 0);
        assert_eq!(cc_trim_subagents_count(137), 37);
        assert_eq!(cc_trim_subagents_count(-1), -1);
        assert_eq!(cc_event_notify_code(0), 1);
        assert_eq!(cc_event_notify_code(13), 1);
        assert_eq!(cc_event_notify_code(14), 0);
        assert_eq!(cc_event_notify_code(15), -1);
    }

    #[test]
    fn cc_next_batch_plans() {
        for has in [false, true] {
            for greater in [false, true] {
                let expected = if greater && !has {
                    -1
                } else if !has || greater {
                    1
                } else {
                    0
                };
                assert_eq!(cc_execution_generation_code(has, greater), expected);
            }
        }
        for has in [false, true] {
            for assistant in [false, true] {
                for open in [false, true] {
                    let expected = if (assistant && !has) || (open && !(has && assistant)) {
                        -1
                    } else if assistant && open {
                        0
                    } else {
                        1
                    };
                    assert_eq!(cc_open_reply_code(has, assistant, open), expected);
                }
            }
        }
        for running in [false, true] {
            for todos in [false, true] {
                for started in [false, true] {
                    let expected = (!running as i64)
                        | if todos && running { 2 } else { 0 }
                        | if !running && !started { 4 } else { 0 };
                    assert_eq!(
                        cc_message_start_mask(running, todos, started),
                        expected
                    );
                }
            }
        }
        for kind in -1..=4 {
            for present in [false, true] {
                for nonempty in [false, true] {
                    let expected = if !(0..=3).contains(&kind)
                        || (nonempty && !present)
                        || (kind == 3 && !present)
                    {
                        -1
                    } else if present && nonempty {
                        1
                    } else {
                        0
                    };
                    assert_eq!(cc_text_gate_code(kind, present, nonempty), expected);
                }
            }
        }
    }
}

// CC2 lifecycle plans: flag/count/code only across the bridge;
// text, ids, tokens, paths and doubles stay in Dart. -1 = decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_open_plan(
    has_stored: bool,
    disposed: bool,
    items_empty: bool,
    has_older: bool,
    page_idx: i64,
) -> i32 {
    if !(0..=5).contains(&page_idx) {
        return -1;
    }
    if !has_stored {
        0
    } else if disposed {
        4
    } else if page_idx == 0 {
        1
    } else if page_idx <= 4 && items_empty && has_older {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_attach_entry_plan(
    has_stored: bool,
    disposed: bool,
    attaching: bool,
    has_completer: bool,
) -> i32 {
    let _ = has_completer;
    if !has_stored || disposed {
        0
    } else if attaching {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_attach_after_resume_plan(
    disposed: bool,
    stored_same: bool,
    authority: bool,
    cursor_null: bool,
    has_runtime: bool,
    running: bool,
    was_running: bool,
) -> i32 {
    if disposed || !stored_same {
        return 8;
    }
    (if authority && cursor_null { 1 } else { 0 })
        | (if has_runtime { 2 } else { 0 })
        | (if running && !was_running { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_attach_finally_plan(completer_done: bool, disposed: bool, has_error: bool) -> i32 {
    (if completer_done { 0 } else { 1 }) | 2 | (if has_error && !disposed { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_reconcile_plan(
    disposed: bool,
    authority: bool,
    has_cursor: bool,
    held_present: bool,
    attaching: bool,
    connected: bool,
    foreground: bool,
) -> i32 {
    let _ = foreground;
    if disposed || held_present || attaching {
        0
    } else if authority && has_cursor && connected {
        1
    } else if connected {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_finish_settle_plan(
    failed: bool,
    queue_nonempty: bool,
    goal_present: bool,
    disposed: bool,
) -> i32 {
    (if goal_present { 2 } else { 0 })
        | (if failed && queue_nonempty { 4 } else { 0 })
        | (if disposed { 0 } else { 8 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_drain_dispatch_plan(
    scheduled: bool,
    paused: bool,
    running: bool,
    owner_current: bool,
    has_next: bool,
    next_is_editing: bool,
) -> i32 {
    if scheduled || paused || running || !owner_current || !has_next || next_is_editing {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_local_edit_plan(
    disposed: bool,
    owner_current: bool,
    same_key: bool,
    queue_empty: bool,
    paused: bool,
) -> i32 {
    (if !disposed && owner_current { 1 } else { 0 })
        | (if same_key { 2 } else { 0 })
        | (if !disposed && !queue_empty && !paused {
            4
        } else {
            0
        })
        | (if disposed { 0 } else { 8 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_edit_queue_plan(
    owner_current: bool,
    text_empty: bool,
    has_display: bool,
    index_found: bool,
    key_exists: bool,
) -> i32 {
    if !owner_current || text_empty || has_display {
        0
    } else if index_found {
        1
    } else if key_exists {
        3
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_send_queued_now_plan(
    owner_current: bool,
    index_found: bool,
    is_editing: bool,
    index_gt0: bool,
    running: bool,
    queue_empty_after: bool,
    first_is_item: bool,
) -> i32 {
    let _ = index_gt0;
    if !owner_current || !index_found || is_editing {
        0
    } else if running {
        1
    } else if queue_empty_after || !first_is_item {
        3
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_stop_plan(
    park: bool,
    queue_nonempty: bool,
    has_runtime: bool,
    canonical: bool,
    has_generation: bool,
) -> i32 {
    (if park && queue_nonempty { 1 } else { 0 })
        | (if has_runtime { 0 } else { 2 })
        | (if has_runtime && canonical && !has_generation {
            4
        } else {
            0
        })
        | (if has_runtime && !(canonical && !has_generation) {
            8
        } else {
            0
        })
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_stop_and_send_plan(text_empty: bool, running: bool, queue_nonempty: bool) -> i32 {
    // HEAD inserts text.trim() and stops with no empty-text decline;
    // code 1 is reserved, never produced for HEAD inputs.
    let _ = (text_empty, running, queue_nonempty);
    0
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_server_request_plan(
    disposed: bool,
    has_session_id: bool,
    is_runtime: bool,
    is_stored: bool,
    phone_tool: bool,
    same_request_id: bool,
    parsed_null: bool,
) -> i32 {
    if disposed || !has_session_id || !(is_runtime || is_stored) {
        0
    } else if phone_tool {
        1
    } else if same_request_id {
        2
    } else if parsed_null {
        0
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_forget_request_plan(has_request: bool, same_id: bool) -> i32 {
    if same_id && !has_request {
        -1
    } else if same_id {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_ensure_session_plan(
    disposed: bool,
    has_stored: bool,
    has_runtime: bool,
    attaching: bool,
    authority: bool,
    create_failed: bool,
) -> i32 {
    let _ = (attaching, authority);
    if disposed {
        3
    } else if has_runtime && has_stored {
        0
    } else if has_stored {
        2
    } else if create_failed {
        3
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_dedicated_plan(
    kind_null: bool,
    is_resume: bool,
    has_method: bool,
    disposed: bool,
    card_settled: bool,
) -> i32 {
    if kind_null || is_resume || !has_method {
        0
    } else if disposed || card_settled {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_answer_plan(
    disposed: bool,
    has_request: bool,
    expected_same: bool,
    already_answered: bool,
) -> i32 {
    if disposed || !has_request || !expected_same {
        0
    } else if already_answered {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_retry_rewind_plan(
    running: bool,
    has_target: bool,
    target_saved: bool,
    disposed: bool,
    queue_nonempty: bool,
) -> i32 {
    if disposed || !has_target || !target_saved {
        0
    } else if running && queue_nonempty {
        3
    } else if running {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_model_switch_plan(
    disposed: bool,
    running: bool,
    needs_confirm: bool,
    retained_present: bool,
    clear_confirm: bool,
) -> i32 {
    let _ = retained_present;
    if needs_confirm {
        2
    } else if clear_confirm {
        3
    } else if disposed {
        4
    } else if running {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cc2_dispose_plan(
    disposed: bool,
    attaching: bool,
    has_completer: bool,
    queue_nonempty: bool,
    has_request: bool,
) -> i32 {
    (if attaching && has_completer { 1 } else { 0 })
        | (if queue_nonempty { 2 } else { 0 })
        | (if has_request { 4 } else { 0 })
        | (if disposed { 0 } else { 8 })
}
#[cfg(test)]
mod cc2_batch_tests {
    use super::*;
    #[test]
    fn cc2_plans_match_spec() {
        assert_eq!(cc2_open_plan(false, false, true, false, 0), 0);
        assert_eq!(cc2_open_plan(true, false, false, false, 0), 1);
        assert_eq!(cc2_open_plan(true, false, true, true, 2), 2);
        assert_eq!(cc2_open_plan(true, false, false, true, 2), 3);
        assert_eq!(cc2_open_plan(true, true, true, true, 1), 4);
        assert_eq!(cc2_open_plan(true, false, true, true, -1), -1);
        // Load-older loop evaluates i=4 with page_idx=5 before stopping:
        // fallback is 4 when disposed, else 3, for every empty/older combo.
        for items_empty in [false, true] {
            for has_older in [false, true] {
                assert_eq!(cc2_open_plan(true, true, items_empty, has_older, 5), 4);
                assert_eq!(cc2_open_plan(true, false, items_empty, has_older, 5), 3);
            }
        }
        assert_eq!(cc2_open_plan(true, false, true, true, 6), -1);
        assert_eq!(cc2_attach_entry_plan(false, false, false, false), 0);
        assert_eq!(cc2_attach_entry_plan(true, true, false, false), 0);
        assert_eq!(cc2_attach_entry_plan(true, false, true, true), 1);
        assert_eq!(cc2_attach_entry_plan(true, false, false, false), 2);
        assert_eq!(
            cc2_attach_after_resume_plan(true, true, true, true, true, true, false),
            8
        );
        assert_eq!(
            cc2_attach_after_resume_plan(false, false, true, true, true, true, false),
            8
        );
        assert_eq!(
            cc2_attach_after_resume_plan(false, true, true, true, true, true, false),
            7
        );
        assert_eq!(
            cc2_attach_after_resume_plan(false, true, false, false, false, false, false),
            0
        );
        assert_eq!(cc2_attach_finally_plan(false, false, true), 7);
        assert_eq!(cc2_attach_finally_plan(true, true, true), 2);
        assert_eq!(cc2_attach_finally_plan(false, true, true), 3);
        assert_eq!(
            cc2_reconcile_plan(true, true, true, false, false, true, true),
            0
        );
        assert_eq!(
            cc2_reconcile_plan(false, true, true, true, false, true, true),
            0
        );
        assert_eq!(
            cc2_reconcile_plan(false, true, true, false, false, true, true),
            1
        );
        assert_eq!(
            cc2_reconcile_plan(false, false, false, false, false, true, false),
            2
        );
        assert_eq!(
            cc2_reconcile_plan(false, false, false, false, false, false, false),
            3
        );
        assert_eq!(cc2_finish_settle_plan(true, true, true, false), 14);
        assert_eq!(cc2_finish_settle_plan(false, true, true, false), 10);
        assert_eq!(cc2_finish_settle_plan(true, false, false, true), 0);
        assert_eq!(
            cc2_drain_dispatch_plan(false, false, false, true, true, false),
            1
        );
        assert_eq!(
            cc2_drain_dispatch_plan(false, true, false, true, true, false),
            0
        );
        assert_eq!(
            cc2_drain_dispatch_plan(false, false, false, false, true, false),
            0
        );
        assert_eq!(
            cc2_drain_dispatch_plan(false, false, false, true, false, false),
            0
        );
        assert_eq!(
            cc2_drain_dispatch_plan(false, false, false, true, true, true),
            0
        );
        assert_eq!(cc2_local_edit_plan(false, true, true, false, false), 15);
        assert_eq!(cc2_local_edit_plan(true, false, true, false, false), 2);
        assert_eq!(cc2_local_edit_plan(false, false, false, true, true), 8);
        assert_eq!(cc2_edit_queue_plan(false, false, false, true, true), 0);
        assert_eq!(cc2_edit_queue_plan(true, true, false, true, true), 0);
        assert_eq!(cc2_edit_queue_plan(true, false, true, true, true), 0);
        assert_eq!(cc2_edit_queue_plan(true, false, false, true, false), 1);
        assert_eq!(cc2_edit_queue_plan(true, false, false, false, false), 2);
        assert_eq!(cc2_edit_queue_plan(true, false, false, false, true), 3);
        assert_eq!(
            cc2_send_queued_now_plan(false, true, false, false, false, false, true),
            0
        );
        assert_eq!(
            cc2_send_queued_now_plan(true, true, false, true, true, false, false),
            1
        );
        assert_eq!(
            cc2_send_queued_now_plan(true, true, false, false, false, false, true),
            2
        );
        assert_eq!(
            cc2_send_queued_now_plan(true, true, false, false, false, true, false),
            3
        );
        assert_eq!(
            cc2_send_queued_now_plan(true, true, true, false, false, false, true),
            0
        );
        assert_eq!(cc2_stop_plan(true, true, false, true, false), 3);
        assert_eq!(cc2_stop_plan(true, true, true, true, false), 5);
        assert_eq!(cc2_stop_plan(false, false, true, true, true), 8);
        assert_eq!(cc2_stop_plan(false, false, true, false, false), 8);
        assert_eq!(cc2_stop_and_send_plan(true, false, false), 0);
        assert_eq!(cc2_stop_and_send_plan(false, true, true), 0);
        assert_eq!(
            cc2_server_request_plan(true, true, true, false, false, false, false),
            0
        );
        assert_eq!(
            cc2_server_request_plan(false, false, false, false, false, false, false),
            0
        );
        assert_eq!(
            cc2_server_request_plan(false, true, true, false, true, true, false),
            1
        );
        assert_eq!(
            cc2_server_request_plan(false, true, false, true, false, true, false),
            2
        );
        assert_eq!(
            cc2_server_request_plan(false, true, true, false, false, false, true),
            0
        );
        assert_eq!(
            cc2_server_request_plan(false, true, true, false, false, false, false),
            3
        );
        assert_eq!(cc2_forget_request_plan(true, true), 1);
        assert_eq!(cc2_forget_request_plan(true, false), 0);
        assert_eq!(cc2_forget_request_plan(false, false), 0);
        assert_eq!(cc2_forget_request_plan(false, true), -1);
        assert_eq!(
            cc2_ensure_session_plan(false, true, true, false, true, false),
            0
        );
        assert_eq!(
            cc2_ensure_session_plan(false, false, false, false, false, false),
            1
        );
        assert_eq!(
            cc2_ensure_session_plan(false, true, false, true, true, false),
            2
        );
        assert_eq!(
            cc2_ensure_session_plan(true, true, true, false, false, false),
            3
        );
        assert_eq!(
            cc2_ensure_session_plan(false, false, false, false, false, true),
            3
        );
        assert_eq!(cc2_dedicated_plan(true, false, true, false, false), 0);
        assert_eq!(cc2_dedicated_plan(false, true, true, false, false), 0);
        assert_eq!(cc2_dedicated_plan(false, false, false, false, false), 0);
        assert_eq!(cc2_dedicated_plan(false, false, true, false, false), 1);
        assert_eq!(cc2_dedicated_plan(false, false, true, true, false), 2);
        assert_eq!(cc2_answer_plan(false, true, false, false), 0);
        assert_eq!(cc2_answer_plan(false, false, true, false), 0);
        assert_eq!(cc2_answer_plan(false, true, true, false), 1);
        assert_eq!(cc2_answer_plan(false, true, true, true), 2);
        assert_eq!(cc2_retry_rewind_plan(false, false, false, false, false), 0);
        assert_eq!(cc2_retry_rewind_plan(false, true, false, false, false), 0);
        assert_eq!(cc2_retry_rewind_plan(true, true, true, false, false), 1);
        assert_eq!(cc2_retry_rewind_plan(false, true, true, false, false), 2);
        assert_eq!(cc2_retry_rewind_plan(true, true, true, false, true), 3);
        assert_eq!(cc2_model_switch_plan(false, false, false, false, false), 0);
        assert_eq!(cc2_model_switch_plan(false, true, false, false, false), 1);
        assert_eq!(cc2_model_switch_plan(false, false, true, true, false), 2);
        assert_eq!(cc2_model_switch_plan(true, false, false, true, true), 3);
        assert_eq!(cc2_model_switch_plan(true, false, false, false, false), 4);
        assert_eq!(cc2_dispose_plan(false, true, true, true, true), 15);
        assert_eq!(cc2_dispose_plan(true, false, false, false, false), 0);
    }
}
