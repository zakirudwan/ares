//! Pure decisions from `main.dart`. Only flags and codes cross the bridge;
//! ids, names, profiles, routes and content stay in Dart.

/// Entry point: 0 popout child, 1 pet child, 2 quick-entry child, 3 main app.
/// Earlier markers win, matching the original if-chain order.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_entry_code(popout: bool, pet: bool, quick_entry: bool) -> i64 {
    if popout {
        0
    } else if pet {
        1
    } else if quick_entry {
        2
    } else {
        3
    }
}

/// Startup surface: 0 loading, 1 home, 2 recovery.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_startup_code(prefs_present: bool, manager_present: bool) -> i64 {
    if !prefs_present {
        0
    } else if manager_present {
        1
    } else {
        2
    }
}

/// Theme mode source: 0 classic store, 1 light, 2 dark, 3 system.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_theme_mode_code(has_nextgen: bool, is_light: bool, is_dark: bool) -> i64 {
    if !has_nextgen {
        0
    } else if is_light {
        1
    } else if is_dark {
        2
    } else {
        3
    }
}

/// The app starts backgrounded when a lifecycle exists and is not resumed.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_background_initial(lifecycle_present: bool, resumed: bool) -> bool {
    lifecycle_present && !resumed
}

/// Keep-awake starts backgrounded on paused or detached.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_keep_awake_background(paused: bool, detached: bool) -> bool {
    paused || detached
}

/// A cold-start notification is dispatched only if present, mounted and
/// from the same generation that was current at the first frame.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_initial_dispatch(present: bool, mounted: bool, generation_same: bool) -> bool {
    present && mounted && generation_same
}

/// Async policy work is dropped when unmounted or closing.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_policy_abort(mounted: bool, closing: bool) -> bool {
    !mounted || closing
}

/// Any active turn, from either owner, counts.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_has_active_turn(owner_active: bool, nextgen_active: bool) -> bool {
    owner_active || nextgen_active
}

/// Background work is protected only when confirmed, not pending a choice,
/// and currently enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_protect_background(confirmed: bool, pending_choice: bool, enabled: bool) -> bool {
    confirmed && !pending_choice && enabled
}

/// Foreground notification setup aborts unmounted, closing or backgrounded.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_foreground_abort(mounted: bool, closing: bool, background: bool) -> bool {
    !mounted || closing || background
}

/// Lifecycle bucket: 0 resumed, 1 backgrounding, 2 anything else.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_lifecycle_code(
    resumed: bool,
    inactive: bool,
    paused: bool,
    hidden: bool,
    detached: bool,
) -> i64 {
    if resumed {
        0
    } else if inactive || paused || hidden || detached {
        1
    } else {
        2
    }
}

/// A pending notice cannot flush without text, mount or while closing.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_notice_abort(text_present: bool, mounted: bool, closing: bool) -> bool {
    !text_present || !mounted || closing
}

/// Work that needs a foreground frame defers while backgrounded or before
/// the root frame is ready.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_defer_foreground(background: bool, root_ready: bool) -> bool {
    background || !root_ready
}

/// A notice needs another frame when there is no context or messenger yet.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_notice_needs_frame(context_present: bool, messenger_present: bool) -> bool {
    !context_present || !messenger_present
}

/// Ongoing chat notifications show only backgrounded, protected, enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_ongoing_gate(background: bool, protect: bool, enabled: bool) -> bool {
    background && protect && enabled
}

/// A failed ongoing write clears the signature only if it is still current.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_ongoing_reset(failed: bool, signature_same: bool) -> bool {
    failed && signature_same
}

/// Push changes are ignored before the root frame, unmounted or closing.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_push_abort(root_ready: bool, mounted: bool, closing: bool) -> bool {
    !root_ready || !mounted || closing
}

/// A push recovery continuation aborts when stale in any dimension.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_push_ready_abort(
    mounted: bool,
    closing: bool,
    signature_same: bool,
    active: bool,
    current: bool,
) -> bool {
    !mounted || closing || !signature_same || !active || !current
}

/// A tap arriving mid-drain bumps the generation to invalidate the drain.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_push_bump(routing: bool, has_pending_tap: bool) -> bool {
    routing && has_pending_tap
}

/// The push drain loop continues while dirty, mounted, open, foreground.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_drain_loop(dirty: bool, mounted: bool, closing: bool, background: bool) -> bool {
    dirty && mounted && !closing && !background
}

/// Connection currency: 0 not current, 1 current, 2 check projected profile.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_connection_code(
    current_present: bool,
    binding_same: bool,
    supports_current: bool,
    supports_origin: bool,
) -> i64 {
    if !current_present {
        0
    } else if binding_same {
        1
    } else if !supports_current || !supports_origin {
        0
    } else {
        2
    }
}

/// Origin candidate: 0 saved as-is, 1 copy with target profile, 2 refuse.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_origin_code(has_origin: bool, profile_same: bool, supports: bool) -> i64 {
    if !has_origin || profile_same {
        0
    } else if supports {
        1
    } else {
        2
    }
}

/// Provenance refuses the origin when present and not matching.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_provenance_refused(has_provenance: bool, matches: bool) -> bool {
    has_provenance && !matches
}

/// Approval dispatch aborts unmounted, closing or with a stale authority.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_dispatch_abort(mounted: bool, closing: bool, authority_current: bool) -> bool {
    !mounted || closing || !authority_current
}

/// Opening a tapped chat aborts unmounted, closing, pending or stale.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_open_abort(mounted: bool, closing: bool, pending: bool, current: bool) -> bool {
    !mounted || closing || pending || !current
}

/// An unrouted tap with no session falls back to a connection request.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_open_fallback(routed: bool, session_present: bool, session_empty: bool) -> bool {
    !routed && (!session_present || session_empty)
}

/// A missing or empty connection id resolves to nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_id_missing(id_present: bool, id_empty: bool) -> bool {
    !id_present || id_empty
}

/// An unrouted session open falls back only with no push or windows route.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_session_fallback(push_present: bool, windows_present: bool) -> bool {
    !push_present && !windows_present
}

/// The approval owner is current only mounted, open, same manager, current.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_owner_current(
    mounted: bool,
    closing: bool,
    manager_same: bool,
    current: bool,
) -> bool {
    mounted && !closing && manager_same && current
}

/// A queued approval duplicates an entry on session, request and capture.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_duplicate_approval(session_same: bool, request_same: bool, capture_same: bool) -> bool {
    session_same && request_same && capture_same
}

/// A restore skips connections without an endpoint digest.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_restore_skip(digest_present: bool) -> bool {
    !digest_present
}

/// An unchanged signature needs no rewrite.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_signature_unchanged(same: bool) -> bool {
    same
}

/// A changed push signature needs reprocessing.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_signature_changed(same: bool) -> bool {
    !same
}

/// A stale generation drops its route.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_generation_stale(same: bool) -> bool {
    !same
}

/// The brand header shows its subtitle only when one is given.
#[flutter_rust_bridge::frb(sync)]
pub fn mn_subtitle_shown(present: bool) -> bool {
    present
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn entry_and_startup() {
        assert_eq!(mn_entry_code(true, true, true), 0);
        assert_eq!(mn_entry_code(false, true, true), 1);
        assert_eq!(mn_entry_code(false, false, true), 2);
        assert_eq!(mn_entry_code(false, false, false), 3);
        assert_eq!(mn_startup_code(false, false), 0);
        assert_eq!(mn_startup_code(true, true), 1);
        assert_eq!(mn_startup_code(true, false), 2);
        assert_eq!(mn_theme_mode_code(false, true, false), 0);
        assert_eq!(mn_theme_mode_code(true, true, false), 1);
        assert_eq!(mn_theme_mode_code(true, false, true), 2);
        assert_eq!(mn_theme_mode_code(true, false, false), 3);
    }

    #[test]
    fn gates() {
        assert!(mn_background_initial(true, false));
        assert!(!mn_background_initial(false, false));
        assert!(mn_keep_awake_background(false, true));
        assert!(mn_initial_dispatch(true, true, true));
        assert!(!mn_initial_dispatch(true, true, false));
        assert!(mn_policy_abort(false, false));
        assert!(mn_has_active_turn(false, true));
        assert!(mn_protect_background(true, false, true));
        assert!(!mn_protect_background(true, true, true));
        assert!(mn_foreground_abort(true, false, true));
        assert_eq!(mn_lifecycle_code(true, false, false, false, false), 0);
        assert_eq!(mn_lifecycle_code(false, false, true, false, false), 1);
        assert_eq!(mn_lifecycle_code(false, false, false, false, false), 2);
        assert!(mn_notice_abort(false, true, false));
        assert!(mn_defer_foreground(false, false));
        assert!(mn_notice_needs_frame(true, false));
        assert!(mn_ongoing_gate(true, true, true));
        assert!(mn_ongoing_reset(true, true));
        assert!(mn_push_abort(false, true, false));
        assert!(mn_push_ready_abort(true, false, false, true, true));
        assert!(mn_push_bump(true, true));
        assert!(mn_drain_loop(true, true, false, false));
        assert!(!mn_drain_loop(true, true, false, true));
    }

    #[test]
    fn routing() {
        assert_eq!(mn_connection_code(false, true, true, true), 0);
        assert_eq!(mn_connection_code(true, true, false, false), 1);
        assert_eq!(mn_connection_code(true, false, true, false), 0);
        assert_eq!(mn_connection_code(true, false, true, true), 2);
        assert_eq!(mn_origin_code(false, false, false), 0);
        assert_eq!(mn_origin_code(true, true, false), 0);
        assert_eq!(mn_origin_code(true, false, true), 1);
        assert_eq!(mn_origin_code(true, false, false), 2);
        assert!(mn_provenance_refused(true, false));
        assert!(mn_dispatch_abort(true, false, false));
        assert!(mn_open_abort(true, false, true, true));
        assert!(mn_open_fallback(false, false, false));
        assert!(mn_open_fallback(false, true, true));
        assert!(!mn_open_fallback(true, false, false));
        assert!(mn_id_missing(true, true));
        assert!(mn_session_fallback(false, false));
        assert!(mn_owner_current(true, false, true, true));
        assert!(mn_duplicate_approval(true, true, true));
        assert!(mn_restore_skip(false));
        assert!(mn_signature_unchanged(true));
        assert!(mn_signature_changed(false));
        assert!(mn_generation_stale(false));
        assert!(mn_subtitle_shown(true));
    }
}
