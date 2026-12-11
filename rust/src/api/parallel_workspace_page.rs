//! Pure decisions from `nextgen/ui/parallel_workspace_page.dart`.
//! Only flags/codes cross; session id/source/title stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngpwp_row_eligible_code(archived: bool, is_cron: bool, is_internal: bool) -> i64 {
    // No is_local_draft term: unlike the pane, this page keeps drafts.
    if !archived && !is_cron && !is_internal {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn parallel_workspace_page_match_dart() {
        // Full 8-combination truth table. In Dart the archived/cron guards
        // short-circuit before the later checks run, so most true
        // combinations are unreachable at the call site but still 0 here.
        for archived in [false, true] {
            for cron in [false, true] {
                for internal in [false, true] {
                    let want = if !archived && !cron && !internal { 1 } else { 0 };
                    assert_eq!(ngpwp_row_eligible_code(archived, cron, internal), want);
                }
            }
        }
    }
}
