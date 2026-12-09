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
