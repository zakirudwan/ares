//! Pure decisions from `nextgen/ui/widgets.dart`. Only flags, codes and
//! counts cross; text, colours, controllers, icons and callbacks stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn ngui_glow_shown(glow: bool) -> bool {
    glow
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_row_icon_shown(icon_present: bool) -> bool {
    icon_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_row_subtitle_shown(present: bool, non_empty: bool) -> bool {
    present && non_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_row_trailing_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_row_chevron_shown(trailing_present: bool, on_tap_present: bool) -> bool {
    !trailing_present && on_tap_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_row_title_code(danger: bool) -> i64 {
    // 0 normal text, 1 danger.
    if danger { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_row_icon_code(danger: bool) -> i64 {
    // 0 secondary text, 1 danger.
    if danger { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_pill_leading_shown(icon_present: bool, leading_present: bool) -> bool {
    icon_present || leading_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_pill_use_leading(leading_present: bool) -> bool {
    leading_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_primary_busy_shown(busy: bool) -> bool {
    busy
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_primary_press_code(busy: bool, on_pressed_present: bool) -> i64 {
    // 0 disabled (null), 1 callback.
    if busy || !on_pressed_present { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_button_icon_shown(icon_present: bool) -> bool {
    icon_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_field_label_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_field_suggestions_enabled(obscure: bool) -> bool {
    !obscure
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_card_source_code(has_color: bool, has_border: bool) -> i64 {
    // Bit 1 custom colour, bit 2 custom border.
    (has_color as i64) | ((has_border as i64) << 1)
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_section_trailing_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_toast_shown(has_messenger: bool) -> bool {
    has_messenger
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_stamp_locale_code(full_exists: bool, language_exists: bool) -> i64 {
    // 0 full locale, 1 language code, 2 en.
    if full_exists {
        0
    } else if language_exists {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_empty_header_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_empty_icon_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_empty_header_gap(icon_present: bool) -> i64 {
    if icon_present { 30 } else { 26 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_empty_title_widget_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_empty_body_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_empty_action_shown(present: bool) -> bool {
    present
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_ago_bucket(seconds: i64, minutes: i64, hours: i64, days: i64) -> i64 {
    // 0 now, 1 minutes, 2 hours, 3 days, 4 weeks, 5 years.
    if seconds < 60 {
        0
    } else if minutes < 60 {
        1
    } else if hours < 24 {
        2
    } else if days < 7 {
        3
    } else if days < 365 {
        4
    } else {
        5
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_ago_value(bucket: i64, minutes: i64, hours: i64, days: i64) -> i64 {
    // Dart floors days/7 and days/365; both operands are non-negative in
    // those buckets, so integer division matches.
    match bucket {
        1 => minutes,
        2 => hours,
        3 => days,
        4 => days / 7,
        5 => days / 365,
        _ => 0,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_compact_bucket(ge_billion: bool, ge_million: bool, ge_thousand: bool) -> i64 {
    // 0 plain, 1 thousands, 2 millions, 3 billions.
    if ge_billion {
        3
    } else if ge_million {
        2
    } else if ge_thousand {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_stamp_same_day(year_eq: bool, month_eq: bool, day_eq: bool) -> bool {
    year_eq && month_eq && day_eq
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_stamp_date_code(same_day: bool, year_eq: bool) -> i64 {
    // 0 clock only, 1 month-day, 2 year-month-day.
    if same_day {
        0
    } else if year_eq {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_stamp_clock_code(seconds: bool, h24: bool) -> i64 {
    // 0 jm, 1 jms, 2 Hm, 3 Hms.
    match (seconds, h24) {
        (false, false) => 0,
        (true, false) => 1,
        (false, true) => 2,
        (true, true) => 3,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn ngui_confirm_result(ok_present: bool, ok: bool) -> bool {
    ok_present && ok
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(ngui_glow_shown(true));
        assert!(!ngui_row_subtitle_shown(true, false));
        assert!(ngui_row_subtitle_shown(true, true));
        assert!(ngui_row_chevron_shown(false, true));
        assert!(!ngui_row_chevron_shown(true, true));
        assert!(!ngui_row_chevron_shown(false, false));
        assert_eq!(ngui_row_title_code(true), 1);
        assert_eq!(ngui_row_icon_code(false), 0);
        assert!(ngui_pill_leading_shown(false, true));
        assert!(!ngui_pill_leading_shown(false, false));
        assert_eq!(ngui_primary_press_code(true, true), 0);
        assert_eq!(ngui_primary_press_code(false, false), 0);
        assert_eq!(ngui_primary_press_code(false, true), 1);
        assert!(!ngui_field_suggestions_enabled(true));
        assert_eq!(ngui_empty_header_gap(false), 26);
        assert_eq!(ngui_empty_header_gap(true), 30);
        assert_eq!(ngui_ago_bucket(-5, -1, 0, 0), 0);
        assert_eq!(ngui_ago_bucket(59, 0, 0, 0), 0);
        assert_eq!(ngui_ago_bucket(60, 1, 0, 0), 1);
        assert_eq!(ngui_ago_bucket(3600, 60, 1, 0), 2);
        assert_eq!(ngui_ago_bucket(86400, 1440, 24, 1), 3);
        assert_eq!(ngui_ago_bucket(604800, 10080, 168, 7), 4);
        assert_eq!(ngui_ago_bucket(31536000, 525600, 8760, 365), 5);
        assert_eq!(ngui_ago_value(4, 0, 0, 13), 1);
        assert_eq!(ngui_ago_value(5, 0, 0, 730), 2);
        assert_eq!(ngui_compact_bucket(true, true, true), 3);
        assert_eq!(ngui_compact_bucket(false, true, true), 2);
        assert_eq!(ngui_compact_bucket(false, false, true), 1);
        assert_eq!(ngui_compact_bucket(false, false, false), 0);
        assert!(ngui_stamp_same_day(true, true, true));
        assert!(!ngui_stamp_same_day(true, true, false));
        assert_eq!(ngui_stamp_date_code(true, false), 0);
        assert_eq!(ngui_stamp_date_code(false, true), 1);
        assert_eq!(ngui_stamp_date_code(false, false), 2);
        assert_eq!(ngui_stamp_clock_code(false, false), 0);
        assert_eq!(ngui_stamp_clock_code(true, true), 3);
        assert!(!ngui_confirm_result(false, true));
        assert!(ngui_confirm_result(true, true));
        assert_eq!(ngui_card_source_code(true, false), 1);
        assert_eq!(ngui_card_source_code(false, true), 2);
        assert_eq!(ngui_stamp_locale_code(true, true), 0);
        assert_eq!(ngui_stamp_locale_code(false, true), 1);
        assert_eq!(ngui_stamp_locale_code(false, false), 2);
    }
}
