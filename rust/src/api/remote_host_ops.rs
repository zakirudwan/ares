//! Pure decisions from `remote_host_ops.dart`. Only flags, codes and counts
//! cross the bridge; ids, names, content and secrets stay in Dart.

/// Decision code for rho_object_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_object_valid(is_map: bool) -> bool { is_map }

/// Decision code for rho_admission.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_admission(install_is_string: bool, install_empty: bool, sessions_is_int: bool, sessions: i64, gateway_busy: bool, agents_is_int: bool, agents: i64) -> i64 { if !install_is_string || install_empty || !sessions_is_int { 1 } else if sessions > 0 || gateway_busy || (agents_is_int && agents > 0) { 2 } else { 0 } }

/// Decision code for rho_bool_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_bool_valid(is_bool: bool) -> bool { is_bool }

/// Decision code for rho_bool_or_null.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_bool_or_null(is_null: bool, is_bool: bool) -> i64 { if is_null { 0 } else if is_bool { 1 } else { 2 } }

/// Decision code for rho_lines_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_lines_valid(is_list: bool, any_non_string: bool) -> bool { is_list && !any_non_string }

/// Decision code for rho_lines_take.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_lines_take(count: i64) -> i64 { count.min(200) }

/// Decision code for rho_receipt_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_receipt_gate(is_null: bool) -> i64 { if is_null { 0 } else { 1 } }

/// Decision code for rho_followups_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_followups_gate(is_null: bool, is_list: bool) -> i64 { if is_null { 0 } else if is_list { 1 } else { 2 } }

/// Decision code for rho_followup_row_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_followup_row_valid(is_map: bool, step_is_string: bool) -> bool { is_map && step_is_string }

/// Decision code for rho_opt_string_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_opt_string_valid(is_null: bool, is_string: bool) -> bool { is_null || is_string }

/// Decision code for rho_string_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_string_valid(is_string: bool) -> bool { is_string }

/// Decision code for rho_own_job_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_own_job_valid(profile_id_ok: bool, effective_eq: bool, route_eq: bool) -> bool { profile_id_ok && effective_eq && route_eq }

/// Decision code for rho_cron_id_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_cron_id_valid(id_is_string: bool, id_regex_ok: bool, named_is_string: bool, named_profile_ok: bool) -> bool { id_is_string && id_regex_ok && named_is_string && named_profile_ok }

/// Decision code for rho_cron_profile_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_cron_profile_mismatch(profile_is_string: bool, name_is_string: bool, differ: bool) -> bool { profile_is_string && name_is_string && differ }

/// Decision code for rho_in_flight.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_in_flight(is_null: bool, claimed: bool, running: bool) -> bool { !is_null && (claimed || running) }

/// Decision code for rho_cron_name_source.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_cron_name_source(is_string: bool, trim_non_empty: bool) -> i64 { if is_string && trim_non_empty { 1 } else { 0 } }

/// Decision code for rho_cron_deliver_source.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_cron_deliver_source(is_string: bool, non_empty: bool) -> i64 { if is_string && non_empty { 1 } else { 0 } }

/// Decision code for rho_status_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_status_valid(sessions_is_int: bool, stale_is_null: bool, stale_is_num: bool) -> bool { sessions_is_int && (stale_is_null || stale_is_num) }

/// Decision code for rho_shared_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_shared_gate(is_null: bool, is_list: bool) -> i64 { if is_null { 0 } else if is_list { 1 } else { 2 } }

/// Decision code for rho_shared_name_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_shared_name_valid(is_string: bool, profile_ok: bool) -> bool { is_string && profile_ok }

/// Decision code for rho_string_or_empty.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_string_or_empty(is_string: bool) -> i64 { if is_string { 1 } else { 0 } }

/// Decision code for rho_string_or_null.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_string_or_null(is_string: bool) -> i64 { if is_string { 1 } else { 0 } }

/// Decision code for rho_string_or_fallback.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_string_or_fallback(is_string: bool) -> i64 { if is_string { 1 } else { 0 } }

/// Decision code for rho_true_flag.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_true_flag(is_true: bool) -> bool { is_true }

/// Decision code for rho_list_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_list_valid(is_list: bool) -> bool { is_list }

/// Decision code for rho_opt_int_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_opt_int_valid(is_null: bool, is_int: bool) -> bool { is_null || is_int }

/// Decision code for rho_update_start_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_update_start_gate(name_ok: bool, ok_true: bool) -> i64 { if !name_ok { 0 } else if !ok_true { 1 } else { 2 } }

/// Decision code for rho_action_id_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_action_id_valid(is_string: bool, regex_ok: bool) -> bool { is_string && regex_ok }

/// Decision code for rho_receipt_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_receipt_mismatch(receipt_present: bool, action_is_string: bool, differ: bool) -> bool { receipt_present && action_is_string && differ }

/// Decision code for rho_ok_name_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_ok_name_valid(ok_true: bool, name_ok: bool) -> bool { ok_true && name_ok }

/// Decision code for rho_maintenance_kind.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_maintenance_kind(doctor: bool, audit: bool, curator: bool) -> i64 { if doctor { 1 } else if audit { 2 } else if curator { 3 } else { 0 } }

/// Decision code for rho_curator_pause_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_curator_pause_valid(ok_true: bool, paused_eq: bool) -> bool { ok_true && paused_eq }

/// Decision code for rho_reset_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_reset_valid(ok_true: bool, deleted_is_list: bool) -> bool { ok_true && deleted_is_list }

/// Decision code for rho_diag_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_diag_gate(redacted_true: bool, urls_is_map: bool) -> i64 { if !redacted_true { 0 } else if urls_is_map { 1 } else { 2 } }

/// Decision code for rho_job_read_mismatch.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_job_read_mismatch(id_differ: bool, profile_differ: bool) -> bool { id_differ || profile_differ }

/// Decision code for rho_cancel_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_cancel_valid(job_eq: bool, cancelled_is_bool: bool) -> bool { job_eq && cancelled_is_bool }

/// Decision code for rho_blueprint_profile_gate.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_blueprint_profile_gate(profile_present: bool, profile_ok: bool) -> bool { profile_present && profile_ok }

/// Decision code for rho_memory_kind_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_memory_kind_valid(is_memory: bool, is_skill: bool) -> bool { is_memory || is_skill }

/// Decision code for rho_layers_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_layers_valid(providers_is_list: bool, memory_is_int: bool, user_is_int: bool) -> bool { providers_is_list && memory_is_int && user_is_int }

/// Decision code for rho_provider_config_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_provider_config_valid(name_eq: bool, fields_is_list: bool) -> bool { name_eq && fields_is_list }

/// Decision code for rho_graph_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_graph_valid(nodes_is_list: bool, edges_is_list: bool) -> bool { nodes_is_list && edges_is_list }

/// Decision code for rho_node_valid.
#[flutter_rust_bridge::frb(sync)]
pub fn rho_node_valid(id_is_string: bool, regex_ok: bool, kind_ok: bool) -> bool { id_is_string && regex_ok && kind_ok }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn admission_and_gates() {
        assert_eq!(rho_admission(false, false, true, 0, false, false, 0), 1);
        assert_eq!(rho_admission(true, false, true, 1, false, false, 0), 2);
        assert_eq!(rho_admission(true, false, true, 0, false, true, 2), 2);
        assert_eq!(rho_admission(true, false, true, 0, false, false, 0), 0);
        assert_eq!(rho_lines_take(500), 200);
        assert_eq!(rho_maintenance_kind(false, true, false), 2);
    }
    #[test]
    fn validity_flags() {
        assert!(rho_own_job_valid(true, true, true));
        assert!(!rho_cron_profile_mismatch(true, true, false));
        assert!(rho_in_flight(false, false, true));
        assert_eq!(rho_diag_gate(true, false), 2);
    }
}
