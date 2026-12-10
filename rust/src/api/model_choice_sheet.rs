//! Pure decisions from `nextgen/ui/model_choice_sheet.dart`.
//! Only flags/codes/counts cross; id/slug/name/query/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mcs_price_code(present: bool, free: bool, input_present: bool, output_present: bool, input_eq_free: bool, output_eq_free: bool) -> i64 { if !present { 0 } else if free { 1 } else if input_present && output_present { 2 } else if !input_present && !output_present { 0 } else if if input_present { input_eq_free } else { output_eq_free } { 1 } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_price_single_from_input(input_present: bool) -> bool { input_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_provider_included(only_present: bool, slug_eq_only: bool, selectable: bool, gateway_only: bool, models_present: bool) -> bool { if only_present { slug_eq_only } else if selectable { !gateway_only && models_present } else { models_present } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_provider_visible(filter_present: bool, slug_eq_filter: bool) -> bool { !filter_present || slug_eq_filter }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_match(q_empty: bool, id_contains: bool, name_contains: bool, slug_contains: bool) -> bool { q_empty || id_contains || name_contains || slug_contains }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_current(model_eq: bool, provider_eq: bool) -> bool { model_eq && provider_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_enabled(selectable: bool, gateway_only: bool, locked: bool, taken_contains: bool) -> bool { selectable && !gateway_only && !locked && !taken_contains }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_pill_shown(flag: bool) -> bool { flag }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_subtitle_present(price_present: bool, pills_present: bool) -> bool { price_present || pills_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_title_bright(enabled: bool, selectable: bool) -> bool { enabled || !selectable }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_leading_shown(selectable: bool) -> bool { selectable }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_leading_current(current: bool) -> bool { current }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_subtitle_price_shown(price_present: bool) -> bool { price_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_subtitle_pills_shown(pills_present: bool) -> bool { pills_present }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_any_match(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_show_subtitle(present: bool, nonempty: bool) -> bool { present && nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_offer_default_shown(offer: bool) -> bool { offer }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_default_selected(selected_model_null: bool) -> bool { selected_model_null }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_offer_effort_shown(offer: bool) -> bool { offer }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_effort_selected(eq: bool) -> bool { eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_show_provider_chrome(provider_count: i64) -> bool { provider_count > 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_filter_all_selected(filter_null: bool) -> bool { filter_null }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_filter_chip_selected(eq: bool) -> bool { eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_filter_toggle_code(current_eq: bool) -> i64 { if current_eq { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_empty_code(providers_empty: bool, any_match: bool) -> i64 { if providers_empty { 1 } else if !any_match { 2 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_section_shown(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_section_label_shown(provider_count: i64) -> bool { provider_count > 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn mcs_tile_shown(matched: bool) -> bool { matched }
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mcs_decisions() {
        assert_eq!(mcs_price_code(false,true,true,true,true,true),0);
        assert_eq!(mcs_price_code(true,true,false,false,false,false),1);
        assert_eq!(mcs_price_code(true,false,true,true,true,false),2);
        assert_eq!(mcs_price_code(true,false,false,false,false,false),0);
        assert_eq!(mcs_price_code(true,false,true,false,true,false),1);
        assert_eq!(mcs_price_code(true,false,false,true,true,true),1);
        assert_eq!(mcs_price_code(true,false,true,false,false,true),3);
        assert_eq!(mcs_price_code(true,false,false,true,true,false),3);
        assert!(mcs_price_single_from_input(true)); assert!(!mcs_price_single_from_input(false));
        assert!(mcs_provider_included(true,true,true,true,false));
        assert!(!mcs_provider_included(true,false,false,false,true));
        assert!(mcs_provider_included(false,false,true,false,true));
        assert!(!mcs_provider_included(false,false,true,true,true));
        assert!(!mcs_provider_included(false,false,true,false,false));
        assert!(mcs_provider_included(false,false,false,true,true));
        assert!(!mcs_provider_included(false,false,false,false,false));
        assert!(mcs_provider_visible(false,false)); assert!(mcs_provider_visible(true,true)); assert!(!mcs_provider_visible(true,false));
        assert!(mcs_match(true,false,false,false)); assert!(mcs_match(false,true,false,false)); assert!(mcs_match(false,false,true,false)); assert!(mcs_match(false,false,false,true)); assert!(!mcs_match(false,false,false,false));
        assert!(mcs_current(true,true)); assert!(!mcs_current(true,false)); assert!(!mcs_current(false,true));
        assert!(mcs_enabled(true,false,false,false)); assert!(!mcs_enabled(false,false,false,false)); assert!(!mcs_enabled(true,true,false,false)); assert!(!mcs_enabled(true,false,true,false)); assert!(!mcs_enabled(true,false,false,true));
        assert!(mcs_pill_shown(true)); assert!(!mcs_pill_shown(false));
        assert!(mcs_subtitle_present(true,false)); assert!(mcs_subtitle_present(false,true)); assert!(!mcs_subtitle_present(false,false));
        assert!(mcs_title_bright(true,true)); assert!(mcs_title_bright(false,false)); assert!(!mcs_title_bright(false,true));
        assert!(mcs_leading_shown(true)); assert!(!mcs_leading_shown(false));
        assert!(mcs_leading_current(true)); assert!(!mcs_leading_current(false));
        assert!(mcs_subtitle_price_shown(true)); assert!(!mcs_subtitle_price_shown(false));
        assert!(mcs_subtitle_pills_shown(true)); assert!(!mcs_subtitle_pills_shown(false));
        assert!(mcs_any_match(true)); assert!(!mcs_any_match(false));
        assert!(mcs_show_subtitle(true,true)); assert!(!mcs_show_subtitle(true,false)); assert!(!mcs_show_subtitle(false,true));
        assert!(mcs_offer_default_shown(true)); assert!(!mcs_offer_default_shown(false));
        assert!(mcs_default_selected(true)); assert!(!mcs_default_selected(false));
        assert!(mcs_offer_effort_shown(true)); assert!(!mcs_offer_effort_shown(false));
        assert!(mcs_effort_selected(true)); assert!(!mcs_effort_selected(false));
        assert!(!mcs_show_provider_chrome(0)); assert!(!mcs_show_provider_chrome(1)); assert!(mcs_show_provider_chrome(2));
        assert!(mcs_filter_all_selected(true)); assert!(!mcs_filter_all_selected(false));
        assert!(mcs_filter_chip_selected(true)); assert!(!mcs_filter_chip_selected(false));
        assert_eq!(mcs_filter_toggle_code(true),0); assert_eq!(mcs_filter_toggle_code(false),1);
        assert_eq!(mcs_empty_code(true,false),1); assert_eq!(mcs_empty_code(true,true),1); assert_eq!(mcs_empty_code(false,false),2); assert_eq!(mcs_empty_code(false,true),0);
        assert!(mcs_section_shown(true)); assert!(!mcs_section_shown(false));
        assert!(!mcs_section_label_shown(1)); assert!(mcs_section_label_shown(2));
        assert!(mcs_tile_shown(true)); assert!(!mcs_tile_shown(false));
    }
}
