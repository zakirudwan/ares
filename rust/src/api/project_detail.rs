//! Pure decisions from `project_detail_screen.dart`. Only flags and codes
//! cross the bridge; ids, names, paths and content stay in Dart.

/// A finished load applies only while mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_load_apply(mounted: bool) -> bool {
    mounted
}

/// Move destinations exclude archived and the current project.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_move_destination_shown(archived: bool, same_project: bool) -> bool {
    !archived && !same_project
}

/// Moving aborts with no target or after unmount.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_move_abort(target_null: bool, mounted: bool) -> bool {
    target_null || !mounted
}

/// A gateway refusal reason shows only while mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_move_reason_shown(mounted: bool, reason_present: bool) -> bool {
    mounted && reason_present
}

/// Rename/archive refuse without a callback or while managing.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_manage_gate(callback_present: bool, managing: bool) -> bool {
    !callback_present || managing
}

/// Delete refuses without a callback or while deleting.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_delete_gate(callback_present: bool, deleting: bool) -> bool {
    !callback_present || deleting
}

/// Rename submits only a non-empty trimmed name.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_rename_submit(trimmed_nonempty: bool) -> bool {
    trimmed_nonempty
}

/// Rename result drops when cancelled, unmounted, or unchanged.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_rename_apply_abort(name_null: bool, mounted: bool, same_name: bool) -> bool {
    name_null || !mounted || same_name
}

/// Confirmed archive/delete proceeds only while mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_confirm_proceed(confirmed_true: bool, mounted: bool) -> bool {
    confirmed_true && mounted
}

/// After archive/delete: 0 pop the route, 1 settle in place.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_settle_code(can_pop: bool) -> i64 {
    if can_pop { 0 } else { 1 }
}

/// Project action bits: 1 rename, 2 archive, 4 delete.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_actions_mask(rename: bool, archive: bool, delete: bool) -> i64 {
    (rename as i64) | ((archive as i64) << 1) | ((delete as i64) << 2)
}

/// The app-bar spinner shows while deleting or managing.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_busy(deleting: bool, managing: bool) -> bool {
    deleting || managing
}

/// A settings snapshot applies only mounted and for this project.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_snapshot_apply(mounted: bool, same_project: bool) -> bool {
    mounted && same_project
}

/// Reload after returning only while mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_reload_after(mounted: bool) -> bool {
    mounted
}

/// The new-chat button exists only with its callback.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_fab_shown(callback_present: bool) -> bool {
    callback_present
}

/// Body: 0 loading, 1 unsupported, 2 first-read error, 3 tabs.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_body_code(loading: bool, view_null: bool, unsupported: bool, error_present: bool, sessions_empty: bool, stale: bool) -> i64 {
    if loading || view_null { 0 } else if unsupported { 1 } else if error_present && sessions_empty && !stale { 2 } else { 3 }
}

/// Search exists only when there are sessions to search.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_search_shown(sessions_empty: bool) -> bool {
    !sessions_empty
}

/// A query is active when its trimmed form is non-empty.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_querying(trimmed_nonempty: bool) -> bool {
    trimmed_nonempty
}

/// Chats: 0 no chats, 1 no matches, 2 list.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_chats_code(sessions_empty: bool, filtered_empty: bool) -> i64 {
    if sessions_empty { 0 } else if filtered_empty { 1 } else { 2 }
}

/// Session row bits: 1 openable, 2 movable.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_session_actions_mask(open_present: bool, move_present: bool) -> i64 {
    (open_present as i64) | ((move_present as i64) << 1)
}

/// Repositories show with a tree holding repos.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_repos_shown(tree_present: bool, repos_empty: bool) -> bool {
    tree_present && !repos_empty
}

/// Location shows when the tree reports a path.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_location_shown(path_present: bool) -> bool {
    path_present
}

/// Count source: 0 server tree, 1 held rows.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_count_source(tree_present: bool) -> i64 {
    if tree_present { 0 } else { 1 }
}

/// Lane new-chat: 0 unavailable (stale or no callback), 1 offered.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_lane_new_code(stale: bool, callback_present: bool) -> i64 {
    if stale || !callback_present { 0 } else { 1 }
}

/// Git review is offered only with a workspace.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_review_shown(workspace_present: bool) -> bool {
    workspace_present
}

/// Review cwd: 0 the safe path, 1 none.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_review_cwd_code(path_present: bool, safe: bool) -> i64 {
    if path_present && safe { 0 } else { 1 }
}

/// Review baseline: 0 none without a path, 1 look it up.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_review_baseline_code(path_present: bool) -> i64 {
    if path_present { 1 } else { 0 }
}

/// Folder source: 0 settings folders, 1 project record.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_files_source(settings_present: bool) -> i64 {
    if settings_present { 0 } else { 1 }
}

/// A folder path joins once, when present and non-blank.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_add_path(present: bool, trimmed_nonempty: bool, contains: bool) -> bool {
    present && trimmed_nonempty && !contains
}

/// Files bits: 1 empty state, 2 folders openable.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_files_mask(paths_empty: bool, create_present: bool) -> i64 {
    (paths_empty as i64) | ((create_present as i64) << 1)
}

/// Activity bits: 1 empty, 2 untitled fallback, 4 running.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_activity_mask(sessions_empty: bool, title_trim_empty: bool, active: bool) -> i64 {
    (sessions_empty as i64) | ((title_trim_empty as i64) << 1) | ((active as i64) << 2)
}

/// Session card bits: 1 running, 2 movable, 4 preview shown.
#[flutter_rust_bridge::frb(sync)]
pub fn pd_card_mask(active: bool, move_present: bool, preview_nonempty: bool) -> i64 {
    (active as i64) | ((move_present as i64) << 1) | ((preview_nonempty as i64) << 2)
}

/// Lane bits: 1 main, 2 path subtitle, 4 new-chat, 8 review, 16 openable, 32 title fallback.
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn pd_lane_mask(is_main: bool, path_present: bool, new_present: bool, safe: bool, review_present: bool, sessions_empty: bool, open_present: bool, title_empty: bool) -> i64 {
    (is_main as i64) | ((path_present as i64) << 1) | (((new_present && path_present && safe) as i64) << 2) | (((review_present && !sessions_empty) as i64) << 3) | ((open_present as i64) << 4) | ((title_empty as i64) << 5)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(pd_load_apply(true));
        assert!(pd_move_destination_shown(false, false));
        assert!(!pd_move_destination_shown(true, false));
        assert!(pd_move_abort(true, true));
        assert!(pd_move_reason_shown(true, true));
        assert!(pd_manage_gate(false, false));
        assert!(pd_delete_gate(true, true));
        assert!(pd_rename_submit(true));
        assert!(pd_rename_apply_abort(false, true, true));
        assert!(pd_confirm_proceed(true, true));
        assert_eq!(pd_settle_code(true), 0);
        assert_eq!(pd_settle_code(false), 1);
        assert_eq!(pd_actions_mask(true, false, true), 5);
        assert!(pd_busy(false, true));
        assert!(pd_snapshot_apply(true, true));
        assert!(pd_reload_after(true));
        assert!(pd_fab_shown(true));
    }

    #[test]
    fn body_and_tabs() {
        assert_eq!(pd_body_code(true, false, false, false, false, false), 0);
        assert_eq!(pd_body_code(false, false, true, false, false, false), 1);
        assert_eq!(pd_body_code(false, false, false, true, true, false), 2);
        assert_eq!(pd_body_code(false, false, false, true, true, true), 3);
        assert!(pd_search_shown(false));
        assert!(pd_querying(true));
        assert_eq!(pd_chats_code(true, true), 0);
        assert_eq!(pd_chats_code(false, true), 1);
        assert_eq!(pd_chats_code(false, false), 2);
        assert_eq!(pd_session_actions_mask(true, true), 3);
        assert!(pd_repos_shown(true, false));
        assert!(pd_location_shown(true));
        assert_eq!(pd_count_source(true), 0);
        assert_eq!(pd_lane_new_code(true, true), 0);
        assert!(pd_review_shown(true));
        assert_eq!(pd_review_cwd_code(true, false), 1);
        assert_eq!(pd_review_baseline_code(false), 0);
        assert_eq!(pd_files_source(true), 0);
        assert!(pd_add_path(true, true, false));
        assert_eq!(pd_files_mask(true, true), 3);
        assert_eq!(pd_activity_mask(false, true, true), 6);
        assert_eq!(pd_card_mask(true, false, true), 5);
        assert_eq!(pd_lane_mask(true, true, true, true, true, false, true, false), 31);
    }
}
