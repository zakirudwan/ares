//! Pure decisions from `nextgen/ui/cloud_providers_page.dart`. Only flags,
//! codes and counts cross; secrets, env keys, profile, provider names,
//! descriptions, messages and l10n stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn cpp_owns_client(client_null: bool) -> bool { client_null }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_rebind(client_changed: bool, connection_changed: bool) -> bool {
    client_changed || connection_changed
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_close_owned(owns_client: bool) -> bool { owns_client }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_next_generation(generation: i64) -> i64 { generation + 1 }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_load_reset(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_load_apply(mounted: bool, generation_current: bool) -> bool {
    mounted && generation_current
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_profile_query_present(profile_null: bool, profile_empty: bool) -> bool {
    !profile_null && !profile_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_secret_rejected(trim_empty: bool) -> bool { trim_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_validate_reject(status_ok: bool, is_map: bool, ok_false: bool, reachable_true: bool) -> bool {
    status_ok && is_map && ok_false && reachable_true
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_validate_message_code(message_null: bool, message_empty: bool) -> i64 {
    if message_null || message_empty { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_remove_present(saved: bool) -> bool { saved }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_edit_apply(mounted: bool, outcome_null: bool) -> bool {
    mounted && !outcome_null
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_toast_code(saved_outcome: bool) -> i64 { if saved_outcome { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_body_code(failed: bool, keys_null: bool, keys_empty: bool) -> i64 {
    if failed { 0 } else if keys_null { 1 } else if keys_empty { 2 } else { 3 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_subtitle_present(description_empty: bool) -> bool { !description_empty }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_saved_code(saved: bool) -> i64 { if saved { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_flow_store_present(preferences_null: bool) -> bool { !preferences_null }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_dialog_description_shown(description_not_empty: bool) -> bool {
    description_not_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_field_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_obscure_icon_code(obscure: bool) -> i64 { if obscure { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_remove_shown(remove_null: bool) -> bool { !remove_null }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_action_enabled(busy: bool) -> bool { !busy }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_save_child_code(busy: bool) -> i64 { if busy { 0 } else { 1 } }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_run_apply(mounted: bool) -> bool { mounted }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_run_success(error_null: bool) -> bool { error_null }
#[flutter_rust_bridge::frb(sync)]
pub fn cpp_finish_once(done: bool) -> bool { !done }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cloud_providers_page_decisions() {
        assert!(cpp_owns_client(true));
        assert!(cpp_rebind(false, true));
        assert!(!cpp_rebind(false, false));
        assert!(cpp_close_owned(true));
        assert_eq!(cpp_next_generation(4), 5);
        assert!(cpp_load_reset(true));
        assert!(cpp_load_apply(true, true));
        assert!(!cpp_load_apply(true, false));
        assert!(!cpp_load_apply(false, true));
        assert!(cpp_profile_query_present(false, false));
        assert!(!cpp_profile_query_present(true, false));
        assert!(!cpp_profile_query_present(false, true));
        assert!(cpp_secret_rejected(true));
        assert!(cpp_validate_reject(true, true, true, true));
        assert!(!cpp_validate_reject(true, true, true, false));
        assert!(!cpp_validate_reject(false, true, true, true));
        assert_eq!(cpp_validate_message_code(true, false), 0);
        assert_eq!(cpp_validate_message_code(false, true), 0);
        assert_eq!(cpp_validate_message_code(false, false), 1);
        assert!(cpp_remove_present(true));
        assert!(cpp_edit_apply(true, false));
        assert!(!cpp_edit_apply(true, true));
        assert_eq!(cpp_toast_code(true), 0);
        assert_eq!(cpp_toast_code(false), 1);
        assert_eq!(cpp_body_code(true, true, true), 0);
        assert_eq!(cpp_body_code(false, true, false), 1);
        assert_eq!(cpp_body_code(false, false, true), 2);
        assert_eq!(cpp_body_code(false, false, false), 3);
        assert!(cpp_subtitle_present(false));
        assert_eq!(cpp_saved_code(true), 0);
        assert_eq!(cpp_saved_code(false), 1);
        assert!(cpp_flow_store_present(false));
        assert!(cpp_dialog_description_shown(true));
        assert!(cpp_field_enabled(false));
        assert_eq!(cpp_obscure_icon_code(true), 0);
        assert_eq!(cpp_obscure_icon_code(false), 1);
        assert!(cpp_remove_shown(false));
        assert!(cpp_action_enabled(false));
        assert_eq!(cpp_save_child_code(true), 0);
        assert_eq!(cpp_save_child_code(false), 1);
        assert!(cpp_run_apply(true));
        assert!(cpp_run_success(true));
        assert!(cpp_finish_once(false));
        assert!(!cpp_finish_once(true));
    }
}
