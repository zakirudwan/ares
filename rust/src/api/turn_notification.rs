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
