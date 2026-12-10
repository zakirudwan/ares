//! Pure decisions from `slash_suggestions.dart`.
//! Only flags and counts cross; query text, command names, descriptions,
//! session ids and gateway content stay in Dart.

/// Box visible for a live query with focus, unless dismissed; argument
/// queries additionally need rows.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_visible(
    query_present: bool,
    dismissed: bool,
    has_focus: bool,
    is_argument: bool,
    items_empty: bool,
) -> bool {
    query_present && !dismissed && has_focus && (!is_argument || !items_empty)
}
/// Loading while debounce, ask, or catalogue load is active.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_loading(timer_active: bool, asking_current: bool, catalog_loading: bool) -> bool {
    timer_active || asking_current || catalog_loading
}
/// Gateway may be asked when connected and completion is supported.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_can_ask(connected: bool, unsupported: bool) -> bool {
    connected && !unsupported
}
/// Back dismisses a mounted visible box.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_dismiss_for_back(mounted: bool, visible: bool) -> bool {
    mounted && visible
}
/// Reattach listeners when controller, focus, or catalogue identity changed.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_reattach(controller_diff: bool, focus_diff: bool, catalog_diff: bool) -> bool {
    controller_diff || focus_diff || catalog_diff
}
/// Catalogue update applies only while mounted with a query.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_catalog_applies(mounted: bool, query_present: bool) -> bool {
    mounted && query_present
}
/// Update code: 0 close, 1 keep as-is, 2 proceed with the new query.
/// Order mirrors Dart: no query closes, same query keeps, a non-edit
/// that is not visible closes, argument without gateway closes.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_update_code(
    query_present: bool,
    same_as: bool,
    edited: bool,
    visible: bool,
    is_argument: bool,
    can_ask: bool,
) -> i64 {
    if !query_present {
        0
    } else if same_as {
        1
    } else if !edited && !visible {
        0
    } else if is_argument && !can_ask {
        0
    } else {
        2
    }
}
/// Carried rows only between two argument queries.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_carry(previous_present: bool, previous_argument: bool, is_argument: bool) -> bool {
    previous_present && previous_argument && is_argument
}
/// Marked row survives recompute only when user-marked and in range.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_marked_valid(marked_by_user: bool, marked: i64, items_len: i64) -> bool {
    marked_by_user && marked < items_len
}
/// Recompute source code: 0 local catalogue, 1 server rows,
/// 2 carried rows filtered, 3 empty. Non-argument prefers a
/// non-argument server answer; argument uses server, else carried.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_recompute_code(
    is_argument: bool,
    server_present: bool,
    server_argument: bool,
) -> i64 {
    if !is_argument {
        if server_present && !server_argument {
            1
        } else {
            0
        }
    } else if server_present {
        if server_argument {
            1
        } else {
            3
        }
    } else {
        2
    }
}
/// New-option row kept when it extends typed text and differs trimmed.
/// String comparisons stay in Dart; only their flags cross.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_option_kept(starts_with: bool, trim_equal: bool) -> bool {
    starts_with && !trim_equal
}
/// Replace offset beyond typed length yields no options.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_options_blocked(replace_from: i64, typed_len: i64) -> bool {
    replace_from > typed_len
}
/// Schedule skipped without gateway, for bare slash browse, or cached
/// argument answers.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_schedule_skip(
    can_ask: bool,
    is_argument: bool,
    name_empty: bool,
    cache_contains: bool,
) -> bool {
    !can_ask || (!is_argument && name_empty) || (is_argument && cache_contains)
}
/// Ask reply still owns rows when mounted and epoch matches.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_ask_current(mounted: bool, epoch_equal: bool) -> bool {
    mounted && epoch_equal
}
/// Argument cache evicts oldest beyond 64 entries.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_cache_evict(len: i64) -> bool {
    len > 64
}
/// Accept appends a space except argument rows when disabled.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_append_space(is_argument: bool, append_argument_space: bool) -> bool {
    !is_argument || append_argument_space
}
/// Mark index wraps into range; empty list yields 0 and Dart returns
/// before calling. Dart modulo is non-negative for positive length.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_mark_index(index: i64, items_len: i64) -> i64 {
    if items_len <= 0 {
        0
    } else {
        index.rem_euclid(items_len)
    }
}
/// Reveal code: 0 none, 1 scroll up to row top, 2 scroll down to row
/// bottom. Geometry stays in Dart; only comparisons cross as flags.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_reveal_code(top_above: bool, bottom_below: bool) -> i64 {
    if top_above {
        1
    } else if bottom_below {
        2
    } else {
        0
    }
}
/// Key handling code: 0 pass to chained handler, 1 handled by box.
/// Swallowed keys and visible non-key-up events are handled here.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_key_route(swallowed: bool, is_key_up: bool, visible: bool) -> i64 {
    if swallowed || (!is_key_up && visible) {
        1
    } else {
        0
    }
}
/// Modifier or empty rows make the box ignore navigation keys.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_key_ignored(
    items_empty: bool,
    control: bool,
    meta: bool,
    alt: bool,
) -> bool {
    items_empty || control || meta || alt
}
/// Enter or Tab accepts only without Shift.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_accept_key(enter: bool, tab: bool, shift: bool) -> bool {
    (enter || tab) && !shift
}
/// Typed exactly: caret ends a non-argument token equal to the row.
/// Equality and kind stay in Dart; only flags cross.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_typed_exactly(
    query_present: bool,
    is_argument: bool,
    caret_at_token_end: bool,
    kind_option: bool,
    insert_equal: bool,
) -> bool {
    query_present && !is_argument && caret_at_token_end && !kind_option && insert_equal
}
/// Overlay shows only when visible with a non-degenerate transform.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_overlay_shows(visible: bool, determinant_zero: bool) -> bool {
    visible && !determinant_zero
}
/// Hover marks only on entering a different row.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_hover_marks(hovering: bool, marked_equal: bool) -> bool {
    hovering && !marked_equal
}
/// Sync code: 0 nothing, 1 show portal, 2 hide portal.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_sync_code(visible: bool, portal_showing: bool) -> i64 {
    if visible && !portal_showing {
        1
    } else if !visible && portal_showing {
        2
    } else {
        0
    }
}
/// Open-state report changes only when visibility differs.
#[flutter_rust_bridge::frb(sync)]
pub fn ssg_report_changed(visible: bool, reported: bool) -> bool {
    visible != reported
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn visible_and_loading() {
        assert!(ssg_visible(true, false, true, false, true));
        assert!(!ssg_visible(true, false, true, true, true));
        assert!(ssg_visible(true, false, true, true, false));
        assert!(!ssg_visible(true, true, true, false, false));
        assert!(ssg_loading(false, true, false));
        assert!(!ssg_loading(false, false, false));
    }

    #[test]
    fn update_codes() {
        assert_eq!(ssg_update_code(false, false, true, false, false, true), 0);
        assert_eq!(ssg_update_code(true, true, false, false, false, true), 1);
        assert_eq!(ssg_update_code(true, false, false, false, false, true), 0);
        assert_eq!(ssg_update_code(true, false, true, false, true, false), 0);
        assert_eq!(ssg_update_code(true, false, true, false, false, true), 2);
    }

    #[test]
    fn recompute_and_schedule() {
        assert_eq!(ssg_recompute_code(false, true, false), 1);
        assert_eq!(ssg_recompute_code(false, true, true), 0);
        assert_eq!(ssg_recompute_code(true, true, false), 3);
        assert_eq!(ssg_recompute_code(true, false, false), 2);
        assert!(ssg_schedule_skip(true, false, true, false));
        assert!(ssg_schedule_skip(true, true, false, true));
        assert!(!ssg_schedule_skip(true, true, false, false));
    }

    #[test]
    fn mark_and_keys() {
        assert_eq!(ssg_mark_index(-1, 5), 4);
        assert_eq!(ssg_mark_index(7, 5), 2);
        assert_eq!(ssg_mark_index(1, 0), 0);
        assert!(ssg_accept_key(true, false, false));
        assert!(!ssg_accept_key(true, false, true));
        assert!(ssg_typed_exactly(true, false, true, false, true));
        assert!(!ssg_typed_exactly(true, false, true, true, true));
    }
}
