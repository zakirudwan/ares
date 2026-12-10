//! Pure decisions from `core/widgets/auxiliary_models.dart`.
//! Only flags/codes/counts cross; ids/labels/provider/model/l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn auxm_update_code(client_not_identical: bool, authority_neq: bool, refresh_neq: bool) -> i64 { if client_not_identical || authority_neq { 2 } else if refresh_neq { 1 } else { 0 } }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_stale(mounted: bool, generation_eq: bool) -> bool { !mounted || !generation_eq }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_load_payload_invalid(tasks_is_list: bool, providers_is_list: bool) -> bool { !tasks_is_list || !providers_is_list }
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn auxm_provider_skip(slug_is_string: bool, models_is_list: bool, slug_is_auto: bool, slug_is_custom: bool, slug_is_local: bool, user_defined_true: bool, api_url_nonempty: bool, base_url_nonempty: bool) -> bool { !slug_is_string || !models_is_list || slug_is_auto || slug_is_custom || slug_is_local || user_defined_true || api_url_nonempty || base_url_nonempty }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_model_entry_code(entry_is_string: bool, entry_is_map: bool) -> i64 { if entry_is_string { 0 } else if entry_is_map { 1 } else { 2 } }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_model_id_keep(id_is_string: bool, id_not_empty: bool) -> bool { id_is_string && id_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_provider_store(ids_count: i64) -> bool { ids_count > 0 }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_task_keep_load(task_is_string: bool, task_not_empty: bool) -> bool { task_is_string && task_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_busy_or_disabled(busy: bool, enabled: bool) -> bool { busy || !enabled }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_not_confirmed(ok_is_true: bool) -> bool { !ok_is_true }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_readback_mismatch(tasks_is_list: bool, any_match: bool) -> bool { !tasks_is_list || !any_match }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_busy_visible(busy: bool) -> bool { busy }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_failed_visible(failed: bool) -> bool { failed }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_provider_source_code(provider_is_string: bool) -> i64 { if provider_is_string { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_model_source_code(model_is_string: bool) -> i64 { if model_is_string { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_reset_needed(task_identical: bool) -> bool { !task_identical }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_custom(base_url_nonempty: bool, provider_is_custom: bool, provider_is_local: bool) -> bool { base_url_nonempty || provider_is_custom || provider_is_local }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_label_code(label_is_string: bool) -> i64 { if label_is_string { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_provider_auto(provider_is_auto: bool) -> bool { provider_is_auto }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_dropdown_disabled(busy: bool) -> bool { busy }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_provider_change_accepted(value_not_null: bool) -> bool { value_not_null }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_model_change_accepted(value_not_null: bool) -> bool { value_not_null }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_model_initial_code(model_not_empty: bool) -> i64 { if model_not_empty { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_include_current_model(model_not_empty: bool) -> bool { model_not_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn auxm_save_disabled(busy: bool, provider_is_auto: bool, model_is_empty: bool) -> bool { busy || (!provider_is_auto && model_is_empty) }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn auxiliary_models_decisions() {
        assert_eq!(auxm_update_code(true,false,true),2); assert_eq!(auxm_update_code(false,true,true),2);
        assert_eq!(auxm_update_code(false,false,true),1); assert_eq!(auxm_update_code(false,false,false),0);
        assert!(!auxm_stale(true,true)); assert!(auxm_stale(false,true)); assert!(auxm_stale(true,false)); assert!(auxm_stale(false,false));
        assert!(!auxm_load_payload_invalid(true,true)); assert!(auxm_load_payload_invalid(false,true)); assert!(auxm_load_payload_invalid(true,false));
        assert!(!auxm_provider_skip(true,true,false,false,false,false,false,false));
        assert!(auxm_provider_skip(false,true,false,false,false,false,false,false));
        assert!(auxm_provider_skip(true,false,false,false,false,false,false,false));
        assert!(auxm_provider_skip(true,true,true,false,false,false,false,false));
        assert!(auxm_provider_skip(true,true,false,true,false,false,false,false));
        assert!(auxm_provider_skip(true,true,false,false,true,false,false,false));
        assert!(auxm_provider_skip(true,true,false,false,false,true,false,false));
        assert!(auxm_provider_skip(true,true,false,false,false,false,true,false));
        assert!(auxm_provider_skip(true,true,false,false,false,false,false,true));
        assert_eq!(auxm_model_entry_code(true,true),0); assert_eq!(auxm_model_entry_code(false,true),1); assert_eq!(auxm_model_entry_code(false,false),2);
        assert!(auxm_model_id_keep(true,true)); assert!(!auxm_model_id_keep(true,false)); assert!(!auxm_model_id_keep(false,true));
        assert!(auxm_provider_store(1)); assert!(!auxm_provider_store(0)); assert!(!auxm_provider_store(-1));
        assert!(auxm_task_keep_load(true,true)); assert!(!auxm_task_keep_load(true,false)); assert!(!auxm_task_keep_load(false,true));
        assert!(auxm_busy_or_disabled(true,true)); assert!(auxm_busy_or_disabled(false,false)); assert!(!auxm_busy_or_disabled(false,true));
        assert!(auxm_not_confirmed(false)); assert!(!auxm_not_confirmed(true));
        assert!(!auxm_readback_mismatch(true,true)); assert!(auxm_readback_mismatch(false,true)); assert!(auxm_readback_mismatch(true,false));
        assert!(auxm_busy_visible(true)); assert!(!auxm_busy_visible(false));
        assert!(auxm_failed_visible(true)); assert!(!auxm_failed_visible(false));
        assert_eq!(auxm_provider_source_code(true),0); assert_eq!(auxm_provider_source_code(false),1);
        assert_eq!(auxm_model_source_code(true),0); assert_eq!(auxm_model_source_code(false),1);
        assert!(auxm_reset_needed(false)); assert!(!auxm_reset_needed(true));
        assert!(auxm_custom(true,false,false)); assert!(auxm_custom(false,true,false)); assert!(auxm_custom(false,false,true)); assert!(!auxm_custom(false,false,false));
        assert_eq!(auxm_label_code(true),0); assert_eq!(auxm_label_code(false),1);
        assert!(auxm_provider_auto(true)); assert!(!auxm_provider_auto(false));
        assert!(auxm_dropdown_disabled(true)); assert!(auxm_provider_change_accepted(true)); assert!(auxm_model_change_accepted(true));
        assert_eq!(auxm_model_initial_code(true),0); assert_eq!(auxm_model_initial_code(false),1);
        assert!(auxm_include_current_model(true)); assert!(!auxm_include_current_model(false));
        assert!(!auxm_save_disabled(false,true,true)); assert!(auxm_save_disabled(false,false,true));
        assert!(auxm_save_disabled(true,true,false)); assert!(!auxm_save_disabled(false,false,false));
    }
}
