//! Stateful decision plans for `mobile_push_service.dart`.
//! Flag/code/count only: ids, binding hashes, tokens, endpoints, challenge
//! text and expiry doubles never cross; Dart computes equality/cast/contains
//! flags with guarded short-circuit and executes every side effect. A plan
//! of -1 (impossible flag combination) declines to the Dart original.

macro_rules! plan {
    ($(#[$m:meta])* $name:ident($($arg:ident: $ty:ty),*) $body:block) => {
        $(#[$m])*
        #[flutter_rust_bridge::frb(sync)]
        #[allow(clippy::too_many_arguments)]
        pub fn $name($($arg: $ty),*) -> i64 $body
    };
}

plan!(
    /// Bits: 1 enabled, 2 active (enabled && activeTrue), 4 pending tap,
    /// 8 revocations pending. Negative count declines.
    mp_state_mask(enabled_true: bool, active_true: bool, has_tap: bool, revocations: i64) {
        if revocations < 0 { return -1; }
        i64::from(enabled_true)
            | i64::from(enabled_true && active_true) << 1
            | i64::from(has_tap) << 2
            | i64::from(revocations > 0) << 3
    }
);
plan!(
    /// 0 unsupported (status, return), 1 closed after load (return), 2 proceed.
    mp_init_plan(supported: bool, closed: bool) {
        if !supported { 0 } else if closed { 1 } else { 2 }
    }
);
plan!(
    /// Bits: 1 master, 2 turn_done, 4 turn_error, 8 input (Dart expands
    /// bit 8 to both 'input' and 'input_resolved').
    mp_kinds_mask(master: bool, turn_done: bool, turn_error: bool, input: bool) {
        i64::from(master) | i64::from(turn_done) << 1 | i64::from(turn_error) << 2
            | i64::from(input) << 3
    }
);
plan!(
    /// 0 return silently, 1 proceed.
    mp_sync_gate(supported: bool, closed: bool) { i64::from(supported && !closed) }
);
plan!(
    /// Pre-epoch gate: 0 throw StateError, 1 proceed to epoch/fingerprint.
    mp_enable_gate(supported: bool, has_manager: bool) {
        i64::from(supported && has_manager)
    }
);
plan!(
    /// Post-fingerprint start gate: 0 return silently, 1 start enabling.
    mp_enable_start(closed: bool, mutation_current: bool) {
        i64::from(!closed && mutation_current)
    }
);
plan!(
    /// The enable `current()` closure. binding_eq is guarded by has_conn.
    mp_enable_current(closed: bool, epoch_eq: bool, mutation_current: bool, has_conn: bool, binding_eq: bool) {
        if binding_eq && !has_conn { return -1; }
        i64::from(!closed && epoch_eq && mutation_current && has_conn && binding_eq)
    }
);
plan!(
    /// 0 notify suppressed (closed), 1 notify.
    mp_enable_validate(closed: bool) { i64::from(!closed) }
);
plan!(
    /// Credential-cache pre-check: 0 return false before await, 1 await.
    mp_cred_pre(mutation_current: bool) { i64::from(mutation_current) }
);
plan!(
    /// Credential-cache post-await: 0 stale, 1 current.
    mp_cred_gate(closed: bool, same_manager: bool, mutation_current: bool) {
        i64::from(!closed && same_manager && mutation_current)
    }
);
plan!(
    /// 0 return null, 1 probe availability.
    mp_availability_gate(supported: bool, closed: bool, enabled: bool, enabling: bool) {
        i64::from(supported && !closed && !enabled && !enabling)
    }
);
plan!(
    /// Availability `current()` closure (adds !enabled && !enabling).
    mp_availability_current(closed: bool, epoch_eq: bool, enabled: bool, enabling: bool, mutation_current: bool, has_conn: bool, binding_eq: bool) {
        if binding_eq && !has_conn { return -1; }
        i64::from(!closed && epoch_eq && !enabled && !enabling && mutation_current && has_conn && binding_eq)
    }
);
plan!(
    /// 0 return, 1 refresh only, 2 retry distributor then refresh.
    mp_retry_plan(supported: bool, closed: bool, enabled: bool, endpoint_null: bool, has_error: bool) {
        if !supported || closed { 0 }
        else if enabled && (endpoint_null || has_error) { 2 } else { 1 }
    }
);
plan!(
    /// Generic post-await epoch gate: 0 stale, 1 current.
    mp_epoch_gate(closed: bool, epoch_eq: bool) { i64::from(!closed && epoch_eq) }
);
plan!(
    /// 0 return completed future, 1 return in-flight, 2 start drain.
    /// Dart sets dirty between the gate check and the flight check.
    mp_refresh_gate(supported: bool, closed: bool, has_flight: bool) {
        if !supported || closed { 0 } else if has_flight { 1 } else { 2 }
    }
);
plan!(
    /// Drain loop condition: 0 stop, 1 another pass.
    mp_drain_loop(dirty: bool, closed: bool) { i64::from(dirty && !closed) }
);
plan!(
    /// Drain catch, pre-snapshot: 0 continue (newer epoch), 1 take live
    /// snapshot, 2 suppress dirty and report.
    mp_drain_catch_pre(epoch_eq: bool, dirty: bool, closed: bool) {
        if !epoch_eq { 0 } else if dirty && !closed { 1 } else { 2 }
    }
);
plan!(
    /// Drain catch, post-snapshot: 0 continue (newer authority), 1 suppress
    /// and report. A snapshot throw is suppressed (equality flags guarded
    /// false by Dart when it threw).
    mp_drain_catch(epoch_eq: bool, nonce_eq: bool, revision_eq: bool, enabled_eq: bool, snapshot_threw: bool) {
        if snapshot_threw && (nonce_eq || revision_eq || enabled_eq) { return -1; }
        if !epoch_eq || (!snapshot_threw && !(nonce_eq && revision_eq && enabled_eq)) { 0 } else { 1 }
    }
);
plan!(
    /// `_current` stage 1: 0 false before snapshot, 1 take snapshot.
    mp_current_stage(closed: bool, epoch_eq: bool) { i64::from(!closed && epoch_eq) }
);
plan!(
    /// `_current` final verdict over guarded equality flags.
    mp_current_final(closed: bool, epoch_eq: bool, cred_ok: bool, live_enabled: bool, scope_ok: bool, has_conn: bool, pending_mutation: bool, binding_eq: bool, installation_eq: bool, nonce_eq: bool, generation_eq: bool, scope_eq: bool, revision_eq: bool) {
        if (binding_eq || pending_mutation) && !has_conn { return -1; }
        if scope_ok && !live_enabled { return -1; }
        i64::from(!closed && epoch_eq && cred_ok && live_enabled && scope_ok && has_conn
            && !pending_mutation && binding_eq && installation_eq && nonce_eq
            && generation_eq && scope_eq && revision_eq)
    }
);
plan!(
    /// One revocation record: 0 continue, 1 return (closed/newer epoch),
    /// 2 attempt revoke. Conn flags are guarded: only computed when the
    /// credential check passed and the epoch is still current.
    mp_revocation_plan(cred_ok: bool, closed: bool, epoch_eq: bool, has_conn: bool, pending_mutation: bool, binding_eq: bool) {
        if binding_eq && !has_conn { return -1; }
        if (!cred_ok || closed || !epoch_eq) && has_conn { return -1; }
        if !cred_ok { 0 }
        else if closed || !epoch_eq { 1 }
        else if !has_conn || pending_mutation || !binding_eq { 0 } else { 2 }
    }
);
plan!(
    /// Refresh pre-credential state: 0 off, 1 off with revocations pending,
    /// 2 enabled, continue to credential check.
    mp_refresh_state(enabled: bool, pending_revocations: i64) {
        if pending_revocations < 0 { return -1; }
        if enabled { 2 } else if pending_revocations > 0 { 1 } else { 0 }
    }
);
plan!(
    /// Refresh connection verdict after credential await: 0 return (cred
    /// failed), 1 return (closed/newer epoch), 2 return (mutation pending),
    /// 3 disable (connection removed/edited), 4 proceed with client.
    mp_refresh_conn(cred_ok: bool, closed: bool, epoch_eq: bool, has_conn: bool, pending_mutation: bool, binding_eq: bool) {
        if binding_eq && !has_conn { return -1; }
        if (!cred_ok || closed || !epoch_eq) && has_conn { return -1; }
        if pending_mutation && !has_conn { return -1; }
        if !cred_ok { 0 }
        else if closed || !epoch_eq { 1 }
        else if pending_mutation { 2 }
        else if !has_conn || !binding_eq { 3 } else { 4 }
    }
);
plan!(
    /// Registration step by stage (0 initial, 1 after recovery, 2 after
    /// register): 0 throw state error, 1 pending endpoint return, 2 recover
    /// registration, 3 register, 4 confirm challenges, 5 final status.
    mp_reg_step(stage: i64, has_error: bool, endpoint_null: bool, active_true: bool, needs_recovery: bool, generation_zero: bool) {
        if !(0..=2).contains(&stage) { return -1; }
        if stage == 0 && has_error { return 0; }
        if stage == 0 && endpoint_null { return 1; }
        if stage == 0 && !active_true && needs_recovery { return 2; }
        if stage <= 1 && generation_zero { return 3; }
        if stage <= 2 && !active_true { return 4; }
        5
    }
);
plan!(
    /// 0 throw invalid registration response, 1 accept generation.
    mp_register_resp(generation_is_int: bool, generation: i64, status_pending: bool, nonce_eq: bool, revision_eq: bool) {
        if generation != 0 && !generation_is_int { return -1; }
        i64::from(generation_is_int && generation > 0 && status_pending && nonce_eq && revision_eq)
    }
);
plan!(
    /// 0 no recovery, 1 recover. One expired matching challenge forces
    /// recovery even beside a live proof; pending_until only decides when
    /// present, otherwise absence of a live proof means recovery.
    mp_needs_recovery(attempt: bool, generation_zero: bool, has_expired: bool, has_live_proof: bool, pending_until_is_int: bool, pending_until_le_now: bool) {
        if pending_until_le_now && !pending_until_is_int { return -1; }
        if attempt { return 1; }
        if generation_zero { return 0; }
        if has_expired { return 1; }
        if pending_until_is_int { return i64::from(pending_until_le_now); }
        i64::from(!has_live_proof)
    }
);
plan!(
    /// One challenge hint: 0 skip, 1 begin confirmation.
    mp_challenge_plan(generation_eq: bool, nonce_eq: bool, expires_is_int: bool, expires_le_now: bool) {
        if expires_le_now && !expires_is_int { return -1; }
        i64::from(generation_eq && nonce_eq && expires_is_int && !expires_le_now)
    }
);
plan!(
    /// 0 throw not confirmed, 1 activate.
    mp_confirm_resp(status_active: bool, generation_is_int: bool, generation_eq: bool) {
        if generation_eq && !generation_is_int { return -1; }
        i64::from(status_active && generation_is_int && generation_eq)
    }
);
plan!(
    /// Events page gate (cap 100): 0 throw incomplete, 1 throw cursor did
    /// not advance, 2 fetch page.
    mp_events_page(page: i64, cursor_new: bool) {
        if page < 0 { return -1; }
        if page >= 100 { 0 } else if !cursor_new { 1 } else { 2 }
    }
);
plan!(
    /// Events response: 0 throw invalid, 1 return reconciled, 2 next page.
    mp_events_resp(events_is_list: bool, has_more_is_bool: bool, has_more: bool) {
        if has_more && !has_more_is_bool { return -1; }
        if !events_is_list || !has_more_is_bool { 0 }
        else if has_more { 2 } else { 1 }
    }
);
plan!(
    /// One event row: 0 skip, 1 accept. Expiry double stays Dart: only the
    /// already-computed <= now flag crosses.
    mp_event_accept(id_valid: bool, session_valid: bool, scope_explicit: bool, session_in_scope: bool, kind_valid: bool, expires_is_num: bool, expires_le_now: bool) {
        if session_in_scope && !scope_explicit { return -1; }
        if expires_le_now && !expires_is_num { return -1; }
        i64::from(id_valid && session_valid && (!scope_explicit || session_in_scope)
            && kind_valid && expires_is_num && !expires_le_now)
    }
);
plan!(
    /// Tap preliminary (Dart already nulled the tap): 0 return null,
    /// 1 verify current authority.
    mp_tap_plan(has_tap: bool, nonce_eq: bool, revision_eq: bool, generation_eq: bool, expires_is_num: bool, expires_le_now: bool) {
        if expires_le_now && !expires_is_num { return -1; }
        if !has_tap && (nonce_eq || revision_eq || generation_eq) { return -1; }
        i64::from(has_tap && nonce_eq && revision_eq && generation_eq && expires_is_num && !expires_le_now)
    }
);
plan!(
    /// Tap final: 0 return null, 1 build route.
    mp_tap_final(current_ok: bool, event_found: bool, has_conn: bool, prefs_enabled: bool, kind_enabled: bool) {
        if kind_enabled && !event_found { return -1; }
        i64::from(current_ok && event_found && has_conn && prefs_enabled && kind_enabled)
    }
);
plan!(
    /// Kind switch: exactly one kind flag may be set.
    mp_kind_enabled(is_turn_done: bool, is_turn_error: bool, is_input: bool, turn_done_enabled: bool, turn_error_enabled: bool, input_enabled: bool) {
        if i64::from(is_turn_done) + i64::from(is_turn_error) + i64::from(is_input) > 1 { return -1; }
        i64::from((is_turn_done && turn_done_enabled)
            || (is_turn_error && turn_error_enabled)
            || (is_input && input_enabled))
    }
);
plan!(
    /// Route currency recheck; expiry flag computed in Dart (double).
    mp_route_current(current_ok: bool, prefs_enabled: bool, kind_enabled: bool, expires_gt_now: bool) {
        i64::from(current_ok && prefs_enabled && kind_enabled && expires_gt_now)
    }
);
plan!(
    /// Error message code: 0 allow-notifications, 1 format, 2 transport
    /// unavailable, 3 transport choice, 4 transport missing, 5 companion
    /// unavailable (404), 6 server denied (401/403), 7 not ready.
    mp_message_code(is_state: bool, msg_eq: bool, is_format: bool, is_platform: bool, code_unavailable: bool, code_choice: bool, code_missing: bool, is_dashboard: bool, status: i64) {
        let types = i64::from(is_state) + i64::from(is_format)
            + i64::from(is_platform) + i64::from(is_dashboard);
        if types > 1 { return -1; }
        if msg_eq && !is_state { return -1; }
        if (code_unavailable || code_choice || code_missing) && !is_platform { return -1; }
        if i64::from(code_unavailable) + i64::from(code_choice) + i64::from(code_missing) > 1 { return -1; }
        if status != 0 && !is_dashboard { return -1; }
        if is_state && msg_eq { 0 }
        else if is_format { 1 }
        else if is_platform && code_unavailable { 2 }
        else if is_platform && code_choice { 3 }
        else if is_platform && code_missing { 4 }
        else if is_dashboard && status == 404 { 5 }
        else if is_dashboard && (status == 401 || status == 403) { 6 }
        else { 7 }
    }
);
plan!(
    /// Disable native call gate (local state already cleared):
    /// 0 return, 1 call native disable then refresh.
    mp_disable_gate(supported: bool, closed: bool) { i64::from(supported && !closed) }
);
plan!(
    /// Lifecycle: 0 ignore, 1 refresh on resume.
    mp_lifecycle(resumed: bool) { i64::from(resumed) }
);
plan!(
    /// Enable finally-block: 0 leave enabling marker, 1 clear it;
    /// bit 2 (value 2) additionally notify when not closed.
    mp_enable_finally(epoch_eq: bool, closed: bool) {
        if !epoch_eq { 0 } else if closed { 1 } else { 3 }
    }
);
plan!(
    /// Enable catch snapshot adoption: 0 keep state, 1 adopt live snapshot.
    mp_enable_catch(current_before: bool, current_after: bool) {
        if current_after && !current_before { return -1; }
        i64::from(current_before && current_after)
    }
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn state_and_kinds_masks() {
        // active requires enabled (quirk), input bit expands in Dart.
        assert_eq!(mp_state_mask(false, true, true, 2), 0b1100);
        assert_eq!(mp_state_mask(true, true, false, 0), 0b0011);
        assert_eq!(mp_state_mask(true, false, false, -1), -1);
        assert_eq!(mp_kinds_mask(true, false, true, true), 0b1101);
    }

    #[test]
    fn gates_and_current() {
        assert_eq!(mp_init_plan(false, false), 0);
        assert_eq!(mp_init_plan(true, true), 1);
        assert_eq!(mp_enable_gate(true, false), 0);
        assert_eq!(mp_enable_current(false, true, true, true, true), 1);
        assert_eq!(mp_enable_current(false, true, true, false, true), -1);
        assert_eq!(mp_availability_gate(true, false, true, false), 0);
        assert_eq!(mp_retry_plan(true, false, true, false, true), 2);
        assert_eq!(mp_retry_plan(true, false, false, true, true), 1);
        assert_eq!(mp_refresh_gate(true, false, true), 1);
        assert_eq!(mp_drain_catch_pre(true, true, false), 1);
        // Snapshot throw suppresses; live mismatch continues.
        assert_eq!(mp_drain_catch(true, false, false, false, true), 1);
        assert_eq!(mp_drain_catch(true, false, true, true, false), 0);
        assert_eq!(mp_drain_catch(false, true, true, true, false), 0);
    }

    #[test]
    fn refresh_and_registration() {
        assert_eq!(mp_revocation_plan(false, false, true, false, false, false), 0);
        assert_eq!(mp_revocation_plan(true, true, true, false, false, false), 1);
        assert_eq!(mp_revocation_plan(true, false, true, true, false, true), 2);
        assert_eq!(mp_refresh_state(false, 1), 1);
        assert_eq!(mp_refresh_conn(true, false, true, false, false, false), 3);
        assert_eq!(mp_refresh_conn(true, false, true, true, true, true), 2);
        assert_eq!(mp_reg_step(0, true, true, false, true, true), 0);
        assert_eq!(mp_reg_step(0, false, false, false, true, true), 2);
        assert_eq!(mp_reg_step(1, false, false, false, true, true), 3);
        assert_eq!(mp_reg_step(2, false, false, false, false, false), 4);
        assert_eq!(mp_reg_step(2, false, false, true, false, false), 5);
        assert_eq!(mp_reg_step(3, false, false, true, false, false), -1);
        assert_eq!(mp_register_resp(true, 0, true, true, true), 0);
        assert_eq!(mp_register_resp(true, 2, true, true, true), 1);
        // One expired challenge forces recovery beside a live proof.
        assert_eq!(mp_needs_recovery(false, false, true, true, true, false), 1);
        assert_eq!(mp_needs_recovery(false, true, true, false, false, false), 0);
        assert_eq!(mp_needs_recovery(false, false, false, true, false, false), 0);
        assert_eq!(mp_needs_recovery(false, false, false, false, false, false), 1);
        assert_eq!(mp_challenge_plan(true, true, true, true), 0);
        assert_eq!(mp_confirm_resp(true, true, false), 0);
    }

    #[test]
    fn events_tap_message() {
        assert_eq!(mp_events_page(99, true), 2);
        assert_eq!(mp_events_page(100, true), 0);
        assert_eq!(mp_events_page(0, false), 1);
        assert_eq!(mp_events_resp(true, true, false), 1);
        assert_eq!(mp_event_accept(true, true, true, false, true, true, false), 0);
        assert_eq!(mp_event_accept(true, true, false, false, true, true, false), 1);
        assert_eq!(mp_tap_plan(false, false, false, false, false, false), 0);
        assert_eq!(mp_tap_final(true, true, true, true, false), 0);
        assert_eq!(mp_kind_enabled(false, false, true, false, false, true), 1);
        assert_eq!(mp_kind_enabled(true, true, false, true, true, false), -1);
        assert_eq!(mp_message_code(false, false, false, false, false, false, false, true, 403), 6);
        assert_eq!(mp_message_code(true, true, true, false, false, false, false, false, 0), -1);
        assert_eq!(mp_disable_gate(true, true), 0);
        assert_eq!(mp_lifecycle(true), 1);
        assert_eq!(mp_enable_finally(true, false), 3);
        assert_eq!(mp_enable_catch(true, false), 0);
        assert_eq!(mp_current_final(false, true, true, true, true, true, false, true, true, true, true, true, true), 1);
        assert_eq!(mp_route_current(true, true, true, false), 0);
    }
}
