//! Pure decisions from `core/widgets/chat_density_settings_card.dart`.
//! Only flags/codes/counts cross; label/l10n/preference stay Dart.
//! Enum index contract: comfortable=0, compact=1.

#[flutter_rust_bridge::frb(sync)]
pub fn cds_label_code(density_index: i64) -> i64 { density_index }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_description_code(density_index: i64) -> i64 { density_index }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_handle_selection_route(mounted: bool, eq_current: bool) -> i64 {
    if !mounted { 0 } else if eq_current { 1 } else { 2 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cds_save_route(has_override: bool) -> i64 { if has_override { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_select_save_route(eq_current: bool) -> i64 { if eq_current { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_select_after_save_route(mounted: bool) -> i64 { if mounted { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_select_pop_route(route_null: bool, is_active: bool, is_current: bool) -> i64 {
    if !route_null && is_active && is_current { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cds_sheet_padding_bottom_code() -> i64 { 16 }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_sheet_spacing_code() -> i64 { 8 }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_radio_route(has_value: bool, saving: bool) -> i64 {
    if has_value && !saving { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cds_radio_saving_route(eq_current: bool) -> i64 { if eq_current { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_radio_enabled_route(saving: bool) -> i64 { if saving { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_when_complete_route(sheet_mounted: bool, route_is_current: bool) -> i64 {
    if sheet_mounted && route_is_current { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cds_semantics_button_code() -> i64 { 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn cds_show_drag_handle_code() -> i64 { 1 }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn chat_density_settings_card_match_dart() {
        assert_eq!(cds_label_code(0), 0);
        assert_eq!(cds_label_code(1), 1);
        assert_eq!(cds_description_code(0), 0);
        assert_eq!(cds_description_code(1), 1);
        assert_eq!(cds_handle_selection_route(false, false), 0);
        assert_eq!(cds_handle_selection_route(false, true), 0);
        assert_eq!(cds_handle_selection_route(true, true), 1);
        assert_eq!(cds_handle_selection_route(true, false), 2);
        assert_eq!(cds_save_route(true), 1);
        assert_eq!(cds_save_route(false), 0);
        assert_eq!(cds_select_save_route(true), 0);
        assert_eq!(cds_select_save_route(false), 1);
        assert_eq!(cds_select_after_save_route(true), 1);
        assert_eq!(cds_select_after_save_route(false), 0);
        assert_eq!(cds_select_pop_route(true, true, true), 0);
        assert_eq!(cds_select_pop_route(false, false, true), 0);
        assert_eq!(cds_select_pop_route(false, true, false), 0);
        assert_eq!(cds_select_pop_route(false, true, true), 1);
        assert_eq!(cds_sheet_padding_bottom_code(), 16);
        assert_eq!(cds_sheet_spacing_code(), 8);
        assert_eq!(cds_radio_route(false, false), 0);
        assert_eq!(cds_radio_route(true, true), 0);
        assert_eq!(cds_radio_route(true, false), 1);
        assert_eq!(cds_radio_saving_route(true), 0);
        assert_eq!(cds_radio_saving_route(false), 1);
        assert_eq!(cds_radio_enabled_route(true), 0);
        assert_eq!(cds_radio_enabled_route(false), 1);
        assert_eq!(cds_when_complete_route(true, true), 1);
        assert_eq!(cds_when_complete_route(true, false), 0);
        assert_eq!(cds_when_complete_route(false, true), 0);
        assert_eq!(cds_semantics_button_code(), 1);
        assert_eq!(cds_show_drag_handle_code(), 1);
    }
}
