//! Pure decisions from `session_dock.dart`. Only flags, codes and counts
//! cross the bridge; ids, titles, content and secrets stay in Dart.

/// Section mask: bit0 control, bit1 agents, bit2 todos, bit3 kanban.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_section_mask(
    control_present: bool,
    agent_count: i64,
    todos_present: bool,
    todo_item_count: i64,
    kanban_present: bool,
    card_count: i64,
) -> i64 {
    i64::from(control_present)
        | (i64::from(agent_count > 0) << 1)
        | (i64::from(todos_present && todo_item_count > 0) << 2)
        | (i64::from(kanban_present && card_count > 0) << 3)
}

/// Toggle: add when it was not open.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_toggle_add(was_open: bool) -> bool {
    !was_open
}

/// Row mask: bit0 open, bit1 trailing, bit2 detail, bit3 spacer.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_section_row_mask(
    open: bool,
    trailing_present: bool,
    detail_present: bool,
    detail_trim_nonempty_guarded: bool,
) -> i64 {
    let detail = detail_present && detail_trim_nonempty_guarded && !open;
    i64::from(open)
        | (i64::from(trailing_present) << 1)
        | (i64::from(detail) << 2)
        | (i64::from(!detail) << 3)
}

/// Goal header: base goal 0, loop 1, heartbeat 2; bit2 accent.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_goal_header_code(
    goal_present: bool,
    loop_present: bool,
    loop_active_guarded: bool,
    loop_deferred_guarded: bool,
    hb_paused_guarded: bool,
) -> i64 {
    if goal_present {
        0
    } else if loop_present {
        1 | (i64::from(loop_active_guarded && !loop_deferred_guarded) << 2)
    } else {
        2 | (i64::from(!hb_paused_guarded) << 2)
    }
}

/// Goal body mask: bit0 goal, bit1 wait, bit2 subgoals, bit3 loop line,
/// bit4 heartbeat line.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_goal_body_mask(
    goal_present: bool,
    wait_present_guarded: bool,
    subgoal_count_guarded: i64,
    loop_present: bool,
    hb_present: bool,
) -> i64 {
    i64::from(goal_present)
        | (i64::from(goal_present && wait_present_guarded) << 1)
        | (i64::from(goal_present && subgoal_count_guarded > 0) << 2)
        | (i64::from(loop_present && goal_present) << 3)
        | (i64::from(hb_present && (goal_present || loop_present)) << 4)
}

/// Loop due: hidden 0, due now 1, next 2.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_loop_due_code(
    status_active: bool,
    deferred: bool,
    next_due_positive: bool,
    due_now_guarded: bool,
) -> i64 {
    if !(status_active && !deferred && next_due_positive) {
        0
    } else if due_now_guarded {
        1
    } else {
        2
    }
}

/// Heartbeat mask: bit0 paused, bit1 every label, bit2 fired label.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_heartbeat_line_mask(paused: bool, interval_seconds: i64, fire_count: i64) -> i64 {
    i64::from(paused)
        | (i64::from(!paused && interval_seconds > 0) << 1)
        | (i64::from(!paused && fire_count > 0) << 2)
}

/// Subagent summary mask: bit0 done label, bit1 current detail.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_subagent_summary_mask(done_count: i64, live_count: i64) -> i64 {
    i64::from(done_count > 0) | (i64::from(live_count > 0) << 1)
}

/// Task mask: bit0 live, bit1 detail, bit2 progress fraction.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_task_section_mask(live: bool, current_present: bool, total_count: i64) -> i64 {
    i64::from(live)
        | (i64::from(live && current_present) << 1)
        | (i64::from(total_count != 0) << 2)
}

/// Kanban mask: bit0 accent, bit1 open callback, bit2 show-all callback.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_kanban_section_mask(
    unsettled_count: i64,
    on_open_present: bool,
    on_show_all_present: bool,
) -> i64 {
    i64::from(unsettled_count > 0)
        | (i64::from(on_open_present) << 1)
        | (i64::from(on_show_all_present) << 2)
}

/// Phase tint: accent 0, warning 1, danger 2, muted 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_phase_tint_code(phase_code: i64) -> i64 {
    match phase_code {
        0 => 0,
        1 | 2 => 1,
        3 => 2,
        _ => 3,
    }
}

/// Count label: none 0, of-form 1, plain 2.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_count_label_code(used_or_fired: i64, max_or_times: i64) -> i64 {
    if used_or_fired <= 0 {
        0
    } else if max_or_times > 0 {
        1
    } else {
        2
    }
}

/// Every label: none 0, seconds 1, minutes 2, hours 3, hours-minutes 4.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_every_label_code(seconds_count: i64) -> i64 {
    if seconds_count <= 0 {
        0
    } else if seconds_count < 60 {
        1
    } else if seconds_count < 3600 {
        2
    } else if seconds_count % 3600 == 0 {
        3
    } else {
        4
    }
}

/// Loop state: held 0, paused 1, finished 2, running 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_loop_state_code(
    deferred: bool,
    status_active: bool,
    status_paused: bool,
    status_done: bool,
) -> i64 {
    if deferred && status_active {
        0
    } else if status_paused {
        1
    } else if status_done {
        2
    } else {
        3
    }
}

/// Wait label: base until 0, resume 1, session 2, process 3; plus 4 reason.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_wait_label_code(
    type_code: i64,
    until_future_guarded: bool,
    reason_nonempty: bool,
) -> i64 {
    let base = match type_code {
        0 if until_future_guarded => 0,
        0 => 1,
        1 => 2,
        _ => 3,
    };
    base + if reason_nonempty { 4 } else { 0 }
}

/// Todo row packed: bits0-2 icon, bits3-4 text colour, bit5 strikethrough.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_todo_row_code(status_code: i64, live: bool) -> i64 {
    let icon = match status_code {
        1 if live => 0,
        1 => 1,
        0 => 2,
        2 => 3,
        _ => 4,
    };
    let colour = match status_code {
        1 => 0,
        0 => 1,
        _ => 2,
    };
    icon | (colour << 3) | (i64::from(status_code == 3) << 5)
}

/// Elapsed: seconds 0, minutes-seconds 1, after clamping at zero.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_elapsed_code(raw_seconds: i64) -> i64 {
    if raw_seconds.max(0) >= 60 {
        1
    } else {
        0
    }
}

/// Subagent line: queued 0, current 1, starting 2, summary 3, current 4,
/// status label 5.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_subagent_line_code(
    status_code: i64,
    current_present: bool,
    summary_present: bool,
) -> i64 {
    match status_code {
        0 => 0,
        1 if current_present => 1,
        1 => 2,
        _ if summary_present => 3,
        _ if current_present => 4,
        _ => 5,
    }
}

/// Subagent meta mask: bit0 model, bit1 tools, bit2 goal, bit3 stop shown,
/// bit4 stop enabled, bit5 goal colour.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_subagent_meta_mask(
    model_present: bool,
    tool_count_or_zero: i64,
    goal_nonempty: bool,
    live: bool,
    stopping: bool,
) -> i64 {
    i64::from(model_present)
        | (i64::from(tool_count_or_zero > 0) << 1)
        | (i64::from(goal_nonempty) << 2)
        | (i64::from(live) << 3)
        | (i64::from(live && !stopping) << 4)
        | (i64::from(live) << 5)
}

/// Control changed mask: bit0 clear, bit1 pop, bit2 setState; 0 unmounted.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_control_changed_mask(
    mounted: bool,
    submitted_present: bool,
    confirmed_guarded: bool,
    control_present: bool,
) -> i64 {
    if !mounted {
        0
    } else {
        i64::from(submitted_present && confirmed_guarded)
            | (i64::from(!control_present) << 1)
            | (i64::from(control_present) << 2)
    }
}

/// Button mask: bit0 enabled, bit1 spinner, bit2 custom press, bit3 outline.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_button_mask(
    busy_present: bool,
    busy_is_action: bool,
    on_pressed_present: bool,
    outline: bool,
) -> i64 {
    i64::from(!busy_present)
        | (i64::from(busy_is_action) << 1)
        | (i64::from(!busy_present && on_pressed_present) << 2)
        | (i64::from(outline) << 3)
}

/// Goal relevant: wait 0, paused reason 1, last reason 2, none 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_goal_relevant_code(
    wait_present: bool,
    paused_reason_present: bool,
    last_reason_nonempty: bool,
) -> i64 {
    if wait_present {
        0
    } else if paused_reason_present {
        1
    } else if last_reason_nonempty {
        2
    } else {
        3
    }
}

/// Goal action: resume 0, pause 1, waiting 2, done 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_goal_action_code(phase_code: i64, resumable_paused_status: bool) -> i64 {
    match phase_code {
        1 => 0,
        0 | 3 if resumable_paused_status => 0,
        0 | 3 => 1,
        2 => 2,
        _ => 3,
    }
}

/// Subgoals mask: bit0 header, bit1 clear-all, bit2 enabled, bit3 add row,
/// bit4 add enabled, bit5 add spinner.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_subgoals_mask(
    subgoal_count: i64,
    busy_present: bool,
    phase_done: bool,
    add_busy: bool,
    text_trim_nonempty: bool,
) -> i64 {
    i64::from(subgoal_count > 0)
        | (i64::from(subgoal_count > 1) << 1)
        | (i64::from(!busy_present) << 2)
        | (i64::from(!phase_done) << 3)
        | (i64::from(!busy_present && text_trim_nonempty) << 4)
        | (i64::from(add_busy) << 5)
}

/// Loop action: active 0, paused 1, done 2, other 3.
#[flutter_rust_bridge::frb(sync)]
pub fn sd_loop_action_code(
    status_active: bool,
    status_paused: bool,
    status_done: bool,
) -> i64 {
    if status_active {
        0
    } else if status_paused {
        1
    } else if status_done {
        2
    } else {
        3
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sections_and_rows() {
        assert_eq!(sd_section_mask(true, 2, true, 0, true, 1), 1 | 2 | 8);
        assert!(sd_toggle_add(false));
        assert!(!sd_toggle_add(true));
        assert_eq!(sd_section_row_mask(false, true, true, true), 2 | 4);
        assert_eq!(sd_section_row_mask(true, false, true, true), 1 | 8);
        assert_eq!(sd_goal_header_code(true, true, true, false, false), 0);
        assert_eq!(sd_goal_header_code(false, true, true, false, false), 1 | 4);
        assert_eq!(sd_goal_header_code(false, true, true, true, false), 1);
        assert_eq!(sd_goal_header_code(false, false, false, false, true), 2);
        assert_eq!(sd_goal_header_code(false, false, false, false, false), 2 | 4);
        assert_eq!(sd_goal_body_mask(true, true, 2, true, true), 31);
        assert_eq!(sd_goal_body_mask(false, false, 0, true, true), 16);
        assert_eq!(sd_loop_due_code(true, false, true, true), 1);
        assert_eq!(sd_loop_due_code(true, false, true, false), 2);
        assert_eq!(sd_loop_due_code(true, true, true, true), 0);
        assert_eq!(sd_heartbeat_line_mask(true, 60, 3), 1);
        assert_eq!(sd_heartbeat_line_mask(false, 60, 3), 6);
        assert_eq!(sd_subagent_summary_mask(1, 0), 1);
        assert_eq!(sd_task_section_mask(true, true, 0), 3);
        assert_eq!(sd_task_section_mask(false, true, 5), 4);
        assert_eq!(sd_kanban_section_mask(0, true, false), 2);
    }

    #[test]
    fn labels_and_actions() {
        assert_eq!(sd_phase_tint_code(0), 0);
        assert_eq!(sd_phase_tint_code(2), 1);
        assert_eq!(sd_phase_tint_code(3), 2);
        assert_eq!(sd_phase_tint_code(4), 3);
        assert_eq!(sd_count_label_code(0, 5), 0);
        assert_eq!(sd_count_label_code(1, 5), 1);
        assert_eq!(sd_count_label_code(1, 0), 2);
        assert_eq!(sd_every_label_code(0), 0);
        assert_eq!(sd_every_label_code(30), 1);
        assert_eq!(sd_every_label_code(120), 2);
        assert_eq!(sd_every_label_code(7200), 3);
        assert_eq!(sd_every_label_code(7260), 4);
        assert_eq!(sd_loop_state_code(true, true, false, false), 0);
        assert_eq!(sd_loop_state_code(true, false, true, false), 1);
        assert_eq!(sd_loop_state_code(true, false, false, true), 2);
        assert_eq!(sd_loop_state_code(false, true, false, false), 3);
        assert_eq!(sd_wait_label_code(0, true, true), 4);
        assert_eq!(sd_wait_label_code(0, false, false), 1);
        assert_eq!(sd_wait_label_code(1, false, false), 2);
        assert_eq!(sd_wait_label_code(2, false, true), 7);
        assert_eq!(sd_todo_row_code(1, true), 0);
        assert_eq!(sd_todo_row_code(1, false), 1);
        assert_eq!(sd_todo_row_code(0, false), 2 | 8);
        assert_eq!(sd_todo_row_code(3, false), 4 | 16 | 32);
        assert_eq!(sd_elapsed_code(-5), 0);
        assert_eq!(sd_elapsed_code(60), 1);
        assert_eq!(sd_subagent_line_code(0, true, true), 0);
        assert_eq!(sd_subagent_line_code(1, false, true), 2);
        assert_eq!(sd_subagent_line_code(2, true, true), 3);
        assert_eq!(sd_subagent_line_code(2, true, false), 4);
        assert_eq!(sd_subagent_line_code(2, false, false), 5);
        assert_eq!(sd_subagent_meta_mask(true, 2, true, true, false), 63);
        assert_eq!(sd_subagent_meta_mask(false, 0, false, true, true), 8 | 32);
        assert_eq!(sd_control_changed_mask(false, true, true, false), 0);
        assert_eq!(sd_control_changed_mask(true, true, true, false), 1 | 2);
        assert_eq!(sd_control_changed_mask(true, false, false, true), 4);
        assert_eq!(sd_button_mask(false, false, true, true), 1 | 4 | 8);
        assert_eq!(sd_button_mask(true, true, true, false), 2);
        assert_eq!(sd_goal_relevant_code(true, true, true), 0);
        assert_eq!(sd_goal_relevant_code(false, false, true), 2);
        assert_eq!(sd_goal_relevant_code(false, false, false), 3);
        assert_eq!(sd_goal_action_code(1, false), 0);
        assert_eq!(sd_goal_action_code(0, true), 0);
        assert_eq!(sd_goal_action_code(3, false), 1);
        assert_eq!(sd_goal_action_code(2, false), 2);
        assert_eq!(sd_goal_action_code(4, false), 3);
        assert_eq!(sd_subgoals_mask(2, false, false, false, true), 1 | 2 | 4 | 8 | 16);
        assert_eq!(sd_subgoals_mask(0, true, true, true, false), 32);
        assert_eq!(sd_loop_action_code(true, false, false), 0);
        assert_eq!(sd_loop_action_code(false, true, false), 1);
        assert_eq!(sd_loop_action_code(false, false, true), 2);
        assert_eq!(sd_loop_action_code(false, false, false), 3);
    }
}
