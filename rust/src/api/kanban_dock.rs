//! Pure decisions from `kanban_dock.dart`.
//! Only flags and counts cross; status text, titles, ids, assignees,
//! labels, icons, colours and gateway objects stay in Dart.

/// Status code from equality flags computed in Dart: 1 triage, 2 todo,
/// 3 scheduled, 4 ready, 5 running, 6 blocked, 7 review, 8 done,
/// 9 archived, 0 unknown (Dart shows the raw word).
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn kd_status_code(
    triage: bool,
    todo: bool,
    scheduled: bool,
    ready: bool,
    running: bool,
    blocked: bool,
    review: bool,
    done: bool,
    archived: bool,
) -> i64 {
    if triage {
        1
    } else if todo {
        2
    } else if scheduled {
        3
    } else if ready {
        4
    } else if running {
        5
    } else if blocked {
        6
    } else if review {
        7
    } else if done {
        8
    } else if archived {
        9
    } else {
        0
    }
}
/// Colour code: 0 accent, 1 danger, 2 warning, 3 success, 4 dim.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_status_color_code(
    running: bool,
    blocked: bool,
    review: bool,
    scheduled: bool,
    done: bool,
) -> i64 {
    if running {
        0
    } else if blocked {
        1
    } else if review || scheduled {
        2
    } else if done {
        3
    } else {
        4
    }
}
/// Collapsed label adds the finished count only when some settled.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_label_show_done(settled_count: i64) -> bool {
    settled_count > 0
}
/// Dots beyond the four drawn; Dart shows the remainder when positive.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_dots_extra(count: i64) -> i64 {
    count - 4
}
/// Show-all row beyond five visible rows.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_show_all(count: i64) -> bool {
    count > 5
}
/// Meta code: 0 none, 1 status, 2 assignee, 3 both.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_meta_code(status_present: bool, assignee_present: bool) -> i64 {
    match (status_present, assignee_present) {
        (true, true) => 3,
        (true, false) => 1,
        (false, true) => 2,
        (false, false) => 0,
    }
}
/// On screen only when ticker, route, pane and visibility all agree.
/// The lookups stay in Dart so dependencies register there.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_on_screen(
    ticker_enabled: bool,
    route_not_false: bool,
    pane_visible: bool,
    visibility: bool,
) -> bool {
    ticker_enabled && route_not_false && pane_visible && visibility
}
/// Attach code: 0 keep, 1 detach old then attach wanted,
/// 2 detach old only.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_attach_code(identical: bool, has_wanted: bool) -> i64 {
    if identical {
        0
    } else if has_wanted {
        1
    } else {
        2
    }
}
/// Classic dock drawn only with cards.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_dock_visible(count: i64) -> bool {
    count > 0
}
/// Current card title shows beside the folded row only.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_current_shown(has_current: bool, open: bool) -> bool {
    has_current && !open
}
/// A blocked dock refreshes once before opening is decided.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_open_refresh(has_block: bool) -> bool {
    has_block
}
/// Opening refused when a block remains and it refuses open.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_open_refused(has_block: bool, refuses_open: bool) -> bool {
    has_block && refuses_open
}
/// Board opens as a pane only when a host exists and fits.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_open_pane(has_pane: bool, fits: bool) -> bool {
    has_pane && fits
}
/// Pane request shown only while the chat stays wide enough.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_pane_shown(fits: bool, has_request: bool) -> bool {
    fits && has_request
}
/// Narrowing under an open pane schedules its close.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_pane_close_schedule(has_request: bool, fits: bool) -> bool {
    has_request && !fits
}
/// Close acts only when a request is held.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_close_acts(has_request: bool) -> bool {
    has_request
}
/// Back pops the pane navigator first, else closes the pane.
#[flutter_rust_bridge::frb(sync)]
pub fn kd_pop_code(can_pop: bool) -> i64 {
    if can_pop {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn status_and_colour() {
        assert_eq!(
            kd_status_code(false, false, false, false, true, false, false, false, false),
            5
        );
        assert_eq!(
            kd_status_code(false, false, false, false, false, false, false, false, false),
            0
        );
        assert_eq!(kd_status_color_code(false, false, true, false, false), 2);
        assert_eq!(kd_status_color_code(false, false, false, false, false), 4);
    }

    #[test]
    fn rows_and_meta() {
        assert_eq!(kd_dots_extra(7), 3);
        assert!(kd_show_all(6));
        assert!(!kd_show_all(5));
        assert_eq!(kd_meta_code(true, true), 3);
        assert_eq!(kd_meta_code(false, false), 0);
        assert!(kd_label_show_done(1));
    }

    #[test]
    fn attach_and_open() {
        assert!(kd_on_screen(true, true, true, true));
        assert!(!kd_on_screen(true, false, true, true));
        assert_eq!(kd_attach_code(true, false), 0);
        assert_eq!(kd_attach_code(false, true), 1);
        assert_eq!(kd_attach_code(false, false), 2);
        assert!(kd_open_refused(true, true));
        assert!(!kd_open_pane(true, false));
        assert!(kd_pane_close_schedule(true, false));
    }
}
