//! Pure decisions from `core/widgets/hermes_components.dart`.
//! Only flags/codes/counts cross; text/l10n/color/key stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_status_label_code(status_index: i64) -> i64 { status_index }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_snackbar_default_duration_seconds_code() -> i64 { 4 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_chip_text_route(has_label: bool) -> i64 { if has_label { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_chip_bg_alpha_permille() -> i64 { 140 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_chip_border_alpha_permille() -> i64 { 400 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_chip_semantics_container_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_optional_action_route(has_action_label: bool, has_on_action: bool) -> i64 {
    if has_action_label && has_on_action { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_section_show_count(has_count: bool) -> i64 { if has_count { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_section_count_vertical_padding_code() -> i64 { 2 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_card_accent_route(has_status: bool) -> i64 { if has_status { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_card_bg_alpha_permille(has_status: bool) -> i64 { if has_status { 80 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_card_border_alpha_permille(has_status: bool) -> i64 { if has_status { 500 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_card_tappable_route(has_on_tap: bool, has_on_long_press: bool) -> i64 {
    if has_on_tap || has_on_long_press { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_card_min_height_code() -> i64 { 48 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_state_icon_size_code() -> i64 { 40 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_error_tone_route(informational: bool) -> i64 { if informational { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_error_show_retry(has_on_retry: bool) -> i64 { if has_on_retry { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_skeleton_duration_ms_code() -> i64 { 1200 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_skeleton_repeat_reverse_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_skeleton_row_count_code(rows: i64) -> i64 { rows }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_skeleton_row_height_code() -> i64 { 64 }
#[flutter_rust_bridge::frb(sync)]
pub fn hcmp_skeleton_semantics_container_code() -> i64 { 1 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn hermes_components_match_dart() {
        for i in 0..5 { assert_eq!(hcmp_status_label_code(i), i); }
        assert_eq!(hcmp_snackbar_default_duration_seconds_code(), 4);
        assert_eq!(hcmp_chip_text_route(true), 1);
        assert_eq!(hcmp_chip_text_route(false), 0);
        assert_eq!(hcmp_chip_bg_alpha_permille(), 140);
        assert_eq!(hcmp_chip_border_alpha_permille(), 400);
        assert_eq!(hcmp_chip_semantics_container_code(), 1);
        assert_eq!(hcmp_optional_action_route(true, true), 1);
        assert_eq!(hcmp_optional_action_route(true, false), 0);
        assert_eq!(hcmp_optional_action_route(false, true), 0);
        assert_eq!(hcmp_optional_action_route(false, false), 0);
        assert_eq!(hcmp_section_show_count(true), 1);
        assert_eq!(hcmp_section_show_count(false), 0);
        assert_eq!(hcmp_section_count_vertical_padding_code(), 2);
        assert_eq!(hcmp_card_accent_route(true), 1);
        assert_eq!(hcmp_card_accent_route(false), 0);
        assert_eq!(hcmp_card_bg_alpha_permille(true), 80);
        assert_eq!(hcmp_card_bg_alpha_permille(false), 0);
        assert_eq!(hcmp_card_border_alpha_permille(true), 500);
        assert_eq!(hcmp_card_border_alpha_permille(false), 0);
        assert_eq!(hcmp_card_tappable_route(true, false), 1);
        assert_eq!(hcmp_card_tappable_route(false, true), 1);
        assert_eq!(hcmp_card_tappable_route(false, false), 0);
        assert_eq!(hcmp_card_min_height_code(), 48);
        assert_eq!(hcmp_state_icon_size_code(), 40);
        assert_eq!(hcmp_error_tone_route(true), 1);
        assert_eq!(hcmp_error_tone_route(false), 0);
        assert_eq!(hcmp_error_show_retry(true), 1);
        assert_eq!(hcmp_error_show_retry(false), 0);
        assert_eq!(hcmp_skeleton_duration_ms_code(), 1200);
        assert_eq!(hcmp_skeleton_repeat_reverse_code(), 1);
        assert_eq!(hcmp_skeleton_row_count_code(3), 3);
        assert_eq!(hcmp_skeleton_row_count_code(0), 0);
        assert_eq!(hcmp_skeleton_row_count_code(-1), -1);
        assert_eq!(hcmp_skeleton_row_height_code(), 64);
        assert_eq!(hcmp_skeleton_semantics_container_code(), 1);
    }
}
