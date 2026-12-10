//! Pure decisions from `presentation_settings.dart`. Only flags, codes and
//! counts cross; ids, labels, theme bytes, queries and errors stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn prs_prepare_code(prepared: bool, has_host: bool) -> i64 {
    if prepared {
        0
    } else if has_host {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_visible(query_empty: bool, any_match: bool) -> bool {
    query_empty || any_match
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_jump_gate(has_target: bool, mounted: bool) -> bool {
    has_target && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_tour_move_code(has_tour: bool, next: i64, count: i64) -> i64 {
    if !has_tour {
        0
    } else if next < 0 || next >= count {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_tour_last_code(index: i64, count: i64) -> i64 {
    if count > 0 && index == count - 1 {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_section_active(has_tour: bool, id_equal: bool) -> bool {
    has_tour && id_equal
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_run_gate(busy: bool) -> bool {
    !busy
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_error_code(is_format: bool) -> i64 {
    if is_format {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_pick_code(
    has_injected: bool,
    file_null: bool,
    picked_empty: bool,
    stream_null: bool,
) -> i64 {
    if has_injected {
        if file_null {
            0
        } else {
            1
        }
    } else if picked_empty {
        0
    } else if stream_null {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_import_gate(is_null: bool, mounted: bool) -> bool {
    !is_null && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_tip_shown(dismissed: bool) -> bool {
    !dismissed
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_search_shown(query_empty: bool) -> bool {
    !query_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_no_match(query_empty: bool, matches_empty: bool) -> bool {
    !query_empty && matches_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_theme_selected_code(equal: bool) -> i64 {
    if equal {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_brightness_code(is_dark: bool) -> i64 {
    if is_dark {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_enabled(busy: bool) -> bool {
    !busy
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_reset_shown(count: i64) -> bool {
    count > 0
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_build_code(prepared: bool) -> i64 {
    if prepared {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_error_shown(has_error: bool) -> bool {
    has_error
}
#[flutter_rust_bridge::frb(sync)]
pub fn prs_face_code(index: i64) -> i64 {
    if (0..=3).contains(&index) {
        index
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn precedence() {
        assert_eq!(prs_prepare_code(true, false), 0);
        assert_eq!(prs_prepare_code(false, true), 1);
        assert_eq!(prs_prepare_code(false, false), 2);
        assert!(prs_visible(true, false));
        assert!(!prs_visible(false, false));
        assert!(!prs_jump_gate(true, false));
        assert_eq!(prs_tour_move_code(false, 0, 5), 0);
        assert_eq!(prs_tour_move_code(true, -1, 5), 1);
        assert_eq!(prs_tour_move_code(true, 5, 5), 1);
        assert_eq!(prs_tour_move_code(true, 4, 5), 2);
        assert_eq!(prs_tour_last_code(4, 5), 1);
        assert_eq!(prs_tour_last_code(0, 0), 0);
        assert!(!prs_section_active(true, false));
        assert!(!prs_run_gate(true));
        assert_eq!(prs_error_code(true), 1);
        assert_eq!(prs_pick_code(true, true, false, false), 0);
        assert_eq!(prs_pick_code(true, false, true, true), 1);
        assert_eq!(prs_pick_code(false, false, true, true), 0);
        assert_eq!(prs_pick_code(false, false, false, true), 2);
        assert_eq!(prs_pick_code(false, false, false, false), 3);
        assert!(!prs_import_gate(false, false));
        assert!(!prs_tip_shown(true));
        assert!(prs_no_match(false, true));
        assert!(!prs_enabled(true));
        assert!(prs_reset_shown(1));
        assert_eq!(prs_face_code(9), 0);
        assert_eq!(prs_face_code(2), 2);
    }
}
