//! Pure decisions from `core/screens/schedule_desk_screen.dart`. Only flags,
//! codes and counts cross; profile/job/blueprint ids, names, values,
//! delivery targets, errors and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_catalog_reuse(current_null: bool, is_current: bool) -> bool { !current_null && is_current }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_open_profile_code(blueprint_null: bool, route_null: bool) -> i64 { if !blueprint_null { 0 } else if !route_null { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_apply_mounted(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_error_apply(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_busy_clear(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_load_blueprints_after(profile_null: bool, mounted: bool) -> bool { !profile_null && mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_create_proceed(profile_null: bool) -> bool { !profile_null }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_refresh_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_error_shown(error_null: bool) -> bool { !error_null }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_run_label_code(run_in_flight: bool) -> i64 { if run_in_flight { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_stop_shown(run_in_flight: bool) -> bool { run_in_flight }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_stop_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_stop_output_code(cancelled: bool) -> i64 { if cancelled { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_pause_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_pause_label_code(enabled: bool) -> i64 { if enabled { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_resume_value(enabled: bool) -> bool { !enabled }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_catchup_value_code(catch_up_code: i64) -> i64 { match catch_up_code { 1 => 0, 0 => 1, _ => 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_catchup_from_value_code(value_code: i64) -> i64 { match value_code { 0 => 1, 1 => 0, _ => -1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_catchup_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_blueprint_value_shown(contains: bool) -> bool { contains }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_blueprint_dropdown_enabled(busy: bool, profiles_empty: bool) -> bool { !busy && !profiles_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_blueprint_pick_proceed(profile_null: bool) -> bool { !profile_null }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_source_code(source_null: bool) -> i64 { if source_null { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_create_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_delivery_reload(profile_changed: bool, id_changed: bool) -> bool { profile_changed || id_changed }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_delivery_error_shown(error_null: bool) -> bool { !error_null }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_delivery_loading(targets_null: bool) -> bool { targets_null }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_delivery_label_code(home_target_set: bool) -> i64 { if home_target_set { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn sdesk_delivery_chip_enabled(busy: bool) -> bool { !busy }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn schedule_desk_decisions() {
        assert!(sdesk_catalog_reuse(false,true));
        assert!(!sdesk_catalog_reuse(true,true));
        assert!(!sdesk_catalog_reuse(false,false));
        assert!(sdesk_open_profile_code(false,false)==0);
        assert!(sdesk_open_profile_code(true,false)==1);
        assert!(sdesk_open_profile_code(true,true)==2);
        assert!(sdesk_apply_mounted(true));
        assert!(!sdesk_error_apply(false));
        assert!(sdesk_busy_clear(true));
        assert!(sdesk_load_blueprints_after(false,true));
        assert!(!sdesk_load_blueprints_after(true,true));
        assert!(!sdesk_load_blueprints_after(false,false));
        assert!(sdesk_create_proceed(false));
        assert!(!sdesk_create_proceed(true));
        assert!(sdesk_refresh_enabled(false));
        assert!(!sdesk_refresh_enabled(true));
        assert!(sdesk_error_shown(false));
        assert!(!sdesk_error_shown(true));
        assert!(sdesk_run_label_code(true)==0);
        assert!(sdesk_run_label_code(false)==1);
        assert!(sdesk_stop_shown(true));
        assert!(!sdesk_stop_enabled(true));
        assert!(sdesk_stop_output_code(true)==0);
        assert!(sdesk_stop_output_code(false)==1);
        assert!(sdesk_pause_enabled(false));
        assert!(sdesk_pause_label_code(true)==0);
        assert!(sdesk_pause_label_code(false)==1);
        assert!(!sdesk_resume_value(true));
        assert!(sdesk_resume_value(false));
        assert!(sdesk_catchup_value_code(1)==0);
        assert!(sdesk_catchup_value_code(0)==1);
        assert!(sdesk_catchup_value_code(-1)==2);
        assert!(sdesk_catchup_from_value_code(0)==1);
        assert!(sdesk_catchup_from_value_code(1)==0);
        assert!(sdesk_catchup_from_value_code(2)==-1);
        assert!(sdesk_catchup_enabled(false));
        assert!(sdesk_blueprint_value_shown(true));
        assert!(!sdesk_blueprint_value_shown(false));
        assert!(sdesk_blueprint_dropdown_enabled(false,false));
        assert!(!sdesk_blueprint_dropdown_enabled(true,false));
        assert!(!sdesk_blueprint_dropdown_enabled(false,true));
        assert!(sdesk_blueprint_pick_proceed(false));
        assert!(sdesk_source_code(false)==0);
        assert!(sdesk_source_code(true)==1);
        assert!(sdesk_create_enabled(false));
        assert!(sdesk_delivery_reload(true,false));
        assert!(sdesk_delivery_reload(false,true));
        assert!(!sdesk_delivery_reload(false,false));
        assert!(sdesk_delivery_error_shown(false));
        assert!(sdesk_delivery_loading(true));
        assert!(!sdesk_delivery_loading(false));
        assert!(sdesk_delivery_label_code(true)==0);
        assert!(sdesk_delivery_label_code(false)==1);
        assert!(sdesk_delivery_chip_enabled(false));
    }
}
