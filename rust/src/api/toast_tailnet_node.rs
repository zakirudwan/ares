//! Windows toast sink and embedded tailnet node lifecycle decisions. Dart
//! keeps channels, objects, preferences, native backends and originals as
//! fallback. No ticket, auth key or secret value crosses into Rust.

fn edge_non_ascii(s: &str) -> bool {
    s.chars().next().is_some_and(|c| !c.is_ascii())
        || s.chars().next_back().is_some_and(|c| !c.is_ascii())
}

fn blank_ascii(s: &str) -> bool {
    s.chars()
        .all(|c| matches!(c, ' ' | '\t' | '\n' | '\u{b}' | '\u{c}' | '\r'))
}

/// 1 a toast target may be captured.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_capture_code(
    is_windows: bool,
    has_origin: bool,
    id_matches: bool,
    has_session: bool,
    session_len: i32,
    session_is_new: bool,
    mutation_pending: bool,
) -> i32 {
    i32::from(
        is_windows
            && has_origin
            && id_matches
            && has_session
            && session_len > 0
            && session_len <= 512
            && !session_is_new
            && !mutation_pending,
    )
}

/// Resolve plan: 0 null, 1 saved candidate, 2 profile-projected candidate.
/// Dart still constructs the candidate and checks origin matching.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_resolve_plan(
    has_saved: bool,
    id_matches: bool,
    has_profile: bool,
    profile_differs: bool,
    supports_switching: bool,
) -> i32 {
    if !has_saved || !id_matches {
        return 0;
    }
    if has_profile && profile_differs {
        return if supports_switching { 2 } else { 0 };
    }
    1
}

/// 1 exact binding (Dart checks origin matching itself).
#[flutter_rust_bridge::frb(sync)]
pub fn toast_exact_code(has_connection: bool, id_matches: bool, origin_matches: bool) -> i32 {
    i32::from(has_connection && id_matches && origin_matches)
}

/// 1 a decoded toast target row is usable.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_decode_code(id_len: i32, session_len: i32, session_is_new: bool) -> i32 {
    i32::from(id_len > 0 && session_len > 0 && session_len <= 512 && !session_is_new)
}

/// 1 a ledger row survives pruning.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_ledger_keep_code(
    row_is_map: bool,
    expires_is_int: bool,
    expires_ms: f64,
    now_ms: f64,
) -> i32 {
    i32::from(row_is_map && expires_is_int && expires_ms > now_ms)
}

/// 1 showing is allowed; a test toast bypasses the preference gates.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_show_gate_code(
    is_test: bool,
    enabled: bool,
    has_kind: bool,
    kind_enabled: bool,
) -> i32 {
    i32::from(is_test || (enabled && (!has_kind || kind_enabled)))
}

/// 1 superseded. still_needed: -1 no callback, 0 false, 1 true.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_superseded_code(still_needed: i32, has_target: bool, issuer_current: bool) -> i32 {
    i32::from(still_needed == 0 || (has_target && !issuer_current))
}

/// How many oldest entries to evict before inserting one more.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_evict_count(entry_count: i32, max_entries: i32) -> i32 {
    if max_entries <= 0 {
        return entry_count.max(0);
    }
    (entry_count - max_entries + 1).max(0)
}

/// 1 the toast is quiet.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_quiet_code(only_alert_once: bool, silent: bool, low_importance: bool) -> i32 {
    i32::from(only_alert_once || silent || low_importance)
}

/// Sound: 0 silent, 1 completion sound, 2 system.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_sound_code(
    silent: bool,
    only_alert_once: bool,
    kind_is_turn_done: bool,
    is_test: bool,
) -> i32 {
    if silent || only_alert_once {
        0
    } else if kind_is_turn_done || is_test {
        1
    } else {
        2
    }
}

/// Delivery: 1 blocked, 2 unknown setting, 0 anything else.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_delivery_code(delivery: String) -> i32 {
    match delivery.as_str() {
        "blocked" => 1,
        "unknown" => 2,
        _ => 0,
    }
}

/// 1 ticket shape is exactly 32 lowercase hex chars. The ticket value
/// itself is only shape-checked here, never stored or logged by Rust.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_ticket_code(ticket: String) -> i32 {
    i32::from(
        ticket.len() == 32
            && ticket
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)),
    )
}

/// 1 activation may proceed; test rows bypass preference gates.
#[flutter_rust_bridge::frb(sync)]
pub fn toast_activation_gate_code(
    is_test: bool,
    enabled: bool,
    has_kind: bool,
    kind_known_enabled: bool,
) -> i32 {
    i32::from(is_test || (enabled && (!has_kind || kind_known_enabled)))
}

/// State directory: 1 usable, 0 blank, -1 decline edge non-ASCII so Dart
/// Unicode trim stays exact.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_state_dir_code(directory: String) -> i32 {
    if edge_non_ascii(&directory) {
        return -1;
    }
    i32::from(!blank_ascii(&directory))
}

/// 1 this service owns the connection (active or starting).
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_owns_code(active_matches: bool, starting_matches: bool) -> i32 {
    i32::from(active_matches || starting_matches)
}

/// 1 running for exactly this connection endpoint with a dialer.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_running_code(
    id_matches: bool,
    host_matches: bool,
    port_matches: bool,
    has_dialer: bool,
) -> i32 {
    i32::from(id_matches && host_matches && port_matches && has_dialer)
}

/// 1 stored settings are unchanged (Dart compares the fields itself).
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_same_settings_code(
    enabled_same: bool,
    control_same: bool,
    hostname_same: bool,
    ephemeral_same: bool,
) -> i32 {
    i32::from(enabled_same && control_same && hostname_same && ephemeral_same)
}

/// Start gate: 0 throw transitioning, 1 throw owned by another,
/// 2 return current status, 3 proceed. Dart order preserved.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_start_gate_code(
    transitioning: bool,
    has_owner: bool,
    owner_matches: bool,
    has_dialer: bool,
) -> i32 {
    if transitioning {
        0
    } else if has_owner && !owner_matches {
        1
    } else if has_owner && owner_matches && has_dialer {
        2
    } else {
        3
    }
}

/// 1 a finished native start is stale and must be closed.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_stale_code(generation_matches: bool, enabled: bool, same_settings: bool) -> i32 {
    i32::from(!generation_matches || !enabled || !same_settings)
}

/// Stale handling: 0 not stale, 1 close and mark disabled,
/// 2 close only (a newer generation owns status).
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_stale_close_code(stale: bool, generation_matches: bool) -> i32 {
    if !stale {
        0
    } else if generation_matches {
        1
    } else {
        2
    }
}

/// Close plan: 1 invalidate now without awaiting native start,
/// 0 await backend close.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_close_code(transitioning: bool) -> i32 {
    i32::from(transitioning)
}

/// 1 forget may proceed (not mid-transition).
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_forget_gate_code(transitioning: bool) -> i32 {
    i32::from(!transitioning)
}

/// 1 a suspended connection exists to resume.
#[flutter_rust_bridge::frb(sync)]
pub fn tailnet_resume_code(has_suspended: bool) -> i32 {
    i32::from(has_suspended)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn toast_decisions() {
        assert_eq!(toast_capture_code(true, true, true, true, 512, false, false), 1);
        assert_eq!(toast_capture_code(true, true, true, true, 513, false, false), 0);
        assert_eq!(toast_capture_code(false, true, true, true, 1, false, false), 0);
        assert_eq!(toast_resolve_plan(true, true, true, true, false), 0);
        assert_eq!(toast_resolve_plan(true, true, true, true, true), 2);
        assert_eq!(toast_resolve_plan(true, true, false, true, false), 1);
        assert_eq!(toast_decode_code(1, 512, false), 1);
        assert_eq!(toast_decode_code(0, 1, false), 0);
        assert_eq!(toast_ledger_keep_code(true, true, 10.0, 9.0), 1);
        assert_eq!(toast_ledger_keep_code(true, true, 9.0, 9.0), 0);
        assert_eq!(toast_show_gate_code(true, false, true, false), 1);
        assert_eq!(toast_show_gate_code(false, true, true, false), 0);
        assert_eq!(toast_superseded_code(-1, true, false), 1);
        assert_eq!(toast_superseded_code(1, true, true), 0);
        assert_eq!(toast_evict_count(256, 256), 1);
        assert_eq!(toast_evict_count(255, 256), 0);
        assert_eq!(toast_sound_code(false, false, true, false), 1);
        assert_eq!(toast_sound_code(true, false, true, true), 0);
        assert_eq!(toast_sound_code(false, false, false, false), 2);
        assert_eq!(toast_delivery_code("blocked".into()), 1);
        assert_eq!(toast_delivery_code("unknown".into()), 2);
        assert_eq!(toast_ticket_code("a".repeat(32)), 1);
        assert_eq!(toast_ticket_code("A".repeat(32)), 0);
        assert_eq!(toast_activation_gate_code(false, true, true, false), 0);
        assert_eq!(toast_activation_gate_code(true, false, true, false), 1);
    }

    #[test]
    fn tailnet_decisions() {
        assert_eq!(tailnet_state_dir_code(" /data ".into()), 1);
        assert_eq!(tailnet_state_dir_code(" \u{b}".into()), 0);
        assert_eq!(tailnet_state_dir_code("\u{2003}".into()), -1);
        assert_eq!(tailnet_owns_code(false, true), 1);
        assert_eq!(tailnet_running_code(true, true, true, false), 0);
        assert_eq!(tailnet_start_gate_code(true, true, false, true), 0);
        assert_eq!(tailnet_start_gate_code(false, true, false, true), 1);
        assert_eq!(tailnet_start_gate_code(false, true, true, true), 2);
        assert_eq!(tailnet_start_gate_code(false, false, false, false), 3);
        assert_eq!(tailnet_stale_code(true, true, true), 0);
        assert_eq!(tailnet_stale_code(true, false, true), 1);
        assert_eq!(tailnet_stale_close_code(true, false), 2);
        assert_eq!(tailnet_close_code(true), 1);
        assert_eq!(tailnet_forget_gate_code(true), 0);
        assert_eq!(tailnet_resume_code(false), 0);
    }
}
