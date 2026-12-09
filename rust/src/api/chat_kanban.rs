//! Pure decisions from `chat_kanban_dock.dart`. Only flags, codes and
//! counts cross the bridge; ids, boards, titles, assignees, statuses and
//! content stay in Dart (equality and emptiness are computed there).

/// Tool kind: 1 create, 2 link, 0 other.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_tool_kind(is_create: bool, is_link: bool) -> i64 {
    if is_create { 1 } else if is_link { 2 } else { 0 }
}

/// A tool answer is refused on ok/success false or any error present.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_answer_refused(ok_false: bool, success_false: bool, has_error: bool) -> bool {
    ok_false || success_false || has_error
}

/// History row role: 1 assistant/agent, 2 tool, 0 other.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_history_role(is_assistant: bool, is_agent: bool, is_tool: bool) -> i64 {
    if is_assistant || is_agent { 1 } else if is_tool { 2 } else { 0 }
}

/// A stored call is skipped without name, id, or a Kanban kind.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_history_call_skip(has_name: bool, has_id: bool, kind: i64) -> bool {
    !has_name || !has_id || kind == 0
}

/// Finished work: archived or done.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_settled(archived: bool, status_done: bool) -> bool { archived || status_done }

/// Block refuses open except unreachable (index 4).
#[flutter_rust_bridge::frb(sync)]
pub fn ck_refuses_open(block: i64) -> bool { block != 4 }

/// Bound target: 0 throw stale, 1 reuse existing, 2 rebind.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_bound_code(closed: bool, has_existing: bool, is_current: bool) -> i64 {
    if closed { 0 } else if has_existing && is_current { 1 } else { 2 }
}

/// Unsupported (WorkspaceFailure index 3) card read means no such card.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_card_missing(reason: i64) -> bool { reason == 3 }

/// Profile kept only when present and non-empty after trim.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_profile_kept(has_profile: bool, trimmed_empty: bool) -> bool {
    has_profile && !trimmed_empty
}

/// Card title falls back to the id when empty.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_title_fallback(title_empty: bool) -> bool { title_empty }

/// Card status code: 1 archived label, 0 stored status.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_status_code(archived: bool) -> i64 { if archived { 1 } else { 0 } }

/// Show-all board wins only with strictly more cards.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_show_all_better(count: i64, most: i64) -> bool { count > most }

/// Watching while any stream, redial, poll or retry is live.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_debug_watching(subs: bool, redials: bool, poll: bool, retry: bool) -> bool {
    subs || redials || poll || retry
}

/// Attached with at least one view and not disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_attached(views: i64, disposed: bool) -> bool { views > 0 && !disposed }

/// Change notice blocked when disposed or already queued.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_changed_blocked(disposed: bool, queued: bool) -> bool { disposed || queued }

/// First attach only when the view count reaches one.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_attach_first(views: i64) -> bool { views == 1 }

/// Detach blocked with no views; stops when the count reaches zero.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_detach_blocked(views: i64) -> bool { views == 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn ck_detach_stop(views: i64) -> bool { views == 0 }

/// Primary id adopted once, when first named non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_primary_adopt(has_primary: bool, primary_empty: bool) -> bool {
    !has_primary && !primary_empty
}

/// Naming the chat refreshes when it added an id, discovery is on and attached.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_set_chat_refresh(added: bool, discover: bool, attached: bool) -> bool {
    added && discover && attached
}

/// Seed board adopted when the entry has none and the seed names one.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_seed_board_adopt(entry_board_missing: bool, seed_board_present: bool) -> bool {
    entry_board_missing && seed_board_present
}

/// A create seed clears the linked flag.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_seed_linked_clear(seed_linked: bool, entry_linked: bool) -> bool {
    !seed_linked && entry_linked
}

/// Confirmed entries ignore seed fields.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_seed_confirmed_skip(confirmed: bool) -> bool { confirmed }

/// Seed field applied when present and different.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_seed_field_apply(present: bool, differs: bool) -> bool { present && differs }

/// Seeds notify on add or change, and refresh on add while attached.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_observe_notify(added: bool, changed: bool) -> bool { added || changed }
#[flutter_rust_bridge::frb(sync)]
pub fn ck_observe_refresh(added: bool, attached: bool) -> bool { added && attached }

/// Turn end blocked while detached or with no entries.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_turn_blocked(attached: bool, entries_empty: bool) -> bool {
    !attached || entries_empty
}

/// One entry is streamed when settled or subscribed on its board.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_turn_streamed_entry(settled: bool, board_present: bool, subscribed: bool) -> bool {
    settled || (board_present && subscribed)
}

/// Dismiss blocked when disposed, unsettled, or already dismissed.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_dismiss_blocked(disposed: bool, settled: bool, added: bool) -> bool {
    disposed || !settled || !added
}

/// Entry cap: index to drop, or -1 while within the cap. The first settled
/// entry goes, else the oldest.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_add_drop(length: i64, max: i64, first_settled: i64) -> i64 {
    if length <= max { -1 } else if first_settled < 0 { 0 } else { first_settled }
}

/// Refresh blocked while detached.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_refresh_blocked(attached: bool) -> bool { !attached }

/// Drain code: 1 share the running read, 2 nothing due, 0 run.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_drain_code(has_running: bool, attached: bool, due_full: bool, due_empty: bool) -> i64 {
    if has_running {
        1
    } else if !attached || !(due_full || !due_empty) {
        2
    } else {
        0
    }
}

/// Drain loop continues while attached with work due.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_drain_loop(attached: bool, due_full: bool, due_empty: bool) -> bool {
    attached && (due_full || !due_empty)
}

/// Frame read: 0 detached, 1 held in the window, 2 due now.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_frame_code(attached: bool, window_open: bool) -> i64 {
    if !attached { 0 } else if window_open { 1 } else { 2 }
}

/// Window fires only while attached with held boards.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_window_fire(attached: bool, held_empty: bool) -> bool {
    attached && !held_empty
}

/// WorkspaceFailure index to ChatKanbanBlock index (noDashboard 0,
/// unsupported 1, denied 2, insecure 3, unreachable 4, stale 5).
#[flutter_rust_bridge::frb(sync)]
pub fn ck_block_for(reason: i64) -> i64 {
    match reason {
        3 => 1,
        4 => 2,
        8 => 3,
        0 | 1 => 5,
        _ => 4,
    }
}

/// Unreachable boards retry while unfinished cards remain.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_blocked_retry(block: i64, any_unsettled: bool) -> bool {
    block == 4 && any_unsettled
}

/// Read blocked when stale, or with no sessions and no entries.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_read_blocked(stale: bool, sessions_empty: bool, entries_empty: bool) -> bool {
    stale || (sessions_empty && entries_empty)
}

/// Board-only read falls back to a full read without source or current board.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_read_boards_fallback(has_source: bool, has_current: bool) -> bool {
    !has_source || !has_current
}

/// A snapshot task is this chat's by provenance session.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_mine(session_present: bool, session_known: bool) -> bool {
    session_present && session_known
}

/// Absent tracked card still asked about directly.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn ck_absent_entry(
    seen: bool,
    concerned_present: bool,
    concerned_contains: bool,
    archived: bool,
    confirmed: bool,
    misses: i64,
    max_misses: i64,
    board_equal: bool,
    entry_board_missing: bool,
    board_is_current: bool,
) -> bool {
    !seen
        && (!concerned_present || concerned_contains)
        && !(archived && confirmed)
        && misses < max_misses
        && (board_equal || (entry_board_missing && board_is_current))
}

/// Absent outcome: 1 take the card, 2 forget it, 0 count a miss.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_absent_outcome(has_task: bool, board_equal: bool) -> i64 {
    if has_task { 1 } else if board_equal { 2 } else { 0 }
}

/// Gone set trimmed past the entry cap.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_gone_trim(length: i64, max: i64) -> bool { length > max }

/// Wanted board: unfinished entry with a board.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_wanted_entry(settled: bool, board_present: bool) -> bool {
    !settled && board_present
}

/// Dial skipped when subscribed, streamless, or already redialling.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_follow_skip(subscribed: bool, no_stream: bool, redialling: bool) -> bool {
    subscribed || no_stream || redialling
}

/// Dial outcome: 0 stale (cancel), 1 no stream offered, 2 subscribed,
/// 3 closed while dialling.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_dial_outcome(stale: bool, has_sub: bool, closed: bool) -> i64 {
    if stale {
        0
    } else if !has_sub {
        1
    } else if closed {
        3
    } else {
        2
    }
}

/// Unfollowed board needs the poll: unsubscribed and streamless/redialling.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_unfollowed(subscribed: bool, no_stream: bool, redialling: bool) -> bool {
    !subscribed && (no_stream || redialling)
}

/// Frame event relevant when created or tracked; tracked ids are read.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_frame_relevant(created: bool, tracked: bool) -> bool { created || tracked }

/// Stream close handled only live, same epoch, not already redialling.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_closed_blocked(disposed: bool, same_epoch: bool, redialling: bool) -> bool {
    disposed || !same_epoch || redialling
}

/// Redial wait seconds: 1, 2, 4 … capped by the shift.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_redial_wait(attempt: i64, max_shift: i64) -> i64 {
    1_i64 << attempt.min(max_shift).max(0)
}

/// Redial blocked when stale, detached, or without a source.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_redial_blocked(stale: bool, attached: bool, has_source: bool) -> bool {
    stale || !attached || !has_source
}

/// Redial pointless when unwanted or already subscribed.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_redial_unwanted(wanted: bool, subscribed: bool) -> bool {
    !wanted || subscribed
}

/// Dismissed scope exists once the primary id is known.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_scope_present(has_primary: bool) -> bool { has_primary }

/// Dismissed load dropped when disposed or the scope moved.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_load_blocked(disposed: bool, scope_same: bool) -> bool {
    disposed || !scope_same
}

/// Dismissed save keeps the newest entries: start index, or -1 for all.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_save_start(length: i64, max: i64) -> i64 {
    if length > max { length - max } else { -1 }
}

/// Dismissed chats evicted past the chat cap.
#[flutter_rust_bridge::frb(sync)]
pub fn ck_save_evict(length: i64, max: i64) -> bool { length > max }

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes() {
        assert_eq!(ck_tool_kind(true, false), 1);
        assert_eq!(ck_tool_kind(false, true), 2);
        assert_eq!(ck_tool_kind(false, false), 0);
        assert_eq!(ck_history_role(false, true, false), 1);
        assert_eq!(ck_history_role(false, false, true), 2);
        assert_eq!(ck_bound_code(true, true, true), 0);
        assert_eq!(ck_bound_code(false, true, true), 1);
        assert_eq!(ck_bound_code(false, true, false), 2);
        assert_eq!(ck_block_for(3), 1);
        assert_eq!(ck_block_for(0), 5);
        assert_eq!(ck_block_for(6), 4);
        assert_eq!(ck_drain_code(true, false, false, true), 1);
        assert_eq!(ck_drain_code(false, true, false, true), 2);
        assert_eq!(ck_drain_code(false, true, true, true), 0);
        assert_eq!(ck_frame_code(false, true), 0);
        assert_eq!(ck_frame_code(true, true), 1);
        assert_eq!(ck_frame_code(true, false), 2);
        assert_eq!(ck_dial_outcome(true, true, false), 0);
        assert_eq!(ck_dial_outcome(false, false, false), 1);
        assert_eq!(ck_dial_outcome(false, true, false), 2);
        assert_eq!(ck_dial_outcome(false, true, true), 3);
        assert_eq!(ck_redial_wait(0, 5), 1);
        assert_eq!(ck_redial_wait(3, 5), 8);
        assert_eq!(ck_redial_wait(9, 5), 32);
        assert_eq!(ck_add_drop(200, 200, -1), -1);
        assert_eq!(ck_add_drop(201, 200, -1), 0);
        assert_eq!(ck_add_drop(201, 200, 7), 7);
        assert_eq!(ck_save_start(250, 200), 50);
        assert_eq!(ck_save_start(10, 200), -1);
    }

    #[test]
    fn gates() {
        assert!(ck_answer_refused(false, false, true));
        assert!(!ck_answer_refused(false, false, false));
        assert!(ck_settled(false, true));
        assert!(!ck_refuses_open(4));
        assert!(ck_refuses_open(5));
        assert!(ck_absent_entry(false, false, false, false, false, 0, 3, true, false, false));
        assert!(!ck_absent_entry(false, false, false, true, true, 0, 3, true, false, false));
        assert!(!ck_absent_entry(false, true, false, false, false, 0, 3, true, false, false));
        assert!(ck_unfollowed(false, false, true));
        assert!(!ck_unfollowed(true, true, true));
        assert!(ck_dismiss_blocked(false, true, false));
        assert!(!ck_dismiss_blocked(false, true, true));
    }
}
