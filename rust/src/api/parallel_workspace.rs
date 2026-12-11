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

/// Menu enabled mask, bits in menu order: 0 split, 1 swap, 2 undock,
/// 3 stack, 4 ratio, 5 focus, 6 popout, 7 hide, 8 previous, 9 next,
/// 10 move left, 11 move right, 12 reload, 13 close, 14 close others,
/// 15 close right, 16 close all, 17 reopen, 18 save, 19 restore,
/// 20 refresh. Declines (-1) on impossible flag combinations so the
/// caller falls back to the original per-item expressions.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn pw_menu_mask(primary_present: bool, pair: bool, popout_page_empty: bool, popout_in_roster: bool, index: i64, tab_count: i64, closed_nonempty: bool, saved_nonempty: bool, prefs_present: bool, loading: bool, supports_popout: bool) -> i64 {
    if tab_count < 0
        || (primary_present && (index < 0 || index >= tab_count))
        || (!primary_present && index != -1)
        || (pair && !primary_present)
        || (!primary_present && (popout_page_empty || popout_in_roster))
    {
        return -1;
    }
    let cycle = tab_count > 1;
    let move_right = primary_present && index < tab_count - 1;
    let bits = [
        primary_present,
        pair,
        pair,
        pair,
        pair,
        primary_present,
        supports_popout && primary_present && popout_page_empty && popout_in_roster,
        primary_present,
        cycle,
        cycle,
        primary_present && index > 0,
        move_right,
        primary_present,
        primary_present,
        primary_present && cycle,
        move_right,
        tab_count > 0,
        closed_nonempty,
        prefs_present,
        saved_nonempty,
        !loading,
    ];
    bits.iter().enumerate().fold(0i64, |mask, (bit, on)| {
        if *on { mask | (1 << bit) } else { mask }
    })
}
/// Pane mask: bit 0 offstage, bit 1 handles back. Declines (-1) when
/// the shown pane is the secondary of a both-panes pair, which the
/// layout never produces, so the caller uses the original expressions.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_pane_mask(both: bool, last_touched_secondary: bool, is_secondary: bool, is_shown: bool) -> i64 {
    if both && is_secondary && is_shown {
        return -1;
    }
    let offstage = !is_shown && !(both && is_secondary);
    let handle_back = if both && last_touched_secondary { is_secondary } else { is_shown };
    (offstage as i64) | ((handle_back as i64) << 1)
}
/// Scaffold mask: bit 0 pane title, bit 1 tab strip, bit 2 pane
/// switcher, bit 3 failed-retry row. Always in 0..15.
#[flutter_rust_bridge::frb(sync)]
pub fn pw_scaffold_mask(focus: bool, primary_present: bool, fold_strip: bool, tabs_nonempty: bool, has_secondary: bool, failed: bool) -> i64 {
    let bits = [
        focus && primary_present,
        !focus && !fold_strip && tabs_nonempty,
        has_secondary && !focus && !fold_strip,
        failed && !fold_strip,
    ];
    bits.iter().enumerate().fold(0i64, |mask, (bit, on)| {
        if *on { mask | (1 << bit) } else { mask }
    })
}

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
        assert_eq!(pw_content_code(false, true, true, false, false), 1);
        assert_eq!(pw_content_code(false, false, false, true, false), 3);
        assert!(pw_both_panes(false, true, true, 340, 360));
        assert!(!pw_both_panes(false, true, false, 439, 900));
        assert!(pw_shown_secondary(false, true, true, true));
    }

    #[test]
    fn menu_mask_brute_force() {
        for flags in 0..512u32 {
            let primary = flags & 1 != 0;
            let pair = flags & 2 != 0;
            let popout_empty = flags & 4 != 0;
            let popout_roster = flags & 8 != 0;
            let closed = flags & 16 != 0;
            let saved = flags & 32 != 0;
            let prefs = flags & 64 != 0;
            let loading = flags & 128 != 0;
            let supports = flags & 256 != 0;
            for tab_count in -1..=4i64 {
                for index in -2..=5i64 {
                    let got = pw_menu_mask(primary, pair, popout_empty, popout_roster, index, tab_count, closed, saved, prefs, loading, supports);
                    let decline = tab_count < 0
                        || (primary && (index < 0 || index >= tab_count))
                        || (!primary && index != -1)
                        || (pair && !primary)
                        || (!primary && (popout_empty || popout_roster));
                    if decline {
                        assert_eq!(got, -1, "flags={flags} index={index} tabs={tab_count}");
                        continue;
                    }
                    // Original per-item enabled expressions, in menu order.
                    let want = [
                        primary,
                        pair,
                        pair,
                        pair,
                        pair,
                        primary,
                        supports && primary && popout_empty && popout_roster,
                        primary,
                        tab_count > 1,
                        tab_count > 1,
                        primary && index > 0,
                        primary && index < tab_count - 1,
                        primary,
                        primary,
                        primary && tab_count > 1,
                        primary && index < tab_count - 1,
                        tab_count > 0,
                        closed,
                        prefs,
                        saved,
                        !loading,
                    ];
                    for (bit, on) in want.iter().enumerate() {
                        assert_eq!(got & (1 << bit) != 0, *on, "bit={bit} flags={flags} index={index} tabs={tab_count}");
                    }
                    assert_eq!(got >> 21, 0);
                }
            }
        }
    }
    #[test]
    fn pane_and_scaffold_mask_brute_force() {
        for flags in 0..16u32 {
            let both = flags & 1 != 0;
            let last = flags & 2 != 0;
            let secondary = flags & 4 != 0;
            let shown = flags & 8 != 0;
            let got = pw_pane_mask(both, last, secondary, shown);
            if both && secondary && shown {
                assert_eq!(got, -1);
            } else {
                let offstage = !shown && !(both && secondary);
                let back = if both && last { secondary } else { shown };
                assert_eq!(got, (offstage as i64) | ((back as i64) << 1));
            }
            let focus = both;
            let primary = last;
            let fold = secondary;
            let tabs = shown;
            for extra in 0..4u32 {
                let has_secondary = extra & 1 != 0;
                let failed = extra & 2 != 0;
                let got = pw_scaffold_mask(focus, primary, fold, tabs, has_secondary, failed);
                assert!((0..16).contains(&got));
                assert_eq!(got & 1 != 0, focus && primary);
                assert_eq!(got & 2 != 0, !focus && !fold && tabs);
                assert_eq!(got & 4 != 0, has_secondary && !focus && !fold);
                assert_eq!(got & 8 != 0, failed && !fold);
            }
        }
    }
}
