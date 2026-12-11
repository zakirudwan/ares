//! Pure decisions from `main_page.dart`. Only flags, codes and counts
//! cross the bridge; ids, titles, content and secrets stay in Dart.

/// Take the cold start.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_cold_start(cold: bool, widget_cold: bool) -> bool {
    cold && widget_cold
}

/// An external action is present.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_external_proceed(share_present: bool, quick: bool) -> bool {
    share_present || quick
}

/// Refuse an open request for another connection or profile.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_open_request_refused(
    request_present: bool,
    same_connection: bool,
    has_profile: bool,
    profile_matches: bool,
) -> bool {
    !request_present || !same_connection || (has_profile && !profile_matches)
}

/// Toast target code: no target 0, leave intact 1, clear and refuse 2,
/// clear and open 3.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_toast_target_code(
    target_present: bool,
    matches_exact: bool,
    resolve_present: bool,
) -> i64 {
    if !target_present {
        0
    } else if !matches_exact {
        if resolve_present {
            1
        } else {
            2
        }
    } else if resolve_present {
        3
    } else {
        2
    }
}

/// Refuse when origin authority does not match.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_origin_refused(
    binding_present: bool,
    mutation_present: bool,
    matches_origin: bool,
) -> bool {
    (binding_present || mutation_present) && !matches_origin
}

/// Created mask: bit0 current id, bit1 cache, bit2 refresh.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_bind_created_mask(mounted: bool, same_chat: bool, stored_nonempty: bool) -> i64 {
    (i64::from(mounted && same_chat))
        | (i64::from(mounted && stored_nonempty) << 1)
        | (i64::from(mounted) << 2)
}

/// A deep-link action applies to this connection.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_launch_action(link_present: bool, ignored: bool, for_connection: bool) -> bool {
    link_present && !ignored && for_connection
}

/// A notification answer applies to this connection.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_answering(answer_present: bool, current_for: bool) -> bool {
    answer_present && current_for
}

/// Landing code: landing 0, adopt parked 1, open 2.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn mp_landing_code(
    cold_start: bool,
    requested_present: bool,
    action: bool,
    external: bool,
    answering: bool,
    parked_present: bool,
) -> i64 {
    if cold_start && !requested_present && !action && !external && !answering && !parked_present {
        0
    } else if !requested_present && !action && !external && !answering && parked_present {
        1
    } else {
        2
    }
}

/// Launch id code: launch session 0, requested 1, answering 2, none 3.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_launch_id_code(
    cold_start: bool,
    action: bool,
    external: bool,
    answering: bool,
    requested_present: bool,
) -> i64 {
    if !cold_start && !action && !external && !answering {
        0
    } else if requested_present {
        1
    } else if answering {
        2
    } else {
        3
    }
}

/// In sight while resumed, or inactive off Windows.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_foreground(resumed: bool, inactive: bool, windows: bool) -> bool {
    resumed || (!windows && inactive)
}

/// Lifecycle mask: bit0 left sight with chat, bit1 notify background,
/// bit2 back in sight, bit3 foreground refresh.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_lifecycle_mask(foreground: bool, was_foreground: bool, chat_present: bool) -> i64 {
    (i64::from(!foreground && was_foreground && chat_present))
        | (i64::from(!foreground && was_foreground) << 1)
        | (i64::from(foreground && !was_foreground) << 2)
        | (i64::from(foreground) << 3)
}

/// Park old code: none 0, cache 1, dispose 2.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_park_old_code(old_present: bool, same_chat: bool, old_id_nonempty: bool) -> i64 {
    if !old_present || same_chat {
        0
    } else if old_id_nonempty {
        1
    } else {
        2
    }
}

/// Abort the background re-check.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_notify_bg_abort(
    mounted: bool,
    foreground: bool,
    turn_same: bool,
    retained: bool,
) -> bool {
    !mounted || foreground || !turn_same || retained
}

/// Refuse posting a request notification before parsing it.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn mp_notify_gate(
    foreground: bool,
    mounted: bool,
    retained: bool,
    posted: bool,
    notified: bool,
    open_present: bool,
) -> bool {
    foreground || !mounted || retained || posted || notified || !open_present
}

/// The request still needs its notification.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn mp_still_needed(
    mounted: bool,
    foreground: bool,
    turn_same: bool,
    retained: bool,
    same_gateway: bool,
    windows: bool,
    mutation_current: bool,
    awaits: bool,
) -> bool {
    mounted
        && !foreground
        && turn_same
        && !retained
        && same_gateway
        && (!windows || mutation_current)
        && awaits
}

/// Answer gate: return 0, clear and return 1, wait 2, proceed 3.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_answer_gate(
    answer_present: bool,
    mounted: bool,
    current: bool,
    current_for: bool,
) -> i64 {
    if !answer_present || !mounted {
        0
    } else if !current {
        1
    } else if !current_for {
        2
    } else {
        3
    }
}

/// Answer pending code: return 0, clear pending 1, proceed 2.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_answer_pending_code(
    answering: bool,
    answer_present: bool,
    gateway_present: bool,
    current_for: bool,
    open_present: bool,
) -> i64 {
    if answering || !answer_present || !gateway_present {
        0
    } else if !current_for {
        1
    } else if !open_present {
        0
    } else {
        2
    }
}

/// Chat changed mask: bit0 cancel reply, bit1 sync activity.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_chat_changed_mask(
    running: bool,
    was_running: bool,
    stored_present: bool,
    mounted: bool,
) -> i64 {
    (i64::from(running && !was_running && stored_present)) | (i64::from(mounted) << 1)
}

/// Turn skip code: parked callback 0, foreground 1, interrupted 2, post 3.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_turn_skip_code(mounted: bool, foreground: bool, interrupted: bool) -> i64 {
    if !mounted {
        0
    } else if foreground {
        1
    } else if interrupted {
        2
    } else {
        3
    }
}

/// Turn body code: failed label 0, finished label 1, truncate 2, text 3.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_turn_body_code(text_nonempty: bool, failed: bool, text_len: i64) -> i64 {
    if !text_nonempty {
        if failed {
            0
        } else {
            1
        }
    } else if text_len > 180 {
        2
    } else {
        3
    }
}

/// Build a conversation target.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_conversation_gate(
    same_gateway: bool,
    mutation_current: bool,
    text_nonempty: bool,
) -> bool {
    same_gateway && mutation_current && text_nonempty
}

/// Search shortcut code: docked focus 0, drawer focus 1, open drawer 2.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_shortcut_search_code(expanded: bool, drawer_open: bool) -> i64 {
    if expanded {
        0
    } else if drawer_open {
        1
    } else {
        2
    }
}

/// Wait for the session list before judging a deep link.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_deeplink_wait(
    kind_session: bool,
    id_present: bool,
    sessions_present: bool,
    loading: bool,
    contains: bool,
) -> bool {
    kind_session && id_present && (!sessions_present || (loading && !contains))
}

/// Back code: return 0, close drawer 1, slash-or-open 2.
#[flutter_rust_bridge::frb(sync)]
pub fn mp_back_code(did_pop: bool, scaffold_present: bool, drawer_open: bool) -> i64 {
    if did_pop || !scaffold_present {
        0
    } else if drawer_open {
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
        assert!(mp_cold_start(true, true));
        assert!(!mp_cold_start(true, false));
        assert!(mp_external_proceed(false, true));
        assert!(mp_open_request_refused(true, true, true, false));
        assert!(!mp_open_request_refused(true, true, false, false));
        assert!(mp_origin_refused(true, false, false));
        assert!(!mp_origin_refused(false, false, false));
        assert!(mp_launch_action(true, false, true));
        assert!(mp_answering(true, true));
        assert!(mp_foreground(false, true, false));
        assert!(!mp_foreground(false, true, true));
        assert!(mp_notify_bg_abort(true, false, false, false));
        assert!(mp_notify_gate(false, true, false, false, false, false));
        assert!(mp_still_needed(
            true, false, true, false, true, false, false, true
        ));
        assert!(!mp_still_needed(
            true, false, true, false, true, true, false, true
        ));
        assert!(mp_conversation_gate(true, true, true));
        assert!(mp_deeplink_wait(true, true, true, true, false));
        assert!(!mp_deeplink_wait(true, true, true, true, true));
    }

    #[test]
    fn codes() {
        assert_eq!(mp_toast_target_code(false, false, false), 0);
        assert_eq!(mp_toast_target_code(true, false, true), 1);
        assert_eq!(mp_toast_target_code(true, false, false), 2);
        assert_eq!(mp_toast_target_code(true, true, true), 3);
        assert_eq!(mp_toast_target_code(true, true, false), 2);
        assert_eq!(mp_bind_created_mask(true, true, true), 7);
        assert_eq!(mp_bind_created_mask(true, false, false), 4);
        assert_eq!(mp_landing_code(true, false, false, false, false, false), 0);
        assert_eq!(mp_landing_code(false, false, false, false, false, true), 1);
        assert_eq!(mp_landing_code(true, true, false, false, false, false), 2);
        assert_eq!(mp_launch_id_code(false, false, false, false, true), 0);
        assert_eq!(mp_launch_id_code(true, false, false, true, true), 1);
        assert_eq!(mp_launch_id_code(true, false, false, true, false), 2);
        assert_eq!(mp_launch_id_code(true, false, false, false, false), 3);
        assert_eq!(mp_lifecycle_mask(false, true, true), 3);
        assert_eq!(mp_lifecycle_mask(true, false, false), 12);
        assert_eq!(mp_park_old_code(true, false, true), 1);
        assert_eq!(mp_park_old_code(true, false, false), 2);
        assert_eq!(mp_answer_gate(true, true, false, false), 1);
        assert_eq!(mp_answer_gate(true, true, true, false), 2);
        assert_eq!(mp_answer_gate(true, true, true, true), 3);
        assert_eq!(mp_answer_pending_code(false, true, true, false, true), 1);
        assert_eq!(mp_answer_pending_code(false, true, true, true, false), 0);
        assert_eq!(mp_answer_pending_code(false, true, true, true, true), 2);
        assert_eq!(mp_chat_changed_mask(true, false, true, true), 3);
        assert_eq!(mp_turn_skip_code(false, true, true), 0);
        assert_eq!(mp_turn_skip_code(true, false, true), 2);
        assert_eq!(mp_turn_body_code(false, true, 0), 0);
        assert_eq!(mp_turn_body_code(true, false, 181), 2);
        assert_eq!(mp_turn_body_code(true, false, 180), 3);
        assert_eq!(mp_shortcut_search_code(false, true), 1);
        assert_eq!(mp_back_code(false, true, false), 2);
    }
}

// MP2 lifecycle plans: flag/count/code only across the bridge;
// text, ids, tokens, paths and doubles stay in Dart. -1 = decline.
#[flutter_rust_bridge::frb(sync)]
pub fn mp2_open_request_plan(
    has_request: bool,
    scope_same: bool,
    chat_bound: bool,
    parked_active: bool,
) -> i32 {
    if !has_request || !scope_same {
        0
    } else if parked_active {
        2
    } else if !chat_bound {
        3
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mp2_external_action_plan(has_action: bool, chat_ready: bool, disposed: bool) -> i32 {
    if disposed || !has_action {
        2
    } else if !chat_ready {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mp2_notify_request_plan(
    still_needed: bool,
    identical_scope: bool,
    posted_present: bool,
) -> i32 {
    if still_needed && identical_scope {
        0
    } else if posted_present && !still_needed {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mp2_turn_activity_plan(running: bool, backgrounded: bool, has_request: bool) -> i32 {
    let _ = running;
    1 | (if backgrounded && has_request { 2 } else { 0 }) | (if backgrounded { 0 } else { 4 })
}
#[flutter_rust_bridge::frb(sync)]
pub fn mp2_back_plan(did_pop: bool, sidebar_open: bool, has_chat: bool) -> i32 {
    let _ = has_chat;
    if did_pop {
        0
    } else if sidebar_open {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mp2_destination_plan(
    same_destination: bool,
    has_settings_category: bool,
    chat_ready: bool,
) -> i32 {
    let _ = chat_ready;
    if same_destination && !has_settings_category {
        1
    } else if has_settings_category {
        2
    } else {
        0
    }
}
#[cfg(test)]
mod mp2_batch_tests {
    use super::*;
    #[test]
    fn mp2_plans_match_spec() {
        assert_eq!(mp2_open_request_plan(false, false, false, false), 0);
        assert_eq!(mp2_open_request_plan(true, true, true, false), 1);
        assert_eq!(mp2_open_request_plan(true, true, true, true), 2);
        assert_eq!(mp2_open_request_plan(true, true, false, false), 3);
        assert_eq!(mp2_external_action_plan(true, true, false), 0);
        assert_eq!(mp2_external_action_plan(true, false, false), 1);
        assert_eq!(mp2_external_action_plan(false, true, false), 2);
        assert_eq!(mp2_external_action_plan(true, true, true), 2);
        assert_eq!(mp2_notify_request_plan(true, true, false), 0);
        assert_eq!(mp2_notify_request_plan(false, true, true), 1);
        assert_eq!(mp2_notify_request_plan(false, false, false), 2);
        assert_eq!(mp2_turn_activity_plan(true, true, true), 3);
        assert_eq!(mp2_turn_activity_plan(false, false, false), 5);
        assert_eq!(mp2_back_plan(true, true, true), 0);
        assert_eq!(mp2_back_plan(false, true, true), 1);
        assert_eq!(mp2_back_plan(false, false, true), 2);
        assert_eq!(mp2_destination_plan(false, false, true), 0);
        assert_eq!(mp2_destination_plan(true, false, true), 1);
        assert_eq!(mp2_destination_plan(true, true, true), 2);
    }
}
