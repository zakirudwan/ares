//! Pure decisions from `turn_notification_service.dart`. Only flags, codes
//! and counts cross the bridge; ids, titles, content and secrets stay in Dart.

/// Turn gate: kind off 0, throttled 1, proceed 2.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_turn_gate_code(kind_enabled: bool, throttled_guarded: bool) -> i64 {
    if !kind_enabled {
        0
    } else if throttled_guarded {
        1
    } else {
        2
    }
}

/// Sound mask: bit0 android sound, bit1 audible, bit2 linux sound,
/// bit3 suppress linux sound.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_details_sound_mask(
    audible: bool,
    android_raw_present: bool,
    linux_theme_present: bool,
) -> i64 {
    i64::from(audible && android_raw_present)
        | (i64::from(audible) << 1)
        | (i64::from(audible && linux_theme_present) << 2)
        | (i64::from(!audible) << 3)
}

/// Interruption code: passive 0, time sensitive 1, active 2.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_interruption_code(silent: bool, importance_high: bool) -> i64 {
    if silent {
        0
    } else if importance_high {
        1
    } else {
        2
    }
}

/// Importance pair code: high 0, low 1, default 2.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_importance_pair_code(is_high: bool, is_low: bool) -> i64 {
    if is_high {
        0
    } else if is_low {
        1
    } else {
        2
    }
}

/// Choice label code: mail 0, reminder 1, silent 2, raw suffix 3.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_choice_label_code(is_mail: bool, is_reminder: bool, is_silent: bool) -> i64 {
    if is_mail {
        0
    } else if is_reminder {
        1
    } else if is_silent {
        2
    } else {
        3
    }
}

/// Ensure permission code: return 0, request 1, refresh 2, none 3.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_ensure_permission_code(
    initialized: bool,
    request_permission: bool,
    permission_requested: bool,
    refresh_permission: bool,
) -> i64 {
    if !initialized {
        0
    } else if request_permission && !permission_requested {
        1
    } else if refresh_permission {
        2
    } else {
        3
    }
}

/// Ongoing show code: uninitialized 0, cancel 1, no prefs 2, proceed 3.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_ongoing_show_code(
    initialized: bool,
    enabled: bool,
    permission_granted: bool,
    prefs_present: bool,
) -> i64 {
    if !initialized {
        0
    } else if !enabled || !permission_granted {
        1
    } else if !prefs_present {
        2
    } else {
        3
    }
}

/// Turn payload mask: bit0 session, bit1 connection, bit2 origin.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_turn_payload_mask(
    session_nonempty: bool,
    connection_nonempty: bool,
    origin_present: bool,
) -> i64 {
    i64::from(session_nonempty)
        | (i64::from(connection_nonempty) << 1)
        | (i64::from(origin_present) << 2)
}

/// Enrich payload code: no origin 0, origin only 1, merge 2, verbatim 3.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_enrich_payload_code(
    origin_present: bool,
    payload_nonempty: bool,
    decoded_is_map: bool,
) -> i64 {
    if !origin_present {
        0
    } else if !payload_nonempty {
        1
    } else if decoded_is_map {
        2
    } else {
        3
    }
}

/// A kind alert is throttled.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_kind_throttle_gate(only_alert_once: bool, throttled_guarded: bool) -> bool {
    !only_alert_once && throttled_guarded
}

/// Refuse a conversation target.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn tn_conversation_target_refused(
    android: bool,
    session_present: bool,
    session_nonempty: bool,
    session_is_new: bool,
    mutation_current_guarded: bool,
) -> bool {
    !android
        || !session_present
        || !session_nonempty
        || session_is_new
        || !mutation_current_guarded
}

/// A conversation target is still current.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_target_current(
    mutation_current: bool,
    saved_present: bool,
    binding_matches_guarded: bool,
) -> bool {
    mutation_current && saved_present && binding_matches_guarded
}

/// Conversation entry code: ordinary 0, disabled 1, changed 2, ticket 3.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_conversation_entry_code(
    target_present: bool,
    android: bool,
    kind_enabled_guarded: bool,
    target_current_guarded: bool,
) -> i64 {
    if !target_present || !android {
        0
    } else if !kind_enabled_guarded {
        1
    } else if !target_current_guarded {
        2
    } else {
        3
    }
}

/// Refuse a conversation ticket.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_conversation_ticket_refused(
    ticket_present: bool,
    target_current_guarded: bool,
) -> bool {
    !ticket_present || !target_current_guarded
}

/// A conversation post is unavailable.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_post_conversation_unavailable(android: bool, owner_available: bool) -> bool {
    !android || !owner_available
}

/// A conversation post handled the alert.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_conversation_handled(conversation_present: bool, post_unavailable: bool) -> bool {
    conversation_present && !post_unavailable
}

/// Permission platform code: android 0, ios 1, macos 2, none 3.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_permission_platform_code(
    android_present: bool,
    ios_present: bool,
    macos_present: bool,
) -> i64 {
    if android_present {
        0
    } else if ios_present {
        1
    } else if macos_present {
        2
    } else {
        3
    }
}

/// Darwin permission is granted.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_darwin_permission_granted(enabled: bool, provisional_enabled: bool) -> bool {
    enabled || provisional_enabled
}

/// Authorization drain is still needed.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_auth_drain_needed(satisfied: i64, demand: i64) -> bool {
    satisfied < demand
}

/// Apply a passive authorization result.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_auth_apply(
    revision: i64,
    current_revision: i64,
    demand: i64,
    current_demand: i64,
) -> bool {
    revision == current_revision && demand == current_demand
}

/// A throttle entry has expired.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_throttle_expired(age_ms: i64) -> bool {
    age_ms >= 1000
}

/// An attempt succeeded.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_attempt_succeeded(is_posted: bool, is_opened: bool, is_focused: bool) -> bool {
    is_posted || is_opened || is_focused
}

/// Attempt reference mask: bit0 id, bit1 error.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_attempt_reference_mask(id_present: bool, error_present: bool) -> i64 {
    i64::from(id_present) | (i64::from(error_present) << 1)
}

/// Error class code: platform 0, platform hresult 1, known state 2, other 3.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_error_class_code(
    is_platform_exception: bool,
    hresult_present: bool,
    is_state_error: bool,
    known_state_error: bool,
) -> i64 {
    if is_platform_exception {
        if hresult_present {
            1
        } else {
            0
        }
    } else if is_state_error && known_state_error {
        2
    } else {
        3
    }
}

/// Approval choice code: once 0, deny 1, none 2.
#[flutter_rust_bridge::frb(sync)]
pub fn tn_approval_choice_code(is_approve: bool, is_reject: bool) -> i64 {
    if is_approve {
        0
    } else if is_reject {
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
        assert_eq!(tn_turn_gate_code(false, false), 0);
        assert_eq!(tn_turn_gate_code(true, true), 1);
        assert_eq!(tn_turn_gate_code(true, false), 2);
        assert_eq!(tn_details_sound_mask(true, true, false), 3);
        assert_eq!(tn_details_sound_mask(false, true, true), 8);
        assert_eq!(tn_interruption_code(true, true), 0);
        assert_eq!(tn_interruption_code(false, true), 1);
        assert_eq!(tn_interruption_code(false, false), 2);
        assert_eq!(tn_importance_pair_code(true, false), 0);
        assert_eq!(tn_importance_pair_code(false, true), 1);
        assert_eq!(tn_importance_pair_code(false, false), 2);
        assert_eq!(tn_choice_label_code(false, false, false), 3);
        assert_eq!(tn_ensure_permission_code(false, true, false, true), 0);
        assert_eq!(tn_ensure_permission_code(true, true, false, true), 1);
        assert_eq!(tn_ensure_permission_code(true, true, true, true), 2);
        assert_eq!(tn_ensure_permission_code(true, false, false, false), 3);
        assert_eq!(tn_ongoing_show_code(false, true, true, true), 0);
        assert_eq!(tn_ongoing_show_code(true, false, true, true), 1);
        assert_eq!(tn_ongoing_show_code(true, true, true, false), 2);
        assert_eq!(tn_ongoing_show_code(true, true, true, true), 3);
        assert_eq!(tn_turn_payload_mask(true, false, true), 5);
        assert_eq!(tn_enrich_payload_code(false, true, true), 0);
        assert_eq!(tn_enrich_payload_code(true, false, false), 1);
        assert_eq!(tn_enrich_payload_code(true, true, true), 2);
        assert_eq!(tn_enrich_payload_code(true, true, false), 3);
        assert!(tn_kind_throttle_gate(false, true));
        assert!(!tn_kind_throttle_gate(true, true));
    }

    #[test]
    fn conversation_and_misc() {
        assert!(tn_conversation_target_refused(
            true, true, true, true, true
        ));
        assert!(!tn_conversation_target_refused(
            true, true, true, false, true
        ));
        assert!(tn_target_current(true, true, true));
        assert!(!tn_target_current(true, false, false));
        assert_eq!(tn_conversation_entry_code(false, true, false, false), 0);
        assert_eq!(tn_conversation_entry_code(true, true, false, false), 1);
        assert_eq!(tn_conversation_entry_code(true, true, true, false), 2);
        assert_eq!(tn_conversation_entry_code(true, true, true, true), 3);
        assert!(tn_conversation_ticket_refused(false, false));
        assert!(!tn_conversation_ticket_refused(true, true));
        assert!(tn_post_conversation_unavailable(false, true));
        assert!(tn_conversation_handled(true, false));
        assert_eq!(tn_permission_platform_code(false, true, true), 1);
        assert_eq!(tn_permission_platform_code(false, false, false), 3);
        assert!(tn_darwin_permission_granted(false, true));
        assert!(tn_auth_drain_needed(1, 2));
        assert!(tn_auth_apply(1, 1, 2, 2));
        assert!(!tn_auth_apply(1, 2, 2, 2));
        assert!(tn_throttle_expired(1000));
        assert!(!tn_throttle_expired(999));
        assert!(tn_attempt_succeeded(false, true, false));
        assert_eq!(tn_attempt_reference_mask(true, true), 3);
        assert_eq!(tn_error_class_code(true, false, false, false), 0);
        assert_eq!(tn_error_class_code(true, true, false, false), 1);
        assert_eq!(tn_error_class_code(false, false, true, true), 2);
        assert_eq!(tn_error_class_code(false, false, true, false), 3);
        assert_eq!(tn_approval_choice_code(true, false), 0);
        assert_eq!(tn_approval_choice_code(false, true), 1);
        assert_eq!(tn_approval_choice_code(false, false), 2);
    }
}

// TN2 lifecycle plans: flag/count/code only across the bridge;
// text, ids, tokens, paths and doubles stay in Dart. -1 = decline.
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_init_plan(
    initialized: bool,
    initializing: bool,
    parked_automotive: bool,
    sink_ok: bool,
) -> i32 {
    if parked_automotive {
        2
    } else if initialized || initializing {
        0
    } else if !sink_ok {
        3
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_prune_channels_plan(
    is_cleaner: bool,
    choice_changed: bool,
    suffix_is_keep: bool,
    delete_ok: bool,
) -> i32 {
    let _ = choice_changed;
    (if is_cleaner && !suffix_is_keep { 1 } else { 0 })
        | (if suffix_is_keep { 2 } else { 0 })
        | (if delete_ok { 0 } else { 4 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_permission_plan(
    granted_known: bool,
    granted: bool,
    request_in_flight: bool,
    parked: bool,
) -> i32 {
    let _ = granted;
    if parked {
        3
    } else if request_in_flight {
        2
    } else if granted_known {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_refresh_auth_plan(
    initialized: bool,
    request_present: bool,
    demand_after_snapshot: bool,
    refreshing: bool,
) -> i32 {
    if !initialized {
        0
    } else if request_present {
        3
    } else if demand_after_snapshot {
        2
    } else if refreshing {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_show_gate_plan(throttled: bool, enabled: bool, parked: bool, superseded: bool) -> i32 {
    // Parked-automotive is fenced at init/post in HEAD, not at this gate;
    // dropping here would change the recorded attempt.
    let _ = parked;
    if superseded || !enabled {
        0
    } else if throttled {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_conversation_fallback_plan(
    owner_present: bool,
    owner_accepted: bool,
    throttled: bool,
    superseded: bool,
    replies_off: bool,
) -> i32 {
    if replies_off || throttled || superseded {
        2
    } else if owner_present && owner_accepted {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_post_plan(
    initialized: bool,
    init_ok: bool,
    show_threw: bool,
    superseded_after: bool,
) -> i32 {
    if superseded_after {
        2
    } else if !initialized || !init_ok || show_threw {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_cancel_plan(parked: bool, flight_same_id: bool, has_sink: bool) -> i32 {
    let _ = has_sink;
    if parked {
        2
    } else if flight_same_id {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_ongoing_queue_plan(queue_busy: bool, orphan_count: i64, persist_ok: bool) -> i32 {
    if orphan_count < 0 {
        return -1;
    }
    (if queue_busy { 0 } else { 1 })
        | (if orphan_count > 0 { 2 } else { 0 })
        | (if persist_ok { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_attempt_log_plan(attempt_count: i64, cap: i64, write_ok: bool) -> i32 {
    if cap <= 0 || attempt_count < 0 {
        -1
    } else if !write_ok {
        2
    } else if attempt_count >= cap {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_channel_plan(kind_code: i64, importance_code: i64) -> i32 {
    if !(0..=6).contains(&kind_code) || !(0..=2).contains(&importance_code) {
        return -1;
    }
    let channel = match kind_code {
        0 | 1 => 0,
        2 | 3 => 1,
        4 => 2,
        _ => 3,
    };
    channel * 4 + importance_code as i32
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_launch_response_plan(has_response: bool, route_known: bool, already_taken: bool) -> i32 {
    if already_taken {
        2
    } else if !has_response || !route_known {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_cancel_all_plan(parked: bool, ongoing_count: i64, fence_ok: bool) -> i32 {
    if ongoing_count < 0 {
        return -1;
    }
    (if fence_ok { 1 } else { 0 })
        | (if parked { 0 } else { 2 })
        | (if ongoing_count > 0 { 4 } else { 0 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn tn2_error_class_plan(is_timeout: bool, is_platform: bool, is_format: bool) -> i32 {
    if is_timeout {
        0
    } else if is_platform {
        1
    } else if is_format {
        2
    } else {
        3
    }
}
#[cfg(test)]
mod tn2_batch_tests {
    use super::*;
    #[test]
    fn tn2_plans_match_spec() {
        assert_eq!(tn2_init_plan(true, false, false, true), 0);
        assert_eq!(tn2_init_plan(false, true, false, true), 0);
        assert_eq!(tn2_init_plan(false, false, false, true), 1);
        assert_eq!(tn2_init_plan(false, false, true, true), 2);
        assert_eq!(tn2_init_plan(false, false, false, false), 3);
        assert_eq!(tn2_prune_channels_plan(true, false, false, true), 1);
        assert_eq!(tn2_prune_channels_plan(true, true, true, true), 2);
        assert_eq!(tn2_prune_channels_plan(true, false, false, false), 5);
        assert_eq!(tn2_prune_channels_plan(false, false, false, true), 0);
        assert_eq!(tn2_permission_plan(true, true, false, false), 0);
        assert_eq!(tn2_permission_plan(false, false, false, false), 1);
        assert_eq!(tn2_permission_plan(false, false, true, false), 2);
        assert_eq!(tn2_permission_plan(true, true, true, true), 3);
        assert_eq!(tn2_refresh_auth_plan(false, false, false, false), 0);
        assert_eq!(tn2_refresh_auth_plan(true, false, false, false), 1);
        assert_eq!(tn2_refresh_auth_plan(true, false, true, false), 2);
        assert_eq!(tn2_refresh_auth_plan(true, true, true, false), 3);
        assert_eq!(tn2_show_gate_plan(false, false, false, false), 0);
        assert_eq!(tn2_show_gate_plan(true, true, false, false), 1);
        assert_eq!(tn2_show_gate_plan(false, true, false, false), 2);
        assert_eq!(tn2_show_gate_plan(false, true, true, true), 0);
        assert_eq!(
            tn2_conversation_fallback_plan(true, true, false, false, false),
            0
        );
        assert_eq!(
            tn2_conversation_fallback_plan(false, false, false, false, false),
            1
        );
        assert_eq!(
            tn2_conversation_fallback_plan(true, false, false, false, false),
            1
        );
        assert_eq!(
            tn2_conversation_fallback_plan(true, true, false, true, false),
            2
        );
        assert_eq!(
            tn2_conversation_fallback_plan(true, true, false, false, true),
            2
        );
        assert_eq!(tn2_post_plan(true, true, false, false), 0);
        assert_eq!(tn2_post_plan(false, false, false, false), 1);
        assert_eq!(tn2_post_plan(true, true, true, false), 1);
        assert_eq!(tn2_post_plan(true, true, true, true), 2);
        assert_eq!(tn2_cancel_plan(false, false, true), 0);
        assert_eq!(tn2_cancel_plan(false, true, true), 1);
        assert_eq!(tn2_cancel_plan(true, true, true), 2);
        assert_eq!(tn2_ongoing_queue_plan(false, 0, false), 1);
        assert_eq!(tn2_ongoing_queue_plan(true, 2, true), 6);
        assert_eq!(tn2_ongoing_queue_plan(false, -1, false), -1);
        assert_eq!(tn2_attempt_log_plan(1, 50, true), 0);
        assert_eq!(tn2_attempt_log_plan(50, 50, true), 1);
        assert_eq!(tn2_attempt_log_plan(1, 50, false), 2);
        assert_eq!(tn2_attempt_log_plan(1, 0, true), -1);
        assert_eq!(tn2_channel_plan(0, 2), 2);
        assert_eq!(tn2_channel_plan(2, 1), 5);
        assert_eq!(tn2_channel_plan(4, 0), 8);
        assert_eq!(tn2_channel_plan(6, 1), 13);
        assert_eq!(tn2_channel_plan(7, 1), -1);
        assert_eq!(tn2_channel_plan(0, 3), -1);
        assert_eq!(tn2_launch_response_plan(true, true, false), 0);
        assert_eq!(tn2_launch_response_plan(false, false, false), 1);
        assert_eq!(tn2_launch_response_plan(true, true, true), 2);
        assert_eq!(tn2_cancel_all_plan(false, 2, true), 7);
        assert_eq!(tn2_cancel_all_plan(true, 0, true), 1);
        assert_eq!(tn2_cancel_all_plan(false, -1, true), -1);
        assert_eq!(tn2_error_class_plan(true, false, false), 0);
        assert_eq!(tn2_error_class_plan(false, true, false), 1);
        assert_eq!(tn2_error_class_plan(false, false, true), 2);
        assert_eq!(tn2_error_class_plan(false, false, false), 3);
    }
}
