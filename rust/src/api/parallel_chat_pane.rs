//! Pure decisions from `nextgen/ui/parallel_chat_pane.dart`.
//! Only flags/codes cross; session id/title/text stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngpcp_lifecycle_resync_code(is_resumed: bool) -> i64 {
    if is_resumed { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpcp_row_eligible_code(
    archived: bool,
    is_local_draft: bool,
    is_cron: bool,
    is_internal: bool,
) -> i64 {
    if !archived && !is_local_draft && !is_cron && !is_internal {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpcp_row_source_code(has_listed_match: bool) -> i64 {
    // 0 listed row (first duplicate wins in Dart), 1 synthetic Session.
    if has_listed_match { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpcp_resume_route_code(has_open: bool, mounted: bool, same_session: bool) -> i64 {
    // 0 delegate to open (wins over unmounted/same), 1 no-op, 2 swap here.
    if has_open {
        0
    } else if !mounted || same_session {
        1
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn parallel_chat_pane_match_dart() {
        // Only resumed resyncs; inactive/paused/hidden/detached stay quiet.
        assert_eq!(ngpcp_lifecycle_resync_code(true), 1);
        assert_eq!(ngpcp_lifecycle_resync_code(false), 0);
        // Full 16-combination truth table. In Dart the archived/draft/cron
        // guards short-circuit before the later checks run, so most true
        // combinations are unreachable at the call site but still 0 here.
        for archived in [false, true] {
            for draft in [false, true] {
                for cron in [false, true] {
                    for internal in [false, true] {
                        let want = if !archived && !draft && !cron && !internal {
                            1
                        } else {
                            0
                        };
                        assert_eq!(
                            ngpcp_row_eligible_code(archived, draft, cron, internal),
                            want
                        );
                    }
                }
            }
        }
        assert_eq!(ngpcp_row_source_code(true), 0);
        assert_eq!(ngpcp_row_source_code(false), 1);
        // Delegation wins over everything, even unmounted + same session.
        assert_eq!(ngpcp_resume_route_code(true, true, true), 0);
        assert_eq!(ngpcp_resume_route_code(true, true, false), 0);
        assert_eq!(ngpcp_resume_route_code(true, false, true), 0);
        assert_eq!(ngpcp_resume_route_code(true, false, false), 0);
        // No open handler: no-op when unmounted or already showing it.
        assert_eq!(ngpcp_resume_route_code(false, false, true), 1);
        assert_eq!(ngpcp_resume_route_code(false, false, false), 1);
        assert_eq!(ngpcp_resume_route_code(false, true, true), 1);
        assert_eq!(ngpcp_resume_route_code(false, true, false), 2);
    }
}
