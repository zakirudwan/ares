//! Pure decisions from `assets_screen.dart`. Only flags, codes and counts
//! cross; ids, titles, paths, queries and session data stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ast_source_changed(identical: bool) -> bool {
    !identical
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_owns(mounted: bool, generation_eq: bool) -> bool {
    mounted && generation_eq
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_scan_refused(loading: bool, reset: bool) -> bool {
    loading && !reset
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_should_list(chats_mode: bool, recent_empty: bool, more: bool) -> bool {
    chats_mode && recent_empty && more
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_no_progress(next_offset: i64, offset: i64, has_more: bool) -> bool {
    next_offset <= offset && has_more
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_partial(partial: bool, page_partial: bool) -> bool {
    partial || page_partial
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_batch_count(queue_len: i64, batch: i64) -> i64 {
    queue_len.clamp(0, batch)
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_retry_remove(retry_mode: bool) -> bool {
    retry_mode
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_link_kind(is_link: bool) -> bool {
    is_link
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_older_enqueue(has_more: bool) -> bool {
    has_more
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_link_rows_hidden(kind_present: bool) -> bool {
    kind_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_visible_hidden(links_only: bool) -> bool {
    links_only
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_query_match(query_empty: bool, any_contains: bool) -> bool {
    query_empty || any_contains
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_kind_match(kind_present: bool, kind_equal: bool) -> bool {
    !kind_present || kind_equal
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_sort_code(time_cmp: i64) -> i64 {
    if time_cmp == 0 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_clear_shown(search_empty: bool) -> bool {
    !search_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_chip_selected(
    kind_null: bool,
    state_kind_null: bool,
    links_only: bool,
    kind_equal: bool,
) -> bool {
    if kind_null {
        state_kind_null && !links_only
    } else {
        kind_equal
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_failure_shown(list_failed: bool, failed_empty: bool) -> bool {
    list_failed || !failed_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_retry_enabled(loading: bool) -> bool {
    !loading
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_more_chats_shown(more: bool, recent_empty: bool) -> bool {
    more || !recent_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_older_shown(older_empty: bool) -> bool {
    !older_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_item_count(visible_len: i64) -> i64 {
    visible_len + 3
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_child_code(is_header: bool, is_footer: bool, is_empty: bool) -> i64 {
    if is_header {
        0
    } else if is_footer {
        1
    } else if is_empty {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_empty_shown(visible_empty: bool, loading: bool, links_empty: bool) -> bool {
    visible_empty && !loading && links_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_empty_title_code(assets_empty: bool) -> i64 {
    if assets_empty {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ast_offset_index(index: i64, delta: i64) -> i64 {
    index + delta
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn precedence() {
        assert!(ast_source_changed(false));
        assert!(!ast_owns(true, false));
        assert!(ast_scan_refused(true, false));
        assert!(!ast_scan_refused(true, true));
        assert!(ast_should_list(true, true, true));
        assert!(!ast_should_list(true, false, true));
        assert!(ast_no_progress(5, 5, true));
        assert!(!ast_no_progress(6, 5, true));
        assert!(!ast_no_progress(5, 5, false));
        assert!(ast_partial(false, true));
        assert_eq!(ast_batch_count(25, 10), 10);
        assert_eq!(ast_batch_count(3, 10), 3);
        assert!(ast_retry_remove(true));
        assert!(ast_link_rows_hidden(true));
        assert!(ast_query_match(true, false));
        assert!(!ast_query_match(false, false));
        assert!(ast_kind_match(false, false));
        assert!(!ast_kind_match(true, false));
        assert_eq!(ast_sort_code(0), 1);
        assert_eq!(ast_sort_code(-1), 0);
        assert!(!ast_clear_shown(true));
        assert!(ast_chip_selected(true, true, false, false));
        assert!(!ast_chip_selected(true, true, true, true));
        assert!(ast_chip_selected(false, false, true, true));
        assert!(ast_failure_shown(false, false));
        assert!(!ast_failure_shown(false, true));
        assert!(!ast_retry_enabled(true));
        assert!(ast_more_chats_shown(false, false));
        assert!(!ast_more_chats_shown(false, true));
        assert!(ast_older_shown(false));
        assert_eq!(ast_item_count(4), 7);
        assert_eq!(ast_child_code(true, true, true), 0);
        assert_eq!(ast_child_code(false, true, true), 1);
        assert_eq!(ast_child_code(false, false, true), 2);
        assert_eq!(ast_child_code(false, false, false), 3);
        assert!(ast_empty_shown(true, false, true));
        assert!(!ast_empty_shown(true, true, true));
        assert_eq!(ast_empty_title_code(true), 0);
        assert_eq!(ast_offset_index(3, -1), 2);
    }
}
