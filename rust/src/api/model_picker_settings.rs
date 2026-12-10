//! Pure decisions from `model_picker_settings_screen.dart`. Only flags,
//! codes and counts cross; slugs, model names, queries, connection data
//! and errors stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mps_uses_dashboard(next_gen: bool, url_nonempty: bool, has_auth: bool) -> bool {
    next_gen || url_nonempty || has_auth
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_load_reset(initial: bool) -> bool {
    !initial
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_stale(mounted: bool, generation_eq: bool) -> bool {
    !mounted || !generation_eq
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_undo_save(identical_value: bool) -> bool {
    identical_value
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_ng_enabled(next_gen: bool) -> bool {
    next_gen
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_style_ng(colors_present: bool) -> bool {
    colors_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_refresh_enabled(loading: bool) -> bool {
    !loading
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_explain_confirmed(confirmed: bool) -> bool {
    confirmed
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_reset_shown(visibility_empty: bool) -> bool {
    !visibility_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_error_shown(error_present: bool) -> bool {
    error_present
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_no_providers(inventory_present: bool, providers_empty: bool) -> bool {
    inventory_present && providers_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_automatic_shows(auto_slugs_empty: bool, configured: bool) -> bool {
    auto_slugs_empty || configured
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_missing_shown(missing_empty: bool) -> bool {
    !missing_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_auto_detail_shown(choice_automatic: bool) -> bool {
    choice_automatic
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_slug_shown(name_eq_slug: bool) -> bool {
    !name_eq_slug
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_chip_selected(choice_eq_option: bool) -> bool {
    choice_eq_option
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_chip_change(choice_eq_option: bool) -> bool {
    !choice_eq_option
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_models_button_shown(models_empty: bool) -> bool {
    !models_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_query_match(query_empty: bool, contains: bool) -> bool {
    query_empty || contains
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_provider_hidden_note(choice_hide: bool) -> bool {
    choice_hide
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_model_shown(hidden: bool) -> bool {
    !hidden
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_toggle_hidden(shown: bool) -> bool {
    !shown
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_hint_code(reason_code: i64, auth_code: i64) -> i64 {
    // reason: 0 userDefined, 1 current, 2 localRuntime, 3 virtual,
    // 4 explicitlyConfigured, 5 none. auth: 0 true, 1 false, 2 null.
    if reason_code < 5 {
        reason_code
    } else if auth_code == 0 {
        5
    } else if auth_code == 1 {
        6
    } else {
        7
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn mps_hidden_label_code(hidden_count: i64) -> i64 {
    if hidden_count == 0 { 0 } else { 1 }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert!(mps_uses_dashboard(false, true, false));
        assert!(!mps_uses_dashboard(false, false, false));
        assert!(mps_load_reset(false));
        assert!(mps_stale(false, true));
        assert!(mps_stale(true, false));
        assert!(!mps_stale(true, true));
        assert!(!mps_refresh_enabled(true));
        assert!(mps_reset_shown(false));
        assert!(mps_no_providers(true, true));
        assert!(!mps_no_providers(false, true));
        assert!(mps_automatic_shows(true, false));
        assert!(mps_automatic_shows(false, true));
        assert!(!mps_automatic_shows(false, false));
        assert_eq!(mps_hint_code(0, 2), 0);
        assert_eq!(mps_hint_code(4, 0), 4);
        assert_eq!(mps_hint_code(5, 0), 5);
        assert_eq!(mps_hint_code(5, 1), 6);
        assert_eq!(mps_hint_code(5, 2), 7);
        assert_eq!(mps_hidden_label_code(0), 0);
        assert_eq!(mps_hidden_label_code(3), 1);
        assert!(mps_query_match(true, false));
        assert!(!mps_query_match(false, false));
        assert!(mps_model_shown(false));
        assert!(mps_toggle_hidden(false));
        assert!(mps_slug_shown(false));
        assert!(mps_chip_change(false));
    }
}
