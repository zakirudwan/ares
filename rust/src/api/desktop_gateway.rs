//! Desktop gateway client decisions. Dart keeps sockets, maps, objects,
//! timers, streams, secrets (token/ticket/password), all text/ids/URLs
//! and originals as fallback. Only flags/codes/numbers cross; Dart
//! computes text predicates (lowercase/contains/set membership) itself.

fn b(v: bool) -> i32 {
    i32::from(v)
}

/// Sleep listener: 0 ignore (closed or unchanged), 1 pause, 2 resume.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_sleep_code(closed: bool, paused: bool, was_paused: bool) -> i32 {
    if closed || paused == was_paused {
        0
    } else if paused {
        1
    } else {
        2
    }
}

/// Reconnect-after-pause remembered: 1 when a live socket, dial or timer.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_reconnect_after_pause_code(
    connected: bool,
    dial_in_flight: bool,
    timer_pending: bool,
) -> i32 {
    b(connected || dial_in_flight || timer_pending)
}

/// Wake reconnect: 1 reconnect now, 0 keep waiting.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_wake_reconnect_code(after_pause: bool, allowed: bool) -> i32 {
    b(after_pause && allowed)
}

/// Owns socket: 1 open, identical and connected.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_owns_socket_code(closed: bool, identical: bool, connected: bool) -> i32 {
    b(!closed && identical && connected)
}

/// Distinct override host: 1 override wins over dashboard host.
/// Dart passes hosts_equal_lower (toLowerCase equality); an empty
/// override host never wins. -1 decline: no override yet a non-empty
/// host is a combination the Dart caller cannot produce.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_distinct_override_code(
    has_override: bool,
    override_empty: bool,
    hosts_equal_lower: bool,
) -> i32 {
    if !has_override && !override_empty {
        return -1;
    }
    b(has_override && !override_empty && !hosts_equal_lower)
}

/// Normalized URL validity: 1 throw ArgumentError. scheme_code:
/// 0 other/empty, 1 http, 2 https (Dart switch); -1 decline for a
/// scheme_code outside 0..=2 or no-URI with a host/scheme present.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_url_invalid_code(has_uri: bool, host_empty: bool, scheme_code: i32) -> i32 {
    if !(0..=2).contains(&scheme_code) || (!has_uri && (!host_empty || scheme_code != 0)) {
        return -1;
    }
    b(!has_uri || host_empty || scheme_code == 0)
}

/// Effective port: explicit port, else 443 https / 80 http.
/// -1 decline: a port value without has_port (Dart passes 0 then).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_effective_port(has_port: bool, port: i32, is_https: bool) -> i32 {
    if !has_port && port != 0 {
        return -1;
    }
    if has_port {
        port
    } else if is_https {
        443
    } else {
        80
    }
}

/// Endpoint digest gate: 1 compute, 0 null (no override and no auth).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_endpoint_digest_gate(has_override: bool, has_auth: bool) -> i32 {
    b(has_override || has_auth)
}

/// Connect route: 0 reuse mapped session, 1 resume/create on live socket,
/// 2 ensure socket first.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_connect_route_code(
    live_socket: bool,
    has_mapped_session: bool,
) -> i32 {
    if live_socket && has_mapped_session {
        0
    } else if live_socket {
        1
    } else {
        2
    }
}

/// Working directory remember: 1 store trimmed value.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_working_dir_code(has_value: bool, trimmed_empty: bool) -> i32 {
    b(has_value && !trimmed_empty)
}

/// Ensure socket route: 0 paused error, 1 existing, 2 in-flight, 3 open.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_ensure_socket_code(
    paused: bool,
    existing_connected: bool,
    in_flight: bool,
) -> i32 {
    if paused {
        0
    } else if existing_connected {
        1
    } else if in_flight {
        2
    } else {
        3
    }
}

/// Open socket announcement: 0 connecting, 1 reconnecting.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_open_state_code(has_existing: bool) -> i32 {
    b(has_existing)
}

/// Ticket route: 0 deployment token present (skip ticket), 1 mint ticket.
/// Only the presence flag crosses, never the token/ticket.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_ticket_route_code(has_deployment_token: bool) -> i32 {
    b(!has_deployment_token)
}

/// Socket client auth route: 0 token, 1 ticket subprotocol.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_socket_auth_code(has_deployment_token: bool) -> i32 {
    b(!has_deployment_token)
}

/// Connection callback: 0 ignore closed, 1 connected, 2 dropped owned,
/// 3 dropped foreign (ignore).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_connection_callback_code(
    closed: bool,
    connected: bool,
    identical: bool,
) -> i32 {
    if closed {
        0
    } else if connected {
        1
    } else if identical {
        2
    } else {
        3
    }
}

/// Rebind on connect: 1 rebind stored sessions.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_rebind_on_connect_code(closed: bool, has_stored: bool) -> i32 {
    b(!closed && has_stored)
}

/// Schedule reconnect gate: 1 schedule, 0 skip.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_schedule_reconnect_code(
    closed: bool,
    paused: bool,
    allowed: bool,
    timer_pending: bool,
) -> i32 {
    b(!closed && !paused && allowed && !timer_pending)
}

/// Reconnect delay seconds for attempt count (after increment):
/// exponent clamp 1..5, delay (1 << (exp-1)) clamp 2..30.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_reconnect_delay_seconds(attempts: i32) -> i32 {
    let exponent = attempts.clamp(1, 5);
    (1i32 << (exponent - 1)).clamp(2, 30)
}

/// Rebind loop stop: 1 stop (closed, disconnected or superseded).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_rebind_stop_code(
    closed: bool,
    connected: bool,
    superseded: bool,
) -> i32 {
    b(closed || !connected || superseded)
}

/// Resume-or-create error route: 0 rethrow, 1 create new session.
/// Dart passes message_contains_not_found (lowercase contains).
/// resume_only beats everything, including code 4007.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_resume_error_code(
    resume_only: bool,
    error_code: i32,
    reason_not_found: bool,
    message_contains_not_found: bool,
) -> i32 {
    if resume_only {
        return 0;
    }
    b(error_code == 4007 || reason_not_found || message_contains_not_found)
}

/// Stale runtime session: 1 stale. A present reason decides alone
/// (beats code 4001); Dart passes the two lowercase-contains flags.
/// -1 decline: reason_not_found without a reason cannot occur.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_stale_runtime_code(
    has_reason: bool,
    reason_not_found: bool,
    error_code: i32,
    message_contains_session_not_found: bool,
    message_contains_not_in_memory: bool,
) -> i32 {
    if !has_reason && reason_not_found {
        return -1;
    }
    if has_reason {
        return b(reason_not_found);
    }
    b(error_code == 4001
        || message_contains_session_not_found
        || message_contains_not_in_memory)
}

/// Binding changed: 1 runtime or stored id differs.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_binding_changed_code(runtime_same: bool, stored_same: bool) -> i32 {
    b(!runtime_same || !stored_same)
}

/// Created delivery: 1 deliver once.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_created_deliver_code(created: bool, delivered: bool) -> i32 {
    b(created && !delivered)
}

/// Binding rollback gate: 1 restore previous ids.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_binding_rollback_code(
    owns: bool,
    runtime_current: bool,
    stored_current: bool,
) -> i32 {
    b(owns && runtime_current && stored_current)
}

/// Resume terminal failure: 1 deliver turn.error. Dart trims and
/// lowercases the status and passes status_terminal (membership in
/// error/failed/interrupted/cancelled/canceled). A non-empty error
/// wins; not resumed or already delivered never delivers.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_resume_terminal_code(
    has_resumed: bool,
    error_non_empty: bool,
    status_terminal: bool,
    delivered: bool,
) -> i32 {
    b(has_resumed && !delivered && (error_non_empty || status_terminal))
}

/// Session-scoped retry gate: 1 retry once after rebind.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_retry_gate_code(
    stale: bool,
    may_retry_false: bool,
    has_client: bool,
    owns: bool,
    remembered_stale: bool,
) -> i32 {
    b(stale && !may_retry_false && has_client && owns && remembered_stale)
}

/// Bind stored session: 1 throw (replace durable binding).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_bind_stored_throw_code(has_previous: bool, same: bool) -> i32 {
    b(has_previous && !same)
}

/// Resume submitted route: 0 join in-flight, 1 start.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_resume_submitted_code(in_flight: bool) -> i32 {
    b(!in_flight)
}

/// Resume replaced gate: 1 throw replaced socket.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_resume_replaced_code(
    closed: bool,
    identical: bool,
    connected: bool,
) -> i32 {
    b(closed || !identical || !connected)
}

/// Set reconnect allowed route: 0 ignore closed, 1 disallow+cancel,
/// 2 allow (maybe reconnect), 3 allow plain.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_set_reconnect_code(
    closed: bool,
    allowed: bool,
    after_pause: bool,
    paused: bool,
) -> i32 {
    if closed {
        0
    } else if !allowed {
        1
    } else if after_pause && !paused {
        2
    } else {
        3
    }
}

/// RPC result route: 0 error, 1 string map, 2 map copy, 3 empty.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_rpc_result_code(
    has_error: bool,
    result_is_string_map: bool,
    result_is_map: bool,
) -> i32 {
    if has_error {
        0
    } else if result_is_string_map {
        1
    } else if result_is_map {
        2
    } else {
        3
    }
}

/// Presence gate: 1 bound live session present.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_presence_code(has_socket: bool, owns: bool, has_id: bool) -> i32 {
    b(has_socket && owns && has_id)
}

/// Listener setter gate: 1 apply (not closed).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_listener_gate_code(closed: bool) -> i32 {
    b(!closed)
}

/// Mobile session lookup route: 0 scan map, 1 single-entry fallback,
/// 2 null.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_mobile_lookup_code(has_gateway_id: bool, map_len: i32) -> i32 {
    if has_gateway_id {
        0
    } else if map_len == 1 {
        1
    } else {
        2
    }
}

/// Handle server request gate: 1 proceed.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_handle_request_gate(
    closed: bool,
    connected: bool,
    supported: bool,
    has_mobile: bool,
    has_listener: bool,
    accepts: bool,
) -> i32 {
    b(!closed && connected && supported && has_mobile && has_listener && accepts)
}

/// Existing request replay: 0 none, 1 same replay (keep), 2 replace.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_existing_request_code(
    has_existing: bool,
    same_method: bool,
    same_params: bool,
) -> i32 {
    if !has_existing {
        0
    } else if same_method && same_params {
        1
    } else {
        2
    }
}

/// Clarify question keep: 1 keep question.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_clarify_keep_code(qid_empty: bool, locked: bool) -> i32 {
    b(!qid_empty && !locked)
}

/// Approval conflict: 1 reject concurrent approval.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_approval_conflict_code(has_previous: bool, same: bool) -> i32 {
    b(has_previous && !same)
}

/// Forget-from-client notify: 1 send request.cancel.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_forget_notify_code(has_request: bool, has_mobile: bool) -> i32 {
    b(has_request && has_mobile)
}

/// Replay entry gate: 1 replay to listener.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_replay_entry_code(same_session: bool, has_event: bool) -> i32 {
    b(same_session && has_event)
}

/// Reject-for-session entry: 1 reject (not setup_beat).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_reject_entry_code(same_session: bool, is_setup_beat: bool) -> i32 {
    b(same_session && !is_setup_beat)
}

/// Revalidate gate: 1 probe gateway.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_revalidate_gate(
    closed: bool,
    has_client: bool,
    connected: bool,
    session_authority: bool,
) -> i32 {
    b(!closed && has_client && connected && !session_authority)
}

/// Revalidate keep: 1 keep request (still listed or unknown).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_revalidate_keep_code(has_request: bool, listed: bool) -> i32 {
    b(!has_request || listed)
}

/// Owns server request: 1 method matches.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_owns_request_code(method_matches: bool) -> i32 {
    b(method_matches)
}

/// Respond connection gate: 1 send.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_respond_connection_gate(
    closed: bool,
    has_runtime: bool,
    op_empty: bool,
) -> i32 {
    b(!closed && has_runtime && !op_empty)
}

/// Respond setup beat gate: 1 answer.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_setup_beat_gate(
    closed: bool,
    method_matches: bool,
    same_session: bool,
    has_client: bool,
    connected: bool,
) -> i32 {
    b(!closed && method_matches && same_session && has_client && connected)
}

/// Holds setup beat: 1 still open for session.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_holds_setup_beat_code(
    closed: bool,
    method_matches: bool,
    same_session: bool,
) -> i32 {
    b(!closed && method_matches && same_session)
}

/// Owns approval: 1 active approval matches.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_owns_approval_code(
    has_active: bool,
    request_matches: bool,
    method_matches: bool,
) -> i32 {
    b(has_active && request_matches && method_matches)
}

/// Live bound gate (steer/run/interrupt/fetch): 1 bound and connected.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_live_bound_code(
    has_gateway_id: bool,
    has_client: bool,
    connected: bool,
) -> i32 {
    b(has_gateway_id && has_client && connected)
}

/// Has live session: 1 bound key or value on live socket.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_has_live_code(
    closed: bool,
    has_client: bool,
    connected: bool,
    bound: bool,
) -> i32 {
    b(!closed && has_client && connected && bound)
}

/// Approval respond route: 0 peer request, 1 stale throw, 2 legacy.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_approval_route_code(has_server_request: bool, has_request_id: bool) -> i32 {
    if has_server_request {
        0
    } else if has_request_id {
        1
    } else {
        2
    }
}

/// Sudo/secret respond route: 0 peer request, 1 legacy client.
/// Only the method flag crosses, never the password/value.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_sensitive_route_code(method_matches: bool) -> i32 {
    b(!method_matches)
}

/// Clarify respond route: 0 stale local throw, 1 peer lock, 2 legacy.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_clarify_route_code(method_matches: bool, local_key: bool) -> i32 {
    if !method_matches && local_key {
        0
    } else if method_matches {
        1
    } else {
        2
    }
}

/// Clarify still active after lock: 1 keep, 0 forget.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_clarify_active_code(remaining_empty: bool) -> i32 {
    b(!remaining_empty)
}

/// Connected client gate: 1 usable.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_connected_client_code(
    closed: bool,
    has_client: bool,
    connected: bool,
) -> i32 {
    b(!closed && has_client && connected)
}

/// Close gate: 1 first close proceeds, 0 idempotent no-op.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_close_code(already_closed: bool) -> i32 {
    b(!already_closed)
}

/// Document intake profile: 0 personal, 1 pro, 2 organizator.
/// Dart splits candidates on '/', lowercases, and passes segment
/// membership (pro also matches "professional"); personal wins.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_intake_profile_code(has_personal_segment: bool, has_pro_segment: bool) -> i32 {
    if has_personal_segment {
        0
    } else if has_pro_segment {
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
        assert_eq!(dg_sleep_code(false, true, false), 1);
        assert_eq!(dg_sleep_code(false, true, true), 0);
        assert_eq!(dg_ensure_socket_code(true, true, true), 0);
        assert_eq!(dg_ensure_socket_code(false, false, true), 2);
        assert_eq!(dg_reconnect_delay_seconds(1), 2);
        assert_eq!(dg_reconnect_delay_seconds(3), 4);
        assert_eq!(dg_reconnect_delay_seconds(9), 16);
        assert_eq!(dg_distinct_override_code(true, false, true), 0);
        assert_eq!(dg_distinct_override_code(true, false, false), 1);
        assert_eq!(dg_distinct_override_code(true, true, false), 0);
        assert_eq!(dg_distinct_override_code(false, false, false), -1);
        assert_eq!(dg_url_invalid_code(true, false, 2), 0);
        assert_eq!(dg_url_invalid_code(true, false, 0), 1);
        assert_eq!(dg_url_invalid_code(false, true, 0), 1);
        assert_eq!(dg_url_invalid_code(true, false, 3), -1);
        assert_eq!(dg_url_invalid_code(false, false, 0), -1);
        assert_eq!(dg_effective_port(false, 0, true), 443);
        assert_eq!(dg_effective_port(false, 0, false), 80);
        assert_eq!(dg_effective_port(true, 8443, true), 8443);
        assert_eq!(dg_effective_port(false, 8443, true), -1);
    }

    #[test]
    fn errors() {
        assert_eq!(dg_resume_error_code(false, 4007, false, false), 1);
        assert_eq!(dg_resume_error_code(true, 4007, true, true), 0);
        assert_eq!(dg_resume_error_code(false, 9, true, false), 1);
        assert_eq!(dg_resume_error_code(false, 9, false, true), 1);
        assert_eq!(dg_resume_error_code(false, 9, false, false), 0);
        assert_eq!(dg_stale_runtime_code(true, false, 4001, true, true), 0);
        assert_eq!(dg_stale_runtime_code(true, true, 9, false, false), 1);
        assert_eq!(dg_stale_runtime_code(false, false, 4001, false, false), 1);
        assert_eq!(dg_stale_runtime_code(false, false, 9, false, true), 1);
        assert_eq!(dg_stale_runtime_code(false, true, 9, false, false), -1);
        assert_eq!(dg_resume_terminal_code(true, false, true, false), 1);
        assert_eq!(dg_resume_terminal_code(true, true, false, false), 1);
        assert_eq!(dg_resume_terminal_code(true, true, true, true), 0);
        assert_eq!(dg_resume_terminal_code(false, true, true, false), 0);
        assert_eq!(dg_intake_profile_code(false, true), 1);
        assert_eq!(dg_intake_profile_code(true, true), 0);
        assert_eq!(dg_intake_profile_code(false, false), 2);
    }
}

// DG2 lifecycle plans: flag/count/code only across the bridge;
// text, ids, tokens, paths and doubles stay in Dart. -1 = decline.
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_ensure_socket_plan(
    paused: bool,
    has_existing: bool,
    connected: bool,
    in_flight: bool,
    closed: bool,
) -> i32 {
    if closed {
        4
    } else if paused {
        0
    } else if has_existing && connected {
        1
    } else if in_flight {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_dial_gate_plan(
    before_request_present: bool,
    before_ok: bool,
    paused_after_ticket: bool,
    closed_after_ticket: bool,
) -> i32 {
    if before_request_present && !before_ok {
        1
    } else if closed_after_ticket {
        3
    } else if paused_after_ticket {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_connected_callback_plan(
    closed: bool,
    was_live: bool,
    has_stored_sessions: bool,
    app_owns_recovery: bool,
) -> i32 {
    if closed {
        0
    } else if has_stored_sessions && !app_owns_recovery {
        if was_live {
            3
        } else {
            1
        }
    } else if was_live {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_ready_plan(greeted: bool, closed_after_ready: bool, paused_after_ready: bool) -> i32 {
    if closed_after_ready {
        2
    } else if paused_after_ready {
        3
    } else if greeted {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_reconnect_plan(
    closed: bool,
    paused: bool,
    already_scheduled: bool,
    attempt: i64,
) -> i32 {
    if attempt < 0 {
        -1
    } else if closed || paused || already_scheduled {
        1
    } else if attempt == 0 {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_rebind_plan(
    app_owns_recovery: bool,
    ws_null: bool,
    ws_same: bool,
    stored_count: i64,
) -> i32 {
    if stored_count < 0 {
        -1
    } else if app_owns_recovery {
        0
    } else if !ws_null && !ws_same {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_bind_stored_plan(
    has_local: bool,
    has_stored: bool,
    already_bound_same: bool,
    bound_elsewhere: bool,
) -> i32 {
    if bound_elsewhere {
        3
    } else if already_bound_same {
        1
    } else if has_local && has_stored {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_server_request_plan(has_existing: bool, same_params: bool, same_client: bool) -> i32 {
    if has_existing && !same_client {
        3
    } else if !has_existing {
        0
    } else if same_params {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_forget_requests_plan(from_client_same: bool, session_match: bool, settled: bool) -> i32 {
    (if session_match && settled { 1 } else { 0 })
        | (if from_client_same { 2 } else { 0 })
        | (if session_match && !settled { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_replay_plan(has_listener: bool, session_match: bool, superseded: bool) -> i32 {
    if superseded {
        2
    } else if has_listener && session_match {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_revalidate_plan(closed: bool, connected: bool, pending_count: i64) -> i32 {
    if pending_count < 0 {
        -1
    } else if closed {
        2
    } else if connected {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_owns_approval_plan(
    session_match: bool,
    has_request_id: bool,
    request_match: bool,
) -> i32 {
    if !session_match {
        0
    } else if has_request_id && !request_match {
        0
    } else if has_request_id {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_rpc_plan(closed: bool, paused: bool, connected: bool, stale_runtime: bool) -> i32 {
    if closed {
        3
    } else if connected && !stale_runtime {
        0
    } else if stale_runtime {
        4
    } else if paused {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_interrupt_plan(has_session: bool, connected: bool, closed: bool) -> i32 {
    if has_session && connected {
        0
    } else if closed || !has_session {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_listener_plan(has_listener: bool, same_listener: bool, closed: bool) -> i32 {
    let _ = same_listener;
    (if closed { 0 } else { 1 })
        | (if !closed && has_listener { 2 } else { 0 })
        | (if has_listener { 0 } else { 4 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn dg2_close_plan(
    closed: bool,
    in_flight: bool,
    reconnect_scheduled: bool,
    has_ws: bool,
) -> i32 {
    let _ = in_flight;
    if closed {
        0
    } else {
        (if reconnect_scheduled { 1 } else { 0 }) | (if has_ws { 2 } else { 0 }) | 4 | 8
    }
}
#[cfg(test)]
mod dg2_batch_tests {
    use super::*;
    #[test]
    fn dg2_plans_match_spec() {
        assert_eq!(dg2_ensure_socket_plan(true, true, true, true, false), 0);
        assert_eq!(dg2_ensure_socket_plan(false, true, true, true, false), 1);
        assert_eq!(dg2_ensure_socket_plan(false, false, false, true, false), 2);
        assert_eq!(dg2_ensure_socket_plan(false, false, false, false, false), 3);
        assert_eq!(dg2_ensure_socket_plan(false, true, true, false, true), 4);
        assert_eq!(dg2_dial_gate_plan(true, false, true, true), 1);
        assert_eq!(dg2_dial_gate_plan(true, true, true, false), 2);
        assert_eq!(dg2_dial_gate_plan(false, true, false, true), 3);
        assert_eq!(dg2_dial_gate_plan(true, true, false, false), 0);
        assert_eq!(dg2_connected_callback_plan(true, false, true, false), 0);
        assert_eq!(dg2_connected_callback_plan(false, false, true, false), 1);
        assert_eq!(dg2_connected_callback_plan(false, true, false, false), 2);
        assert_eq!(dg2_connected_callback_plan(false, true, true, false), 3);
        assert_eq!(dg2_connected_callback_plan(false, false, true, true), 0);
        assert_eq!(dg2_ready_plan(true, false, false), 0);
        assert_eq!(dg2_ready_plan(false, false, false), 1);
        assert_eq!(dg2_ready_plan(true, true, true), 2);
        assert_eq!(dg2_ready_plan(true, false, true), 3);
        assert_eq!(dg2_reconnect_plan(false, false, false, 1), 0);
        assert_eq!(dg2_reconnect_plan(true, false, false, 1), 1);
        assert_eq!(dg2_reconnect_plan(false, false, false, 0), 2);
        assert_eq!(dg2_reconnect_plan(false, false, false, -1), -1);
        assert_eq!(dg2_rebind_plan(true, false, true, 2), 0);
        assert_eq!(dg2_rebind_plan(false, true, false, 2), 1);
        assert_eq!(dg2_rebind_plan(false, false, false, 2), 2);
        assert_eq!(dg2_rebind_plan(false, false, true, -1), -1);
        assert_eq!(dg2_bind_stored_plan(false, true, false, false), 0);
        assert_eq!(dg2_bind_stored_plan(true, true, true, false), 1);
        assert_eq!(dg2_bind_stored_plan(true, true, false, false), 2);
        assert_eq!(dg2_bind_stored_plan(true, true, false, true), 3);
        assert_eq!(dg2_server_request_plan(false, false, true), 0);
        assert_eq!(dg2_server_request_plan(true, true, true), 1);
        assert_eq!(dg2_server_request_plan(true, false, true), 2);
        assert_eq!(dg2_server_request_plan(true, true, false), 3);
        assert_eq!(dg2_forget_requests_plan(false, true, true), 1);
        assert_eq!(dg2_forget_requests_plan(true, false, false), 2);
        assert_eq!(dg2_forget_requests_plan(false, true, false), 4);
        assert_eq!(dg2_forget_requests_plan(true, true, false), 6);
        assert_eq!(dg2_replay_plan(true, true, false), 0);
        assert_eq!(dg2_replay_plan(false, true, false), 1);
        assert_eq!(dg2_replay_plan(true, false, false), 1);
        assert_eq!(dg2_replay_plan(true, true, true), 2);
        assert_eq!(dg2_revalidate_plan(false, true, 2), 0);
        assert_eq!(dg2_revalidate_plan(false, false, 2), 1);
        assert_eq!(dg2_revalidate_plan(true, true, 2), 2);
        assert_eq!(dg2_revalidate_plan(false, true, -1), -1);
        assert_eq!(dg2_owns_approval_plan(false, false, false), 0);
        assert_eq!(dg2_owns_approval_plan(true, true, true), 1);
        assert_eq!(dg2_owns_approval_plan(true, false, false), 2);
        assert_eq!(dg2_owns_approval_plan(true, true, false), 0);
        assert_eq!(dg2_rpc_plan(false, false, true, false), 0);
        assert_eq!(dg2_rpc_plan(false, false, false, false), 1);
        assert_eq!(dg2_rpc_plan(false, true, false, false), 2);
        assert_eq!(dg2_rpc_plan(true, false, true, false), 3);
        assert_eq!(dg2_rpc_plan(false, false, true, true), 4);
        assert_eq!(dg2_interrupt_plan(true, true, false), 0);
        assert_eq!(dg2_interrupt_plan(true, false, false), 1);
        assert_eq!(dg2_interrupt_plan(false, false, false), 2);
        assert_eq!(dg2_interrupt_plan(true, false, true), 2);
        assert_eq!(dg2_listener_plan(true, false, false), 3);
        assert_eq!(dg2_listener_plan(false, false, false), 5);
        assert_eq!(dg2_listener_plan(true, true, true), 0);
        assert_eq!(dg2_close_plan(true, true, true, true), 0);
        assert_eq!(dg2_close_plan(false, false, true, true), 15);
        assert_eq!(dg2_close_plan(false, false, false, false), 12);
    }
}
