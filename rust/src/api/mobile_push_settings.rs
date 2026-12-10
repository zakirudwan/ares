//! Pure decisions from `core/widgets/mobile_push_settings.dart`.
//! Only flags/codes/counts cross; ids/labels/status/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mpush_changed_gate(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_binding_changed(neq: bool) -> bool { neq }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_load_first_mounted(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_load_second_mounted(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_load_catch_mounted(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_run_catch_gate(mounted: bool, ticket_eq: bool) -> bool { mounted && ticket_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_run_finally_gate(mounted: bool, ticket_eq: bool) -> bool { mounted && ticket_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_refresh_current(mounted: bool, ticket_eq: bool, binding_eq: bool) -> bool { mounted && ticket_eq && binding_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_refresh_stale(current: bool) -> bool { !current }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_refresh_enabled(enabled: bool) -> bool { enabled }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_bound_id_empty(is_empty: bool) -> bool { is_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_bound_label_present(present: bool, not_empty: bool) -> bool { present && not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_supported(supported: bool) -> bool { supported }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_on(enabled: bool, enabling: bool) -> bool { enabled || enabling }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_bound_id_code(enabling: bool) -> i64 { if enabling { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_another(on: bool, bound_neq: bool) -> bool { on && bound_neq }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_bound_label_shown(another: bool) -> bool { another }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_status_bound(another: bool) -> bool { another }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_subtitle_bound(another: bool) -> bool { another }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_switch_value(on: bool, another: bool) -> bool { on && !another }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_switch_disabled(another: bool, on: bool, ready: bool, busy: bool) -> bool { another || (!on && (!ready || busy)) }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_switch_action_code(value: bool) -> i64 { if value { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_busy_visible(busy: bool) -> bool { busy }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_another_warning(another: bool) -> bool { another }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_bound_warning_named(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_local_mute_warning(enabled: bool, another: bool, prefs_enabled: bool) -> bool { enabled && !another && !prefs_enabled }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_legacy_visible(enabled: bool, another: bool, scope_explicit: bool) -> bool { enabled && !another && scope_explicit }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_authorized_visible(enabled: bool, another: bool, scope_authorized: bool) -> bool { enabled && !another && scope_authorized }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_revocation_visible(count: i64) -> bool { count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_refresh_disabled(busy: bool, ready: bool) -> bool { busy || !ready }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_disable_visible(on: bool) -> bool { on }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_disable_named(another: bool) -> bool { another }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_distributor_initial_code(present: bool) -> i64 { if present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_selected_unavailable(unavailable: bool) -> bool { unavailable }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_transport_disabled(on: bool, busy: bool) -> bool { on || busy }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_distributor_auto(is_automatic: bool) -> bool { is_automatic }
#[flutter_rust_bridge::frb(sync)]
pub fn mpush_no_transport(is_empty: bool) -> bool { is_empty }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mobile_push_settings_decisions() {
        assert!(mpush_changed_gate(true)); assert!(!mpush_changed_gate(false));
        assert!(mpush_binding_changed(true)); assert!(mpush_load_first_mounted(true));
        assert!(mpush_load_second_mounted(true)); assert!(mpush_load_catch_mounted(true));
        assert!(mpush_run_catch_gate(true,true)); assert!(!mpush_run_catch_gate(true,false)); assert!(!mpush_run_catch_gate(false,true));
        assert!(mpush_run_finally_gate(true,true)); assert!(!mpush_run_finally_gate(false,true));
        assert!(mpush_refresh_current(true,true,true)); assert!(!mpush_refresh_current(true,true,false)); assert!(!mpush_refresh_current(true,false,true)); assert!(!mpush_refresh_current(false,true,true));
        assert!(mpush_refresh_stale(false)); assert!(!mpush_refresh_stale(true)); assert!(mpush_refresh_enabled(true));
        assert!(mpush_bound_id_empty(true)); assert!(mpush_bound_label_present(true,true)); assert!(!mpush_bound_label_present(true,false)); assert!(!mpush_bound_label_present(false,true));
        assert!(mpush_supported(true)); assert!(mpush_on(true,false)); assert!(mpush_on(false,true)); assert!(!mpush_on(false,false));
        assert_eq!(mpush_bound_id_code(true),0); assert_eq!(mpush_bound_id_code(false),1);
        assert!(mpush_another(true,true)); assert!(!mpush_another(true,false)); assert!(!mpush_another(false,true));
        assert!(mpush_bound_label_shown(true)); assert!(mpush_status_bound(true)); assert!(mpush_subtitle_bound(true));
        assert!(mpush_switch_value(true,false)); assert!(!mpush_switch_value(true,true)); assert!(!mpush_switch_value(false,false));
        assert!(mpush_switch_disabled(true,true,true,false)); assert!(mpush_switch_disabled(false,false,false,false)); assert!(mpush_switch_disabled(false,false,true,true)); assert!(!mpush_switch_disabled(false,false,true,false)); assert!(!mpush_switch_disabled(false,true,false,true));
        assert_eq!(mpush_switch_action_code(true),0); assert_eq!(mpush_switch_action_code(false),1);
        assert!(mpush_busy_visible(true)); assert!(mpush_another_warning(true)); assert!(mpush_bound_warning_named(true));
        assert!(mpush_local_mute_warning(true,false,false)); assert!(!mpush_local_mute_warning(true,false,true)); assert!(!mpush_local_mute_warning(true,true,false)); assert!(!mpush_local_mute_warning(false,false,false));
        assert!(mpush_legacy_visible(true,false,true)); assert!(!mpush_legacy_visible(true,false,false));
        assert!(mpush_authorized_visible(true,false,true)); assert!(!mpush_authorized_visible(true,true,true));
        assert!(mpush_revocation_visible(1)); assert!(!mpush_revocation_visible(0)); assert!(!mpush_revocation_visible(-1));
        assert!(mpush_refresh_disabled(true,true)); assert!(mpush_refresh_disabled(false,false)); assert!(!mpush_refresh_disabled(false,true));
        assert!(mpush_disable_visible(true)); assert!(mpush_disable_named(true));
        assert_eq!(mpush_distributor_initial_code(true),0); assert_eq!(mpush_distributor_initial_code(false),1);
        assert!(mpush_selected_unavailable(true)); assert!(mpush_transport_disabled(true,false)); assert!(mpush_transport_disabled(false,true)); assert!(!mpush_transport_disabled(false,false));
        assert!(mpush_distributor_auto(true)); assert!(mpush_no_transport(true));
    }
}
