//! Pure decisions from `kanban_board_screen.dart`. Only flags, codes and
//! counts cross the bridge; names, ids, content and secrets stay in Dart.

/// Drop a reload reply for an unmounted or superseded load.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_reload_drop(mounted: bool, identical_token: bool) -> bool {
    !mounted || !identical_token
}

/// Live-events fence: mounted, same generation, target still current.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_live_current(
    mounted: bool,
    generation: i64,
    realtime_generation: i64,
    target_current: bool,
) -> bool {
    mounted && generation == realtime_generation && target_current
}

/// Redial plan: -1 when a timer is already active, else backoff seconds.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_redial_plan(timer_active: bool, attempt: i32) -> i32 {
    if timer_active {
        -1
    } else {
        1 << attempt.clamp(0, 5)
    }
}

/// Drop a snapshot reply that is stale on any fence.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_snapshot_drop(
    mounted: bool,
    identical_token: bool,
    epoch: i64,
    board_epoch: i64,
    target_current: bool,
) -> bool {
    !mounted || !identical_token || epoch != board_epoch || !target_current
}

/// No column follow when the card is absent or already shown.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_follow_column_drop(index: i32, narrow_column_index: i32) -> bool {
    index < 0 || index == narrow_column_index
}

/// Move prompt plan: 0 drop, 1 block reason, 2 review summary, 3 direct.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_move_prompt_plan(same_status: bool, target_blocked: bool, target_review: bool) -> i32 {
    if same_status {
        0
    } else if target_blocked {
        1
    } else if target_review {
        2
    } else {
        3
    }
}

/// A prompt answer cancels when missing or blank.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_prompt_cancelled(prompt_null: bool, prompt_trim_empty: bool) -> bool {
    prompt_null || prompt_trim_empty
}

/// Drop a bulk action that was not confirmed or lost its screen.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_bulk_confirm_drop(confirmed: bool, mounted: bool) -> bool {
    !confirmed || !mounted
}

/// Drop bulk results that are stale on any fence.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_bulk_result_drop(
    mounted: bool,
    target_current: bool,
    epoch: i64,
    board_epoch: i64,
) -> bool {
    !mounted || !target_current || epoch != board_epoch
}

/// Patch a created card into its target column when it landed elsewhere.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_created_patch_gate(target_triage: bool, status_equal: bool, target_locked: bool) -> bool {
    !target_triage && !status_equal && !target_locked
}

/// Body plan: 0 spinner, 1 failure, 2 board.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_body_plan(loading: bool, snapshot_null: bool, failure_present: bool) -> i32 {
    if loading && snapshot_null {
        0
    } else if failure_present && snapshot_null {
        1
    } else {
        2
    }
}

/// A wide column collapses by override, else when empty and drag-locked.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_column_collapsed(
    wide: bool,
    override_present: bool,
    override_value: bool,
    tasks_empty: bool,
    drag_locked: bool,
) -> bool {
    wide && (if override_present {
        override_value
    } else {
        tasks_empty && drag_locked
    })
}

/// Accept a drag onto an unlocked column of a different status.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_drag_accept(drag_locked: bool, status_equal: bool) -> bool {
    !drag_locked && !status_equal
}

/// Drag-end plan: 0 ignore, 1 tap select, 2 not a tap.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_drag_tap_plan(
    was_accepted: bool,
    start_null: bool,
    mounted: bool,
    distance_lt_slop: bool,
) -> i32 {
    if was_accepted || start_null || !mounted {
        0
    } else if distance_lt_slop {
        1
    } else {
        2
    }
}

/// Optional new-task fields bitmask: bit set means send null.
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn kb_new_task_optional_mask(
    body_trim_empty: bool,
    assignee_parked: bool,
    assignee_empty: bool,
    workspace_scratch: bool,
    workspace_path_trim_empty: bool,
    skills_empty: bool,
    provider_trim_empty: bool,
    model_trim_empty: bool,
    reasoning_empty: bool,
) -> i32 {
    let mut mask = 0;
    if body_trim_empty {
        mask |= 1;
    }
    if assignee_parked || assignee_empty {
        mask |= 2;
    }
    if workspace_scratch || workspace_path_trim_empty {
        mask |= 4;
    }
    if skills_empty {
        mask |= 8;
    }
    if provider_trim_empty {
        mask |= 16;
    }
    if model_trim_empty {
        mask |= 32;
    }
    if reasoning_empty {
        mask |= 64;
    }
    mask
}

/// Drop a status change with no task or no actual change.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_change_status_drop(current_null: bool, status_equal: bool) -> bool {
    current_null || status_equal
}

/// Reassigning a running card to a named profile reclaims it first.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_reassign_reclaim_gate(status_running: bool, profile_nonempty: bool) -> bool {
    status_running && profile_nonempty
}

/// Save-edits bitmask: bit0 model null, bit1 provider null, bit2 reasoning null.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_save_edits_mask(
    clear_model: bool,
    model_empty: bool,
    provider_empty: bool,
    reasoning_empty: bool,
) -> i32 {
    let mut mask = 0;
    if clear_model || model_empty {
        mask |= 1;
    }
    if clear_model || provider_empty {
        mask |= 2;
    }
    if reasoning_empty {
        mask |= 4;
    }
    mask
}

/// Decompose plan: 0 refusal, 1 refusal with reason, 2 decomposed,
/// 3 no children, 4 no children with reason.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_decompose_plan(ok: bool, fanout: bool, child_count: i32, reason_null: bool) -> i32 {
    if !ok {
        if reason_null {
            0
        } else {
            1
        }
    } else if fanout && child_count > 0 {
        2
    } else if reason_null {
        3
    } else {
        4
    }
}

/// Detail body plan: 0 spinner, 1 error, 2 tabs.
#[flutter_rust_bridge::frb(sync)]
pub fn kb_detail_body_plan(loading: bool, detail_null: bool) -> i32 {
    if loading && detail_null {
        0
    } else if detail_null {
        1
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(kb_reload_drop(false, true));
        assert!(!kb_reload_drop(true, true));
        assert!(kb_live_current(true, 2, 2, true));
        assert!(!kb_live_current(true, 1, 2, true));
        assert_eq!(kb_redial_plan(true, 0), -1);
        assert_eq!(kb_redial_plan(false, 0), 1);
        assert_eq!(kb_redial_plan(false, 9), 32);
        assert_eq!(kb_redial_plan(false, -3), 1);
        assert!(kb_snapshot_drop(true, true, 1, 2, true));
        assert!(!kb_snapshot_drop(true, true, 2, 2, true));
        assert!(kb_follow_column_drop(-1, 0));
        assert!(kb_follow_column_drop(1, 1));
        assert!(!kb_follow_column_drop(1, 0));
        assert_eq!(kb_move_prompt_plan(true, true, false), 0);
        assert_eq!(kb_move_prompt_plan(false, true, false), 1);
        assert_eq!(kb_move_prompt_plan(false, false, true), 2);
        assert_eq!(kb_move_prompt_plan(false, false, false), 3);
        assert!(kb_prompt_cancelled(true, false));
        assert!(kb_prompt_cancelled(false, true));
        assert!(!kb_prompt_cancelled(false, false));
        assert!(kb_bulk_confirm_drop(false, true));
        assert!(kb_bulk_result_drop(true, true, 1, 2));
        assert!(!kb_bulk_result_drop(true, true, 2, 2));
        assert!(kb_created_patch_gate(false, false, false));
        assert!(!kb_created_patch_gate(true, false, false));
    }

    #[test]
    fn plans() {
        assert_eq!(kb_body_plan(true, true, true), 0);
        assert_eq!(kb_body_plan(false, true, true), 1);
        assert_eq!(kb_body_plan(false, false, true), 2);
        assert!(kb_column_collapsed(true, false, false, true, true));
        assert!(!kb_column_collapsed(true, true, false, true, true));
        assert!(!kb_column_collapsed(false, false, false, true, true));
        assert!(kb_drag_accept(false, false));
        assert!(!kb_drag_accept(true, false));
        assert_eq!(kb_drag_tap_plan(true, false, true, true), 0);
        assert_eq!(kb_drag_tap_plan(false, false, true, true), 1);
        assert_eq!(kb_drag_tap_plan(false, false, true, false), 2);
        assert_eq!(
            kb_new_task_optional_mask(true, true, false, false, true, true, false, true, false),
            1 | 2 | 4 | 8 | 32
        );
        assert_eq!(
            kb_new_task_optional_mask(false, false, false, false, false, false, false, false, false),
            0
        );
        assert!(kb_change_status_drop(true, false));
        assert!(kb_change_status_drop(false, true));
        assert!(kb_reassign_reclaim_gate(true, true));
        assert!(!kb_reassign_reclaim_gate(true, false));
        assert_eq!(kb_save_edits_mask(true, false, false, true), 7);
        assert_eq!(kb_save_edits_mask(false, true, false, false), 1);
        assert_eq!(kb_decompose_plan(false, false, 0, true), 0);
        assert_eq!(kb_decompose_plan(false, false, 0, false), 1);
        assert_eq!(kb_decompose_plan(true, true, 2, true), 2);
        assert_eq!(kb_decompose_plan(true, false, 0, true), 3);
        assert_eq!(kb_decompose_plan(true, true, 0, false), 4);
        assert_eq!(kb_detail_body_plan(true, true), 0);
        assert_eq!(kb_detail_body_plan(false, true), 1);
        assert_eq!(kb_detail_body_plan(false, false), 2);
    }
}

// ---- kb2 batch (331): flag/code/count only, decline -1 via Dart validation ----
/// Dart gate `SearchApply`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_search_apply(changed: bool, mounted: bool) -> i32 {
    if changed && mounted {
        1
    } else {
        0
    }
}
/// Dart gate `OwnerRouteChanged`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_owner_route_changed(owner_same: bool, route_same: bool) -> i32 {
    if !owner_same || !route_same {
        1
    } else {
        0
    }
}
/// Dart gate `ExistingCurrent`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_existing_current(existing_present: bool, is_current: bool) -> i32 {
    if existing_present && is_current {
        1
    } else {
        0
    }
}
/// Dart gate `SilentLoading`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_silent_loading(silent: bool, mounted: bool) -> i32 {
    if !silent && mounted {
        1
    } else {
        0
    }
}
/// Dart gate `RebindEvents`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_rebind_events(rebind_events: bool, live_polling: bool) -> i32 {
    if rebind_events && live_polling {
        1
    } else {
        0
    }
}
/// Dart gate `EventsSubscribeGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_events_subscribe_gate(sub_present: bool, mounted: bool, target_current: bool) -> i32 {
    if !sub_present && mounted && target_current {
        1
    } else {
        0
    }
}
/// Dart gate `EventsClosedGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_events_closed_gate(sub_present: bool, closed: bool) -> i32 {
    if !sub_present || closed {
        1
    } else {
        0
    }
}
/// Dart gate `FreshEventKeep`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_fresh_event_keep(id_present: bool, id: i64, seen: i64) -> i32 {
    if !id_present || id > seen {
        1
    } else {
        0
    }
}
/// Dart gate `CursorAdvanceEvent`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_cursor_advance_event(id_present: bool, id: i64, cursor: i64) -> i32 {
    if id_present && id > cursor {
        1
    } else {
        0
    }
}
/// Dart gate `CursorAdvanceFrame`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_cursor_advance_frame(frame_cursor: i64, cursor: i64) -> i32 {
    if frame_cursor > cursor {
        1
    } else {
        0
    }
}
/// Dart gate `FreshEmptyAfterCursor`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_fresh_empty_after_cursor(fresh_count: i64, cursor: i64, seen: i64) -> i32 {
    if fresh_count < 0 || cursor < seen {
        return -1;
    }
    if fresh_count == 0 && cursor > seen {
        // Gap: the frame claims progress past `seen` but delivered no
        // fresh event. Distinct code 2: caller must hold the cursor at
        // `seen` (never ack the gap) and reload the snapshot.
        2
    } else if fresh_count == 0 {
        1
    } else {
        0
    }
}
/// Dart gate `SelectionClearsMode`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_selection_clears_mode(selected_count: i64, selection_mode: bool) -> i32 {
    if selected_count < 0 {
        return -1;
    }
    let _ = selection_mode;
    if selected_count == 0 {
        1
    } else {
        0
    }
}
/// Dart gate `BulkDeleteFailedKept`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_bulk_delete_failed_kept(failed_count: i64, total_count: i64) -> i32 {
    if failed_count < 0 || total_count < failed_count {
        return -1;
    }
    if failed_count == 0 {
        1
    } else {
        0
    }
}
/// Dart gate `BulkApplyFailedKept`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_bulk_apply_failed_kept(failed_count: i64, total_count: i64) -> i32 {
    if failed_count < 0 || total_count < failed_count {
        return -1;
    }
    if failed_count == 0 {
        1
    } else {
        0
    }
}
/// Dart gate `EpochToastGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_epoch_toast_gate(epoch: i64, board_epoch: i64) -> i32 {
    if epoch == board_epoch {
        1
    } else {
        0
    }
}
/// Dart gate `CreatedWarningGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_created_warning_gate(warning_present: bool, warning_nonempty: bool) -> i32 {
    if warning_present && warning_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `FocusBoardGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_focus_board_gate(wanted_present: bool, slug_same: bool) -> i32 {
    if wanted_present && !slug_same {
        1
    } else {
        0
    }
}
/// Dart gate `SelectionTapGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_selection_tap_gate(selection_mode: bool, selected_count: i64) -> i32 {
    if selection_mode || selected_count > 0 {
        1
    } else {
        0
    }
}
/// Dart gate `ModelOverrideGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_model_override_gate(override_present: bool, override_nonempty: bool) -> i32 {
    if override_present && override_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `CreateBoardConfirm`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_create_board_confirm(ok: bool, path_trim_nonempty: bool, mounted: bool) -> i32 {
    if ok && path_trim_nonempty && mounted {
        1
    } else {
        0
    }
}
/// Dart gate `EstimateDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_estimate_drop(title_empty: bool, submitting: bool) -> i32 {
    if title_empty || submitting {
        1
    } else {
        0
    }
}
/// Dart gate `BlockReasonGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_block_reason_gate(reason_present: bool, reason_nonempty: bool) -> i32 {
    if reason_present && reason_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `ResultGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_result_gate(result_present: bool, result_nonempty: bool) -> i32 {
    if result_present && result_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `RunErrorGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_run_error_gate(error_present: bool, error_nonempty: bool) -> i32 {
    if error_present && error_nonempty {
        1
    } else {
        0
    }
}
/// Dart gate `CommentSubmitGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_comment_submit_gate(text_empty: bool, requeue_after: bool) -> i32 {
    let _ = requeue_after;
    if text_empty {
        1
    } else {
        0
    }
}
/// Dart gate `AttachFileGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn kb2_attach_file_gate(file_present: bool, bytes_present: bool, mounted: bool) -> i32 {
    if !file_present || !bytes_present || !mounted {
        1
    } else {
        0
    }
}
#[cfg(test)]
mod kb2_batch_tests {
    use super::*;
    #[test]
    fn kb2_gates_match_dart_truth_tables() {
        assert_eq!(kb2_search_apply(false, false), 0);
        assert_eq!(kb2_search_apply(false, true), 0);
        assert_eq!(kb2_search_apply(true, false), 0);
        assert_eq!(kb2_search_apply(true, true), 1);
        assert_eq!(kb2_owner_route_changed(false, false), 1);
        assert_eq!(kb2_owner_route_changed(false, true), 1);
        assert_eq!(kb2_owner_route_changed(true, false), 1);
        assert_eq!(kb2_owner_route_changed(true, true), 0);
        assert_eq!(kb2_existing_current(false, false), 0);
        assert_eq!(kb2_existing_current(false, true), 0);
        assert_eq!(kb2_existing_current(true, false), 0);
        assert_eq!(kb2_existing_current(true, true), 1);
        assert_eq!(kb2_silent_loading(false, false), 0);
        assert_eq!(kb2_silent_loading(false, true), 1);
        assert_eq!(kb2_silent_loading(true, false), 0);
        assert_eq!(kb2_silent_loading(true, true), 0);
        assert_eq!(kb2_rebind_events(false, false), 0);
        assert_eq!(kb2_rebind_events(false, true), 0);
        assert_eq!(kb2_rebind_events(true, false), 0);
        assert_eq!(kb2_rebind_events(true, true), 1);
        assert_eq!(kb2_events_subscribe_gate(false, false, false), 0);
        assert_eq!(kb2_events_subscribe_gate(false, false, true), 0);
        assert_eq!(kb2_events_subscribe_gate(false, true, false), 0);
        assert_eq!(kb2_events_subscribe_gate(false, true, true), 1);
        assert_eq!(kb2_events_subscribe_gate(true, false, false), 0);
        assert_eq!(kb2_events_subscribe_gate(true, false, true), 0);
        assert_eq!(kb2_events_subscribe_gate(true, true, false), 0);
        assert_eq!(kb2_events_subscribe_gate(true, true, true), 0);
        assert_eq!(kb2_events_closed_gate(false, false), 1);
        assert_eq!(kb2_events_closed_gate(false, true), 1);
        assert_eq!(kb2_events_closed_gate(true, false), 0);
        assert_eq!(kb2_events_closed_gate(true, true), 1);
        assert_eq!(kb2_created_warning_gate(false, false), 0);
        assert_eq!(kb2_created_warning_gate(false, true), 0);
        assert_eq!(kb2_created_warning_gate(true, false), 0);
        assert_eq!(kb2_created_warning_gate(true, true), 1);
        assert_eq!(kb2_focus_board_gate(false, false), 0);
        assert_eq!(kb2_focus_board_gate(false, true), 0);
        assert_eq!(kb2_focus_board_gate(true, false), 1);
        assert_eq!(kb2_focus_board_gate(true, true), 0);
        assert_eq!(kb2_model_override_gate(false, false), 0);
        assert_eq!(kb2_model_override_gate(false, true), 0);
        assert_eq!(kb2_model_override_gate(true, false), 0);
        assert_eq!(kb2_model_override_gate(true, true), 1);
        assert_eq!(kb2_create_board_confirm(false, false, false), 0);
        assert_eq!(kb2_create_board_confirm(false, false, true), 0);
        assert_eq!(kb2_create_board_confirm(false, true, false), 0);
        assert_eq!(kb2_create_board_confirm(false, true, true), 0);
        assert_eq!(kb2_create_board_confirm(true, false, false), 0);
        assert_eq!(kb2_create_board_confirm(true, false, true), 0);
        assert_eq!(kb2_create_board_confirm(true, true, false), 0);
        assert_eq!(kb2_create_board_confirm(true, true, true), 1);
        assert_eq!(kb2_estimate_drop(false, false), 0);
        assert_eq!(kb2_estimate_drop(false, true), 1);
        assert_eq!(kb2_estimate_drop(true, false), 1);
        assert_eq!(kb2_estimate_drop(true, true), 1);
        assert_eq!(kb2_block_reason_gate(false, false), 0);
        assert_eq!(kb2_block_reason_gate(false, true), 0);
        assert_eq!(kb2_block_reason_gate(true, false), 0);
        assert_eq!(kb2_block_reason_gate(true, true), 1);
        assert_eq!(kb2_result_gate(false, false), 0);
        assert_eq!(kb2_result_gate(false, true), 0);
        assert_eq!(kb2_result_gate(true, false), 0);
        assert_eq!(kb2_result_gate(true, true), 1);
        assert_eq!(kb2_run_error_gate(false, false), 0);
        assert_eq!(kb2_run_error_gate(false, true), 0);
        assert_eq!(kb2_run_error_gate(true, false), 0);
        assert_eq!(kb2_run_error_gate(true, true), 1);
        assert_eq!(kb2_comment_submit_gate(false, false), 0);
        assert_eq!(kb2_comment_submit_gate(false, true), 0);
        assert_eq!(kb2_comment_submit_gate(true, false), 1);
        assert_eq!(kb2_comment_submit_gate(true, true), 1);
        assert_eq!(kb2_attach_file_gate(false, false, false), 1);
        assert_eq!(kb2_attach_file_gate(false, false, true), 1);
        assert_eq!(kb2_attach_file_gate(false, true, false), 1);
        assert_eq!(kb2_attach_file_gate(false, true, true), 1);
        assert_eq!(kb2_attach_file_gate(true, false, false), 1);
        assert_eq!(kb2_attach_file_gate(true, false, true), 1);
        assert_eq!(kb2_attach_file_gate(true, true, false), 1);
        assert_eq!(kb2_attach_file_gate(true, true, true), 0);
    }
}
