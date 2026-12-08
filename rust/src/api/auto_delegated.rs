//! Auto-messaging and delegated-task controller decisions. Dart keeps
//! channels, objects, timers, futures and originals as fallback. No secret
//! values cross into Rust; only presence booleans and kinds.

fn edge_non_ascii(s: &str) -> bool {
    s.chars().next().is_some_and(|c| !c.is_ascii())
        || s.chars().next_back().is_some_and(|c| !c.is_ascii())
}

/// Supported gate: parked automotive always wins; override -1 absent,
/// 0 false, 1 true; otherwise Android only.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_supported_code(parked: bool, supported_override: i32, is_android: bool) -> i32 {
    let supported = match supported_override {
        0 => false,
        1 => true,
        _ => is_android,
    };
    i32::from(!parked && supported)
}

/// 1 consume a claimed action, 0 drop it (missing token/id/session or the
/// synthetic new-session id).
#[flutter_rust_bridge::frb(sync)]
pub fn auto_claim_code(
    has_token: bool,
    has_id: bool,
    has_session: bool,
    session_is_new: bool,
) -> i32 {
    i32::from(has_token && has_id && has_session && !session_is_new)
}

/// Action kind: 1 open, 2 read, 3 reply, 0 anything else.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_kind_code(kind: String) -> i32 {
    match kind.as_str() {
        "open" => 1,
        "read" => 2,
        "reply" => 3,
        _ => 0,
    }
}

/// Current gate: same account always required; opening bypasses the
/// reply-only gates (active turn, replies preference).
#[flutter_rust_bridge::frb(sync)]
pub fn auto_current_code(
    same_account: bool,
    opening: bool,
    turn_active: bool,
    notification_enabled: bool,
) -> i32 {
    i32::from(same_account && (opening || (!turn_active && notification_enabled)))
}

/// Reply text: 1 usable, 0 drop (missing, blank, over 16000 UTF-16 units),
/// -1 decline edge non-ASCII so Dart Unicode trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_reply_text_code(has_text: bool, text: String, utf16_len: i32) -> i32 {
    if !has_text {
        return 0;
    }
    if edge_non_ascii(&text) {
        return -1;
    }
    let blank = text
        .chars()
        .all(|c| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'));
    i32::from(!blank && utf16_len <= 16000)
}

/// 1 the looked-up session may be acted on.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_session_gate_code(has_session: bool, id_matches: bool, is_local_draft: bool) -> i32 {
    i32::from(has_session && id_matches && !is_local_draft)
}

/// Resume gate: running -1 null, 0 false, 1 true; only an explicitly
/// not-running resume with no open requests may proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_resume_gate_code(running: i32, open_requests_empty: bool) -> i32 {
    i32::from(running == 0 && open_requests_empty)
}

/// Dispose bitmask: 1 clear the method handler, 2 clear owner proof.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_dispose_code(supported: bool, owns_platform: bool) -> i32 {
    i32::from(supported) + if supported && owns_platform { 2 } else { 0 }
}

/// 1 start may proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_start_code(closed: bool, started: bool) -> i32 {
    i32::from(!closed && !started)
}

/// Task update: 0 ignore, 1 merge only, 2 merge and queue a refresh
/// (newly complete or child session changed).
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_update_code(
    closed: bool,
    matches: bool,
    was_complete: bool,
    is_complete: bool,
    child_changed: bool,
) -> i32 {
    if closed || !matches {
        0
    } else if (!was_complete && is_complete) || child_changed {
        2
    } else {
        1
    }
}

/// Foreground change: 0 ignore, 1 apply only, 2 apply and queue refresh.
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_foreground_code(
    closed: bool,
    same: bool,
    foreground: bool,
    started: bool,
) -> i32 {
    if closed || same {
        0
    } else if foreground && started {
        2
    } else {
        1
    }
}

/// Queue refresh: 0 none, 1 mark queued behind the flight, 2 refresh now.
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_queue_code(foreground: bool, closed: bool, has_flight: bool) -> i32 {
    if !foreground || closed {
        0
    } else if has_flight {
        1
    } else {
        2
    }
}

/// Read gate, in Dart order: 0 return, 1 join the flight, 2 missing
/// child reference, 3 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_read_gate_code(
    closed: bool,
    foreground: bool,
    has_flight: bool,
    older: bool,
    has_older: bool,
    has_child: bool,
) -> i32 {
    if closed || !foreground {
        0
    } else if has_flight {
        1
    } else if older && !has_older {
        0
    } else if !has_child {
        2
    } else {
        3
    }
}

/// 1 retain durable rows across a segment reset.
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_retain_code(canonical_is_null: bool, lineage_contains: bool) -> i32 {
    i32::from(canonical_is_null || lineage_contains)
}

/// 1 accept as an older page, 0 as the recent page.
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_accept_code(older: bool, offset_is_zero: bool) -> i32 {
    i32::from(older && !offset_is_zero)
}

/// 1 schedule the 2s retry/refresh timer.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn delegated_schedule_code(
    started: bool,
    foreground: bool,
    closed: bool,
    has_unavailable: bool,
    limitation_partial: bool,
    is_complete: bool,
    has_error: bool,
    final_retries: i32,
) -> i32 {
    if !started || !foreground || closed || has_unavailable || limitation_partial {
        return 0;
    }
    i32::from(!is_complete || (has_error && final_retries <= 3))
}

/// Recent-page coverage bitmask: 1 replace covered ids (disjoint page),
/// 2 mark has-older (full 50-row page).
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_recent_code(page_len: i32, ids_empty: bool, intersection_empty: bool) -> i32 {
    let replace = !ids_empty && intersection_empty;
    i32::from(replace) + if page_len == 50 { 2 } else { 0 }
}

/// 1 an older page leaves has-older set (full 50-row page).
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_older_code(page_len: i32) -> i32 {
    i32::from(page_len == 50)
}

/// 1 dispose may proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn delegated_dispose_code(closed: bool) -> i32 {
    i32::from(!closed)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn auto_decisions() {
        assert_eq!(auto_supported_code(true, 1, true), 0);
        assert_eq!(auto_supported_code(false, -1, true), 1);
        assert_eq!(auto_supported_code(false, -1, false), 0);
        assert_eq!(auto_supported_code(false, 0, true), 0);
        assert_eq!(auto_claim_code(true, true, true, false), 1);
        assert_eq!(auto_claim_code(true, true, true, true), 0);
        assert_eq!(auto_kind_code("open".into()), 1);
        assert_eq!(auto_kind_code("read".into()), 2);
        assert_eq!(auto_kind_code("reply".into()), 3);
        assert_eq!(auto_kind_code("".into()), 0);
        assert_eq!(auto_current_code(true, true, true, false), 1);
        assert_eq!(auto_current_code(true, false, true, true), 0);
        assert_eq!(auto_current_code(true, false, false, true), 1);
        assert_eq!(auto_current_code(false, true, false, true), 0);
        assert_eq!(auto_reply_text_code(false, "".into(), 0), 0);
        assert_eq!(auto_reply_text_code(true, "  ".into(), 2), 0);
        assert_eq!(auto_reply_text_code(true, " hi ".into(), 4), 1);
        assert_eq!(auto_reply_text_code(true, "hi".into(), 16001), 0);
        assert_eq!(auto_reply_text_code(true, "\u{00a0}hi".into(), 3), -1);
        assert_eq!(auto_session_gate_code(true, true, false), 1);
        assert_eq!(auto_session_gate_code(true, true, true), 0);
        assert_eq!(auto_resume_gate_code(0, true), 1);
        assert_eq!(auto_resume_gate_code(-1, true), 0);
        assert_eq!(auto_resume_gate_code(1, true), 0);
        assert_eq!(auto_dispose_code(true, true), 3);
        assert_eq!(auto_dispose_code(true, false), 1);
        assert_eq!(auto_dispose_code(false, true), 0);
    }

    #[test]
    fn delegated_decisions() {
        assert_eq!(delegated_start_code(false, false), 1);
        assert_eq!(delegated_start_code(false, true), 0);
        assert_eq!(delegated_update_code(false, true, false, true, false), 2);
        assert_eq!(delegated_update_code(false, true, true, true, false), 1);
        assert_eq!(delegated_update_code(false, false, false, true, true), 0);
        assert_eq!(delegated_foreground_code(false, false, true, true), 2);
        assert_eq!(delegated_foreground_code(false, false, false, true), 1);
        assert_eq!(delegated_foreground_code(false, true, true, true), 0);
        assert_eq!(delegated_queue_code(true, false, true), 1);
        assert_eq!(delegated_queue_code(true, false, false), 2);
        assert_eq!(delegated_queue_code(false, false, false), 0);
        assert_eq!(
            delegated_read_gate_code(false, true, false, false, false, true),
            3
        );
        assert_eq!(
            delegated_read_gate_code(false, true, true, true, false, false),
            1
        );
        assert_eq!(
            delegated_read_gate_code(false, true, false, true, false, true),
            0
        );
        assert_eq!(
            delegated_read_gate_code(false, true, false, false, false, false),
            2
        );
        assert_eq!(delegated_retain_code(true, false), 1);
        assert_eq!(delegated_retain_code(false, false), 0);
        assert_eq!(delegated_accept_code(true, false), 1);
        assert_eq!(delegated_accept_code(true, true), 0);
        assert_eq!(
            delegated_schedule_code(true, true, false, false, false, false, false, 0),
            1
        );
        assert_eq!(
            delegated_schedule_code(true, true, false, false, false, true, true, 3),
            1
        );
        assert_eq!(
            delegated_schedule_code(true, true, false, false, false, true, true, 4),
            0
        );
        assert_eq!(
            delegated_schedule_code(true, true, false, true, false, false, false, 0),
            0
        );
        assert_eq!(delegated_recent_code(50, false, true), 3);
        assert_eq!(delegated_recent_code(3, false, false), 0);
        assert_eq!(delegated_recent_code(3, true, true), 0);
        assert_eq!(delegated_older_code(50), 1);
        assert_eq!(delegated_older_code(49), 0);
        assert_eq!(delegated_dispose_code(false), 1);
    }
}
