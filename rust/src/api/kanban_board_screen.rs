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
