//! Pure decisions from `chat_view.dart`. Only flags, codes and counts cross
//! the bridge; names, ids, content and secrets stay in Dart.

/// Refuse a widget intent unless the chat is idle and owned.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_widget_intent_refused(
    mounted: bool,
    running: bool,
    listening: bool,
    preparing: bool,
    draft_owner_current: bool,
) -> bool {
    !mounted || running || listening || preparing || !draft_owner_current
}

/// Refuse restoring a draft on any stale fence.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_restore_draft_refused(
    mounted: bool,
    writer_current: bool,
    draft_owner_current: bool,
    text_null: bool,
    revision_unchanged: bool,
    input_nonempty: bool,
) -> bool {
    !mounted
        || !writer_current
        || !draft_owner_current
        || text_null
        || !revision_unchanged
        || input_nonempty
}

/// Refuse continuing a new-chat draft on any stale fence.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cv_continue_draft_refused(
    carried_null: bool,
    mounted: bool,
    writer_current: bool,
    draft_owner_current: bool,
    is_new: bool,
    listening: bool,
    preparing: bool,
    drafts_nonempty: bool,
    revision_unchanged: bool,
    input_nonempty: bool,
) -> bool {
    carried_null
        || !mounted
        || !writer_current
        || !draft_owner_current
        || !is_new
        || listening
        || preparing
        || drafts_nonempty
        || !revision_unchanged
        || input_nonempty
}

/// Pause wake capture while any voice path holds the microphone.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cv_wake_paused_for_voice(
    listening: bool,
    starting_dictation: bool,
    composer_bound: bool,
    composer_starting: bool,
    composer_releasing: bool,
    reading: bool,
    live_active: bool,
    live_holds_mic: bool,
) -> bool {
    listening
        || starting_dictation
        || (composer_bound && (composer_starting || composer_releasing))
        || reading
        || live_active
        || live_holds_mic
}

/// Wake voice plan: 0 drop, 1 conversation, 2 dictation, 3 already listening.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_start_wake_voice_plan(
    mounted: bool,
    live_active: bool,
    has_status: bool,
    effective_gpt_live: bool,
    listening: bool,
) -> i32 {
    if !mounted || live_active {
        0
    } else if !has_status || effective_gpt_live {
        1
    } else if !listening {
        2
    } else {
        3
    }
}

/// Live reply settle plan: 0 wait, 1 settle, 2 think then settle.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_live_reply_settle_plan(
    turn_observed: bool,
    grace_expired: bool,
    spoken_cursor: i64,
) -> i32 {
    if turn_observed || grace_expired {
        if spoken_cursor == 0 {
            2
        } else {
            1
        }
    } else {
        0
    }
}

/// Live delegation ownership fence.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cv_live_delegation_owned(
    mounted: bool,
    same_chat: bool,
    same_engine: bool,
    engine_active: bool,
    epoch_equal: bool,
    connection_equal: bool,
    profile_equal: bool,
    barrier_current: bool,
) -> bool {
    mounted
        && same_chat
        && same_engine
        && engine_active
        && epoch_equal
        && connection_equal
        && profile_equal
        && barrier_current
}

/// Read-aloud dictation plan: 0 none, 1 intent and stop, 2 intent and
/// cancel, 3 clear paused, 4 intent only.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_read_aloud_dictation_plan(
    reading: bool,
    listening: bool,
    starting: bool,
    starting_dictation: bool,
    paused: bool,
) -> i32 {
    if !reading {
        0
    } else if listening {
        1
    } else if starting {
        2
    } else if starting_dictation {
        4
    } else if paused {
        3
    } else {
        0
    }
}

/// Breakdown transition bitmask: bit0 started, bit1 ended, bit2 sync,
/// bit3 load.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_breakdown_transition_steps(
    was_running: bool,
    running: bool,
    runtime_bound: bool,
) -> i32 {
    let started = !was_running && running;
    let ended = was_running && !running;
    let mut mask = 0;
    if started {
        mask |= 1;
    } else if ended {
        mask |= 2;
    } else if running && runtime_bound {
        mask |= 4;
    }
    if runtime_bound && !ended {
        mask |= 8;
    }
    mask
}

/// Auto-read plan: 0 skip unmarked, 1 mark only, 2 mark and read.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_auto_read_plan(
    live_active: bool,
    auto_enabled: bool,
    already_served: bool,
    text_trim_empty: bool,
) -> i32 {
    if live_active || !auto_enabled || already_served {
        0
    } else if text_trim_empty {
        1
    } else {
        2
    }
}

/// Stop breakdown polling on any stale or exhausted fence.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_breakdown_polling_stopped(
    mounted: bool,
    running: bool,
    runtime_present: bool,
    unsupported: bool,
    consecutive_errors: i32,
    max_errors: i32,
) -> bool {
    !mounted
        || !running
        || !runtime_present
        || unsupported
        || consecutive_errors >= max_errors
}

/// Load-older plan: 0 none, 1 load, 2 load and count an auto page.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_load_older_plan(
    has_clients: bool,
    has_older: bool,
    loading_older: bool,
    near_top: bool,
    auto: bool,
    auto_pages: i32,
) -> i32 {
    if !has_clients || !has_older || loading_older || !near_top {
        0
    } else if auto {
        if auto_pages >= 3 {
            0
        } else {
            2
        }
    } else {
        1
    }
}

/// Lifecycle plan: 0 none, 1 background teardown, 2 companion unread.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_lifecycle_plan(
    paused: bool,
    hidden: bool,
    detached: bool,
    resumed: bool,
    left_during_turn: bool,
    running: bool,
    mounted: bool,
) -> i32 {
    if paused || hidden || detached {
        1
    } else if resumed && left_during_turn && !running && mounted {
        2
    } else {
        0
    }
}

/// Block sending while a command or voice path is deciding.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_send_blocked(
    deciding_command: bool,
    listening: bool,
    starting_dictation: bool,
    composer_bound: bool,
    composer_starting: bool,
) -> bool {
    deciding_command
        || listening
        || starting_dictation
        || (composer_bound && composer_starting)
}

/// Empty-enter plan: 0 normal send, 1 no-op, 2 send queued, 3 unpause.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_empty_enter_plan(
    text_empty: bool,
    drafts_empty: bool,
    listening: bool,
    queued_nonempty: bool,
    draft_owner_current: bool,
    writer_current: bool,
    running: bool,
) -> i32 {
    if !(text_empty && drafts_empty) {
        0
    } else if !listening && queued_nonempty && draft_owner_current && writer_current {
        if running {
            2
        } else {
            3
        }
    } else {
        1
    }
}

/// A busy choice is stale on any changed fence.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_busy_choice_stale(
    mounted: bool,
    choice_null: bool,
    same_source: bool,
    same_writer: bool,
    revision_unchanged: bool,
    stored_unchanged: bool,
    draft_owner_current: bool,
) -> bool {
    !mounted
        || choice_null
        || !same_source
        || !same_writer
        || !revision_unchanged
        || !stored_unchanged
        || !draft_owner_current
}

/// Breakdown request fence.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_breakdown_still_current(
    mounted: bool,
    generation: i64,
    current_generation: i64,
    identical_owner: bool,
) -> bool {
    mounted && generation == current_generation && identical_owner
}

/// Command outcome plan by result code: 0 unsupported, 1 prefill,
/// 2 keeps draft, 3 other.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_command_outcome_plan(
    result_code: i32,
    composer_free: bool,
    running: bool,
    card_present: bool,
) -> i32 {
    match result_code {
        0 => {
            if composer_free {
                0
            } else if running {
                1
            } else {
                2
            }
        }
        1 => {
            if composer_free {
                3
            } else if card_present {
                4
            } else {
                6
            }
        }
        2 => {
            if composer_free {
                5
            } else {
                6
            }
        }
        _ => 6,
    }
}

/// Block starting dictation while another voice path is active.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_start_dictation_blocked(
    parked_automotive: bool,
    starting_dictation: bool,
    listening: bool,
    starting: bool,
    releasing: bool,
    live_active: bool,
) -> bool {
    parked_automotive || starting_dictation || listening || starting || releasing || live_active
}

/// Whether an assistant row is the latest one after the last user row.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_latest_assistant(index: i32, last_user_index: i32, has_later_assistant: bool) -> bool {
    index >= 0 && index >= last_user_index && !has_later_assistant
}

/// Breakdown entry: 0 proceed, 1 unsupported cancel, 2 unsupported
/// cancel+set-empty, 3 runtime null, 4 in-flight, 5 in-flight+pending.
/// State: 0 null, 1 empty, 2 other (null counts as not-empty).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cv_breakdown_entry_plan(
    unsupported: bool,
    runtime_present: bool,
    in_flight: bool,
    refresh_after_in_flight: bool,
    from_poll: bool,
    breakdown_state: i32,
    loading: bool,
) -> i32 {
    if !(0..=2).contains(&breakdown_state) {
        return -1;
    }
    if unsupported {
        if !from_poll && (breakdown_state != 1 || loading) {
            2
        } else {
            1
        }
    } else if !runtime_present {
        3
    } else if in_flight {
        if refresh_after_in_flight {
            5
        } else {
            4
        }
    } else {
        0
    }
}

/// Breakdown pre-await: 0 stale return, 1 id-null return, 2 id-null
/// set-empty (loading kept), 3 unsupported cancel, 4 unsupported
/// cancel+set-empty, 5 proceed, 6 proceed+show-loading.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cv_breakdown_pre_await_plan(
    still_current: bool,
    id_present: bool,
    unsupported_now: bool,
    from_poll: bool,
    breakdown_state: i32,
    loading: bool,
    usable: bool,
) -> i32 {
    if !(0..=2).contains(&breakdown_state)
        || (usable && breakdown_state != 2)
        || (unsupported_now && !(still_current && id_present))
    {
        return -1;
    }
    if !still_current {
        0
    } else if !id_present {
        if !from_poll && breakdown_state == 0 {
            2
        } else {
            1
        }
    } else if unsupported_now {
        if !from_poll && (breakdown_state != 1 || loading) {
            4
        } else {
            3
        }
    } else if (breakdown_state == 0 || !usable) && !loading {
        6
    } else {
        5
    }
}

/// Breakdown result: 0 stale return, 1 discard+pending, 2 accept.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_breakdown_result_plan(
    still_current: bool,
    scope_same: bool,
    runtime_present: bool,
    runtime_same: bool,
) -> i32 {
    if (runtime_same && !runtime_present) || (scope_same && !still_current) {
        return -1;
    }
    if !still_current {
        0
    } else if !scope_same || (runtime_present && !runtime_same) {
        1
    } else {
        2
    }
}

/// Breakdown error: 0 stale return, 1 stale scope+pending,
/// 2 missing-method (no error increment), 3 generic increment,
/// 4 generic increment+cancel poll at max.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_breakdown_error_plan(
    still_current: bool,
    request_scope_present: bool,
    request_scope_same: bool,
    missing_method: bool,
    errors_before: i32,
    max_errors: i32,
) -> i32 {
    if errors_before < 0
        || max_errors <= 0
        || (request_scope_same && !request_scope_present)
        || (missing_method
            && !(still_current && !(request_scope_present && !request_scope_same)))
    {
        return -1;
    }
    if !still_current {
        0
    } else if request_scope_present && !request_scope_same {
        1
    } else if missing_method {
        2
    } else if errors_before + 1 >= max_errors {
        4
    } else {
        3
    }
}

/// Breakdown finally: 0 not active (touch nothing), 1 refresh reload,
/// 2 clear in-flight+pending, 3 clear in-flight only.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_breakdown_finally_plan(
    request_active: bool,
    refresh_pending: bool,
    still_current: bool,
    unsupported_guarded: bool,
) -> i32 {
    if unsupported_guarded && !(refresh_pending && still_current) {
        return -1;
    }
    if !request_active {
        0
    } else if refresh_pending && still_current && !unsupported_guarded {
        1
    } else if !still_current {
        2
    } else {
        3
    }
}

/// Observe usage: 0 identical return, 1 assign only,
/// 2 assign+advance shared sequence.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_observe_usage_plan(identical_current: bool, percent_present_guarded: bool) -> i32 {
    if identical_current && percent_present_guarded {
        -1
    } else if identical_current {
        0
    } else if percent_present_guarded {
        2
    } else {
        1
    }
}

/// Wake detected: 0 unmounted, 1 route other profile,
/// 2 fresh same profile (request+new chat), 3 start voice here.
/// Profile names stay in Dart; only the differs flag crosses.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cv_wake_detected_plan(
    mounted: bool,
    target_present: bool,
    profile_differs_guarded: bool,
    start_new_session: bool,
    is_new: bool,
    has_on_new_chat: bool,
) -> i32 {
    if profile_differs_guarded && !target_present {
        -1
    } else if !mounted {
        0
    } else if profile_differs_guarded {
        1
    } else if start_new_session && !is_new && has_on_new_chat {
        2
    } else {
        3
    }
}

/// Wake route: 0 toast+sync-pause, 1 request+switch (clear on error).
#[flutter_rust_bridge::frb(sync)]
pub fn cv_wake_route_plan(
    scope_present: bool,
    match_present_guarded: bool,
    barrier_pending_guarded: bool,
) -> i32 {
    if (match_present_guarded && !scope_present)
        || (barrier_pending_guarded && !match_present_guarded)
    {
        -1
    } else if !scope_present || !match_present_guarded || barrier_pending_guarded {
        0
    } else {
        1
    }
}

/// Wake take: 0 unmounted, 1 no pending, 2 route not current
/// (request kept), 3 open fresh chat (request kept),
/// 4 take(isNewChat=true), 5 take(isNewChat=false).
/// Route null counts as current: Dart passes `== false` only.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn cv_wake_take_plan(
    mounted: bool,
    pending_present_guarded: bool,
    pending_fresh_guarded: bool,
    route_not_current_guarded: bool,
    is_new: bool,
    has_on_new_chat: bool,
) -> i32 {
    if (pending_fresh_guarded && !pending_present_guarded)
        || (route_not_current_guarded && !pending_present_guarded)
    {
        -1
    } else if !mounted {
        0
    } else if !pending_present_guarded {
        1
    } else if route_not_current_guarded {
        2
    } else if pending_fresh_guarded && !is_new && has_on_new_chat {
        3
    } else if is_new || !has_on_new_chat {
        4
    } else {
        5
    }
}

/// Send-tail plan after the command path: 0 setup-beat yield (clear +
/// enqueue), 1 attachment send, 2 empty text return, 3 busy choice,
/// 4 ordinary send. Dart calls `yieldSetupBeatToMessage()` unconditionally
/// first and passes its result; empty+nonempty drafts decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_send_tail_plan(
    yield_beat: bool,
    running: bool,
    drafts_empty: bool,
    drafts_nonempty: bool,
    text_empty: bool,
) -> i32 {
    if drafts_empty && drafts_nonempty {
        -1
    } else if yield_beat && running && drafts_empty && !text_empty {
        0
    } else if drafts_nonempty && !running {
        1
    } else if text_empty {
        2
    } else if running {
        3
    } else {
        4
    }
}

/// Busy dispatch plan. Choice codes from Dart: 0 steer, 1 queue, 2 stop,
/// 3 other; outside 0..=3 declines. 0 queue toast + return (session
/// authority without a stored id, or with drafts), 1 open the gateway
/// queue, 2 clear the composer and dispatch the choice in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_busy_dispatch_plan(
    choice: i32,
    authority: bool,
    stored_present: bool,
    drafts_nonempty: bool,
) -> i32 {
    if !(0..=3).contains(&choice) {
        -1
    } else if choice == 1 && authority && (!stored_present || drafts_nonempty) {
        0
    } else if choice == 1 && authority {
        1
    } else {
        2
    }
}

/// Dedicated-command result plan: 0 unmounted or owner changed (handled),
/// 1 restore the typed command (not handled), 2 handled without restore,
/// 3 watch the handoff, 4 handled. Writer/revision flags are guarded by
/// the null result in Dart; a handoff without a result declines.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_dedicated_result_plan(
    mounted: bool,
    owner_identical: bool,
    result_present: bool,
    writer_same_guarded: bool,
    revision_same_guarded: bool,
    input_empty: bool,
    handoff_present_guarded: bool,
) -> i32 {
    if handoff_present_guarded && !result_present {
        -1
    } else if !mounted || !owner_identical {
        0
    } else if !result_present {
        if writer_same_guarded && revision_same_guarded && input_empty {
            1
        } else {
            2
        }
    } else if handoff_present_guarded {
        3
    } else {
        4
    }
}

/// Resume-picker result plan: 0 unmounted, 1 open the picked session,
/// 2 notice then the restore check, 3 the restore check only. The
/// restore check itself (writer/revision/input) stays verbatim in Dart;
/// a guarded revision flag without the same writer declines.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_resume_result_plan(
    mounted: bool,
    picked: bool,
    has_on_resume: bool,
    writer_same: bool,
    revision_same_guarded: bool,
    input_empty: bool,
) -> i32 {
    let _ = input_empty;
    if revision_same_guarded && !writer_same {
        -1
    } else if !mounted {
        0
    } else if picked && has_on_resume {
        1
    } else if picked {
        2
    } else {
        3
    }
}

/// Live-reply feed plan: 0 return (no engine, inactive, or no
/// delegation), 1 running think (+ speak when a reply is present),
/// 2 running speak, 3 running observed only, 4 speak flush + stop +
/// settle, 5 the existing settle decision. Guarded flags without their
/// parent decline.
#[flutter_rust_bridge::frb(sync)]
pub fn cv_live_feed_plan(
    engine_present: bool,
    engine_active_guarded: bool,
    delegation_present: bool,
    running: bool,
    reply_nonempty: bool,
    running_tool_guarded: bool,
) -> i32 {
    if (engine_active_guarded && !engine_present) || (running_tool_guarded && !running) {
        -1
    } else if !engine_present || !engine_active_guarded || !delegation_present {
        0
    } else if running && running_tool_guarded {
        1
    } else if running && reply_nonempty {
        2
    } else if running {
        3
    } else if reply_nonempty {
        4
    } else {
        5
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(cv_widget_intent_refused(true, true, false, false, true));
        assert!(!cv_widget_intent_refused(true, false, false, false, true));
        assert!(cv_restore_draft_refused(true, true, true, false, false, false));
        assert!(!cv_restore_draft_refused(true, true, true, false, true, false));
        assert!(cv_continue_draft_refused(
            false, true, true, true, true, false, false, false, true, true
        ));
        assert!(!cv_continue_draft_refused(
            false, true, true, true, true, false, false, false, true, false
        ));
        assert!(cv_wake_paused_for_voice(
            false, false, true, false, true, false, false, false
        ));
        assert!(!cv_wake_paused_for_voice(
            false, false, false, true, true, false, false, false
        ));
        assert!(cv_live_delegation_owned(
            true, true, true, true, true, true, true, true
        ));
        assert!(!cv_live_delegation_owned(
            true, true, true, true, true, true, false, true
        ));
        assert!(cv_breakdown_polling_stopped(true, true, true, false, 3, 3));
        assert!(!cv_breakdown_polling_stopped(true, true, true, false, 2, 3));
        assert!(cv_send_blocked(false, false, false, true, true));
        assert!(!cv_send_blocked(false, false, false, false, true));
        assert!(cv_busy_choice_stale(
            true, false, true, true, true, false, true
        ));
        assert!(cv_breakdown_still_current(true, 2, 2, true));
        assert!(!cv_breakdown_still_current(true, 1, 2, true));
        assert!(cv_start_dictation_blocked(
            false, false, false, false, false, true
        ));
        assert!(cv_latest_assistant(3, 2, false));
        assert!(!cv_latest_assistant(1, 2, false));
        assert!(!cv_latest_assistant(-1, -1, false));
    }

    #[test]
    fn plans() {
        assert_eq!(cv_start_wake_voice_plan(true, false, false, false, false), 1);
        assert_eq!(cv_start_wake_voice_plan(true, false, true, false, false), 2);
        assert_eq!(cv_start_wake_voice_plan(true, false, true, false, true), 3);
        assert_eq!(cv_start_wake_voice_plan(false, false, false, false, false), 0);
        assert_eq!(cv_live_reply_settle_plan(false, true, 0), 2);
        assert_eq!(cv_live_reply_settle_plan(true, false, 5), 1);
        assert_eq!(cv_live_reply_settle_plan(false, false, 0), 0);
        assert_eq!(cv_read_aloud_dictation_plan(true, false, false, true, true), 4);
        assert_eq!(cv_read_aloud_dictation_plan(true, false, false, false, true), 3);
        assert_eq!(cv_read_aloud_dictation_plan(true, true, true, false, false), 1);
        assert_eq!(cv_breakdown_transition_steps(false, true, true), 1 | 8);
        assert_eq!(cv_breakdown_transition_steps(true, false, true), 2);
        assert_eq!(cv_breakdown_transition_steps(true, true, true), 4 | 8);
        assert_eq!(cv_auto_read_plan(false, true, false, true), 1);
        assert_eq!(cv_auto_read_plan(false, true, false, false), 2);
        assert_eq!(cv_auto_read_plan(true, true, false, false), 0);
        assert_eq!(cv_load_older_plan(true, true, false, true, true, 3), 0);
        assert_eq!(cv_load_older_plan(true, true, false, true, true, 2), 2);
        assert_eq!(cv_load_older_plan(true, true, false, true, false, 9), 1);
        assert_eq!(cv_lifecycle_plan(true, false, false, false, false, false, false), 1);
        assert_eq!(cv_lifecycle_plan(false, false, false, true, true, false, true), 2);
        assert_eq!(cv_empty_enter_plan(true, true, false, true, true, true, true), 2);
        assert_eq!(cv_empty_enter_plan(true, true, false, true, true, true, false), 3);
        assert_eq!(cv_empty_enter_plan(false, true, false, true, true, true, true), 0);
        assert_eq!(cv_command_outcome_plan(0, true, true, false), 0);
        assert_eq!(cv_command_outcome_plan(0, false, true, false), 1);
        assert_eq!(cv_command_outcome_plan(1, false, false, true), 4);
        assert_eq!(cv_command_outcome_plan(2, true, false, false), 5);
        assert_eq!(cv_command_outcome_plan(3, true, false, false), 6);
    }

    #[test]
    fn breakdown_lifecycle_plans() {
        for bits in 0..64u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            for state in -1..=3 {
                let want = if !(0..=2).contains(&state) {
                    -1
                } else if b(0) {
                    if !b(4) && (state != 1 || b(5)) { 2 } else { 1 }
                } else if !b(1) {
                    3
                } else if b(2) {
                    if b(3) { 5 } else { 4 }
                } else {
                    0
                };
                assert_eq!(
                    cv_breakdown_entry_plan(b(0), b(1), b(2), b(3), b(4), state, b(5)),
                    want
                );
            }
        }
        for bits in 0..64u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            for state in -1..=3 {
                let want = if !(0..=2).contains(&state)
                    || (b(5) && state != 2)
                    || (b(2) && !(b(0) && b(1)))
                {
                    -1
                } else if !b(0) {
                    0
                } else if !b(1) {
                    if !b(3) && state == 0 { 2 } else { 1 }
                } else if b(2) {
                    if !b(3) && (state != 1 || b(4)) { 4 } else { 3 }
                } else if (state == 0 || !b(5)) && !b(4) {
                    6
                } else {
                    5
                };
                assert_eq!(
                    cv_breakdown_pre_await_plan(b(0), b(1), b(2), b(3), state, b(4), b(5)),
                    want
                );
            }
        }
        for bits in 0..16u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            let want = if (b(3) && !b(2)) || (b(1) && !b(0)) {
                -1
            } else if !b(0) {
                0
            } else if !b(1) || (b(2) && !b(3)) {
                1
            } else {
                2
            };
            assert_eq!(cv_breakdown_result_plan(b(0), b(1), b(2), b(3)), want);
            let want = if b(3) && !(b(1) && b(2)) {
                -1
            } else if !b(0) {
                0
            } else if b(1) && b(2) && !b(3) {
                1
            } else if !b(2) {
                2
            } else {
                3
            };
            assert_eq!(cv_breakdown_finally_plan(b(0), b(1), b(2), b(3)), want);
        }
        for bits in 0..16u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            for errors in -1..=5 {
                for max in [0, 1, 3] {
                    let want = if errors < 0
                        || max <= 0
                        || (b(2) && !b(1))
                        || (b(3) && !(b(0) && !(b(1) && !b(2))))
                    {
                        -1
                    } else if !b(0) {
                        0
                    } else if b(1) && !b(2) {
                        1
                    } else if b(3) {
                        2
                    } else if errors + 1 >= max {
                        4
                    } else {
                        3
                    };
                    assert_eq!(
                        cv_breakdown_error_plan(b(0), b(1), b(2), b(3), errors, max),
                        want
                    );
                }
            }
        }
        assert_eq!(cv_observe_usage_plan(true, true), -1);
        assert_eq!(cv_observe_usage_plan(true, false), 0);
        assert_eq!(cv_observe_usage_plan(false, false), 1);
        assert_eq!(cv_observe_usage_plan(false, true), 2);
    }

    #[test]
    fn wake_routing_plans() {
        for bits in 0..64 {
            let b = |i: u32| bits & (1 << i) != 0;
            let (mounted, target, differs, fresh, is_new, has_new) =
                (b(0), b(1), b(2), b(3), b(4), b(5));
            let want = if differs && !target {
                -1
            } else if !mounted {
                0
            } else if differs {
                1
            } else if fresh && !is_new && has_new {
                2
            } else {
                3
            };
            assert_eq!(
                cv_wake_detected_plan(mounted, target, differs, fresh, is_new, has_new),
                want
            );
            let (pending, pfresh, not_current) = (b(1), b(2), b(3));
            let want = if (pfresh && !pending) || (not_current && !pending) {
                -1
            } else if !mounted {
                0
            } else if !pending {
                1
            } else if not_current {
                2
            } else if pfresh && !is_new && has_new {
                3
            } else if is_new || !has_new {
                4
            } else {
                5
            };
            assert_eq!(
                cv_wake_take_plan(mounted, pending, pfresh, not_current, is_new, has_new),
                want
            );
        }
        for bits in 0..8 {
            let b = |i: u32| bits & (1 << i) != 0;
            let (scope, matched, barrier) = (b(0), b(1), b(2));
            let want = if (matched && !scope) || (barrier && !matched) {
                -1
            } else if !scope || !matched || barrier {
                0
            } else {
                1
            };
            assert_eq!(cv_wake_route_plan(scope, matched, barrier), want);
        }
    }

    #[test]
    fn send_busy_dedicated_resume_live_plans_brute_force() {
        for bits in 0..32u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            // Dart order: yield, attachment, empty, busy, ordinary.
            let want = if b(2) && b(3) {
                -1
            } else if b(0) && b(1) && b(2) && !b(4) {
                0
            } else if b(3) && !b(1) {
                1
            } else if b(4) {
                2
            } else if b(1) {
                3
            } else {
                4
            };
            assert_eq!(cv_send_tail_plan(b(0), b(1), b(2), b(3), b(4)), want);
        }
        for choice in -2..=5 {
            for bits in 0..8u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                // Dart: queue+authority toast/open, else clear+dispatch.
                let want = if !(0..=3).contains(&choice) {
                    -1
                } else if choice == 1 && b(0) && (!b(1) || b(2)) {
                    0
                } else if choice == 1 && b(0) {
                    1
                } else {
                    2
                };
                assert_eq!(cv_busy_dispatch_plan(choice, b(0), b(1), b(2)), want);
            }
        }
        for bits in 0..128u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            // Dart: stale owner, null-result restore check, handoff watch.
            let want = if b(6) && !b(2) {
                -1
            } else if !b(0) || !b(1) {
                0
            } else if !b(2) {
                if b(3) && b(4) && b(5) { 1 } else { 2 }
            } else if b(6) {
                3
            } else {
                4
            };
            assert_eq!(
                cv_dedicated_result_plan(b(0), b(1), b(2), b(3), b(4), b(5), b(6)),
                want
            );
        }
        for bits in 0..64u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            // Dart: unmounted, open picked, notice+restore-check, restore.
            let want = if b(4) && !b(3) {
                -1
            } else if !b(0) {
                0
            } else if b(1) && b(2) {
                1
            } else if b(1) {
                2
            } else {
                3
            };
            assert_eq!(
                cv_resume_result_plan(b(0), b(1), b(2), b(3), b(4), b(5)),
                want
            );
            // Dart: guard return, running think/speak/observed, flush, settle.
            let want = if (b(1) && !b(0)) || (b(5) && !b(3)) {
                -1
            } else if !b(0) || !b(1) || !b(2) {
                0
            } else if b(3) && b(5) {
                1
            } else if b(3) && b(4) {
                2
            } else if b(3) {
                3
            } else if b(4) {
                4
            } else {
                5
            };
            assert_eq!(cv_live_feed_plan(b(0), b(1), b(2), b(3), b(4), b(5)), want);
        }
    }
}

// ---- cv2 batch (331): flag/code/count only, decline -1 via Dart validation ----
/// Dart gate `PrefillDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_prefill_drop(mounted: bool, writer_same: bool) -> i32 {
    if !mounted || !writer_same {
        1
    } else {
        0
    }
}
/// Dart gate `ContinueDraftGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_continue_draft_gate(is_new: bool, items_empty: bool) -> i32 {
    if !is_new || !items_empty {
        1
    } else {
        0
    }
}
/// Dart gate `PasteCommit`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_paste_commit(paste_present: bool, hydrating: bool, contains_paste: bool) -> i32 {
    if paste_present && !hydrating && contains_paste {
        1
    } else {
        0
    }
}
/// Dart gate `VoicePauseClear`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_voice_pause_clear(
    bound: bool,
    listening: bool,
    paused: bool,
    text_trim_empty: bool,
) -> i32 {
    if bound && !listening && paused && text_trim_empty {
        1
    } else {
        0
    }
}
/// Dart gate `DraftEditDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_draft_edit_drop(hydrating: bool, owner_current: bool) -> i32 {
    if hydrating || !owner_current {
        1
    } else {
        0
    }
}
/// Dart gate `SharedIntake`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_shared_intake(shared_present: bool, files_nonempty: bool) -> i32 {
    if shared_present && files_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `ScrollReset`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_scroll_reset(has_clients: bool, direction_idle: bool) -> i32 {
    if has_clients && !direction_idle {
        1
    } else {
        0
    }
}
/// Dart gate `TickerRefresh`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_ticker_refresh(running: bool, mounted: bool) -> i32 {
    if running && mounted {
        1
    } else {
        0
    }
}
/// Dart gate `VoiceModeRefresh`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_voice_mode_refresh(controller_present: bool, connected: bool) -> i32 {
    if controller_present || connected {
        1
    } else {
        0
    }
}
/// Dart gate `RunningToolPick`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_running_tool_pick(running: bool, name_trim_nonempty: bool) -> i32 {
    if running && name_trim_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `LiveStopGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_live_stop_gate(engine_present: bool, engaged: bool) -> i32 {
    if !engine_present || !engaged {
        1
    } else {
        0
    }
}
/// Dart gate `LiveTeardownDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_live_teardown_drop(teardowns: i64, live_teardowns: i64, engine_same: bool) -> i32 {
    if teardowns != live_teardowns || !engine_same {
        1
    } else {
        0
    }
}
/// Dart gate `CompanionUnread`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_companion_unread(left_during_turn: bool, running: bool) -> i32 {
    if left_during_turn && !running {
        1
    } else {
        0
    }
}
/// Dart gate `ReadAloudStop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_read_aloud_stop(reading_present: bool, key_present: bool) -> i32 {
    if reading_present && !key_present {
        1
    } else {
        0
    }
}
/// Dart gate `SharedToastJoin`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_shared_toast_join(mounted: bool, error_count: i64) -> i32 {
    if mounted && error_count > 0 {
        1
    } else {
        0
    }
}
/// Dart gate `AttachChoiceDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_attach_choice_drop(choice_present: bool, mounted: bool) -> i32 {
    if !choice_present || !mounted {
        1
    } else {
        0
    }
}
/// Dart gate `ImageSlotsRecheck`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_image_slots_recheck(slots_left: i64, mounted: bool) -> i32 {
    if slots_left <= 0 || !mounted {
        1
    } else {
        0
    }
}
/// Dart gate `FileSlotsRecheck`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_file_slots_recheck(slots_left: i64, mounted: bool) -> i32 {
    if slots_left <= 0 || !mounted {
        1
    } else {
        0
    }
}
/// Dart gate `AttachToastFirst`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_attach_toast_first(error_count: i64, mounted: bool) -> i32 {
    if error_count > 0 && mounted {
        1
    } else {
        0
    }
}
/// Dart gate `CommandDraftStale`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_command_draft_stale(mounted: bool, trim_equals_text: bool) -> i32 {
    if !mounted || !trim_equals_text {
        1
    } else {
        0
    }
}
/// Dart gate `ProviderSheetGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_provider_sheet_gate(provider_present: bool, provider_nonempty: bool) -> i32 {
    if !provider_present || !provider_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `EditFailedGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_edit_failed_gate(text_present: bool, trim_nonempty: bool) -> i32 {
    if !text_present || !trim_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `QueueDraftOwnerSilent`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_queue_draft_owner_silent(mounted: bool, owner_same: bool) -> i32 {
    if !mounted || !owner_same {
        1
    } else {
        0
    }
}
/// Dart gate `QueueDraftPrepareDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_queue_draft_prepare_drop(mounted: bool, owner_same: bool, slots_left: i64) -> i32 {
    if !mounted || !owner_same || slots_left <= 0 {
        1
    } else {
        0
    }
}
/// Dart gate `DropStagedSlots`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_drop_staged_slots(staged: bool, slots_left: i64) -> i32 {
    if !staged && slots_left <= 0 {
        1
    } else {
        0
    }
}
/// Dart gate `RetryKeepsTyping`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_retry_keeps_typing(text_present: bool, input_trim_empty: bool, draft_count: i64) -> i32 {
    if text_present && input_trim_empty && draft_count == 0 {
        1
    } else {
        0
    }
}
/// Dart gate `EditLocalDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_edit_local_drop(text_empty: bool, equals_trimmed: bool) -> i32 {
    if text_empty || equals_trimmed {
        1
    } else {
        0
    }
}
/// Dart gate `OlderAutoLoad`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn cv2_older_auto_load(older: i64, has_older: bool, loading_older: bool) -> i32 {
    if older == 1 && has_older && !loading_older {
        1
    } else {
        0
    }
}
#[cfg(test)]
mod cv2_batch_tests {
    use super::*;
    #[test]
    fn cv2_gates_match_dart_truth_tables() {
        assert_eq!(cv2_prefill_drop(false, false), 1);
        assert_eq!(cv2_prefill_drop(false, true), 1);
        assert_eq!(cv2_prefill_drop(true, false), 1);
        assert_eq!(cv2_prefill_drop(true, true), 0);
        assert_eq!(cv2_continue_draft_gate(false, false), 1);
        assert_eq!(cv2_continue_draft_gate(false, true), 1);
        assert_eq!(cv2_continue_draft_gate(true, false), 1);
        assert_eq!(cv2_continue_draft_gate(true, true), 0);
        assert_eq!(cv2_paste_commit(false, false, false), 0);
        assert_eq!(cv2_paste_commit(false, false, true), 0);
        assert_eq!(cv2_paste_commit(false, true, false), 0);
        assert_eq!(cv2_paste_commit(false, true, true), 0);
        assert_eq!(cv2_paste_commit(true, false, false), 0);
        assert_eq!(cv2_paste_commit(true, false, true), 1);
        assert_eq!(cv2_paste_commit(true, true, false), 0);
        assert_eq!(cv2_paste_commit(true, true, true), 0);
        assert_eq!(cv2_voice_pause_clear(false, false, false, false), 0);
        assert_eq!(cv2_voice_pause_clear(false, false, false, true), 0);
        assert_eq!(cv2_voice_pause_clear(false, false, true, false), 0);
        assert_eq!(cv2_voice_pause_clear(false, false, true, true), 0);
        assert_eq!(cv2_voice_pause_clear(false, true, false, false), 0);
        assert_eq!(cv2_voice_pause_clear(false, true, false, true), 0);
        assert_eq!(cv2_voice_pause_clear(false, true, true, false), 0);
        assert_eq!(cv2_voice_pause_clear(false, true, true, true), 0);
        assert_eq!(cv2_voice_pause_clear(true, false, false, false), 0);
        assert_eq!(cv2_voice_pause_clear(true, false, false, true), 0);
        assert_eq!(cv2_voice_pause_clear(true, false, true, false), 0);
        assert_eq!(cv2_voice_pause_clear(true, false, true, true), 1);
        assert_eq!(cv2_voice_pause_clear(true, true, false, false), 0);
        assert_eq!(cv2_voice_pause_clear(true, true, false, true), 0);
        assert_eq!(cv2_voice_pause_clear(true, true, true, false), 0);
        assert_eq!(cv2_voice_pause_clear(true, true, true, true), 0);
        assert_eq!(cv2_draft_edit_drop(false, false), 1);
        assert_eq!(cv2_draft_edit_drop(false, true), 0);
        assert_eq!(cv2_draft_edit_drop(true, false), 1);
        assert_eq!(cv2_draft_edit_drop(true, true), 1);
        assert_eq!(cv2_shared_intake(false, false), 0);
        assert_eq!(cv2_shared_intake(false, true), 0);
        assert_eq!(cv2_shared_intake(true, false), 0);
        assert_eq!(cv2_shared_intake(true, true), 1);
        assert_eq!(cv2_scroll_reset(false, false), 0);
        assert_eq!(cv2_scroll_reset(false, true), 0);
        assert_eq!(cv2_scroll_reset(true, false), 1);
        assert_eq!(cv2_scroll_reset(true, true), 0);
        assert_eq!(cv2_ticker_refresh(false, false), 0);
        assert_eq!(cv2_ticker_refresh(false, true), 0);
        assert_eq!(cv2_ticker_refresh(true, false), 0);
        assert_eq!(cv2_ticker_refresh(true, true), 1);
        assert_eq!(cv2_voice_mode_refresh(false, false), 0);
        assert_eq!(cv2_voice_mode_refresh(false, true), 1);
        assert_eq!(cv2_voice_mode_refresh(true, false), 1);
        assert_eq!(cv2_voice_mode_refresh(true, true), 1);
        assert_eq!(cv2_running_tool_pick(false, false), 0);
        assert_eq!(cv2_running_tool_pick(false, true), 0);
        assert_eq!(cv2_running_tool_pick(true, false), 0);
        assert_eq!(cv2_running_tool_pick(true, true), 1);
        assert_eq!(cv2_live_stop_gate(false, false), 1);
        assert_eq!(cv2_live_stop_gate(false, true), 1);
        assert_eq!(cv2_live_stop_gate(true, false), 1);
        assert_eq!(cv2_live_stop_gate(true, true), 0);
        assert_eq!(cv2_companion_unread(false, false), 0);
        assert_eq!(cv2_companion_unread(false, true), 0);
        assert_eq!(cv2_companion_unread(true, false), 1);
        assert_eq!(cv2_companion_unread(true, true), 0);
        assert_eq!(cv2_read_aloud_stop(false, false), 0);
        assert_eq!(cv2_read_aloud_stop(false, true), 0);
        assert_eq!(cv2_read_aloud_stop(true, false), 1);
        assert_eq!(cv2_read_aloud_stop(true, true), 0);
        assert_eq!(cv2_attach_choice_drop(false, false), 1);
        assert_eq!(cv2_attach_choice_drop(false, true), 1);
        assert_eq!(cv2_attach_choice_drop(true, false), 1);
        assert_eq!(cv2_attach_choice_drop(true, true), 0);
        assert_eq!(cv2_command_draft_stale(false, false), 1);
        assert_eq!(cv2_command_draft_stale(false, true), 1);
        assert_eq!(cv2_command_draft_stale(true, false), 1);
        assert_eq!(cv2_command_draft_stale(true, true), 0);
        assert_eq!(cv2_provider_sheet_gate(false, false), 1);
        assert_eq!(cv2_provider_sheet_gate(false, true), 1);
        assert_eq!(cv2_provider_sheet_gate(true, false), 1);
        assert_eq!(cv2_provider_sheet_gate(true, true), 0);
        assert_eq!(cv2_edit_failed_gate(false, false), 1);
        assert_eq!(cv2_edit_failed_gate(false, true), 1);
        assert_eq!(cv2_edit_failed_gate(true, false), 1);
        assert_eq!(cv2_edit_failed_gate(true, true), 0);
        assert_eq!(cv2_queue_draft_owner_silent(false, false), 1);
        assert_eq!(cv2_queue_draft_owner_silent(false, true), 1);
        assert_eq!(cv2_queue_draft_owner_silent(true, false), 1);
        assert_eq!(cv2_queue_draft_owner_silent(true, true), 0);
        assert_eq!(cv2_edit_local_drop(false, false), 0);
        assert_eq!(cv2_edit_local_drop(false, true), 1);
        assert_eq!(cv2_edit_local_drop(true, false), 1);
        assert_eq!(cv2_edit_local_drop(true, true), 1);
    }
}
