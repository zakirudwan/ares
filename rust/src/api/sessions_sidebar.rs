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
