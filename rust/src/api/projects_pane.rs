//! Pure decisions from `projects_pane.dart`.
//! Only flags, codes and counts cross; ids, names, paths, descriptions
//! and error text stay in Dart.

/// Refresh on becoming visible again.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_refresh_on_visible(was_visible: i64, visible: bool) -> bool {
    was_visible == 0 && visible
}
/// Refresh on app resume while visible and route current.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_refresh_on_resume(resumed: bool, was_visible: i64, route_current: bool) -> bool {
    resumed && was_visible == 1 && route_current
}
/// Cached view worth showing (has projects or archived).
#[flutter_rust_bridge::frb(sync)]
pub fn pp_cache_worth_showing(projects_empty: bool, archived_empty: bool) -> bool {
    !(projects_empty && archived_empty)
}
/// Refresh result still current.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_refresh_current(mounted: bool, generation_equal: bool) -> bool {
    mounted && generation_equal
}
/// Migration refresh after complete result.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_migration_refresh(is_complete: bool, mounted: bool) -> bool {
    is_complete && mounted
}
/// Local spaces exist to migrate.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_has_local_spaces(spaces_present: bool, spaces_nonempty: bool) -> bool {
    spaces_present && spaces_nonempty
}
/// Create result still applies to this repository.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_create_applies(spec_present: bool, mounted: bool, repo_equal: bool) -> bool {
    spec_present && mounted && repo_equal
}
/// Warn gateway did not confirm the created description.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_create_warn(mounted: bool, repo_equal: bool, idea_nonempty: bool, desc_differs: bool) -> bool {
    mounted && repo_equal && idea_nonempty && desc_differs
}
/// Adopted project result applies.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_adopt_applies(project_present: bool, mounted: bool) -> bool {
    project_present && mounted
}
/// Rename applies (name present, mounted, changed).
#[flutter_rust_bridge::frb(sync)]
pub fn pp_rename_applies(name_present: bool, mounted: bool, name_differs: bool) -> bool {
    name_present && mounted && name_differs
}
/// Archive confirmed and still mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_archive_applies(confirmed: bool, mounted: bool) -> bool {
    confirmed && mounted
}
/// Mutation error code: 0 create, 1 rename, 2 archive, 3 restore, 4 other.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_mutation_code(action_code: i64) -> i64 {
    if (0..=3).contains(&action_code) { action_code } else { 4 }
}
/// Show adopt-folder action beside create.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_show_adopt(discovery_present: bool) -> bool { discovery_present }
/// Body state code: 0 loading, 1 compatibility, 2 error, 3 empty, 4 list.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_body_code(view_present: bool, unsupported: bool, projects_empty: bool, error_present: bool, is_empty: bool) -> i64 {
    if !view_present { 0 }
    else if unsupported { 1 }
    else if projects_empty && error_present { 2 }
    else if is_empty { 3 }
    else { 4 }
}
/// Archived section visible.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_show_archived(archived_nonempty: bool) -> bool { archived_nonempty }
/// Compatibility local spaces empty state.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_compat_empty(local_empty: bool) -> bool { local_empty }
/// Dialog name invalid (empty after Dart trim).
#[flutter_rust_bridge::frb(sync)]
pub fn pp_name_invalid(name_empty: bool) -> bool { name_empty }
/// Overview node match for a project row.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_overview_match(id_equal: bool) -> bool { id_equal }
/// Project row is the active project.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_row_active(id_equal: bool) -> bool { id_equal }
/// Stale offline banner visible.
#[flutter_rust_bridge::frb(sync)]
pub fn pp_show_stale(is_stale: bool) -> bool { is_stale }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(pp_refresh_on_visible(0, true));
        assert!(!pp_refresh_on_visible(1, true));
        assert!(!pp_refresh_on_visible(-1, true));
        assert!(pp_refresh_on_resume(true, 1, true));
        assert!(!pp_refresh_on_resume(true, 0, true));
        assert!(!pp_cache_worth_showing(true, true));
        assert!(pp_cache_worth_showing(false, true));
        assert!(pp_refresh_current(true, true));
        assert!(pp_migration_refresh(true, true));
        assert!(!pp_has_local_spaces(false, true));
        assert!(pp_create_applies(true, true, true));
        assert!(pp_create_warn(true, true, true, true));
        assert!(!pp_create_warn(true, true, false, true));
        assert!(pp_adopt_applies(true, true));
        assert!(!pp_rename_applies(true, true, false));
        assert!(pp_archive_applies(true, true));
        assert_eq!(pp_mutation_code(2), 2);
        assert_eq!(pp_mutation_code(9), 4);
        assert!(pp_show_adopt(true));
        assert_eq!(pp_body_code(false, false, false, false, false), 0);
        assert_eq!(pp_body_code(true, true, false, false, false), 1);
        assert_eq!(pp_body_code(true, false, true, true, false), 2);
        assert_eq!(pp_body_code(true, false, true, false, true), 3);
        assert_eq!(pp_body_code(true, false, false, false, false), 4);
        assert!(pp_show_archived(true));
        assert!(pp_compat_empty(true));
        assert!(pp_name_invalid(true));
        assert!(pp_overview_match(true));
        assert!(pp_row_active(true));
        assert!(pp_show_stale(true));
    }
}
