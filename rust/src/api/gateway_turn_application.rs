//! Pure plan/status decisions from `gateway_turn_application_controller.dart`.
//! Only flags and counts cross; connection ids, hosts, usernames, passwords,
//! API keys, tokens, certificates, session/request ids and text stay in Dart
//! (equality and hashing are computed there).

/// Guarded submission admitted only for a guarded session that may submit.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_guarded_admit(is_guarded: bool, may_submit: bool) -> bool {
    is_guarded && may_submit
}
/// Slot belongs to a connection (equality/prefix computed in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn gta_slot_matches(equal: bool, has_prefix: bool) -> bool {
    equal || has_prefix
}
/// Prune loop skips a slot that is not this connection's.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_prune_skip_foreign(matches: bool) -> bool {
    !matches
}
/// Prune loop skips the exact next slot/scope pair.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_prune_skip_current(slot_equal: bool, scope_equal: bool) -> bool {
    slot_equal && scope_equal
}
/// Preserve a running sibling profile scope instead of pruning it.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gta_preserve_sibling(
    slot_differs: bool,
    supports_switching: bool,
    has_existing: bool,
    has_current_account: bool,
    has_active_turn: bool,
    same_server_access: bool,
) -> bool {
    slot_differs
        && supports_switching
        && has_existing
        && has_current_account
        && has_active_turn
        && same_server_access
}
/// Presentation prune skips a preserved active sibling slot.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_presentation_skip_active(is_active_sibling: bool) -> bool {
    is_active_sibling
}
/// Same server access ignoring profile: every field equality (computed in
/// Dart, secrets never cross) must hold.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn gta_same_server_access(
    id_equal: bool,
    single_login_equal: bool,
    host_equal: bool,
    port_equal: bool,
    https_equal: bool,
    gateway_prefix_equal: bool,
    dashboard_prefix_equal: bool,
    dashboard_port_equal: bool,
    dashboard_proxied_equal: bool,
    desktop_url_equal: bool,
    dashboard_username_equal: bool,
    dashboard_password_equal: bool,
    api_key_equal: bool,
    deployment_token_equal: bool,
    client_certificate_equal: bool,
) -> bool {
    id_equal
        && single_login_equal
        && host_equal
        && port_equal
        && https_equal
        && gateway_prefix_equal
        && dashboard_prefix_equal
        && dashboard_port_equal
        && dashboard_proxied_equal
        && desktop_url_equal
        && dashboard_username_equal
        && dashboard_password_equal
        && api_key_equal
        && deployment_token_equal
        && client_certificate_equal
}
/// Notify activity listeners after a prune/revoke removed a session.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_notify_removed(removed_session: bool) -> bool {
    removed_session
}
/// Closed owner rejects new work with a StateError in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_require_open(closed: bool) -> bool {
    !closed
}
/// Stale mutation scope: recorded mutation is no longer current.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_mutation_stale(has_mutation: bool, is_current: bool) -> bool {
    has_mutation && !is_current
}
/// Previous session exists to close.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_has_previous(has_previous: bool) -> bool {
    has_previous
}
/// Forward activity when listeners are registered.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_forward_activity(listener_count: i64) -> bool {
    listener_count > 0
}
/// Old normal scope replaced: different scope or lost current account.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_replace_old_scope(
    has_old: bool,
    scope_differs: bool,
    lost_current_account: bool,
) -> bool {
    has_old && (scope_differs || lost_current_account)
}
/// Lifecycle background-work flag applies when provided.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_apply_background_work(provided: bool) -> bool {
    provided
}
/// Slot retained by the retained-connection set.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_slot_retained(matches_any: bool) -> bool {
    matches_any
}
/// Any active turn across legacy, recovery and normal sessions.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_has_active_turn(
    legacy_count: i64,
    recovery_active: bool,
    normal_active: bool,
) -> bool {
    legacy_count > 0 || recovery_active || normal_active
}
/// Legacy turn registers only while the owner is open.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_begin_legacy(closed: bool) -> bool {
    !closed
}
/// Ending a legacy turn notifies only when the token was present.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_end_legacy_notify(removed: bool) -> bool {
    removed
}
/// Session already has its one forwarding registration.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_already_forwarded(forwarded: bool) -> bool {
    forwarded
}
/// Close is a no-op once already closed.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_close_noop(closed: bool) -> bool {
    closed
}
/// Close notifies when tracked turns flip to inactive.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_close_notify(had_tracked_turns: bool) -> bool {
    had_tracked_turns
}
/// First close error is kept; later errors do not replace it.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_keep_first_error(has_first: bool) -> bool {
    !has_first
}
/// Async dispatcher clears when no listeners remain.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_dispatcher_clear(listener_count: i64) -> bool {
    listener_count == 0
}
/// Removing a listener is ignored after close.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_remove_ignored_closed(closed: bool) -> bool {
    closed
}
/// Async listener removal applies only to the exact registration.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_remove_async_applies(has_current: bool, identical_token: bool) -> bool {
    has_current && identical_token
}
/// Approval response proceeds only with an owned request id.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_approval_proceeds(has_request_id: bool, owns_request: bool) -> bool {
    has_request_id && owns_request
}
/// Clarify/sudo/secret response proceeds only for an owned request.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_owned_proceeds(owns_request: bool) -> bool {
    owns_request
}
/// Connection/setup-beat response is refused once closed.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_respond_refused_closed(closed: bool) -> bool {
    closed
}
/// Setup beat still held: open and the client still holds it.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_holds_setup_beat(closed: bool, client_holds: bool) -> bool {
    !closed && client_holds
}
/// Legacy credential-digest namespace: no certificate, token or headers.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_legacy_digest(
    has_certificate: bool,
    has_deployment_token: bool,
    headers_empty: bool,
) -> bool {
    !has_certificate && !has_deployment_token && headers_empty
}
/// Deployment token/headers join the digest payload when either is present.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_digest_includes_token_headers(
    has_deployment_token: bool,
    headers_not_empty: bool,
) -> bool {
    has_deployment_token || headers_not_empty
}
/// Client certificate joins the scope payload when present.
#[flutter_rust_bridge::frb(sync)]
pub fn gta_scope_includes_certificate(has_certificate: bool) -> bool {
    has_certificate
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(gta_guarded_admit(true, true));
        assert!(!gta_guarded_admit(false, true));
        assert!(gta_slot_matches(false, true));
        assert!(gta_prune_skip_current(true, true));
        assert!(!gta_preserve_sibling(true, true, true, true, false, true));
        assert!(gta_same_server_access(
            true, true, true, true, true, true, true, true, true, true, true,
            true, true, true, true
        ));
        assert!(!gta_same_server_access(
            true, true, true, true, true, true, true, true, true, true, true,
            true, false, true, true
        ));
        assert!(gta_mutation_stale(true, false));
        assert!(!gta_mutation_stale(false, false));
        assert!(gta_replace_old_scope(true, false, true));
        assert!(!gta_replace_old_scope(false, true, true));
        assert!(gta_has_active_turn(0, false, true));
        assert!(!gta_has_active_turn(0, false, false));
        assert!(gta_remove_async_applies(true, true));
        assert!(!gta_approval_proceeds(false, true));
        assert!(gta_legacy_digest(false, false, true));
        assert!(!gta_legacy_digest(true, false, true));
        assert!(gta_digest_includes_token_headers(false, true));
    }
}
