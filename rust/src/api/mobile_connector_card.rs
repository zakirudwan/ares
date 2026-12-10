//! Pure decisions from `nextgen/ui/mobile_connector_card.dart`.
//! Only flags/codes/counts cross; ids/profile/detail/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn mcc_update_refresh(dashboard_not_identical: bool, profile_neq: bool, connection_neq: bool) -> bool { dashboard_not_identical || profile_neq || connection_neq }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_on_local_proceed(mounted: bool, server_checked: bool) -> bool { mounted && server_checked }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_derive_code(delivers: bool, relay_running: bool) -> i64 { if delivers { 1 } else if relay_running { 2 } else { 3 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_refresh_loading(mounted: bool, quiet: bool) -> bool { mounted && !quiet }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_profile_query_code(profile_is_null: bool) -> i64 { if profile_is_null { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_stale(mounted: bool, generation_eq: bool) -> bool { !mounted || !generation_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_is_missing(status_code: i64) -> bool { status_code == 404 }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_is_error(status_code: i64, body_is_map: bool) -> bool { status_code != 200 || !body_is_map }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_relay_running(relay_present: bool, relay_running_true: bool) -> bool { relay_present && relay_running_true }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_action_error_visible(present: bool) -> bool { present }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_pair_visible(state_code: i64) -> bool { state_code == 2 }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_unpair_visible(state_code: i64) -> bool { state_code == 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_button_disabled(busy: bool) -> bool { busy }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_pair_icon_code(busy: bool) -> i64 { if busy { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_pair_label_code(busy: bool) -> i64 { if busy { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_refresh_disabled(state_code: i64, busy: bool) -> bool { state_code == 0 || busy }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_detail_code(detail_present: bool) -> i64 { if detail_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_push_source_code(push_present: bool) -> i64 { if push_present { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_run_error_apply(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn mcc_run_finally_apply(mounted: bool) -> bool { mounted }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mobile_connector_card_decisions() {
        assert!(mcc_update_refresh(true,false,false)); assert!(mcc_update_refresh(false,true,false));
        assert!(mcc_update_refresh(false,false,true)); assert!(!mcc_update_refresh(false,false,false));
        assert!(mcc_on_local_proceed(true,true)); assert!(!mcc_on_local_proceed(false,true)); assert!(!mcc_on_local_proceed(true,false));
        assert_eq!(mcc_derive_code(true,true),1); assert_eq!(mcc_derive_code(true,false),1);
        assert_eq!(mcc_derive_code(false,true),2); assert_eq!(mcc_derive_code(false,false),3);
        assert!(mcc_refresh_loading(true,false)); assert!(!mcc_refresh_loading(true,true)); assert!(!mcc_refresh_loading(false,false));
        assert_eq!(mcc_profile_query_code(true),0); assert_eq!(mcc_profile_query_code(false),1);
        assert!(!mcc_stale(true,true)); assert!(mcc_stale(false,true)); assert!(mcc_stale(true,false));
        assert!(mcc_is_missing(404)); assert!(!mcc_is_missing(200)); assert!(!mcc_is_missing(0));
        assert!(!mcc_is_error(200,true)); assert!(mcc_is_error(200,false)); assert!(mcc_is_error(500,true)); assert!(mcc_is_error(404,false));
        assert!(mcc_relay_running(true,true)); assert!(!mcc_relay_running(false,true)); assert!(!mcc_relay_running(true,false));
        assert!(mcc_action_error_visible(true)); assert!(!mcc_action_error_visible(false));
        assert!(mcc_pair_visible(2)); assert!(!mcc_pair_visible(1)); assert!(!mcc_pair_visible(0));
        assert!(mcc_unpair_visible(1)); assert!(!mcc_unpair_visible(2));
        assert!(mcc_button_disabled(true)); assert!(!mcc_button_disabled(false));
        assert_eq!(mcc_pair_icon_code(true),0); assert_eq!(mcc_pair_icon_code(false),1);
        assert_eq!(mcc_pair_label_code(true),0); assert_eq!(mcc_pair_label_code(false),1);
        assert!(mcc_refresh_disabled(0,false)); assert!(mcc_refresh_disabled(2,true)); assert!(!mcc_refresh_disabled(2,false));
        assert_eq!(mcc_detail_code(true),0); assert_eq!(mcc_detail_code(false),1);
        assert_eq!(mcc_push_source_code(true),0); assert_eq!(mcc_push_source_code(false),1);
        assert!(mcc_run_error_apply(true)); assert!(!mcc_run_error_apply(false));
        assert!(mcc_run_finally_apply(true)); assert!(!mcc_run_finally_apply(false));
    }
}
