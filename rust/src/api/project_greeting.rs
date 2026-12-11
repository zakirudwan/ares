//! Pure decisions from `nextgen/ui/project_greeting.dart`.
//! Only flags/codes cross; project name/cwd/folder/l10n/regex stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_projects_rebind_code(identical_projects: bool) -> i64 {
    if identical_projects { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_change_rebuild_code(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_project_eligible_code(archived: bool, has_nonblank_working_dir: bool) -> i64 {
    if !archived && has_nonblank_working_dir { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_picker_enabled_code(can_pick_project: bool, gateway_identical: bool) -> i64 {
    if can_pick_project && gateway_identical { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_picker_show_code(enabled: bool, has_projects: bool, has_cwd: bool) -> i64 {
    if enabled && (has_projects || has_cwd) { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_label_source_code(has_cwd: bool, has_matched_project: bool) -> i64 {
    // 0 home l10n, 1 matched project name, 2 cwd basename. No cwd wins
    // even if a match flag somehow arrives (unreachable in Dart).
    if !has_cwd {
        0
    } else if has_matched_project {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_label_fallback_code(label_empty: bool) -> i64 {
    if label_empty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_selection_gate_code(mounted: bool, gateway_identical: bool) -> i64 {
    if mounted && gateway_identical { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_selection_folder_code(folder_empty: bool) -> i64 {
    if folder_empty { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_home_checked_code(has_cwd: bool) -> i64 {
    if has_cwd { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngpg_project_checked_code(has_cwd: bool, same_path: bool) -> i64 {
    if has_cwd && same_path { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn project_greeting_match_dart() {
        // Identical projects object: keep the live subscription, no rebind.
        assert_eq!(ngpg_projects_rebind_code(true), 0);
        assert_eq!(ngpg_projects_rebind_code(false), 1);
        assert_eq!(ngpg_change_rebuild_code(true), 1);
        assert_eq!(ngpg_change_rebuild_code(false), 0);
        // Archived short-circuits in Dart before the trim check, so
        // (true, *) is unreachable there but still 0 here.
        assert_eq!(ngpg_project_eligible_code(false, true), 1);
        assert_eq!(ngpg_project_eligible_code(false, false), 0);
        assert_eq!(ngpg_project_eligible_code(true, true), 0);
        assert_eq!(ngpg_project_eligible_code(true, false), 0);
        // canPickProject/mounted guard the scope lookup in Dart, so the
        // false-first combinations are unreachable there but still 0.
        assert_eq!(ngpg_picker_enabled_code(true, true), 1);
        assert_eq!(ngpg_picker_enabled_code(true, false), 0);
        assert_eq!(ngpg_picker_enabled_code(false, true), 0);
        assert_eq!(ngpg_picker_enabled_code(false, false), 0);
        assert_eq!(ngpg_picker_show_code(true, true, true), 1);
        assert_eq!(ngpg_picker_show_code(true, true, false), 1);
        assert_eq!(ngpg_picker_show_code(true, false, true), 1);
        assert_eq!(ngpg_picker_show_code(true, false, false), 0);
        assert_eq!(ngpg_picker_show_code(false, true, true), 0);
        assert_eq!(ngpg_picker_show_code(false, false, false), 0);
        // Label is computed even when the picker is hidden.
        assert_eq!(ngpg_label_source_code(false, false), 0);
        assert_eq!(ngpg_label_source_code(false, true), 0);
        assert_eq!(ngpg_label_source_code(true, true), 1);
        assert_eq!(ngpg_label_source_code(true, false), 2);
        // Empty label (no trim) falls back to the raw cwd in Dart.
        assert_eq!(ngpg_label_fallback_code(true), 1);
        assert_eq!(ngpg_label_fallback_code(false), 0);
        assert_eq!(ngpg_selection_gate_code(true, true), 1);
        assert_eq!(ngpg_selection_gate_code(true, false), 0);
        assert_eq!(ngpg_selection_gate_code(false, true), 0);
        assert_eq!(ngpg_selection_gate_code(false, false), 0);
        // Only '' (Home) starts at null; whitespace folders pass through.
        assert_eq!(ngpg_selection_folder_code(true), 0);
        assert_eq!(ngpg_selection_folder_code(false), 1);
        assert_eq!(ngpg_home_checked_code(false), 1);
        assert_eq!(ngpg_home_checked_code(true), 0);
        // cwd null guard stays in Dart before _samePath, so (false, true)
        // is unreachable there but still 0 here. Duplicate paths all check.
        assert_eq!(ngpg_project_checked_code(true, true), 1);
        assert_eq!(ngpg_project_checked_code(true, false), 0);
        assert_eq!(ngpg_project_checked_code(false, true), 0);
        assert_eq!(ngpg_project_checked_code(false, false), 0);
    }
}
