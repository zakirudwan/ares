//! Pure decisions from `bots_screen.dart`. Only flags, codes and counts
//! cross the bridge; names, ids, content and secrets stay in Dart.

/// End the desktop session in background states.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_lifecycle_end(paused: bool, hidden: bool, detached: bool) -> bool {
    paused || hidden || detached
}

/// Ownership fence for a captured target.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_owns_gate(
    mounted: bool,
    identical_target: bool,
    is_current: bool,
    profile_equal: bool,
) -> bool {
    mounted && identical_target && is_current && profile_equal
}

/// Target index for a section move, or -1 for no-op.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_move_section_target(from: i32, delta: i32, len: i32) -> i32 {
    let Some(to) = from.checked_add(delta) else {
        return -1;
    };
    if from < 0 || to < 0 || to >= len {
        -1
    } else {
        to
    }
}

/// Move-to choice: 0 drop, 1 new section, 2 unassigned, 3 chosen section.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_move_to_choice(choice_null: bool, owns: bool, is_fresh: bool, is_none: bool) -> i32 {
    if choice_null || !owns {
        0
    } else if is_fresh {
        1
    } else if is_none {
        2
    } else {
        3
    }
}

/// Save-profile steps bitmask: bit0 write look, bit1 configure.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_save_profile_steps(
    look_present: bool,
    remove_count: i32,
    description_present: bool,
    advanced: bool,
) -> i32 {
    let mut mask = 0;
    if look_present || remove_count > 0 {
        mask |= 1;
    }
    if description_present || advanced {
        mask |= 2;
    }
    mask
}

/// Ask before confirming an expensive model.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_model_confirm_gate(message_present: bool, model_present: bool) -> bool {
    message_present && model_present
}

/// A reply lands only for the current request on an owned target.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_request_current(request: i64, current_request: i64, owns: bool) -> bool {
    request == current_request && owns
}

/// Install outcome: 0 done, 1 cancelled, 2 no sudo, 3 exit-code failure.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_install_done_plan(code: i32, installed: bool) -> i32 {
    if code == 0 && installed {
        0
    } else if code == -1 {
        1
    } else if code == -2 {
        2
    } else {
        3
    }
}

/// Sudo answer gate: only a nonempty flag crosses, never the password.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_sudo_answer_gate(mounted: bool, password_nonempty: bool) -> bool {
    mounted && password_nonempty
}

/// Stop-screen plan: -1 drop, else the force flag as 0 or 1.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_stop_screen_plan(
    confirmed: bool,
    mounted: bool,
    profile_unchanged: bool,
    human_held: bool,
) -> i32 {
    if !confirmed || !mounted || !profile_unchanged {
        -1
    } else if human_held {
        1
    } else {
        0
    }
}

/// Close a just-opened takeover session when no longer foreground-owned.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_takeover_close_gate(
    mounted: bool,
    owns_screen: bool,
    lifecycle_null: bool,
    lifecycle_resumed: bool,
) -> bool {
    !mounted || !owns_screen || !(lifecycle_null || lifecycle_resumed)
}

/// Tab change: 0 same tab, 1 set only, 2 rooms, 3 routines, 4 screen,
/// 5 roster. Tab code: 0 roster, 1 rooms, 2 screen, 3 routines.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_tab_change_plan(same_tab: bool, has_target: bool, tab_code: i32) -> i32 {
    if same_tab {
        0
    } else if !has_target {
        1
    } else {
        match tab_code {
            1 => 2,
            3 => 3,
            2 => 4,
            _ => 5,
        }
    }
}

/// Routine action: 0 drop, 1 confirm-remove, 2 pause, 3 resume,
/// 4 remove, 5 unknown (loading then reload, as Dart does).
#[flutter_rust_bridge::frb(sync)]
pub fn bs_routine_action_plan(
    has_target: bool,
    has_profile: bool,
    is_pause: bool,
    is_resume: bool,
    is_remove: bool,
    confirmed: bool,
) -> i32 {
    if !has_target || !has_profile {
        0
    } else if is_remove && !confirmed {
        1
    } else if is_pause {
        2
    } else if is_resume {
        3
    } else if is_remove {
        4
    } else {
        5
    }
}

/// Routine form can-add gate; text stays in Dart as nonempty flags.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_routine_can_add(
    busy: bool,
    title_nonempty: bool,
    instruction_nonempty: bool,
    schedule_nonempty: bool,
) -> bool {
    !busy && title_nonempty && instruction_nonempty && schedule_nonempty
}

/// Create-room button gate; the room name stays in Dart.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_create_room_gate(busy: bool, name_trim_empty: bool, members_count: i32) -> bool {
    !busy && !name_trim_empty && members_count > 0
}

/// Room driver status: 0 unknown, 1 blocked, 2 working, 3 running, 4 idle.
#[flutter_rust_bridge::frb(sync)]
pub fn bs_room_driver_plan(has_driver: bool, running: bool, blocked: bool, working: bool) -> i32 {
    if !has_driver {
        0
    } else if running && blocked {
        1
    } else if running && working {
        2
    } else if running {
        3
    } else {
        4
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gates() {
        assert!(bs_lifecycle_end(true, false, false));
        assert!(!bs_lifecycle_end(false, false, false));
        assert!(bs_owns_gate(true, true, true, true));
        assert!(!bs_owns_gate(true, true, true, false));
        assert_eq!(bs_move_section_target(1, 1, 3), 2);
        assert_eq!(bs_move_section_target(2, 1, 3), -1);
        assert_eq!(bs_move_section_target(-1, 1, 3), -1);
        assert_eq!(bs_move_to_choice(false, true, true, false), 1);
        assert_eq!(bs_move_to_choice(false, false, true, false), 0);
        assert_eq!(bs_save_profile_steps(false, 1, false, true), 3);
        assert!(bs_model_confirm_gate(true, true));
        assert!(bs_request_current(2, 2, true));
        assert!(!bs_request_current(1, 2, true));
    }

    #[test]
    fn plans() {
        assert_eq!(bs_install_done_plan(0, true), 0);
        assert_eq!(bs_install_done_plan(0, false), 3);
        assert_eq!(bs_install_done_plan(-1, false), 1);
        assert_eq!(bs_install_done_plan(-2, false), 2);
        assert!(bs_sudo_answer_gate(true, true));
        assert!(!bs_sudo_answer_gate(true, false));
        assert_eq!(bs_stop_screen_plan(true, true, true, true), 1);
        assert_eq!(bs_stop_screen_plan(false, true, true, true), -1);
        assert!(bs_takeover_close_gate(true, true, false, false));
        assert!(!bs_takeover_close_gate(true, true, true, false));
        assert_eq!(bs_tab_change_plan(false, true, 1), 2);
        assert_eq!(bs_tab_change_plan(false, false, 1), 1);
        assert_eq!(bs_routine_action_plan(true, true, false, false, true, false), 1);
        assert_eq!(bs_routine_action_plan(true, true, false, false, false, true), 5);
        assert!(bs_routine_can_add(false, true, true, true));
        assert!(bs_create_room_gate(false, false, 2));
        assert_eq!(bs_room_driver_plan(true, true, true, true), 1);
        assert_eq!(bs_room_driver_plan(true, false, true, true), 4);
    }
}

// ---- bs2 batch (331): flag/code/count only, decline -1 via Dart validation ----
/// Dart gate `SearchApply`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_search_apply(changed: bool, mounted: bool) -> i32 {
    if changed && mounted {
        1
    } else {
        0
    }
}
/// Dart gate `OwnerRouteChanged`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_owner_route_changed(owner_same: bool, route_same: bool) -> i32 {
    if !owner_same || !route_same {
        1
    } else {
        0
    }
}
/// Dart gate `ExistingCurrent`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_existing_current(existing_present: bool, is_current: bool) -> i32 {
    if existing_present && is_current {
        1
    } else {
        0
    }
}
/// Dart gate `AvatarSkip`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_avatar_skip(has_avatar: bool, cached: bool) -> i32 {
    if !has_avatar || cached {
        1
    } else {
        0
    }
}
/// Dart gate `AvatarStaleDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_avatar_stale_drop(owns: bool, target_same: bool) -> i32 {
    if !owns || !target_same {
        1
    } else {
        0
    }
}
/// Dart gate `AvatarUnsupportedStop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_avatar_unsupported_stop(owns: bool, unsupported: bool) -> i32 {
    if !owns || unsupported {
        1
    } else {
        0
    }
}
/// Dart gate `TargetOwnsGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_target_owns_gate(target_present: bool, owns: bool) -> i32 {
    if !target_present || !owns {
        1
    } else {
        0
    }
}
/// Dart gate `SectionBackfillSkip`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_section_backfill_skip(
    id_present: bool,
    known: bool,
    section_name_present: bool,
    backfill_added: bool,
) -> i32 {
    if !id_present || !known || section_name_present || !backfill_added {
        1
    } else {
        0
    }
}
/// Dart gate `FileBotsSectionGone`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_file_bots_section_gone(section_present: bool, section_known: bool) -> i32 {
    if section_present && !section_known {
        1
    } else {
        0
    }
}
/// Dart gate `FileBotsAlreadyFiled`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_file_bots_already_filed(section_id_same: bool, section_name_same: bool) -> i32 {
    if section_id_same && section_name_same {
        1
    } else {
        0
    }
}
/// Dart gate `SectionScopeDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_section_scope_drop(owns: bool, scope_same: bool) -> i32 {
    if !owns || !scope_same {
        1
    } else {
        0
    }
}
/// Dart gate `ScreenTargetBotGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_screen_target_bot_gate(target_present: bool, bot_present: bool) -> i32 {
    if !target_present || !bot_present {
        1
    } else {
        0
    }
}
/// Dart gate `InstallStartGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_install_start_gate(
    target_present: bool,
    bot_present: bool,
    install_running: bool,
) -> i32 {
    if !target_present || !bot_present || install_running {
        1
    } else {
        0
    }
}
/// Dart gate `InstallLinesTrim`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_install_lines_trim(line_count: i64, keep: i64) -> i32 {
    if line_count > keep {
        1
    } else {
        0
    }
}
/// Dart gate `StopScreenGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_stop_screen_gate(
    target_present: bool,
    profile_present: bool,
    session_present: bool,
) -> i32 {
    if !target_present || !profile_present || session_present {
        1
    } else {
        0
    }
}
/// Dart gate `TakeoverConfirmDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_takeover_confirm_drop(confirmed: bool, mounted: bool, profile_same: bool) -> i32 {
    if !confirmed || !mounted || !profile_same {
        1
    } else {
        0
    }
}
/// Dart gate `ReleaseConfirmDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_release_confirm_drop(confirmed: bool, mounted: bool, profile_same: bool) -> i32 {
    if !confirmed || !mounted || !profile_same {
        1
    } else {
        0
    }
}
/// Dart gate `ChatOpenDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_chat_open_drop(mounted: bool, owns: bool) -> i32 {
    if !mounted || !owns {
        1
    } else {
        0
    }
}
/// Dart gate `BlockRowsGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_block_rows_gate(row_count: i64, id_present: bool) -> i32 {
    if row_count > 0 || id_present {
        1
    } else {
        0
    }
}
/// Dart gate `BlockExpandedGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_block_expanded_gate(searching: bool, collapsed: bool) -> i32 {
    if searching || !collapsed {
        1
    } else {
        0
    }
}
/// Dart gate `ScreenProfilePickDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_screen_profile_pick_drop(picked_present: bool, same_profile: bool) -> i32 {
    if !picked_present || same_profile {
        1
    } else {
        0
    }
}
/// Dart gate `DisplayEmptyGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_display_empty_gate(status_present: bool, screen_busy: bool) -> i32 {
    if !status_present && !screen_busy {
        1
    } else {
        0
    }
}
/// Dart gate `InstallOfferGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_install_offer_gate(unsupported: bool, installed: bool, missing_count: i64) -> i32 {
    if !unsupported && !installed && missing_count == 0 {
        1
    } else {
        0
    }
}
/// Dart gate `ScreenStartGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_screen_start_gate(unsupported: bool, installed: bool, running: bool) -> i32 {
    if !unsupported && installed && !running {
        1
    } else {
        0
    }
}
/// Dart gate `ScreenStopGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_screen_stop_gate(unsupported: bool, installed: bool, running: bool) -> i32 {
    if !unsupported && installed && running {
        1
    } else {
        0
    }
}
/// Dart gate `TakeoverOfferGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_takeover_offer_gate(
    unsupported: bool,
    running: bool,
    human_held: bool,
    session_present: bool,
) -> i32 {
    if !unsupported && running && human_held && !session_present {
        1
    } else {
        0
    }
}
/// Dart gate `MissingGate`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_missing_gate(missing_count: i64, unsupported: bool) -> i32 {
    if missing_count > 0 && !unsupported {
        1
    } else {
        0
    }
}
/// Dart gate `RoutinesProfilePickDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_routines_profile_pick_drop(picked_present: bool, same_profile: bool) -> i32 {
    if !picked_present || same_profile {
        1
    } else {
        0
    }
}
/// Dart gate `RoutineActionDrop`: 1 when the original condition holds, else 0.
#[flutter_rust_bridge::frb(sync)]
pub fn bs2_routine_action_drop(
    routine_plan: i64,
    target_present: bool,
    profile_present: bool,
) -> i32 {
    if routine_plan == 0 || !target_present || !profile_present {
        1
    } else {
        0
    }
}
#[cfg(test)]
mod bs2_batch_tests {
    use super::*;
    #[test]
    fn bs2_gates_match_dart_truth_tables() {
        assert_eq!(bs2_search_apply(false, false), 0);
        assert_eq!(bs2_search_apply(false, true), 0);
        assert_eq!(bs2_search_apply(true, false), 0);
        assert_eq!(bs2_search_apply(true, true), 1);
        assert_eq!(bs2_owner_route_changed(false, false), 1);
        assert_eq!(bs2_owner_route_changed(false, true), 1);
        assert_eq!(bs2_owner_route_changed(true, false), 1);
        assert_eq!(bs2_owner_route_changed(true, true), 0);
        assert_eq!(bs2_existing_current(false, false), 0);
        assert_eq!(bs2_existing_current(false, true), 0);
        assert_eq!(bs2_existing_current(true, false), 0);
        assert_eq!(bs2_existing_current(true, true), 1);
        assert_eq!(bs2_avatar_skip(false, false), 1);
        assert_eq!(bs2_avatar_skip(false, true), 1);
        assert_eq!(bs2_avatar_skip(true, false), 0);
        assert_eq!(bs2_avatar_skip(true, true), 1);
        assert_eq!(bs2_avatar_stale_drop(false, false), 1);
        assert_eq!(bs2_avatar_stale_drop(false, true), 1);
        assert_eq!(bs2_avatar_stale_drop(true, false), 1);
        assert_eq!(bs2_avatar_stale_drop(true, true), 0);
        assert_eq!(bs2_avatar_unsupported_stop(false, false), 1);
        assert_eq!(bs2_avatar_unsupported_stop(false, true), 1);
        assert_eq!(bs2_avatar_unsupported_stop(true, false), 0);
        assert_eq!(bs2_avatar_unsupported_stop(true, true), 1);
        assert_eq!(bs2_target_owns_gate(false, false), 1);
        assert_eq!(bs2_target_owns_gate(false, true), 1);
        assert_eq!(bs2_target_owns_gate(true, false), 1);
        assert_eq!(bs2_target_owns_gate(true, true), 0);
        assert_eq!(bs2_section_backfill_skip(false, false, false, false), 1);
        assert_eq!(bs2_section_backfill_skip(false, false, false, true), 1);
        assert_eq!(bs2_section_backfill_skip(false, false, true, false), 1);
        assert_eq!(bs2_section_backfill_skip(false, false, true, true), 1);
        assert_eq!(bs2_section_backfill_skip(false, true, false, false), 1);
        assert_eq!(bs2_section_backfill_skip(false, true, false, true), 1);
        assert_eq!(bs2_section_backfill_skip(false, true, true, false), 1);
        assert_eq!(bs2_section_backfill_skip(false, true, true, true), 1);
        assert_eq!(bs2_section_backfill_skip(true, false, false, false), 1);
        assert_eq!(bs2_section_backfill_skip(true, false, false, true), 1);
        assert_eq!(bs2_section_backfill_skip(true, false, true, false), 1);
        assert_eq!(bs2_section_backfill_skip(true, false, true, true), 1);
        assert_eq!(bs2_section_backfill_skip(true, true, false, false), 1);
        assert_eq!(bs2_section_backfill_skip(true, true, false, true), 0);
        assert_eq!(bs2_section_backfill_skip(true, true, true, false), 1);
        assert_eq!(bs2_section_backfill_skip(true, true, true, true), 1);
        assert_eq!(bs2_file_bots_section_gone(false, false), 0);
        assert_eq!(bs2_file_bots_section_gone(false, true), 0);
        assert_eq!(bs2_file_bots_section_gone(true, false), 1);
        assert_eq!(bs2_file_bots_section_gone(true, true), 0);
        assert_eq!(bs2_file_bots_already_filed(false, false), 0);
        assert_eq!(bs2_file_bots_already_filed(false, true), 0);
        assert_eq!(bs2_file_bots_already_filed(true, false), 0);
        assert_eq!(bs2_file_bots_already_filed(true, true), 1);
        assert_eq!(bs2_section_scope_drop(false, false), 1);
        assert_eq!(bs2_section_scope_drop(false, true), 1);
        assert_eq!(bs2_section_scope_drop(true, false), 1);
        assert_eq!(bs2_section_scope_drop(true, true), 0);
        assert_eq!(bs2_screen_target_bot_gate(false, false), 1);
        assert_eq!(bs2_screen_target_bot_gate(false, true), 1);
        assert_eq!(bs2_screen_target_bot_gate(true, false), 1);
        assert_eq!(bs2_screen_target_bot_gate(true, true), 0);
        assert_eq!(bs2_install_start_gate(false, false, false), 1);
        assert_eq!(bs2_install_start_gate(false, false, true), 1);
        assert_eq!(bs2_install_start_gate(false, true, false), 1);
        assert_eq!(bs2_install_start_gate(false, true, true), 1);
        assert_eq!(bs2_install_start_gate(true, false, false), 1);
        assert_eq!(bs2_install_start_gate(true, false, true), 1);
        assert_eq!(bs2_install_start_gate(true, true, false), 0);
        assert_eq!(bs2_install_start_gate(true, true, true), 1);
        assert_eq!(bs2_stop_screen_gate(false, false, false), 1);
        assert_eq!(bs2_stop_screen_gate(false, false, true), 1);
        assert_eq!(bs2_stop_screen_gate(false, true, false), 1);
        assert_eq!(bs2_stop_screen_gate(false, true, true), 1);
        assert_eq!(bs2_stop_screen_gate(true, false, false), 1);
        assert_eq!(bs2_stop_screen_gate(true, false, true), 1);
        assert_eq!(bs2_stop_screen_gate(true, true, false), 0);
        assert_eq!(bs2_stop_screen_gate(true, true, true), 1);
        assert_eq!(bs2_takeover_confirm_drop(false, false, false), 1);
        assert_eq!(bs2_takeover_confirm_drop(false, false, true), 1);
        assert_eq!(bs2_takeover_confirm_drop(false, true, false), 1);
        assert_eq!(bs2_takeover_confirm_drop(false, true, true), 1);
        assert_eq!(bs2_takeover_confirm_drop(true, false, false), 1);
        assert_eq!(bs2_takeover_confirm_drop(true, false, true), 1);
        assert_eq!(bs2_takeover_confirm_drop(true, true, false), 1);
        assert_eq!(bs2_takeover_confirm_drop(true, true, true), 0);
        assert_eq!(bs2_release_confirm_drop(false, false, false), 1);
        assert_eq!(bs2_release_confirm_drop(false, false, true), 1);
        assert_eq!(bs2_release_confirm_drop(false, true, false), 1);
        assert_eq!(bs2_release_confirm_drop(false, true, true), 1);
        assert_eq!(bs2_release_confirm_drop(true, false, false), 1);
        assert_eq!(bs2_release_confirm_drop(true, false, true), 1);
        assert_eq!(bs2_release_confirm_drop(true, true, false), 1);
        assert_eq!(bs2_release_confirm_drop(true, true, true), 0);
        assert_eq!(bs2_chat_open_drop(false, false), 1);
        assert_eq!(bs2_chat_open_drop(false, true), 1);
        assert_eq!(bs2_chat_open_drop(true, false), 1);
        assert_eq!(bs2_chat_open_drop(true, true), 0);
        assert_eq!(bs2_block_expanded_gate(false, false), 1);
        assert_eq!(bs2_block_expanded_gate(false, true), 0);
        assert_eq!(bs2_block_expanded_gate(true, false), 1);
        assert_eq!(bs2_block_expanded_gate(true, true), 1);
        assert_eq!(bs2_screen_profile_pick_drop(false, false), 1);
        assert_eq!(bs2_screen_profile_pick_drop(false, true), 1);
        assert_eq!(bs2_screen_profile_pick_drop(true, false), 0);
        assert_eq!(bs2_screen_profile_pick_drop(true, true), 1);
        assert_eq!(bs2_display_empty_gate(false, false), 1);
        assert_eq!(bs2_display_empty_gate(false, true), 0);
        assert_eq!(bs2_display_empty_gate(true, false), 0);
        assert_eq!(bs2_display_empty_gate(true, true), 0);
        assert_eq!(bs2_screen_start_gate(false, false, false), 0);
        assert_eq!(bs2_screen_start_gate(false, false, true), 0);
        assert_eq!(bs2_screen_start_gate(false, true, false), 1);
        assert_eq!(bs2_screen_start_gate(false, true, true), 0);
        assert_eq!(bs2_screen_start_gate(true, false, false), 0);
        assert_eq!(bs2_screen_start_gate(true, false, true), 0);
        assert_eq!(bs2_screen_start_gate(true, true, false), 0);
        assert_eq!(bs2_screen_start_gate(true, true, true), 0);
        assert_eq!(bs2_screen_stop_gate(false, false, false), 0);
        assert_eq!(bs2_screen_stop_gate(false, false, true), 0);
        assert_eq!(bs2_screen_stop_gate(false, true, false), 0);
        assert_eq!(bs2_screen_stop_gate(false, true, true), 1);
        assert_eq!(bs2_screen_stop_gate(true, false, false), 0);
        assert_eq!(bs2_screen_stop_gate(true, false, true), 0);
        assert_eq!(bs2_screen_stop_gate(true, true, false), 0);
        assert_eq!(bs2_screen_stop_gate(true, true, true), 0);
        assert_eq!(bs2_takeover_offer_gate(false, false, false, false), 0);
        assert_eq!(bs2_takeover_offer_gate(false, false, false, true), 0);
        assert_eq!(bs2_takeover_offer_gate(false, false, true, false), 0);
        assert_eq!(bs2_takeover_offer_gate(false, false, true, true), 0);
        assert_eq!(bs2_takeover_offer_gate(false, true, false, false), 0);
        assert_eq!(bs2_takeover_offer_gate(false, true, false, true), 0);
        assert_eq!(bs2_takeover_offer_gate(false, true, true, false), 1);
        assert_eq!(bs2_takeover_offer_gate(false, true, true, true), 0);
        assert_eq!(bs2_takeover_offer_gate(true, false, false, false), 0);
        assert_eq!(bs2_takeover_offer_gate(true, false, false, true), 0);
        assert_eq!(bs2_takeover_offer_gate(true, false, true, false), 0);
        assert_eq!(bs2_takeover_offer_gate(true, false, true, true), 0);
        assert_eq!(bs2_takeover_offer_gate(true, true, false, false), 0);
        assert_eq!(bs2_takeover_offer_gate(true, true, false, true), 0);
        assert_eq!(bs2_takeover_offer_gate(true, true, true, false), 0);
        assert_eq!(bs2_takeover_offer_gate(true, true, true, true), 0);
        assert_eq!(bs2_routines_profile_pick_drop(false, false), 1);
        assert_eq!(bs2_routines_profile_pick_drop(false, true), 1);
        assert_eq!(bs2_routines_profile_pick_drop(true, false), 0);
        assert_eq!(bs2_routines_profile_pick_drop(true, true), 1);
    }
}
