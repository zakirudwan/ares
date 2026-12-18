//! Pure plan/status decisions from `provider_oauth_screen.dart`.
//! Only flags and counts cross; provider/session ids, user codes, urls,
//! tokens and credentials stay in Dart.

/// Flow key present to register.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_has_key(has_key: bool) -> bool { has_key }
/// Origin scheme is https (url stays in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn pos_https_scheme(is_https: bool) -> bool { is_https }
/// Root path maps to empty prefix.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_path_prefix_empty(is_root: bool) -> bool { is_root }
/// Transport unavailable notice present.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_unavailable(has_unavailable: bool) -> bool { has_unavailable }
/// Same local device across rebuild (id compared in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn pos_same_device(old_local: bool, new_local: bool, id_equal: bool) -> bool { old_local && new_local && id_equal }
/// Endpoint moved (token compared in Dart, never crosses).
#[flutter_rust_bridge::frb(sync)]
pub fn pos_endpoint_moved(port_differs: bool, token_differs: bool) -> bool { port_differs || token_differs }
/// Injected client instance changed.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_client_moved(identical_client: bool) -> bool { !identical_client }
/// Adopt replacement injected client.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_adopt_client(client_moved: bool, has_client: bool) -> bool { client_moved && has_client }
/// Rebind owned client when endpoint moved.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_bind_endpoint(client_adopted: bool, endpoint_moved: bool) -> bool { !client_adopted && endpoint_moved }
/// Poll while foreground with a session.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_poll_foreground(foreground: bool, has_session: bool) -> bool { foreground && has_session }
/// Widget authority changed.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_widget_changed(connection_differs: bool, client_differs: bool) -> bool { connection_differs || client_differs }
/// Clear pending flow store.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_clear_store(preserve: bool, has_store: bool) -> bool { !preserve && has_store }
/// Cancel host session on retire.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_cancel_on_retire(preserve: bool, has_session: bool, has_client: bool) -> bool { !preserve && has_session && has_client }
/// Close owned client.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_close_client(close: bool, has_client: bool) -> bool { close && has_client }
/// Preserve flow on dispose.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_preserve_dispose(has_store: bool, route_current: bool) -> bool { has_store && route_current }
/// App resumed is foreground.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_foreground(resumed: bool) -> bool { resumed }
/// Rebind after browser resume.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_resume_bind(has_current: bool, port_differs: bool, token_differs: bool) -> bool { has_current && (port_differs || token_differs) }
/// Poll after resume.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_resume_poll(foreground: bool, has_session: bool, already_polling: bool) -> bool { foreground && has_session && !already_polling }
/// Close previous owned client.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_close_previous(owned: bool, has_previous: bool, identical_client: bool) -> bool { owned && has_previous && !identical_client }
/// Generation still current.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_current(mounted: bool, generation_equal: bool) -> bool { mounted && generation_equal }
/// Phone browser pkce flow (flow name compared in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn pos_phone_browser(local_device: bool, pkce_flow: bool) -> bool { local_device && pkce_flow }
/// Provider disabled on this device.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_disabled(has_reason: bool, phone_browser: bool) -> bool { has_reason && !phone_browser }
/// Phone requirement notice applies.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_phone_requirement(local_device: bool, disabled: bool) -> bool { local_device && disabled }
/// Opening browser blocked.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_open_blocked(busy: bool, has_session: bool) -> bool { busy || has_session }
/// Reload catalog on return from the browser route, whatever its result:
/// host-owned approval can be durable even when the route's readback failed
/// or the user left with Back, so the pre-sign-in row must never stay.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_connected_reload(returned: bool) -> bool { returned }
/// Restore pending flow blocked.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_restore_blocked(has_store: bool, current: bool, busy: bool, has_session: bool, has_provider: bool) -> bool { !has_store || !current || busy || has_session || has_provider }
/// Pending provider match invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_restore_invalid(match_count: i64, has_disabled_reason: bool) -> bool { match_count != 1 || has_disabled_reason }
/// Starting provider blocked.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_start_blocked(busy: bool, has_session: bool, disabled: bool) -> bool { busy || has_session || disabled }
/// Session id shape valid (id stays in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn pos_valid_session_id(is_string: bool, valid: bool) -> bool { is_string && valid }
/// Scheduling poll blocked.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_schedule_blocked(has_session: bool, foreground: bool, already_polling: bool) -> bool { !has_session || !foreground || already_polling }
/// Poll blocked.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_poll_blocked(current: bool, identical_session: bool, already_polling: bool) -> bool { !current || !identical_session || already_polling }
/// Retry resume poll once.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_retry_resume(from_resume: bool, failures: i64) -> bool { from_resume && failures < 1 }
/// Adopt saved login blocked.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_adopt_blocked(has_provider: bool, has_client: bool, current: bool) -> bool { !has_provider || !has_client || !current }
/// Saved login row matches.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_saved_login(id_equal: bool, status_known: bool, logged_in: bool) -> bool { id_equal && status_known && logged_in }
/// Account status unconfirmed.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_account_unconfirmed(match_count: i64, status_known: bool, logged_in: bool) -> bool { match_count != 1 || !status_known || !logged_in }
/// Clear store on finish.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_finish_clear(preserve_pending: bool, has_store: bool) -> bool { !preserve_pending && has_store }
/// Busy while finishing.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_finish_busy(cancel: bool, keep_busy: bool) -> bool { cancel || keep_busy }
/// Cancel host on finish.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_finish_cancel(cancel: bool, has_session: bool, has_client: bool) -> bool { cancel && has_session && has_client }
/// Retry action available.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_can_retry(busy: bool, has_session: bool, has_provider: bool, retryable_notice: bool) -> bool { !busy && !has_session && has_provider && retryable_notice }
/// Provider start button enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pos_start_enabled(unavailable: bool, busy: bool, has_session: bool, disabled: bool) -> bool { !unavailable && !busy && !has_session && !disabled }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(pos_same_device(true, true, true));
        assert!(pos_connected_reload(true));
        assert!(!pos_connected_reload(false));
        assert!(!pos_same_device(true, false, true));
        assert!(pos_endpoint_moved(false, true));
        assert!(pos_disabled(true, false));
        assert!(!pos_disabled(true, true));
        assert!(pos_restore_invalid(2, false));
        assert!(pos_retry_resume(true, 0));
        assert!(!pos_retry_resume(true, 1));
        assert!(pos_saved_login(true, true, true));
        assert!(pos_account_unconfirmed(1, true, false));
        assert!(pos_can_retry(false, false, true, true));
        assert!(!pos_start_enabled(true, false, false, false));
    }
}
