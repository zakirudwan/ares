//! Desktop gateway client decisions. Dart keeps sockets, maps, objects,
//! timers, streams, secrets (token/ticket/password) and originals as
//! fallback. Only flags/codes/non-secret ids and method/type names cross.

fn b(v: bool) -> i32 {
    i32::from(v)
}

fn ascii_lower(s: &str) -> Option<String> {
    if s.is_ascii() {
        Some(s.to_ascii_lowercase())
    } else {
        None
    }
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
/// Hosts compare ASCII-lowercased; -1 decline (non-ASCII) to Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_distinct_override_code(
    has_override: bool,
    override_host: String,
    connection_host: String,
) -> i32 {
    if !has_override || override_host.is_empty() {
        return 0;
    }
    match (ascii_lower(&override_host), ascii_lower(&connection_host)) {
        (Some(a), Some(c)) => b(a != c),
        _ => -1,
    }
}

/// Normalized URL validity: 1 throw ArgumentError.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_url_invalid_code(has_uri: bool, host_empty: bool, scheme: String) -> i32 {
    b(!has_uri || host_empty || (scheme != "http" && scheme != "https"))
}

/// Path prefix: 1 root path becomes empty, 0 keep path.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_path_prefix_code(path: String) -> i32 {
    b(path == "/")
}

/// Effective port: explicit port, else 443 https / 80 http.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_effective_port(has_port: bool, port: i32, scheme: String) -> i32 {
    if has_port {
        port
    } else if scheme == "https" {
        443
    } else {
        80
    }
}

/// Endpoint digest scope string (hash itself stays Dart crypto).
#[flutter_rust_bridge::frb(sync)]
pub fn dg_endpoint_scope(base_url: String, profile: Option<String>) -> String {
    match profile {
        Some(p) => format!("{base_url}\u{0}profile={p}"),
        None => base_url,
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
/// Message match is ASCII-lowercase contains; -1 decline non-ASCII.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_resume_error_code(
    resume_only: bool,
    error_code: i32,
    reason_not_found: bool,
    message: String,
) -> i32 {
    if resume_only {
        return 0;
    }
    if error_code == 4007 || reason_not_found {
        return 1;
    }
    match ascii_lower(&message) {
        Some(m) => b(m.contains("session not found")),
        None => -1,
    }
}

/// Stale runtime session: 1 stale. Reason present decides alone.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_stale_runtime_code(
    has_reason: bool,
    reason_not_found: bool,
    error_code: i32,
    message: String,
) -> i32 {
    if has_reason {
        return b(reason_not_found);
    }
    if error_code == 4001 {
        return 1;
    }
    match ascii_lower(&message) {
        Some(m) => b(m.contains("session not found") || m.contains("not in memory")),
        None => -1,
    }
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

/// Resume terminal failure: 1 deliver turn.error. Status set match is
/// ASCII-lowercase trimmed in Dart; -1 decline non-ASCII status.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_resume_terminal_code(
    has_resumed: bool,
    error_non_empty: bool,
    status: Option<String>,
    delivered: bool,
) -> i32 {
    if !has_resumed || delivered {
        return 0;
    }
    if error_non_empty {
        return 1;
    }
    match status {
        None => 0,
        Some(s) => match ascii_lower(s.trim()) {
            Some(v) => b(matches!(
                v.as_str(),
                "error" | "failed" | "interrupted" | "cancelled" | "canceled"
            )),
            None => -1,
        },
    }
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

/// Async event types that route to the async listener.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_async_event_type_code(event_type: String) -> i32 {
    b(matches!(
        event_type.as_str(),
        "background.complete"
            | "btw.complete"
            | "review.summary"
            | "notification.show"
            | "notification.clear"
            | "subagent.spawn_requested"
            | "subagent.start"
            | "subagent.thinking"
            | "subagent.tool"
            | "subagent.progress"
            | "subagent.complete"
            | "message.complete"
            | "turn.end"
            | "turn.error"
            | "error"
            | "request.cancel"
    ))
}

/// Session event delivery: 1 deliver to session listener.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_session_event_code(has_owner: bool, event_type: String) -> i32 {
    b(has_owner && event_type != "request.cancel")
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

/// Server request method supported: clarify/approval/sudo/secret/setup_beat.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_server_method_code(method: String) -> i32 {
    b(matches!(
        method.as_str(),
        "clarify" | "approval" | "sudo" | "secret" | "setup_beat"
    ))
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

/// Server request data route: 0 clarify, 1 approval, 2 other.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_request_data_route_code(method: String) -> i32 {
    match method.as_str() {
        "clarify" => 0,
        "approval" => 1,
        _ => 2,
    }
}

/// Server request local key: namespace.clientOrdinal.ordinal:wireId.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_server_request_key(
    namespace: String,
    client_ordinal: i32,
    ordinal: i32,
    wire_id: String,
) -> String {
    format!("{namespace}.{client_ordinal}.{ordinal}:{wire_id}")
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

/// Connection reply ok: 1 status ok.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_connection_ok_code(status: Option<String>) -> i32 {
    b(status.as_deref() == Some("ok"))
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

/// Clarify remaining source: 0 result list, 1 expired empty, 2 stored set.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_clarify_remaining_code(raw_is_list: bool, status: Option<String>) -> i32 {
    if raw_is_list {
        0
    } else if status.as_deref() == Some("expired") {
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

/// Document intake profile from path segments: 0 personal, 1 pro,
/// 2 organizator. Segments are ASCII-lowercased split on '/';
/// -1 decline non-ASCII to Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn dg_intake_profile_code(candidates: Vec<String>) -> i32 {
    let mut personal = false;
    let mut pro = false;
    for cand in &candidates {
        let Some(lower) = ascii_lower(cand) else {
            return -1;
        };
        for seg in lower.split('/') {
            match seg {
                "personal" => personal = true,
                "pro" | "professional" => pro = true,
                _ => {}
            }
        }
    }
    if personal {
        0
    } else if pro {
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
        assert_eq!(dg_distinct_override_code(true, "A.com".into(), "a.com".into()), 0);
        assert_eq!(dg_effective_port(false, 0, "https".into()), 443);
        assert_eq!(dg_async_event_type_code("error".into()), 1);
        assert_eq!(dg_async_event_type_code("delta".into()), 0);
    }

    #[test]
    fn errors() {
        assert_eq!(dg_resume_error_code(false, 4007, false, "".into()), 1);
        assert_eq!(dg_resume_error_code(true, 4007, false, "".into()), 0);
        assert_eq!(dg_stale_runtime_code(true, false, 4001, "".into()), 0);
        assert_eq!(dg_stale_runtime_code(false, false, 9, "Not In Memory".into()), 1);
        assert_eq!(dg_resume_terminal_code(true, false, Some(" Failed ".into()), false), 1);
        assert_eq!(dg_intake_profile_code(vec!["/Pro/x".into()]), 1);
        assert_eq!(dg_intake_profile_code(vec!["/personal".into(), "/pro".into()]), 0);
        assert_eq!(
            dg_server_request_key("ns".into(), 2, 3, "w".into()),
            "ns.2.3:w"
        );
    }
}
