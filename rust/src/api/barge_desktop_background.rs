//! Barge-in monitor, bot desktop session and local-background decisions.
//! Dart keeps adapters, channels, objects and the original
//! implementations as fallback.

/// SpeechToTextBargeInMonitor result handling: 0 ignore, 1 stop only
/// (stale generation), 2 interrupt. Order matches Dart exactly: dead
/// monitor, empty transcript, stale check, echo check, interrupt.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn barge_result_code(
    active: bool,
    stopping: bool,
    consumed: bool,
    text_empty: bool,
    has_is_current: bool,
    is_current: bool,
    has_echo: bool,
    is_echo: bool,
) -> i32 {
    if !active || stopping || consumed || text_empty {
        return 0;
    }
    if has_is_current && !is_current {
        return 1;
    }
    if has_echo && is_echo {
        return 0;
    }
    2
}

/// Barge-in start outcome: armed only when initialize succeeded and no
/// stop raced in meanwhile.
#[flutter_rust_bridge::frb(sync)]
pub fn barge_start_code(ok: bool, stopping: bool) -> i32 {
    i32::from(ok && !stopping)
}

/// BotDesktopSession.open gate: observe must mint both ids.
#[flutter_rust_bridge::frb(sync)]
pub fn desktop_observe_code(viewer_empty: bool, ticket_empty: bool) -> i32 {
    i32::from(!viewer_empty && !ticket_empty)
}

/// BotDesktopClose index for a viewer close: bridge code 4000 means
/// controlTaken (2), anything else viewerLost (3).
#[flutter_rust_bridge::frb(sync)]
pub fn desktop_close_code(close_code: i32) -> i32 {
    if close_code == 4000 {
        2
    } else {
        3
    }
}

/// Force-release only a lease that is still this viewer's own.
#[flutter_rust_bridge::frb(sync)]
pub fn desktop_force_release_code(is_agent: bool, hash_matches: bool) -> i32 {
    i32::from(!is_agent && hash_matches)
}

/// LocalBackgroundIssue index: permissionDenied 0, unavailable 1,
/// failed 2. Null or 'unavailable' is unavailable, matching Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn background_issue_code(error_code: Option<String>) -> i32 {
    match error_code.as_deref() {
        None | Some("unavailable") => 1,
        Some("permission_denied") => 0,
        Some(_) => 2,
    }
}

/// Native background result plan: [enabled, issue_index_or_-1]. The
/// switch is on only when the native side both succeeded and reports
/// enabled; otherwise the issue is derived from the error code.
#[flutter_rust_bridge::frb(sync)]
pub fn background_result_plan(ok: bool, enabled: bool, error_code: Option<String>) -> Vec<i32> {
    if ok && enabled {
        vec![1, -1]
    } else {
        vec![0, background_issue_code(error_code)]
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn barge_decisions() {
        assert_eq!(barge_result_code(false, false, false, false, false, false, false, false), 0);
        assert_eq!(barge_result_code(true, true, false, false, false, false, false, false), 0);
        assert_eq!(barge_result_code(true, false, true, false, false, false, false, false), 0);
        assert_eq!(barge_result_code(true, false, false, true, false, false, false, false), 0);
        // Stale beats echo, exactly like Dart's order.
        assert_eq!(barge_result_code(true, false, false, false, true, false, true, true), 1);
        assert_eq!(barge_result_code(true, false, false, false, true, true, true, true), 0);
        assert_eq!(barge_result_code(true, false, false, false, false, false, false, false), 2);
        assert_eq!(barge_start_code(true, false), 1);
        assert_eq!(barge_start_code(true, true), 0);
        assert_eq!(barge_start_code(false, false), 0);
    }

    #[test]
    fn desktop_and_background_decisions() {
        assert_eq!(desktop_observe_code(false, false), 1);
        assert_eq!(desktop_observe_code(true, false), 0);
        assert_eq!(desktop_observe_code(false, true), 0);
        assert_eq!(desktop_close_code(4000), 2);
        assert_eq!(desktop_close_code(1006), 3);
        assert_eq!(desktop_force_release_code(false, true), 1);
        assert_eq!(desktop_force_release_code(true, true), 0);
        assert_eq!(desktop_force_release_code(false, false), 0);
        assert_eq!(background_issue_code(None), 1);
        assert_eq!(background_issue_code(Some("unavailable".into())), 1);
        assert_eq!(background_issue_code(Some("permission_denied".into())), 0);
        assert_eq!(background_issue_code(Some("boom".into())), 2);
        assert_eq!(background_result_plan(true, true, None), vec![1, -1]);
        assert_eq!(background_result_plan(true, false, None), vec![0, 1]);
        assert_eq!(
            background_result_plan(false, true, Some("permission_denied".into())),
            vec![0, 0]
        );
    }
}
