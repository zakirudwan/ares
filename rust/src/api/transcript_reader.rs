//! Pure decisions from `core/widgets/transcript_reader.dart`. Only flags,
//! codes and counts cross; transcript text, query, ids, storage keys,
//! scroll geometry and callbacks stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn trd_scope_changed(
    owner_changed: bool,
    storage_changed: bool,
    scroll_changed: bool,
) -> bool {
    owner_changed || storage_changed || scroll_changed
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_dismiss_route_code(has_route: bool, is_active: bool) -> i64 {
    // 0 stay, 1 remove route.
    if has_route && is_active { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_restore_saved_usable(has_saved: bool, saved_le_one: bool, saved_finite: bool) -> bool {
    has_saved && !saved_le_one && saved_finite
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_restore_frame_code(
    mounted: bool,
    epoch_current: bool,
    has_clients: bool,
    has_dimensions: bool,
    max_extent_positive: bool,
) -> i64 {
    // 0 abort, 1 continue waiting, 2 proceed. Check order preserved.
    if !mounted || !epoch_current {
        0
    } else if !has_clients || !has_dimensions || !max_extent_positive {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_restore_max_frames() -> i64 {
    8
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_remember_clear(has_key: bool, has_prefs: bool) -> bool {
    has_key && has_prefs
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_latest_code(has_on_latest: bool, has_clients: bool) -> i64 {
    // 0 stay, 1 callback, 2 jump.
    if has_on_latest {
        1
    } else if has_clients {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_save_guard(has_clients: bool, has_scope: bool) -> bool {
    has_clients && has_scope
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_save_persist(has_prefs: bool, distance_finite: bool) -> bool {
    has_prefs && distance_finite
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_step_code(is_open: bool, hits_empty: bool) -> i64 {
    // 0 open, 1 clear, 2 select.
    if !is_open {
        0
    } else if hits_empty {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_step_index(at: i64, delta: i64, hit_count: i64) -> i64 {
    // Dart guarantees hit_count > 0. Dart % is Euclidean.
    let base = if at < 0 {
        if delta < 0 { hit_count - 1 } else { 0 }
    } else {
        at + delta
    };
    base.rem_euclid(hit_count)
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_reveal_frame_code(
    mounted: bool,
    epoch_current: bool,
    has_clients: bool,
    has_target: bool,
    has_sliver: bool,
    has_first_child: bool,
    has_row: bool,
) -> i64 {
    // 0 abort, 1 break unavailable, 2 reveal, 3 seek.
    if !mounted || !epoch_current || !has_clients {
        0
    } else if !has_target || !has_sliver || !has_first_child {
        1
    } else if has_row {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_reveal_max_frames() -> i64 {
    48
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_seek_forward(target_index: i64, last_index: i64) -> bool {
    target_index > last_index
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_seek_span_count(first_index: i64, last_index: i64) -> i64 {
    last_index - first_index + 1
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_seek_guess_code(has_lower: bool, has_upper: bool, forward: bool) -> i64 {
    // 0 bracket mean, 1 forward, 2 backward.
    if has_lower && has_upper {
        0
    } else if forward {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_timeline_result_code(has_choice: bool, has_prompt: bool) -> i64 {
    // 0 ignore, 1 latest, 2 select.
    if !has_choice {
        0
    } else if !has_prompt {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_nav_enabled(hit_count: i64) -> bool {
    hit_count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_counter_visible(query_empty: bool) -> bool {
    !query_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_scroll_notice_code(
    depth_zero: bool,
    is_user_scroll: bool,
    direction_idle: bool,
    is_scroll_end: bool,
    user_scrolling: bool,
) -> i64 {
    // 0 ignore, 1 mark user scrolling, 2 save and clear.
    if !depth_zero {
        0
    } else if is_user_scroll && !direction_idle {
        1
    } else if is_scroll_end && user_scrolling {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_marker_enabled(has_selected: bool) -> bool {
    has_selected
}
#[flutter_rust_bridge::frb(sync)]
pub fn trd_marker_paint_ready(has_sliver: bool, has_row: bool, has_root: bool) -> bool {
    has_sliver && has_row && has_root
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decisions() {
        assert!(trd_scope_changed(false, true, false));
        assert!(!trd_scope_changed(false, false, false));
        assert_eq!(trd_dismiss_route_code(true, true), 1);
        assert_eq!(trd_dismiss_route_code(true, false), 0);
        assert!(trd_restore_saved_usable(true, false, true));
        assert!(!trd_restore_saved_usable(true, true, true));
        assert_eq!(trd_restore_frame_code(false, true, true, true, true), 0);
        assert_eq!(trd_restore_frame_code(true, true, false, true, true), 1);
        assert_eq!(trd_restore_frame_code(true, true, true, true, true), 2);
        assert_eq!(trd_restore_max_frames(), 8);
        assert_eq!(trd_latest_code(true, true), 1);
        assert_eq!(trd_latest_code(false, true), 2);
        assert_eq!(trd_latest_code(false, false), 0);
        assert_eq!(trd_step_code(false, true), 0);
        assert_eq!(trd_step_code(true, true), 1);
        assert_eq!(trd_step_code(true, false), 2);
        // Euclidean wrap, matching Dart %.
        assert_eq!(trd_step_index(0, -1, 5), 4);
        assert_eq!(trd_step_index(-1, -1, 5), 4);
        assert_eq!(trd_step_index(-1, 1, 5), 0);
        assert_eq!(trd_step_index(4, 1, 5), 0);
        assert_eq!(
            trd_reveal_frame_code(true, true, true, true, true, true, true),
            2
        );
        assert_eq!(
            trd_reveal_frame_code(true, true, true, true, true, true, false),
            3
        );
        assert_eq!(
            trd_reveal_frame_code(true, true, true, false, true, true, false),
            1
        );
        assert_eq!(trd_reveal_max_frames(), 48);
        assert!(trd_seek_forward(9, 4));
        assert_eq!(trd_seek_span_count(2, 6), 5);
        assert_eq!(trd_seek_guess_code(true, true, false), 0);
        assert_eq!(trd_seek_guess_code(true, false, true), 1);
        assert_eq!(trd_seek_guess_code(false, true, false), 2);
        assert_eq!(trd_timeline_result_code(false, true), 0);
        assert_eq!(trd_timeline_result_code(true, false), 1);
        assert_eq!(trd_timeline_result_code(true, true), 2);
        assert!(trd_nav_enabled(3));
        assert!(!trd_nav_enabled(0));
        assert!(trd_counter_visible(false));
        assert_eq!(trd_scroll_notice_code(false, true, false, false, false), 0);
        assert_eq!(trd_scroll_notice_code(true, true, false, false, false), 1);
        assert_eq!(trd_scroll_notice_code(true, false, true, true, true), 2);
        assert!(trd_marker_enabled(true));
        assert!(trd_marker_paint_ready(true, true, true));
        assert!(!trd_marker_paint_ready(true, false, true));
    }
}
