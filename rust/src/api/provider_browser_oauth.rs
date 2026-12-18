//! Pure state decisions from `provider_browser_oauth_screen.dart`.
//! Only flags and counts cross; codes, urls, ids and tokens stay in Dart.

/// Embedded endpoint rotation keeps the session.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_embedded_rotation(client_changed: bool, provider_changed: bool, old_local: bool, new_local: bool, same_id: bool) -> bool {
    client_changed && !provider_changed && old_local && new_local && same_id
}
/// Full restart needed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_restart_needed(provider_changed: bool, client_changed: bool, embedded_rotation: bool) -> bool {
    provider_changed || (client_changed && !embedded_rotation)
}
/// Close owned client.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_close_owned(has_external_client: bool) -> bool { !has_external_client }
/// Rotate action code: 0 readback, 1 poll session, 2 start.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_rotate_code(approved: bool, has_session: bool) -> i64 {
    if approved { 0 } else if has_session { 1 } else { 2 }
}
/// Generation still current.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_current(mounted: bool, generation: i64, current: i64) -> bool {
    mounted && generation == current
}
/// Schedule poll allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_schedule_poll(has_session: bool, foreground: bool, polling: bool, submitting: bool) -> bool {
    has_session && foreground && !polling && !submitting
}
/// Poll entry allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_poll_entry(current: bool, same_session: bool, polling: bool, submitting: bool) -> bool {
    current && same_session && !polling && !submitting
}
/// Retain session after poll error.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_retain_session(current: bool, same_session: bool) -> bool { current && same_session }
/// Clear flag for this generation.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_clear_flag(generation: i64, current: i64) -> bool { generation == current }
/// Catalog confirms login.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_catalog_confirmed(match_count: i64, status_known: bool, logged_in: bool) -> bool {
    match_count == 1 && status_known && logged_in
}
/// Cancel host on finish.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_cancel_host(cancel: bool, has_session: bool) -> bool { cancel && has_session }
/// Submit entry allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_submit_entry(has_session: bool, submitting: bool) -> bool { has_session && !submitting }
/// Code length rejected; length counted in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_code_rejected(length: i64) -> bool { length == 0 || length > 16384 }
/// Submit result code: 0 approved, 1 denied, 2 expired, 3 cancelled, 4 pending, 5 host failed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_submit_code(status_code: i64, ok: bool) -> i64 {
    match status_code {
        0 if ok => 0,
        1 => 1,
        2 => 2,
        3 => 3,
        4 => 4,
        _ => 5,
    }
}
/// Consume deep-link return allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_consume_return(has_session: bool, submitting: bool) -> bool { has_session && !submitting }
/// Browser failure notice shown.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_browser_failed_notice(mounted: bool, same_session: bool) -> bool { mounted && same_session }
/// Foreground from lifecycle code: 0 resumed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_foreground(lifecycle_code: i64) -> bool { lifecycle_code == 0 }
/// Resume rotation needed; token equality computed in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_resume_rotate(has_current: bool, port_changed: bool, token_changed: bool) -> bool {
    has_current && (port_changed || token_changed)
}
/// Resume poll allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_resume_poll(has_session: bool, polling: bool, submitting: bool) -> bool {
    has_session && !polling && !submitting
}
/// Retry code: 0 readback, 1 start.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_retry_code(approved: bool) -> i64 { if approved { 0 } else { 1 } }
/// Retry button visible.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_retry_visible(is_connected_notice: bool) -> bool { !is_connected_notice }
/// Readback entry allowed: current generation, none already in flight.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_readback_entry(current: bool, reading_back: bool) -> bool {
    current && !reading_back
}
/// Retry the durable account read exactly once after the first attempt
/// (attempt 0) fails to confirm; returning from a Custom Tab can race the
/// local runtime's resume.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_readback_retry(attempt: i64, confirmed: bool) -> bool {
    !confirmed && attempt == 0
}
/// On resume, an approved-but-unconfirmed sign-in reads back again;
/// once connected, resume never re-reads.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_resume_readback(approved: bool, reading_back: bool, connected: bool) -> bool {
    approved && !reading_back && !connected
}
/// Browser launch mode code: 0 external system browser (desktop runners
/// have no in-app browser view), 1 in-app Custom Tab (mobile return stays
/// in the app's task).
#[flutter_rust_bridge::frb(sync)]
pub fn pob_launch_mode_code(desktop: bool) -> i64 { if desktop { 0 } else { 1 } }
/// Anthropic instruction visible; id equality in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn pob_anthropic_instruction(is_anthropic: bool) -> bool { is_anthropic }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(pob_embedded_rotation(true, false, true, true, true));
        assert!(!pob_embedded_rotation(true, true, true, true, true));
        assert!(pob_restart_needed(false, true, false));
        assert!(!pob_restart_needed(false, true, true));
        assert_eq!(pob_rotate_code(true, true), 0);
        assert_eq!(pob_rotate_code(false, true), 1);
        assert_eq!(pob_rotate_code(false, false), 2);
        assert!(pob_schedule_poll(true, true, false, false));
        assert!(!pob_schedule_poll(true, false, false, false));
        assert!(pob_catalog_confirmed(1, true, true));
        assert!(!pob_catalog_confirmed(2, true, true));
        assert!(pob_code_rejected(0));
        assert!(pob_code_rejected(16385));
        assert!(!pob_code_rejected(16384));
        assert_eq!(pob_submit_code(0, true), 0);
        assert_eq!(pob_submit_code(0, false), 5);
        assert_eq!(pob_submit_code(4, false), 4);
        assert!(pob_resume_rotate(true, false, true));
        assert!(!pob_resume_rotate(false, true, true));
        assert!(pob_readback_entry(true, false));
        assert!(!pob_readback_entry(true, true));
        assert!(!pob_readback_entry(false, false));
        assert!(pob_readback_retry(0, false));
        assert!(!pob_readback_retry(0, true));
        assert!(!pob_readback_retry(1, false));
        assert!(pob_resume_readback(true, false, false));
        assert!(!pob_resume_readback(true, false, true));
        assert!(!pob_resume_readback(true, true, false));
        assert!(!pob_resume_readback(true, true, true));
        assert!(!pob_resume_readback(false, false, false));
        assert!(!pob_resume_readback(false, false, true));
        assert!(!pob_resume_readback(false, true, false));
        assert!(!pob_resume_readback(false, true, true));
        assert!(!pob_retry_visible(true));
        assert!(pob_retry_visible(false));
        assert_eq!(pob_launch_mode_code(true), 0);
        assert_eq!(pob_launch_mode_code(false), 1);
    }
}
