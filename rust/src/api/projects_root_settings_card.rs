//! Pure decisions from `core/widgets/projects_root_settings_card.dart`.
//! Only flags/codes cross; path/identity/url/controller/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn prsc_rebind(id_neq: bool, client_neq: bool) -> bool { id_neq || client_neq }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_close_owned_on_rebind(rebind: bool, owned_present: bool) -> bool { rebind && owned_present }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_has_dashboard_route(injected_present: bool, gateway_trim_nonempty: bool) -> bool { injected_present || gateway_trim_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_saved_on_load_start(saved: bool, keep_saved_notice: bool) -> bool { saved && keep_saved_notice }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_continue_no_route(mounted: bool, generation_current: bool) -> bool { mounted && generation_current }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_continue_after_preference(mounted: bool, generation_current: bool) -> bool { mounted && generation_current }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_continue_after_resolve(mounted: bool, generation_current: bool) -> bool { mounted && generation_current }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_continue_after_save(mounted: bool, generation_current: bool) -> bool { mounted && generation_current }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_continue_after_reset(mounted: bool, generation_current: bool) -> bool { mounted && generation_current }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_preference_source_code(cached_present: bool, injected_present: bool) -> i64 { if cached_present { 0 } else if injected_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_client_source_code(injected_present: bool, owned_present: bool) -> i64 { if injected_present { 0 } else if owned_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_controller_text_code(is_locked: bool, configured_present: bool) -> i64 { if is_locked { 0 } else if configured_present { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_save_blocked(preference_present: bool) -> bool { !preference_present }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_reset_blocked(preference_present: bool) -> bool { !preference_present }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_validation_blocked(is_valid: bool) -> bool { !is_valid }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_issue_code(issue_present: bool, issue_index: i64) -> i64 { if issue_present && (0..=2).contains(&issue_index) { issue_index } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_body_code(loading: bool, supported: bool, resolution_present: bool, source_index: i64) -> i64 {
    if loading { 0 } else if !supported { 1 } else if !resolution_present || source_index == 3 { 2 } else if source_index == 0 { 3 } else { 4 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_hint_present(server_default_present: bool) -> bool { server_default_present }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_reset_visible(source_index: i64) -> bool { source_index == 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_saved_visible(saved: bool, issue_present: bool) -> bool { saved && !issue_present }
#[flutter_rust_bridge::frb(sync)]
pub fn prsc_dispose_close_owned(owned_present: bool) -> bool { owned_present }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn projects_root_settings_card_decisions() {
        assert!(!prsc_rebind(false, false));
        assert!(prsc_rebind(true, false)); assert!(prsc_rebind(false, true));
        assert!(prsc_close_owned_on_rebind(true, true));
        assert!(!prsc_close_owned_on_rebind(true, false));
        assert!(!prsc_close_owned_on_rebind(false, true));
        assert!(prsc_has_dashboard_route(true, false));
        assert!(prsc_has_dashboard_route(false, true));
        assert!(!prsc_has_dashboard_route(false, false));
        assert!(prsc_saved_on_load_start(true, true));
        assert!(!prsc_saved_on_load_start(true, false));
        assert!(!prsc_saved_on_load_start(false, true));
        for f in [prsc_continue_no_route, prsc_continue_after_preference,
                  prsc_continue_after_resolve, prsc_continue_after_save,
                  prsc_continue_after_reset] {
            assert!(f(true, true)); assert!(!f(false, true));
            assert!(!f(true, false)); assert!(!f(false, false));
        }
        assert_eq!(prsc_preference_source_code(true, true), 0);
        assert_eq!(prsc_preference_source_code(true, false), 0);
        assert_eq!(prsc_preference_source_code(false, true), 1);
        assert_eq!(prsc_preference_source_code(false, false), 2);
        assert_eq!(prsc_client_source_code(true, true), 0);
        assert_eq!(prsc_client_source_code(true, false), 0);
        assert_eq!(prsc_client_source_code(false, true), 1);
        assert_eq!(prsc_client_source_code(false, false), 2);
        assert_eq!(prsc_controller_text_code(true, true), 0);
        assert_eq!(prsc_controller_text_code(true, false), 0);
        assert_eq!(prsc_controller_text_code(false, true), 1);
        assert_eq!(prsc_controller_text_code(false, false), 2);
        assert!(prsc_save_blocked(false)); assert!(!prsc_save_blocked(true));
        assert!(prsc_reset_blocked(false)); assert!(!prsc_reset_blocked(true));
        assert!(prsc_validation_blocked(false)); assert!(!prsc_validation_blocked(true));
        assert_eq!(prsc_issue_code(true, 0), 0);
        assert_eq!(prsc_issue_code(true, 1), 1);
        assert_eq!(prsc_issue_code(true, 2), 2);
        assert_eq!(prsc_issue_code(false, -1), 3);
        assert_eq!(prsc_issue_code(true, 3), 3);
        assert_eq!(prsc_body_code(true, false, false, -1), 0);
        assert_eq!(prsc_body_code(false, false, true, 0), 1);
        assert_eq!(prsc_body_code(false, true, false, -1), 2);
        assert_eq!(prsc_body_code(false, true, true, 3), 2);
        assert_eq!(prsc_body_code(false, true, true, 0), 3);
        assert_eq!(prsc_body_code(false, true, true, 1), 4);
        assert_eq!(prsc_body_code(false, true, true, 2), 4);
        assert!(prsc_hint_present(true)); assert!(!prsc_hint_present(false));
        assert!(prsc_reset_visible(1)); assert!(!prsc_reset_visible(0));
        assert!(!prsc_reset_visible(2)); assert!(!prsc_reset_visible(-1));
        assert!(prsc_saved_visible(true, false));
        assert!(!prsc_saved_visible(true, true));
        assert!(!prsc_saved_visible(false, false));
        assert!(prsc_dispose_close_owned(true));
        assert!(!prsc_dispose_close_owned(false));
    }
}
