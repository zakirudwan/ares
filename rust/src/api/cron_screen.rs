//! Pure plan/status decisions from `cron_screen.dart`.
//! Only flags, codes and counts cross; ids, names, prompts, schedules,
//! model/provider/base-url values and secrets stay in Dart.

/// Connection config changed (equality in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn crn_connection_changed(equal: bool) -> bool { !equal }
/// Apply async result only when mounted and client still current.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_apply_result(mounted: bool, identical_client: bool) -> bool { mounted && identical_client }
/// Job id present (id itself stays in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn crn_job_actionable(id_len: i64) -> bool { id_len > 0 }
/// Target paused flag after toggle.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_toggle_paused(paused: bool) -> bool { !paused }
/// Resume branch when currently paused.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_resume_branch(paused: bool) -> bool { paused }
/// Delete proceeds only on explicit true.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_delete_confirmed(confirmed_true: bool) -> bool { confirmed_true }
/// Runs section expands when it was collapsed.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_runs_expand(was_expanded: bool) -> bool { !was_expanded }
/// Load runs unless already loading.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_runs_load_allowed(already_loading: bool) -> bool { !already_loading }
/// Open run only with host callback.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_open_run_allowed(has_callback: bool) -> bool { has_callback }
/// Use fallback run title when empty.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_title_fallback(title_len: i64) -> bool { title_len == 0 }
/// Show run preview subtitle when present.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_preview_visible(preview_len: i64) -> bool { preview_len > 0 }
/// Apply add-job dialog result.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_dialog_apply(has_result: bool, mounted: bool) -> bool { has_result && mounted }
/// Follow-up no-agent update needed.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_no_agent_update(no_agent: bool, id_len: i64) -> bool { no_agent && id_len > 0 }
/// Edit dialog may open when not already editing.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_edit_allowed(editing: bool) -> bool { !editing }
/// Apply edit dialog result.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_edit_apply(has_result: bool, mounted: bool, identical_client: bool) -> bool { has_result && mounted && identical_client }
/// Update response explicitly not ok.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_update_rejected(ok_false: bool) -> bool { ok_false }
/// Readback mismatch when any field differs (equality in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn crn_readback_mismatch(id_eq: bool, name_eq: bool, prompt_eq: bool, no_agent_eq: bool, model_eq: bool, provider_eq: bool, base_url_eq: bool) -> bool { !(id_eq && name_eq && prompt_eq && no_agent_eq && model_eq && provider_eq && base_url_eq) }
/// Trimmed form fields all present (text stays in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn crn_form_valid(name_len: i64, prompt_len: i64, schedule_len: i64) -> bool { name_len > 0 && prompt_len > 0 && schedule_len > 0 }
/// Include model route in dialog result.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_include_model_route(model_changed: bool, no_agent: bool) -> bool { model_changed && !no_agent }
/// Empty model/provider becomes null.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_nullable_field(len: i64) -> bool { len == 0 }
/// Refresh and add actions enabled when not loading.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_actions_enabled(loading: bool) -> bool { !loading }
/// Model picker enabled for agent jobs.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_model_picker_enabled(no_agent: bool) -> bool { !no_agent }
/// Show prompt preview when present.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_prompt_visible(len: i64) -> bool { len > 0 }
/// Show schedule row when present.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_schedule_visible(len: i64) -> bool { len > 0 }
/// Runs section: 0 loading, 1 error, 2 empty, 3 list.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_runs_section_code(loading: bool, has_error: bool, empty: bool) -> i64 { if loading { 0 } else if has_error { 1 } else if empty { 2 } else { 3 } }
/// Body: 0 loading, 1 error, 2 empty, 3 list.
#[flutter_rust_bridge::frb(sync)]
pub fn crn_body_code(loading: bool, has_error: bool, empty: bool) -> i64 { if loading { 0 } else if has_error { 1 } else if empty { 2 } else { 3 } }
/// Menu action code (string compare in Dart).
#[flutter_rust_bridge::frb(sync)]
pub fn crn_menu_action_code(trigger: bool, edit: bool, toggle: bool, delete: bool) -> i64 { if trigger { 0 } else if edit { 1 } else if toggle { 2 } else if delete { 3 } else { 4 } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cron_decisions() {
        assert!(crn_connection_changed(false));
        assert!(!crn_apply_result(true, false));
        assert!(crn_form_valid(1, 1, 1) && !crn_form_valid(0, 1, 1));
        assert!(crn_readback_mismatch(true,true,true,true,true,true,false));
        assert_eq!(crn_runs_section_code(false,false,true), 2);
        assert_eq!(crn_menu_action_code(false,false,true,false), 2);
    }
}
