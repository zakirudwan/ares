//! Pure decisions from `nextgen/ui/model_sheet.dart` (parent sheet).
//! Only flags/codes/counts cross; slug/id/name/query/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn msh_parse_slug_source_code(slug_present: bool, id_present: bool) -> i64 { if slug_present { 1 } else if id_present { 2 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_parse_row_code(is_map: bool, slug_present: bool, slug_empty: bool, slug_seen: bool) -> i64 { if is_map && slug_present && !slug_empty && !slug_seen { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_parse_model_id_source_code(is_map: bool, self_present: bool, id_present: bool, name_present: bool) -> i64 { if is_map { if id_present { 1 } else if name_present { 2 } else { 0 } } else if self_present { 3 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_parse_model_code(id_present: bool, id_empty: bool, unavailable_contains: bool, already_in_models: bool) -> i64 { if id_present && !id_empty && !unavailable_contains && !already_in_models { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_parse_provider_code(models_empty: bool, name_present: bool, name_empty: bool) -> i64 { if models_empty { 0 } else if name_present && !name_empty { 2 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_effort_label_code(found: bool) -> i64 { if found { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_route_label_code(clamp_present: bool, picked_found: bool, sent_found: bool) -> i64 { if !clamp_present { 0 } else if picked_found && sent_found { 1 } else if picked_found { 2 } else if sent_found { 3 } else { 4 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_pinned_present(provider_present: bool, model_present: bool) -> bool { provider_present && model_present }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_visible_provider_shown(has_visible_models: bool) -> bool { has_visible_models }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_pick_confirm_code(is_needs_confirmation: bool, confirmed_true: bool, mounted: bool) -> i64 { if !is_needs_confirmation { 0 } else if !confirmed_true || !mounted { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_pick_outcome_code(kind: i64) -> i64 { match kind { 0 => 0, 1 => 1, _ => 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_sheet_kind_code(pref_present: bool, pref_value: bool) -> i64 { if !pref_present || pref_value { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_badge_code(caps_present: bool, on_device: bool, tools_code: i64) -> i64 { if !caps_present { 0 } else if on_device { 1 } else if tools_code == 2 { 2 } else if tools_code == 1 { 3 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_pick_allowed(switching: bool) -> bool { !switching }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_star_toggle_code(contains: bool) -> i64 { if contains { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_provider_filter_shown(filter_present: bool, slug_eq: bool) -> bool { !filter_present || slug_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_match(q_empty: bool, model_contains: bool, provider_name_contains: bool, provider_contains: bool) -> bool { q_empty || model_contains || provider_name_contains || provider_contains }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_current(model_eq: bool, provider_present: bool, provider_eq: bool) -> bool { model_eq && (!provider_present || provider_eq) }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_effort_chip_selected(eq: bool) -> bool { eq }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_provider_chips_shown(providers_present: bool, provider_count: i64) -> bool { providers_present && provider_count > 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_filter_all_selected(filter_present: bool) -> bool { !filter_present }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_filter_chip_selected(eq: bool) -> bool { eq }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_filter_toggle_code(current_eq: bool) -> i64 { if current_eq { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_body_code(error_present: bool, providers_present: bool, providers_empty: bool, hidden_by_user: bool) -> i64 { if error_present { 0 } else if !providers_present { 1 } else if providers_empty { if hidden_by_user { 2 } else { 3 } } else { 4 } }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_starred_section_shown(q_empty: bool, any_starred_in_all: bool) -> bool { q_empty && any_starred_in_all }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_recent_section_shown(q_empty: bool, any_recent_unstarred_in_all: bool) -> bool { q_empty && any_recent_unstarred_in_all }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_recent_tile_shown(in_all: bool, is_starred: bool) -> bool { in_all && !is_starred }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_no_match_shown(any_match: bool) -> bool { !any_match }
#[flutter_rust_bridge::frb(sync)]
pub fn msh_cloud_row_shown(is_local_device: bool) -> bool { is_local_device }
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn msh_decisions() {
        assert_eq!(msh_parse_slug_source_code(true,true),1); assert_eq!(msh_parse_slug_source_code(false,true),2); assert_eq!(msh_parse_slug_source_code(false,false),0);
        for bits in 0..16 { let v=|i:u32| bits>>i&1==1; assert_eq!(msh_parse_row_code(v(0),v(1),v(2),v(3)), if v(0)&&v(1)&&!v(2)&&!v(3){1}else{0}); assert_eq!(msh_parse_model_code(v(0),v(1),v(2),v(3)), if v(0)&&!v(1)&&!v(2)&&!v(3){1}else{0}); }
        assert_eq!(msh_parse_model_id_source_code(true,false,true,true),1); assert_eq!(msh_parse_model_id_source_code(true,false,false,true),2); assert_eq!(msh_parse_model_id_source_code(true,true,false,false),0); assert_eq!(msh_parse_model_id_source_code(false,true,false,false),3); assert_eq!(msh_parse_model_id_source_code(false,false,false,false),0);
        assert_eq!(msh_parse_provider_code(true,true,false),0); assert_eq!(msh_parse_provider_code(false,true,false),2); assert_eq!(msh_parse_provider_code(false,true,true),1); assert_eq!(msh_parse_provider_code(false,false,false),1);
        assert_eq!(msh_effort_label_code(true),1); assert_eq!(msh_effort_label_code(false),0);
        for bits in 0..8 { let v=|i:u32| bits>>i&1==1; assert_eq!(msh_route_label_code(v(0),v(1),v(2)), if !v(0){0}else if v(1)&&v(2){1}else if v(1){2}else if v(2){3}else{4}); }
        assert!(msh_pinned_present(true,true)); assert!(!msh_pinned_present(true,false)); assert!(msh_visible_provider_shown(true)); assert!(!msh_visible_provider_shown(false));
        assert_eq!(msh_pick_confirm_code(false,false,false),0); assert_eq!(msh_pick_confirm_code(true,false,true),1); assert_eq!(msh_pick_confirm_code(true,true,false),1); assert_eq!(msh_pick_confirm_code(true,true,true),2);
        assert_eq!(msh_pick_outcome_code(0),0); assert_eq!(msh_pick_outcome_code(1),1); assert_eq!(msh_pick_outcome_code(2),2); assert_eq!(msh_pick_outcome_code(3),2);
        assert_eq!(msh_sheet_kind_code(false,false),1); assert_eq!(msh_sheet_kind_code(true,true),1); assert_eq!(msh_sheet_kind_code(true,false),0);
        assert_eq!(msh_badge_code(false,true,2),0); assert_eq!(msh_badge_code(true,true,0),1); assert_eq!(msh_badge_code(true,false,2),2); assert_eq!(msh_badge_code(true,false,1),3); assert_eq!(msh_badge_code(true,false,0),0);
        assert!(msh_pick_allowed(false)); assert!(!msh_pick_allowed(true)); assert_eq!(msh_star_toggle_code(true),0); assert_eq!(msh_star_toggle_code(false),1);
        assert!(msh_provider_filter_shown(false,false)); assert!(msh_provider_filter_shown(true,true)); assert!(!msh_provider_filter_shown(true,false));
        assert!(msh_match(true,false,false,false)); assert!(msh_match(false,false,true,false)); assert!(!msh_match(false,false,false,false));
        assert!(msh_current(true,false,false)); assert!(msh_current(true,true,true)); assert!(!msh_current(true,true,false)); assert!(!msh_current(false,false,false));
        assert!(msh_effort_chip_selected(true)); assert!(!msh_effort_chip_selected(false));
        assert!(!msh_provider_chips_shown(true,0)); assert!(!msh_provider_chips_shown(true,1)); assert!(msh_provider_chips_shown(true,2)); assert!(!msh_provider_chips_shown(false,2));
        assert!(msh_filter_all_selected(false)); assert!(!msh_filter_all_selected(true)); assert!(msh_filter_chip_selected(true)); assert_eq!(msh_filter_toggle_code(true),0); assert_eq!(msh_filter_toggle_code(false),1);
        assert_eq!(msh_body_code(true,true,false,false),0); assert_eq!(msh_body_code(false,false,false,false),1); assert_eq!(msh_body_code(false,true,true,true),2); assert_eq!(msh_body_code(false,true,true,false),3); assert_eq!(msh_body_code(false,true,false,true),4);
        assert!(msh_starred_section_shown(true,true)); assert!(!msh_starred_section_shown(false,true)); assert!(msh_recent_section_shown(true,true)); assert!(!msh_recent_section_shown(true,false));
        assert!(msh_recent_tile_shown(true,false)); assert!(!msh_recent_tile_shown(true,true)); assert!(!msh_recent_tile_shown(false,false));
        assert!(msh_no_match_shown(false)); assert!(!msh_no_match_shown(true)); assert!(msh_cloud_row_shown(true)); assert!(!msh_cloud_row_shown(false));
    }
}
