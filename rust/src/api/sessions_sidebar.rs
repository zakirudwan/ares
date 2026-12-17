//! Pure decisions from `sessions_sidebar.dart`. Only flags, codes and
//! counts cross the bridge; ids, titles, previews and secrets stay in Dart.

/// The scope swap is a no-op when gateway and search identity both match.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_scope_unchanged(same_gateway: bool, same_identity: bool) -> bool {
    same_gateway && same_identity
}

/// A row removed during a read, by its own id or its lineage root.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_removed(contains_id: bool, contains_lineage: bool) -> bool {
    contains_id || contains_lineage
}

/// Normal chat presentation excludes crons, and internal rows outside search.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_includes_chat(is_cron: bool, query_nonempty: bool, is_internal: bool) -> bool {
    !is_cron && (query_nonempty || !is_internal)
}

/// Toggling cron browsing to the value it already has does nothing.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_browse_crons_noop(current: bool, value: bool) -> bool {
    current == value
}

/// Socket events refresh only for session changes, and never while paused.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_event_accepted(sessions_changed: bool, session_title: bool, paused: bool) -> bool {
    (sessions_changed || session_title) && !paused
}

/// Visible drawer refreshes sooner than a hidden one.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_event_delay_seconds(drawer_open: bool) -> i64 {
    if drawer_open { 2 } else { 5 }
}

/// The chat on screen is never unread while it is shown.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_is_unread(is_current: bool, seen_unread: bool) -> bool {
    !is_current && seen_unread
}

/// Attention code matching the Dart enum order: waiting, finished,
/// updates, none.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_attention_code(needs_you: bool, unread: bool, active: bool) -> i64 {
    if needs_you {
        0
    } else if !unread {
        3
    } else if active {
        2
    } else {
        1
    }
}

/// A lower attention index is more urgent than the current top.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_attention_better(candidate: i64, top: i64) -> bool {
    candidate < top
}

/// Marking read needs a real id.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_mark_read_refused(id_null: bool, id_empty: bool) -> bool {
    id_null || id_empty
}

/// Activity comes from last-active when positive, else the start time.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_activity_from_last_active(last_active_positive: bool) -> bool {
    last_active_positive
}

/// The looked-at stamp never goes backwards from the newest activity.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_looked_at_is_activity(activity_after_now: bool) -> bool {
    activity_after_now
}

/// Local read state updates only for a listed row the gateway tracks.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_read_state_update(row_present: bool, unread: bool, last_read_present: bool) -> bool {
    row_present && (unread || last_read_present)
}

/// The shared unread mark clears when unread or read before the activity.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_clear_unread_remote(unread: bool, last_read_before_activity: bool) -> bool {
    unread || last_read_before_activity
}

/// Marking unread remotely needs a listed row with gateway read state.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_mark_unread_remote(index_found: bool, last_read_present: bool) -> bool {
    index_found && last_read_present
}

/// Search may run only for the current generation and active access.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_may_search(
    generation_current: bool,
    same_access: bool,
    access_active: bool,
    access_value: bool,
) -> bool {
    generation_current && same_access && access_active && access_value
}

/// Refresh plan: 0 browse pages, 1 empty search projection, 2 search page.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_refresh_plan(query_nonempty: bool, access_value: bool) -> i64 {
    if !query_nonempty {
        0
    } else if !access_value {
        1
    } else {
        2
    }
}

/// Stop paging a refresh when exhausted or the visible target is met.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_refresh_page_break(
    more: bool,
    page_empty: bool,
    visible: i64,
    target: i64,
) -> bool {
    !more || page_empty || visible >= target
}

/// The chat on screen is marked read through the refreshed list.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_current_mark_read(
    current_present: bool,
    row_present: bool,
    row_unread: bool,
) -> bool {
    current_present && row_present && row_unread
}

/// Load-more refuses while loading, exhausted, or searching.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_load_more_refused(loading: bool, has_more: bool, query_nonempty: bool) -> bool {
    loading || !has_more || query_nonempty
}

/// More pages exist only after a non-empty page that says so.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_load_more_has_more(page_nonempty: bool, page_has_more: bool) -> bool {
    page_nonempty && page_has_more
}

/// Stop load-more when exhausted or enough visible rows were added.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_load_more_break(has_more: bool, added_visible: i64, target: i64) -> bool {
    !has_more || added_visible >= target
}

/// A search shows loading for an empty query or usable search access.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_search_loading(query_empty: bool, access_value: bool) -> bool {
    query_empty || access_value
}

/// Title source: 0 title, 1 preview, 2 the new-chat label.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_title_source(title_nonempty: bool, preview_nonempty: bool) -> i64 {
    if title_nonempty {
        0
    } else if preview_nonempty {
        1
    } else {
        2
    }
}

/// Scrolling near the end loads the next page.
#[flutter_rust_bridge::frb(sync)]
pub fn ss_scroll_load_more(extent_after: f64) -> bool {
    extent_after < 400.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(ss_scope_unchanged(true, true));
        assert!(!ss_scope_unchanged(true, false));
        assert!(ss_removed(false, true));
        assert!(ss_includes_chat(false, false, false));
        assert!(ss_includes_chat(false, true, true));
        assert!(!ss_includes_chat(true, true, false));
        assert!(!ss_includes_chat(false, false, true));
        assert!(ss_browse_crons_noop(true, true));
        assert!(ss_event_accepted(false, true, false));
        assert!(!ss_event_accepted(true, false, true));
        assert!(!ss_event_accepted(false, false, false));
        assert_eq!(ss_event_delay_seconds(true), 2);
        assert_eq!(ss_event_delay_seconds(false), 5);
        assert!(ss_is_unread(false, true));
        assert!(!ss_is_unread(true, true));
        assert!(ss_mark_read_refused(true, false));
        assert!(ss_activity_from_last_active(true));
        assert!(!ss_looked_at_is_activity(false));
        assert!(ss_read_state_update(true, false, true));
        assert!(!ss_read_state_update(false, true, true));
        assert!(ss_clear_unread_remote(false, true));
        assert!(ss_mark_unread_remote(true, true));
        assert!(ss_may_search(true, true, true, true));
        assert!(!ss_may_search(true, true, false, true));
        assert!(ss_current_mark_read(true, true, true));
        assert!(ss_load_more_refused(false, false, false));
        assert!(ss_load_more_has_more(true, true));
        assert!(ss_search_loading(true, false));
        assert!(ss_scroll_load_more(399.0));
        assert!(!ss_scroll_load_more(400.0));
    }

    #[test]
    fn plans() {
        assert_eq!(ss_attention_code(true, false, false), 0);
        assert_eq!(ss_attention_code(false, true, false), 1);
        assert_eq!(ss_attention_code(false, true, true), 2);
        assert_eq!(ss_attention_code(false, false, true), 3);
        assert!(ss_attention_better(0, 3));
        assert!(!ss_attention_better(3, 3));
        assert_eq!(ss_refresh_plan(false, false), 0);
        assert_eq!(ss_refresh_plan(true, false), 1);
        assert_eq!(ss_refresh_plan(true, true), 2);
        assert!(ss_refresh_page_break(false, false, 0, 20));
        assert!(ss_refresh_page_break(true, true, 0, 20));
        assert!(ss_refresh_page_break(true, false, 20, 20));
        assert!(!ss_refresh_page_break(true, false, 19, 20));
        assert!(ss_load_more_break(false, 0, 20));
        assert!(ss_load_more_break(true, 20, 20));
        assert!(!ss_load_more_break(true, 19, 20));
        assert_eq!(ss_title_source(true, true), 0);
        assert_eq!(ss_title_source(false, true), 1);
        assert_eq!(ss_title_source(false, false), 2);
    }
}

// SS2 lifecycle plans: flag/count/code only across the bridge; ids,
// titles, queries and excerpts stay in Dart. -1 = decline (out-of-range
// code or count); the Dart wrapper latches native off and runs the
// verbatim HEAD fallback. Generation/mounted are re-read in Dart after
// every await, exactly as HEAD, and only flags cross.

/// Scope swap: bit0 assign only (unchanged), bit1 full swap, bit2 cancel
/// search debounce, bit3 cancel changed debounce. HEAD's full swap does
/// not reset loading, currentId or paused.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_scope_swap_plan(
    unchanged: bool,
    debounce_present: bool,
    changed_debounce_present: bool,
) -> i32 {
    if unchanged {
        1
    } else {
        2 | (if debounce_present { 4 } else { 0 }) | (if changed_debounce_present { 8 } else { 0 })
    }
}

/// Search mode changed: 1 re-run the query, 2 notify listeners.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_mode_changed_plan(query_nonempty: bool) -> i32 {
    if query_nonempty {
        1
    } else {
        2
    }
}

/// Browse crons toggle: 0 no-op (same value), 1 set + generation bump +
/// refresh.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_browse_crons_plan(current: bool, value: bool) -> i32 {
    i32::from(current != value)
}

/// Gateway event debounce: 0 ignore, else bit1 cancel the pending
/// timer, bit2 schedule a new one, bit3 short delay (drawer open).
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_event_debounce_plan(accepted: bool, drawer_open: bool, debounce_present: bool) -> i32 {
    if !accepted {
        0
    } else {
        (if debounce_present { 1 } else { 0 }) | 2 | (if drawer_open { 4 } else { 0 })
    }
}

/// Mark read: 0 refused (null/empty id), else bit0 record looked-at,
/// bit1 update the row's read state, bit2 clear unread remotely,
/// bit3 notify.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_mark_read_plan(
    refused: bool,
    row_present: bool,
    unread: bool,
    last_read_present: bool,
    clear_remote: bool,
) -> i32 {
    if refused {
        0
    } else {
        let update = row_present && (unread || last_read_present);
        1 | (if update { 2 } else { 0 }) | (if update && clear_remote { 4 } else { 0 }) | 8
    }
}

/// Mark unread: bit0 record unread locally, bit1 replace the row (from
/// the passed session, as HEAD) and mark unread remotely, bit2 notify.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_mark_unread_plan(index_found: bool, last_read_present: bool) -> i32 {
    1 | (if index_found && last_read_present {
        2
    } else {
        0
    }) | 4
}

/// Refresh coalescing: stage 0 refresh() entry, 1 drain loop check,
/// 2 drain finally (decline stage > 2). Bit0 join the active drain,
/// bit1 start a drain, bit2 mark pending, bit3 run one refresh,
/// bit4 clear the refreshing future.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_refresh_coalesce_plan(stage: i64, pending: bool, refreshing_present: bool) -> i32 {
    match stage {
        0 => (if refreshing_present { 1 } else { 2 }) | 4,
        1 => i32::from(pending) * 8,
        2 => 16,
        _ => -1,
    }
}

/// One refresh: stage 0 entry (0 browse, 1 empty search result,
/// 2 search fetch), 1 search result gate, 2 subagents fetch/apply,
/// 3 browse page loop, 4 finally, 5 failure (decline stage > 5).
/// Stage 3 pages is the count already fetched: 10 is the valid loop
/// termination, not a decline; decline pages outside 0..=10 or a
/// negative visible/target. Bit0 proceed/apply, bit1 break the page
/// loop, bit2 clear loading + notify, bit3 record the error.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_refresh_once_plan(
    stage: i64,
    flag_a: bool,
    flag_b: bool,
    pages: i64,
    visible: i64,
    target: i64,
) -> i32 {
    match stage {
        0 => {
            if !flag_a {
                0
            } else if !flag_b {
                1
            } else {
                2
            }
        }
        1 => i32::from(flag_a),
        2 => i32::from(flag_a),
        3 => {
            if !(0..=10).contains(&pages) || visible < 0 || target < 0 {
                -1
            } else if pages >= 10 || !flag_a || flag_b || visible >= target {
                2
            } else {
                0
            }
        }
        4 => i32::from(flag_a) * 4,
        5 => i32::from(flag_a) * 8,
        _ => -1,
    }
}

/// Load more: stage 0 entry, 1 page result gate, 2 page loop break,
/// 3 failure, 4 finally (decline stage > 4). Pages 10 is valid loop
/// termination; decline pages outside 0..=10 or negative counts.
/// Bit0 proceed/apply, bit1 break, bit2 clear hasMore, bit3 clear
/// loading + notify.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_load_more_plan(
    stage: i64,
    flag_a: bool,
    flag_b: bool,
    flag_c: bool,
    pages: i64,
    added_visible: i64,
    target: i64,
) -> i32 {
    match stage {
        0 => i32::from(!flag_a && flag_b && !flag_c),
        1 => i32::from(flag_a),
        2 => {
            if !(0..=10).contains(&pages) || added_visible < 0 || target < 0 {
                -1
            } else if pages >= 10 || !flag_a || added_visible >= target {
                2
            } else {
                0
            }
        }
        3 => i32::from(flag_a) * 4,
        4 => i32::from(flag_a) * 8,
        _ => -1,
    }
}

/// Search input: bit0 loading, bit1 restore browse rows, bit2 project
/// empty search, bit3 notify, bit4 cancel debounce, bit5 schedule the
/// debounce (only while loading). HEAD bumps the generation before
/// trimming; that order stays in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_search_plan(query_empty: bool, access_value: bool, debounce_present: bool) -> i32 {
    let loading = query_empty || access_value;
    (if loading { 1 } else { 0 })
        | (if query_empty { 2 } else { 4 })
        | 8
        | (if debounce_present { 16 } else { 0 })
        | (if loading { 32 } else { 0 })
}

/// Clear search: bit0 cancel debounce, bit1 generation bump + clear
/// query/restore rows, bit2 refresh.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_clear_search_plan(debounce_present: bool) -> i32 {
    (if debounce_present { 1 } else { 0 }) | 2 | 4
}

/// Replace/remove: action 0 replace, 1 remove (decline action > 1).
/// Replace: bit0 update browse row, bit1 update session row, bit2
/// notify. Remove: bit3 track removed ids, bit4 also track lineage
/// roots, bit5 drop excerpt + rows, bit6 notify.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_replace_remove_plan(action: i64, flag_a: bool, flag_b: bool, flag_c: bool) -> i32 {
    let _ = flag_c;
    match action {
        0 => (if flag_a { 1 } else { 0 }) | (if flag_b { 2 | 4 } else { 0 }),
        1 => (if flag_a { 8 } else { 0 }) | (if flag_a && flag_b { 16 } else { 0 }) | 32 | 64,
        _ => -1,
    }
}

/// Model dispose: bit0 dispose search access, bit1 generation bump,
/// bit2 clear pending, bit3 cancel search debounce, bit4 cancel changed
/// debounce, bit5 cancel event subscription, bit6 super.dispose.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_model_dispose_plan(
    debounce_present: bool,
    changed_debounce_present: bool,
    changes_present: bool,
) -> i32 {
    1 | 2
        | 4
        | (if debounce_present { 8 } else { 0 })
        | (if changed_debounce_present { 16 } else { 0 })
        | (if changes_present { 32 } else { 0 })
        | 64
}

/// Sidebar lifecycle: stage 0 init filter, 1 sync search owner,
/// 2 dispose (decline stage > 2). Bit0 crons filter, bit1 all filter,
/// bit2 adopt owner + reset field text, bit3 dispose controllers +
/// super.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_sidebar_lifecycle_plan(stage: i64, flag: bool) -> i32 {
    match stage {
        0 => {
            if flag {
                1
            } else {
                2
            }
        }
        1 => i32::from(!flag) * 4,
        2 => 8,
        _ => -1,
    }
}

/// Chat action items mask: bit0 pin, bit1 read/unread (not the current
/// chat), bit2 copy id, bit3 move to project, bit4 rename, bit5
/// archive, bit6 delete.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_action_items_mask(pin_known: bool, is_current: bool, can_copy: bool) -> i32 {
    (if pin_known { 1 } else { 0 })
        | (if is_current { 0 } else { 2 })
        | (if can_copy { 4 } else { 0 })
        | 8
        | 16
        | 32
        | 64
}

/// Actions gate: 1 run the chosen action on the current row, 0 stop.
/// Every HEAD condition must hold: mounted, a choice, same api owner,
/// row still present, choice still offered.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_actions_gate_plan(
    mounted: bool,
    choice_present: bool,
    same_api: bool,
    current_present: bool,
    choice_offered: bool,
) -> i32 {
    i32::from(mounted && choice_present && same_api && current_present && choice_offered)
}

/// Run one chat action: choice 0 pin, 1 read, 2 copyId, 3 moveToProject,
/// 4 rename, 5 archive, 6 delete, 7 unknown (valid no-op, not a
/// decline; decline choice > 7). Stage 0 dispatch, 1 post-await owner
/// gate, 2 move toast gates, 3 move-picked/rename/delete post gates,
/// 4 failure toast (decline stage > 4). Bit0
/// proceed/apply, bit1 refresh after, bit2 toast, bit3 remove row,
/// bit4 remove composer draft (HEAD runs it even if the owner changed
/// during the delete).
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_run_action_plan(
    choice: i64,
    stage: i64,
    mounted: bool,
    owner_current: bool,
    flag_a: bool,
) -> i32 {
    if !(0..=7).contains(&choice) {
        return -1;
    }
    match stage {
        0 => i32::from(choice != 7),
        1 => match choice {
            0 => {
                if owner_current {
                    1 | 2
                } else {
                    0
                }
            }
            1 | 2 => 1,
            3 => i32::from(owner_current),
            4 => i32::from(owner_current && flag_a),
            5 => {
                if owner_current {
                    8 | if mounted { 4 } else { 0 }
                } else {
                    0
                }
            }
            6 => i32::from(owner_current && flag_a),
            _ => 0,
        },
        2 => match choice {
            // Move: flag_a true = projects-empty toast (mounted only,
            // owner already gated), false = final toast (mounted+owner).
            3 => {
                if flag_a {
                    i32::from(mounted) * 4
                } else {
                    i32::from(mounted && owner_current) * 4
                }
            }
            _ => 0,
        },
        3 => match choice {
            // Move picked gate: flag_a = a project was picked.
            3 => i32::from(flag_a && owner_current),
            4 => {
                if owner_current {
                    1 | 2
                } else {
                    0
                }
            }
            6 => 16 | if owner_current { 8 } else { 0 },
            _ => 0,
        },
        4 => i32::from(mounted) * 4,
        _ => -1,
    }
}

/// Sidebar list: filter 0 all, 1 running, 2 needsYou, 3 crons (decline
/// filter > 3). Bit0 pinned section, bit1 error line, bit2 empty line
/// (HEAD else-if: never with the error), bit3 load-more button, bit4
/// loading spinner, bit5 grouped sections, bit6 recent label, bit7
/// navigation tiles (hidden while a search query is active so results
/// are not pushed below the fold).
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_list_plan(
    filter: i64,
    query_nonempty: bool,
    loading: bool,
    has_more: bool,
    error_present: bool,
    all_empty: bool,
    filtered_empty: bool,
    pinned_nonempty: bool,
    rest_nonempty: bool,
    group_status: bool,
) -> i32 {
    if !(0..=3).contains(&filter) {
        return -1;
    }
    let error_shown = error_present && (query_nonempty || all_empty);
    (if filter == 0 { 1 } else { 0 })
        | (if error_shown { 2 } else { 0 })
        | (if !error_shown && !loading && filtered_empty {
            4
        } else {
            0
        })
        | (if has_more && !loading && !query_nonempty {
            8
        } else {
            0
        })
        | (if loading { 16 } else { 0 })
        | (if group_status { 32 } else { 0 })
        | (if pinned_nonempty && rest_nonempty {
            64
        } else {
            0
        })
        | (if query_nonempty { 0 } else { 128 })
}

/// Filter chip tap: filter 0..=3 (decline > 3), current_filter likewise.
/// Bit0 set the filter, bit1 browseCrons argument is true (crons chip).
/// HEAD sets and calls browseCrons even for the current filter.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_filter_tap_plan(filter: i64, current_filter: i64) -> i32 {
    if !(0..=3).contains(&filter) || !(0..=3).contains(&current_filter) {
        -1
    } else {
        1 | if filter == 3 { 2 } else { 0 }
    }
}

/// Gateway/profile switcher: action 0 gateway, 1 server profile;
/// stage 0 pick result, 1 failure (decline action > 1 or stage > 1).
/// Bit0 add gateway, bit1 switch gateway, bit2 switch profile,
/// bit3 failure toast on mounted.
#[flutter_rust_bridge::frb(sync)]
pub fn ss2_switcher_plan(action: i64, stage: i64, flag_a: bool, flag_b: bool, flag_c: bool) -> i32 {
    if !(0..=1).contains(&action) {
        return -1;
    }
    match stage {
        0 => match action {
            0 => {
                if !flag_a {
                    0
                } else if flag_b {
                    1
                } else if flag_c {
                    0
                } else {
                    2
                }
            }
            _ => i32::from(flag_a && flag_b && flag_c) * 4,
        },
        1 => match action {
            0 => 0,
            _ => i32::from(flag_a) * 8,
        },
        _ => -1,
    }
}

#[cfg(test)]
mod ss2_tests {
    use super::*;

    #[test]
    fn ss2_truth_tables() {
        for bits in 0..16u32 {
            let b = |i: u32| bits & (1 << i) != 0;
            assert_eq!(
                ss2_scope_swap_plan(b(0), b(1), b(2)),
                if b(0) {
                    1
                } else {
                    2 | (i32::from(b(1)) * 4) | (i32::from(b(2)) * 8)
                }
            );
            assert_eq!(ss2_mode_changed_plan(b(0)), if b(0) { 1 } else { 2 });
            assert_eq!(ss2_browse_crons_plan(b(0), b(1)), i32::from(b(0) != b(1)));
            assert_eq!(
                ss2_event_debounce_plan(b(0), b(1), b(2)),
                if !b(0) {
                    0
                } else {
                    i32::from(b(2)) | 2 | (i32::from(b(1)) * 4)
                }
            );
            let update = b(1) && (b(2) || b(3));
            assert_eq!(
                ss2_mark_read_plan(b(0), b(1), b(2), b(3), true),
                if b(0) {
                    0
                } else {
                    1 | (i32::from(update) * 2) | (i32::from(update) * 4) | 8
                }
            );
            assert_eq!(
                ss2_mark_unread_plan(b(0), b(1)),
                1 | (i32::from(b(0) && b(1)) * 2) | 4
            );
            assert_eq!(
                ss2_search_plan(b(0), b(1), b(2)),
                i32::from(b(0) || b(1))
                    | if b(0) { 2 } else { 4 }
                    | 8
                    | (i32::from(b(2)) * 16) | (i32::from(b(0) || b(1)) * 32)
            );
            assert_eq!(ss2_clear_search_plan(b(0)), i32::from(b(0)) | 6);
            assert_eq!(
                ss2_model_dispose_plan(b(0), b(1), b(2)),
                71 | (i32::from(b(0)) * 8) | (i32::from(b(1)) * 16) | (i32::from(b(2)) * 32)
            );
            assert_eq!(
                ss2_action_items_mask(b(0), b(1), b(2)),
                i32::from(b(0)) | (i32::from(!b(1)) * 2) | (i32::from(b(2)) * 4) | 120
            );
            assert_eq!(
                ss2_actions_gate_plan(b(0), b(1), b(2), b(3), true),
                i32::from(b(0) && b(1) && b(2) && b(3))
            );
        }
        for stage in -1..=3i64 {
            for bits in 0..4u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = match stage {
                    0 => (if b(1) { 1 } else { 2 }) | 4,
                    1 => i32::from(b(0)) * 8,
                    2 => 16,
                    _ => -1,
                };
                assert_eq!(ss2_refresh_coalesce_plan(stage, b(0), b(1)), want);
                let want_life = match stage {
                    0 => {
                        if b(0) {
                            1
                        } else {
                            2
                        }
                    }
                    1 => i32::from(!b(0)) * 4,
                    2 => 8,
                    _ => -1,
                };
                assert_eq!(ss2_sidebar_lifecycle_plan(stage, b(0)), want_life);
            }
        }
        // Refresh-once page termination: pages=10 valid break, 11 declines.
        for pages in [-1i64, 0, 1, 9, 10, 11] {
            for bits in 0..4u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = if !(0..=10).contains(&pages) {
                    -1
                } else if pages >= 10 || !b(0) || b(1) {
                    2
                } else {
                    0
                };
                assert_eq!(ss2_refresh_once_plan(3, b(0), b(1), pages, 0, 20), want);
                let want_more = if !(0..=10).contains(&pages) {
                    -1
                } else if pages >= 10 || !b(0) {
                    2
                } else {
                    0
                };
                assert_eq!(
                    ss2_load_more_plan(2, b(0), false, false, pages, 0, 20),
                    want_more
                );
            }
        }
        assert_eq!(ss2_refresh_once_plan(3, true, false, 10, 0, 20), 2);
        assert_eq!(ss2_refresh_once_plan(3, true, false, 11, 0, 20), -1);
        assert_eq!(ss2_refresh_once_plan(3, true, false, 1, -1, 20), -1);
        assert_eq!(ss2_refresh_once_plan(0, false, false, 0, 0, 20), 0);
        assert_eq!(ss2_refresh_once_plan(0, true, false, 0, 0, 20), 1);
        assert_eq!(ss2_refresh_once_plan(0, true, true, 0, 0, 20), 2);
        assert_eq!(ss2_refresh_once_plan(6, true, true, 0, 0, 20), -1);
        assert_eq!(ss2_load_more_plan(0, false, true, false, 0, 0, 20), 1);
        assert_eq!(ss2_load_more_plan(0, true, true, false, 0, 0, 20), 0);
        assert_eq!(ss2_load_more_plan(5, true, true, false, 0, 0, 20), -1);
        for action in -1..=2i64 {
            for bits in 0..8u32 {
                let b = |i: u32| bits & (1 << i) != 0;
                let want = match action {
                    0 => i32::from(b(0)) | (i32::from(b(1)) * 6),
                    1 => (i32::from(b(0)) * 8) | (i32::from(b(0) && b(1)) * 16) | 96,
                    _ => -1,
                };
                assert_eq!(ss2_replace_remove_plan(action, b(0), b(1), b(2)), want);
            }
        }
        // Run-action choice boundary: 7 unknown is a valid no-op, 8 declines.
        for choice in -1..=8i64 {
            for stage in -1..=5i64 {
                for bits in 0..8u32 {
                    let b = |i: u32| bits & (1 << i) != 0;
                    let got = ss2_run_action_plan(choice, stage, b(0), b(1), b(2));
                    if !(0..=7).contains(&choice) || !(0..=4).contains(&stage) {
                        assert_eq!(got, -1);
                    } else if stage == 0 {
                        assert_eq!(got, i32::from(choice != 7));
                    } else if choice == 7 {
                        assert_eq!(got, if stage == 4 { i32::from(b(0)) * 4 } else { 0 });
                    }
                }
            }
        }
        assert_eq!(ss2_run_action_plan(7, 0, true, true, true), 0);
        assert_eq!(ss2_run_action_plan(8, 0, true, true, true), -1);
        assert_eq!(ss2_run_action_plan(6, 3, false, false, false), 16);
        assert_eq!(ss2_run_action_plan(6, 3, false, true, false), 24);
        assert_eq!(ss2_run_action_plan(5, 1, true, true, false), 12);
        assert_eq!(ss2_run_action_plan(0, 1, false, true, false), 3);
        // List filter boundary: 3 valid, 4 declines.
        for filter in -1..=4i64 {
            let got = ss2_list_plan(
                filter, false, false, true, false, false, true, true, true, true,
            );
            if !(0..=3).contains(&filter) {
                assert_eq!(got, -1);
            } else {
                assert_eq!(got & 1, i32::from(filter == 0));
                assert_eq!(got & 4, 4);
                assert_eq!(got & 8, 8);
            }
        }
        // Error line suppresses the empty line (HEAD else-if).
        let masked = ss2_list_plan(
            0, true, false, false, true, false, true, false, false, false,
        );
        assert_eq!(masked & 2, 2);
        assert_eq!(masked & 4, 0);
        // Navigation tiles: shown with no query, hidden while searching.
        assert_eq!(masked & 128, 0);
        let browsing = ss2_list_plan(
            0, false, false, false, false, false, false, false, false, false,
        );
        assert_eq!(browsing & 128, 128);
        for filter in -1..=4i64 {
            assert_eq!(
                ss2_filter_tap_plan(filter, 0),
                if (0..=3).contains(&filter) {
                    1 | (i32::from(filter == 3) * 2)
                } else {
                    -1
                }
            );
        }
        assert_eq!(ss2_filter_tap_plan(0, 4), -1);
        for action in -1..=2i64 {
            for stage in -1..=2i64 {
                for bits in 0..8u32 {
                    let b = |i: u32| bits & (1 << i) != 0;
                    let want = if !(0..=1).contains(&action) {
                        -1
                    } else {
                        match stage {
                            0 => match action {
                                0 => {
                                    if !b(0) {
                                        0
                                    } else if b(1) {
                                        1
                                    } else if b(2) {
                                        0
                                    } else {
                                        2
                                    }
                                }
                                _ => i32::from(b(0) && b(1) && b(2)) * 4,
                            },
                            1 => match action {
                                0 => 0,
                                _ => i32::from(b(0)) * 8,
                            },
                            _ => -1,
                        }
                    };
                    assert_eq!(ss2_switcher_plan(action, stage, b(0), b(1), b(2)), want);
                }
            }
        }
    }
}
