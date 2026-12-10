//! Pure decisions from `parallel_workspace.dart`.
//! Only flags, codes and counts cross; ids, titles, page names,
//! connection data and layout payloads stay in Dart.

/// Roster row accepted when live, unarchived and identified.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_roster_accept(is_local_draft: bool, archived: bool, id_nonempty: bool) -> bool {
    !is_local_draft && !archived && id_nonempty
}
/// Refresh allowed when not already loading.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_refresh_allowed(loading: bool) -> bool { !loading }
/// Layout edit allowed for the current connection with prefs ready.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_edit_allowed(current: bool, prefs_present: bool) -> bool { current && prefs_present }
/// Title code: 0 first slot, 1 second slot, 2 page, 3 roster title, 4 session id.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_title_code(is_slot: bool, is_first: bool, page_nonempty: bool, title_nonempty: bool) -> i64 {
    if is_slot { if is_first { 0 } else { 1 } }
    else if page_nonempty { 2 }
    else if title_nonempty { 3 } else { 4 }
}
/// Opening a picked session as a pane is allowed.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_open_session_allowed(current: bool, id_nonempty: bool, is_local_draft: bool) -> bool {
    current && id_nonempty && !is_local_draft
}
/// Next split percent in the 50 to 60 to 40 cycle.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_ratio_next(percent: i64) -> i64 {
    match percent { 50 => 60, 60 => 40, _ => 50 }
}
/// Layout source code: 0 decode stored, 1 unbound geometry, 2 default.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_layout_source_code(raw_is_string: bool, geometry_present: bool) -> i64 {
    if raw_is_string { 0 } else if geometry_present { 1 } else { 2 }
}
/// Presentation change requires a layout reload.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_presentation_reload(current: bool, prefs_present: bool, key_equal: bool) -> bool {
    current && prefs_present && !key_equal
}
/// Workspace target is still current.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_target_current(current: bool, owner_present: bool, version_identical: bool, id_empty: bool, row_present: bool, row_identical: bool) -> bool {
    current && (!owner_present || version_identical) && (id_empty || (row_present && row_identical))
}
/// Contribution run allowed when current and unblocked.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_run_allowed(current: bool, reason_present: bool) -> bool { current && !reason_present }
/// Menu command needing a primary pane.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_primary_enabled(primary_present: bool) -> bool { primary_present }
/// Menu command needing a paired secondary pane.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_pair_enabled(pair: bool) -> bool { pair }
/// Move tab left enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_move_left_enabled(primary_present: bool, index: i64) -> bool {
    primary_present && index > 0
}
/// Move tab right enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_move_right_enabled(primary_present: bool, index: i64, tab_count: i64) -> bool {
    primary_present && index < tab_count - 1
}
/// Cycle tabs enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_cycle_enabled(tab_count: i64) -> bool { tab_count > 1 }
/// Close others or right enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_close_group_enabled(primary_present: bool, tab_count: i64) -> bool {
    primary_present && tab_count > 1
}
/// Close all enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_close_all_enabled(tab_count: i64) -> bool { tab_count > 0 }
/// Reopen closed tab enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_reopen_enabled(closed_nonempty: bool) -> bool { closed_nonempty }
/// Restore named layout enabled.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_restore_enabled(saved_nonempty: bool) -> bool { saved_nonempty }
/// Popout enabled for a roster chat pane.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_popout_enabled(primary_present: bool, page_empty: bool, in_roster: bool) -> bool {
    primary_present && page_empty && in_roster
}
/// Slot choice accepted when current and rows unchanged.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_choose_slot_accept(current: bool, selected_present: bool, row_identical: bool, version_identical: bool) -> bool {
    current && selected_present && row_identical && version_identical
}
/// Content code: 0 slot picker, 1 chat, 2 registry page, 3 unavailable.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_content_code(is_slot: bool, page_empty: bool, row_present: bool, page_present: bool, reason_null: bool) -> i64 {
    if is_slot { 0 }
    else if page_empty && row_present { 1 }
    else if page_present && reason_null { 2 } else { 3 }
}
/// Both panes shown side by side or stacked. Sizes are floored in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_both_panes(focus: bool, has_secondary: bool, vertical: bool, min_side: i64, width: i64) -> bool {
    !focus && has_secondary && if vertical { min_side >= 340 && width >= 360 } else { min_side >= 440 }
}
/// Shown pane is the secondary while typing in a squeezed pair.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_shown_secondary(both: bool, typing: bool, has_secondary: bool, last_touched_secondary: bool) -> bool {
    !both && typing && has_secondary && last_touched_secondary
}
/// Pane is offstage.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_offstage(is_shown: bool, both: bool, is_secondary: bool) -> bool {
    !is_shown && !(both && is_secondary)
}
/// Pane handles back navigation.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_handle_back(both: bool, last_touched_secondary: bool, is_secondary: bool, is_shown: bool) -> bool {
    if both && last_touched_secondary { is_secondary } else { is_shown }
}
/// Focus title code: 0 pane title, 1 workspace title.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_focus_title_code(focus: bool, primary_present: bool) -> i64 {
    if focus && primary_present { 0 } else { 1 }
}
/// Tab strip visible.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_show_strip(focus: bool, fold_strip: bool, tabs_nonempty: bool) -> bool {
    !focus && !fold_strip && tabs_nonempty
}
/// Pane switcher visible.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_show_switcher(has_secondary: bool, focus: bool, fold_strip: bool) -> bool {
    has_secondary && !focus && !fold_strip
}
/// Load failure retry visible.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_show_failed(failed: bool, fold_strip: bool) -> bool { failed && !fold_strip }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(pw_roster_accept(false, false, true));
        assert!(!pw_roster_accept(true, false, true));
        assert!(!pw_refresh_allowed(true));
        assert_eq!(pw_title_code(true, false, true, true), 1);
        assert_eq!(pw_title_code(false, false, false, false), 4);
        assert_eq!(pw_ratio_next(50), 60);
        assert_eq!(pw_ratio_next(60), 40);
        assert_eq!(pw_ratio_next(40), 50);
        assert_eq!(pw_layout_source_code(false, true), 1);
        assert!(pw_target_current(true, false, false, true, false, false));
        assert!(!pw_target_current(true, true, false, true, false, false));
        assert!(pw_move_right_enabled(true, 0, 2));
        assert!(!pw_move_right_enabled(true, 1, 2));
        assert_eq!(pw_content_code(false, true, true, false, false), 1);
        assert_eq!(pw_content_code(false, false, false, true, false), 3);
        assert!(pw_both_panes(false, true, true, 340, 360));
        assert!(!pw_both_panes(false, true, false, 439, 900));
        assert!(pw_shown_secondary(false, true, true, true));
        assert!(pw_offstage(false, false, true));
        assert!(!pw_offstage(false, true, true));
        assert!(pw_handle_back(true, true, true, false));
        assert_eq!(pw_focus_title_code(true, true), 0);
    }
}
