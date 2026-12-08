//! Delegated task-history and chat-presentation decisions.
//! Dart keeps HTTP, maps, objects, draft storage, secrets and originals
//! as fallback. Only booleans/numbers/ids cross, never draft text.

/// fetch gate: 1 invalid reference, 2 auth required, 0 proceed.
/// Invalid (bad opaque id or negative offset) wins over auth, as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_fetch_gate_code(invalid: bool, auth_available: bool) -> i32 {
    if invalid {
        return 1;
    }
    if !auth_available {
        return 2;
    }
    0
}

/// Per-read budget: the incremented read count may not exceed 100.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_read_budget_code(reads: i32) -> i32 {
    i32::from(reads <= 100)
}

/// A detail row must keep the task owner's profile once known.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_owner_code(owner_known: bool, same_profile: bool) -> i32 {
    i32::from(!owner_known || same_profile)
}

/// Lineage candidates already in the lineage (or absent) are skipped.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_candidate_code(present: bool, in_lineage: bool) -> i32 {
    i32::from(present && !in_lineage)
}

/// A proven path must contain the current lineage head.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_path_code(contains_head: bool) -> i32 {
    i32::from(contains_head)
}

/// Offset resets to 0 when the current session is not the lineage head.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_zero_offset_code(has_current: bool, head_is_current: bool) -> i32 {
    i32::from(has_current && !head_is_current)
}

/// Rotation found by messages restarts paging at the head.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_restart_code(offset_nonzero: bool, head_is_expected: bool) -> i32 {
    i32::from(offset_nonzero && !head_is_expected)
}

/// Messages page shape: every Dart check must hold. Flags in Dart order:
/// messages list, length ok, rows maps, pagination map, limit, offset,
/// order, returned, profile ok, owner profile ok.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_page_valid_code(flags: Vec<bool>) -> i32 {
    if flags.len() != 10 {
        return -1;
    }
    i32::from(flags.iter().all(|f| *f))
}

/// Limitation: 1 partial compression, 2 partial ancestors, 0 none.
/// Compression wins over missing ancestors, as Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_limitation_code(end_compression: bool, missing_ancestors: bool) -> i32 {
    if end_compression {
        return 1;
    }
    if missing_ancestors {
        return 2;
    }
    0
}

/// Dashboard HTTP outcome: 1 auth rejected (401/403), 2 not ready (404),
/// 0 rethrow anything else.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_http_code(status: i32) -> i32 {
    match status {
        401 | 403 => 1,
        404 => 2,
        _ => 0,
    }
}

/// Exact detail must echo the requested id and profile.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_detail_code(id_match: bool, profile_ok: bool) -> i32 {
    i32::from(id_match && profile_ok)
}

/// Lineage walk step: 0 stop (hop cap, no current, or cycle),
/// 1 reached the original, 2 keep walking to the parent.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_lineage_step_code(
    hop: i32,
    has_current: bool,
    in_path: bool,
    is_original: bool,
) -> i32 {
    if hop >= 32 || !has_current || in_path {
        return 0;
    }
    if is_original {
        return 1;
    }
    2
}

/// Compression-parent probe needs a distinct parent and no fork marker
/// naming that parent.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_parent_code(parent_present: bool, parent_is_tip: bool, fork_marker: bool) -> i32 {
    i32::from(parent_present && !parent_is_tip && !fork_marker)
}

/// Compression edge numeric/shape gate. Times cross as f64 with finite
/// flags; source/config shape flags follow Dart order.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn hist_edge_code(
    end_compression: bool,
    ended: f64,
    started: f64,
    parent_started: f64,
    ended_finite: bool,
    started_finite: bool,
    parent_started_finite: bool,
    source_is_string: bool,
    source_same: bool,
    child_has_config: bool,
    parent_has_config: bool,
    config_shape_ok: bool,
) -> i32 {
    let ok = end_compression
        && ended_finite
        && started_finite
        && parent_started_finite
        && ended >= parent_started
        && started >= parent_started
        && source_is_string
        && source_same
        && child_has_config
        && parent_has_config
        && config_shape_ok;
    i32::from(ok)
}

/// One fork marker breaks the edge when it names the parent or differs
/// from the inherited parent marker.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_fork_marker_code(marker_is_parent: bool, marker_eq_inherited: bool) -> i32 {
    i32::from(marker_is_parent || !marker_eq_inherited)
}

/// Local dashboard hosts need no dashboard auth.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_local_host_code(host: String) -> i32 {
    i32::from(matches!(host.as_str(), "localhost" | "127.0.0.1" | "::1"))
}

/// Root path means no path prefix.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_path_prefix_code(path_is_root: bool) -> i32 {
    i32::from(!path_is_root)
}

/// Auth is available locally or with dashboard auth configured.
#[flutter_rust_bridge::frb(sync)]
pub fn hist_auth_available_code(local: bool, has_dashboard_auth: bool) -> i32 {
    i32::from(local || has_dashboard_auth)
}

/// Registry chatFor throws once closed.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_chat_for_code(closed: bool) -> i32 {
    i32::from(!closed)
}

/// Bind merge bitmask: 1 merge visits/aliases, 2 adopt source text
/// (newer edit), 4 adopt source writer (newer authority).
#[flutter_rust_bridge::frb(sync)]
pub fn pres_bind_merge_code(
    has_target: bool,
    identical: bool,
    source_edit_newer: bool,
    source_authority_newer: bool,
) -> i32 {
    if !has_target || identical {
        return 0;
    }
    let mut code = 1;
    if source_edit_newer {
        code |= 2;
    }
    if source_authority_newer {
        code |= 4;
    }
    code
}

/// Bind migrates when the session id changed or roots converged.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_bind_migrate_code(session_changed: bool, identical_source: bool) -> i32 {
    i32::from(session_changed || !identical_source)
}

/// Rejected-draft restore needs the admitted lease still current.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_restore_code(
    closed: bool,
    has_state: bool,
    identical_writer: bool,
    is_current: bool,
) -> i32 {
    i32::from(!closed && has_state && identical_writer && is_current)
}

/// Visits open only while the registry is open.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_open_visit_code(closed: bool) -> i32 {
    i32::from(!closed)
}

/// Tool aliasing is a no-op once closed.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_alias_code(closed: bool) -> i32 {
    i32::from(!closed)
}

/// A drained detached writer forces a durable re-read on next mount.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_open_writer_reset_code(writer_closed: bool, pending_zero: bool) -> i32 {
    i32::from(writer_closed && pending_zero)
}

/// Persist only a known, edited value while open.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_persist_code(text_present: bool, edit_zero: bool, closed: bool) -> i32 {
    i32::from(text_present && !edit_zero && !closed)
}

/// Writer currency: open, registry open, still the root writer.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_writer_current_code(
    closed: bool,
    registry_closed: bool,
    identical_writer: bool,
) -> i32 {
    i32::from(!closed && !registry_closed && identical_writer)
}

/// Confirmed-empty needs currency and a known empty text.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_confirmed_empty_code(is_current: bool, text_empty: bool) -> i32 {
    i32::from(is_current && text_empty)
}

/// Read loop continues only while current; cached text returns at once.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_read_code(is_current: bool, text_present: bool) -> i32 {
    if !is_current {
        return 0;
    }
    if text_present {
        return 1;
    }
    2
}

/// A read result applies only to the same root and binding.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_read_apply_code(same_root: bool, binding_same: bool) -> i32 {
    i32::from(same_root && binding_same)
}

/// Explicit edit is ignored once writer or registry closed.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_edit_code(closed: bool, registry_closed: bool) -> i32 {
    i32::from(!closed && !registry_closed)
}

/// Save bitmask: 1 proceed, 2 value changed, 4 keep intent text.
/// Not current or unknown text never saves.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_save_code(
    is_current: bool,
    text_present: bool,
    text_diff: bool,
    edit_nonzero: bool,
) -> i32 {
    if !is_current || !text_present {
        return 0;
    }
    let mut code = 1;
    if text_diff {
        code |= 2;
        if edit_nonzero {
            code |= 4;
        }
    }
    code
}

/// Close marks the root writer closed only while still current.
#[flutter_rust_bridge::frb(sync)]
pub fn pres_close_code(is_current: bool) -> i32 {
    i32::from(is_current)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn history_decisions() {
        assert_eq!(hist_fetch_gate_code(true, false), 1);
        assert_eq!(hist_fetch_gate_code(false, false), 2);
        assert_eq!(hist_fetch_gate_code(false, true), 0);
        assert_eq!(hist_read_budget_code(100), 1);
        assert_eq!(hist_read_budget_code(101), 0);
        assert_eq!(hist_owner_code(false, false), 1);
        assert_eq!(hist_owner_code(true, false), 0);
        assert_eq!(hist_candidate_code(true, true), 0);
        assert_eq!(hist_zero_offset_code(true, false), 1);
        assert_eq!(hist_restart_code(true, true), 0);
        assert_eq!(hist_page_valid_code(vec![true; 10]), 1);
        assert_eq!(hist_page_valid_code(vec![true; 9]), -1);
        assert_eq!(hist_limitation_code(true, true), 1);
        assert_eq!(hist_limitation_code(false, true), 2);
        assert_eq!(hist_http_code(403), 1);
        assert_eq!(hist_http_code(404), 2);
        assert_eq!(hist_http_code(500), 0);
        assert_eq!(hist_lineage_step_code(32, true, false, true), 0);
        assert_eq!(hist_lineage_step_code(0, true, false, true), 1);
        assert_eq!(hist_lineage_step_code(0, true, false, false), 2);
        assert_eq!(hist_parent_code(true, false, true), 0);
        assert_eq!(
            hist_edge_code(
                true, 10.0, 9.0, 5.0, true, true, true, true, true, true, true, true
            ),
            1
        );
        assert_eq!(
            hist_edge_code(
                true, 4.0, 9.0, 5.0, true, true, true, true, true, true, true, true
            ),
            0
        );
        assert_eq!(hist_fork_marker_code(false, false), 1);
        assert_eq!(hist_local_host_code("::1".into()), 1);
        assert_eq!(hist_local_host_code("example.com".into()), 0);
    }

    #[test]
    fn presentation_decisions() {
        assert_eq!(pres_chat_for_code(true), 0);
        assert_eq!(pres_bind_merge_code(true, false, true, false), 3);
        assert_eq!(pres_bind_merge_code(true, true, true, true), 0);
        assert_eq!(pres_bind_migrate_code(false, false), 1);
        assert_eq!(pres_restore_code(false, true, true, false), 0);
        assert_eq!(pres_open_writer_reset_code(true, true), 1);
        assert_eq!(pres_persist_code(true, false, false), 1);
        assert_eq!(pres_persist_code(true, true, false), 0);
        assert_eq!(pres_writer_current_code(false, false, true), 1);
        assert_eq!(pres_read_code(true, false), 2);
        assert_eq!(pres_read_code(false, true), 0);
        assert_eq!(pres_save_code(true, true, true, true), 7);
        assert_eq!(pres_save_code(true, false, true, true), 0);
        assert_eq!(pres_close_code(true), 1);
    }
}
