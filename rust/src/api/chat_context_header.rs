//! Pure decisions from `core/widgets/chat_context_header.dart`.
//! Only flags/codes/counts cross; project/model/effort/connection text,
//! l10n, icons, colors and geometry objects stay Dart. Trim, lowercase,
//! string equality and enum index are computed in Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn cch_project_label_code(project_missing_or_empty: bool) -> i64 {
    if project_missing_or_empty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_trailing_label_code(status_index: i64) -> i64 {
    // connected=0 hides the trailing state label; every other state shows it.
    if status_index == 0 { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_connection_icon_code(status_index: i64) -> i64 {
    match status_index {
        0 => 0,     // connected: circle
        1 | 2 => 1, // connecting/reconnecting: sync
        _ => 2,     // offline: cloud_off (unknown unreachable from enum)
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_connection_color_code(status_index: i64) -> i64 {
    match status_index {
        0 => 0,     // connected: success
        1 | 2 => 1, // connecting/reconnecting: warning
        _ => 2,     // offline: danger
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_effort_chip_code(clamp_is_null: bool) -> i64 {
    if clamp_is_null { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_reasoning_label_code(normalized_index: i64) -> i64 {
    // Dart maps ''/none=0, minimal=1, low=2, medium=3, high=4, xhigh=5,
    // max=6, ultra=7, unknown=-1 (raw value shown). Identity, no clamp.
    normalized_index
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_header_height_code() -> i64 {
    48
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_chip_constraints_code(trailing_is_null: bool) -> i64 {
    if trailing_is_null { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_chip_max_width_code() -> i64 {
    220
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_icon_size_code() -> i64 {
    13
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_icon_color_code(icon_color_is_null: bool) -> i64 {
    if icon_color_is_null { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_label_gap_code() -> i64 {
    5
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_label_max_width_code() -> i64 {
    160
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_trailing_section_code(trailing_is_null: bool) -> i64 {
    if trailing_is_null { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_trailing_gap_code() -> i64 {
    4
}
#[flutter_rust_bridge::frb(sync)]
pub fn cch_trailing_color_code(icon_color_is_null: bool) -> i64 {
    if icon_color_is_null { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn chat_context_header_match_dart() {
        assert_eq!(cch_project_label_code(true), 1);
        assert_eq!(cch_project_label_code(false), 0);
        // Trailing state label hidden only when connected.
        assert_eq!(cch_trailing_label_code(0), 0);
        assert_eq!(cch_trailing_label_code(1), 1);
        assert_eq!(cch_trailing_label_code(2), 1);
        assert_eq!(cch_trailing_label_code(3), 1);
        assert_eq!(cch_connection_icon_code(0), 0);
        assert_eq!(cch_connection_icon_code(1), 1);
        assert_eq!(cch_connection_icon_code(2), 1);
        assert_eq!(cch_connection_icon_code(3), 2);
        assert_eq!(cch_connection_color_code(0), 0);
        assert_eq!(cch_connection_color_code(1), 1);
        assert_eq!(cch_connection_color_code(2), 1);
        assert_eq!(cch_connection_color_code(3), 2);
        // No clamp: plain label; clamp present: picked->wire arrow.
        assert_eq!(cch_effort_chip_code(true), 1);
        assert_eq!(cch_effort_chip_code(false), 0);
        for i in -1..=7 {
            assert_eq!(cch_reasoning_label_code(i), i);
        }
        assert_eq!(cch_header_height_code(), 48);
        assert_eq!(cch_chip_constraints_code(true), 1);
        assert_eq!(cch_chip_constraints_code(false), 0);
        assert_eq!(cch_chip_max_width_code(), 220);
        assert_eq!(cch_icon_size_code(), 13);
        assert_eq!(cch_icon_color_code(true), 1);
        assert_eq!(cch_icon_color_code(false), 0);
        assert_eq!(cch_label_gap_code(), 5);
        assert_eq!(cch_label_max_width_code(), 160);
        assert_eq!(cch_trailing_section_code(true), 0);
        assert_eq!(cch_trailing_section_code(false), 1);
        assert_eq!(cch_trailing_gap_code(), 4);
        assert_eq!(cch_trailing_color_code(true), 1);
        assert_eq!(cch_trailing_color_code(false), 0);
    }
}
