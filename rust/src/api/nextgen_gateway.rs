//! Pure connection-loop decisions from `nextgen_gateway.dart`. Only flags,
//! codes and counts cross the bridge; tokens, tickets, ids, urls, headers,
//! params and error text stay in Dart, which keeps every side effect.

/// Backoff seconds for an attempt (table 1,2,4,8,16,30, index clamped).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_backoff_seconds(attempt: i64) -> i64 {
    const TABLE: [i64; 6] = [1, 2, 4, 8, 16, 30];
    TABLE[(attempt - 1).clamp(0, 5) as usize]
}
/// Mint status: 0 expired, 1 rate-limited, 2 parse body, 3 other retry.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_mint_status_code(status: i64) -> i64 {
    match status {
        401 => 0,
        429 => 1,
        200 => 2,
        _ => 3,
    }
}
/// Ticket accepted only as a non-empty string (checked in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_ticket_accept(is_string: bool, non_empty: bool) -> bool {
    is_string && non_empty
}
/// Subprotocol ticket when no deployment token or local device.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_use_subprotocol(has_token: bool, is_local: bool) -> bool {
    !has_token || is_local
}
/// Mint exception is terminal only on 401.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_mint_exception_terminal(status: i64) -> bool {
    status == 401
}
/// Error plan: action*10+rejection-delta. Action 0 backoff, 1 fail-404,
/// 2 fail-refused, 3 session-expired. Order: 404, then 403/4403 increment
/// (fail when >2, 4401 not evaluated), then 4401 increment (expired >2).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_error_plan(status: i64, has_4403: bool, has_4401: bool, rejections: i64) -> i64 {
    if status == 404 {
        return 10;
    }
    let mut delta = 0;
    if status == 403 || has_4403 {
        delta += 1;
        if rejections + delta > 2 {
            return 20 + delta;
        }
    }
    if has_4401 {
        delta += 1;
        if rejections + delta > 2 {
            return 30 + delta;
        }
    }
    delta
}
/// Attempt resets only when a connection held strictly over 30 seconds.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_held_reset(has_connected: bool, held_ms: i64) -> bool {
    has_connected && held_ms > 30_000
}
/// Start: 0 no-op, 1 pause for sleep, 2 start loop.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_start_action(running: bool, disposed: bool, recovery: bool, sleeping: bool) -> i64 {
    if running || disposed || recovery {
        0
    } else if sleeping {
        1
    } else {
        2
    }
}
/// Request retry: 0 local-recovery hook, 1 plain retry.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_request_retry_action(disposed: bool, is_local: bool, has_hook: bool) -> i64 {
    if !disposed && is_local && has_hook { 0 } else { 1 }
}
/// Begin local recovery only when alive and local.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_begin_recovery(disposed: bool, is_local: bool) -> bool {
    !disposed && is_local
}
/// End recovery: 0 no-op, 1 fail, 2 restart.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_end_recovery_action(active: bool, disposed: bool, has_failure: bool) -> i64 {
    if !active || disposed {
        0
    } else if has_failure {
        1
    } else {
        2
    }
}
/// Retry: 0 restart loop, 1 wake backoff.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_retry_action(running: bool) -> i64 {
    if running { 1 } else { 0 }
}
/// Loop continues while running and not disposed.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_loop_continue(running: bool, disposed: bool) -> bool {
    running && !disposed
}
/// Notified ids: 0 duplicate, 1 accept, 2 accept and evict over cap 256.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_notified_code(already: bool, count_after: i64) -> i64 {
    if already {
        0
    } else if count_after > 256 {
        2
    } else {
        1
    }
}
/// Evictions needed to bring dropped map to cap 64.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_dropped_evict(count: i64) -> i64 {
    (count - 64).max(0)
}
/// Resolve mask: bit0 emit withdrawn, bit1 notify+activity.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_resolve_mask(open: bool, dropped: bool, disposed: bool) -> i64 {
    if !open && !dropped {
        0
    } else if open && !disposed {
        3
    } else {
        1
    }
}
/// Belongs when runtime or stored id is in the set (membership in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_belongs(has_sid: bool, runtime_in: bool, stored_in: bool) -> bool {
    has_sid && (runtime_in || stored_in)
}
/// Canonical clarify surface guard.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_clarify_surface(disposed: bool, id_empty: bool, open: bool, dropped: bool, events_closed: bool) -> bool {
    !disposed && !id_empty && !open && !dropped && !events_closed
}
/// Activity probe schedule guard (session authority skips).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_probe_schedule(has_session: bool, disposed: bool, authority: bool, probing: bool, relevant: bool) -> bool {
    has_session && !disposed && !authority && !probing && relevant
}
/// Answerable method code range check (method mapped in Dart, -1 unknown).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_answerable(method_code: i64) -> bool {
    (0..=8).contains(&method_code)
}
/// Socket event route: 0 cancel, 1 clarify (emit+return), 2 probe+emit.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_socket_event_route(type_code: i64) -> i64 {
    match type_code {
        0 => 0,
        1 => 1,
        _ => 2,
    }
}
/// Id precedence index: first non-null field, -1 none (empty still wins).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_id_precedence(first: bool, second: bool, third: bool) -> i64 {
    if first {
        0
    } else if second {
        1
    } else if third {
        2
    } else {
        -1
    }
}
/// Short message truncate flag (length in Dart units).
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_short_truncate(length: i64) -> bool {
    length > 160
}
/// Phase terminal for connection waiters: sessionExpired=4, failed=5.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_phase_terminal(phase_code: i64) -> bool {
    phase_code == 4 || phase_code == 5
}
/// Reconcile only when open payload is a list; deliver when non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn ngw_reconcile_code(is_list: bool, non_empty: bool) -> i64 {
    if !is_list {
        0
    } else if non_empty {
        2
    } else {
        1
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn backoff_and_mint() {
        assert_eq!(ngw_backoff_seconds(0), 1);
        assert_eq!(ngw_backoff_seconds(1), 1);
        assert_eq!(ngw_backoff_seconds(6), 30);
        assert_eq!(ngw_backoff_seconds(99), 30);
        assert_eq!(ngw_mint_status_code(401), 0);
        assert_eq!(ngw_mint_status_code(429), 1);
        assert_eq!(ngw_mint_status_code(200), 2);
        assert_eq!(ngw_mint_status_code(500), 3);
        assert!(ngw_use_subprotocol(false, false));
        assert!(ngw_use_subprotocol(true, true));
        assert!(!ngw_use_subprotocol(true, false));
    }
    #[test]
    fn error_plan_order() {
        assert_eq!(ngw_error_plan(404, true, true, 9), 10);
        assert_eq!(ngw_error_plan(403, false, false, 2), 21);
        assert_eq!(ngw_error_plan(-1, true, true, 1), 32);
        assert_eq!(ngw_error_plan(-1, false, true, 2), 31);
        assert_eq!(ngw_error_plan(-1, true, false, 0), 1);
        assert_eq!(ngw_error_plan(-1, false, false, 0), 0);
        assert!(!ngw_held_reset(true, 30_000));
        assert!(ngw_held_reset(true, 30_001));
    }
    #[test]
    fn lifecycle_and_bookkeeping() {
        assert_eq!(ngw_start_action(false, false, false, true), 1);
        assert_eq!(ngw_start_action(true, false, false, true), 0);
        assert_eq!(ngw_end_recovery_action(true, false, true), 1);
        assert_eq!(ngw_notified_code(false, 257), 2);
        assert_eq!(ngw_dropped_evict(70), 6);
        assert_eq!(ngw_resolve_mask(true, false, true), 1);
        assert_eq!(ngw_resolve_mask(false, true, false), 1);
        assert_eq!(ngw_id_precedence(false, true, true), 1);
        assert!(!ngw_answerable(-1));
        assert!(ngw_answerable(8));
    }
}
