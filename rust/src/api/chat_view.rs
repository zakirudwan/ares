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
}
