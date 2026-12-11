//! Pure decisions from `core/widgets/text_size_settings_card.dart`.
//! Only flags/codes/counts cross; label/l10n/preference stay Dart.
//! Enum index contract: system=0, small=1, standard=2, large=3, extraLarge=4.
//! Percent/multiplier already in presentation_prefs; card percent count only here.

#[flutter_rust_bridge::frb(sync)]
pub fn tss_label_code(preference_index: i64) -> i64 { preference_index }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_description_route(follows_system: bool) -> i64 { if follows_system { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_percent_count(multiplier_milli: i64) -> i64 { (multiplier_milli + 5) / 10 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_select_same_route(selected_eq_current: bool) -> i64 { if selected_eq_current { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_select_after_save_route(mounted: bool) -> i64 { if mounted { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_select_pop_route(mounted: bool) -> i64 { if mounted { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_radio_route(has_value: bool) -> i64 { if has_value { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_semantics_button_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_divider_height_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_preview_padding_top_code() -> i64 { 12 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_preview_padding_bottom_code() -> i64 { 4 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_body_padding_top_code() -> i64 { 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_body_padding_bottom_code() -> i64 { 16 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_preview_weight_code() -> i64 { 600 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_sheet_padding_bottom_code() -> i64 { 16 }
#[flutter_rust_bridge::frb(sync)]
pub fn tss_sheet_spacing_code() -> i64 { 8 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn text_size_settings_card_match_dart() {
        assert_eq!(tss_label_code(0), 0);
        assert_eq!(tss_label_code(4), 4);
        assert_eq!(tss_description_route(true), 0);
        assert_eq!(tss_description_route(false), 1);
        assert_eq!(tss_percent_count(900), 90);
        assert_eq!(tss_percent_count(1150), 115);
        assert_eq!(tss_percent_count(1300), 130);
        assert_eq!(tss_select_same_route(true), 1);
        assert_eq!(tss_select_same_route(false), 0);
        assert_eq!(tss_select_after_save_route(true), 1);
        assert_eq!(tss_select_after_save_route(false), 0);
        assert_eq!(tss_select_pop_route(true), 1);
        assert_eq!(tss_select_pop_route(false), 0);
        assert_eq!(tss_radio_route(true), 1);
        assert_eq!(tss_radio_route(false), 0);
        assert_eq!(tss_semantics_button_code(), 1);
        assert_eq!(tss_divider_height_code(), 1);
        assert_eq!(tss_preview_padding_top_code(), 12);
        assert_eq!(tss_preview_padding_bottom_code(), 4);
        assert_eq!(tss_body_padding_top_code(), 0);
        assert_eq!(tss_body_padding_bottom_code(), 16);
        assert_eq!(tss_preview_weight_code(), 600);
        assert_eq!(tss_sheet_padding_bottom_code(), 16);
        assert_eq!(tss_sheet_spacing_code(), 8);
    }
}
