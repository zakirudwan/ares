//! Pure decisions from `session_control.dart`.
//! Only flags, codes and counts cross; ids, content, goal text, thinking,
//! activity and summaries stay in Dart. Todo status codes: 0 pending,
//! 1 in progress, 2 completed, 3 cancelled.

/// Completed todo count (cancelled counts on neither side).
#[flutter_rust_bridge::frb(sync)]
pub fn sc_todo_done(codes: Vec<i64>) -> i64 {
    codes.iter().filter(|c| **c == 2).count() as i64
}
/// Todo total excluding cancelled.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_todo_total(codes: Vec<i64>) -> i64 {
    codes.iter().filter(|c| **c != 3).count() as i64
}
/// Something still to do: any pending or in progress.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_todo_active(codes: Vec<i64>) -> bool {
    codes.iter().any(|c| *c == 0 || *c == 1)
}
/// Empty todo list with revision zero parses to null.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_todo_parse_null(empty: bool, revision: i64) -> bool {
    empty && revision == 0
}
/// Parent kept only when present and not the item itself.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_parent_kept(parent_present: bool, parent_is_self: bool) -> bool {
    parent_present && !parent_is_self
}
/// Goal contract empty when all five fields empty.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_goal_empty(a: bool, b: bool, c: bool, d: bool, e: bool) -> bool {
    a && b && c && d && e
}
/// Goal phase code: 0 active, 1 paused, 2 waiting, 3 blocked, 4 done.
/// Blocked wins, then waiting, paused, done.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_goal_phase(blocked: bool, waiting: bool, paused: bool, done: bool) -> i64 {
    if blocked {
        3
    } else if waiting {
        2
    } else if paused {
        1
    } else if done {
        4
    } else {
        0
    }
}
/// Gate present only for a map with a command.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_gate_present(is_map: bool, command_present: bool) -> bool {
    is_map && command_present
}
/// Wait barrier code from type code (0 until, 1 session, 2 pid, 3 other):
/// the named type, or -1 when its required field is missing.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_wait_barrier_code(
    type_code: i64,
    has_until: bool,
    has_target_text: bool,
    has_target_number: bool,
) -> i64 {
    match type_code {
        0 if has_until => 0,
        1 if has_target_text => 1,
        2 if has_target_number => 2,
        _ => -1,
    }
}
/// Session control present when any of goal, loop, heartbeat present.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_control_present(goal: bool, loop_present: bool, heartbeat: bool) -> bool {
    goal || loop_present || heartbeat
}
/// Subagent live: status code 0 queued or 1 running.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_subagent_live(code: i64) -> bool {
    code == 0 || code == 1
}
/// Subagent status code from wire code (0 completed, 1 failed,
/// 2 interrupted, 3 queued, 4 other) and terminal flag.
/// Result: 0 queued, 1 running, 2 done, 3 failed, 4 interrupted.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_subagent_event_code(wire_code: i64, terminal: bool) -> i64 {
    match wire_code {
        0 => 2,
        1 => 3,
        2 => 4,
        3 if terminal => 3,
        3 => 0,
        _ if terminal => 3,
        _ => 1,
    }
}
/// Spawn-requested keeps a running status with activity, else queued.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_spawn_keeps_running(running: bool, activity_nonempty: bool) -> bool {
    running && activity_nonempty
}
/// Activity list over its cap of 24.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_activity_overflow(length: i64) -> bool {
    length > 24
}
/// Thinking action from event type code (0 thinking, 1 tool, 2 complete,
/// 3 other): 0 set, 1 clear, 2 keep.
#[flutter_rust_bridge::frb(sync)]
pub fn sc_thinking_action(type_code: i64) -> i64 {
    match type_code {
        0 => 0,
        1 | 2 => 1,
        _ => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn decisions() {
        assert_eq!(sc_todo_done(vec![0, 1, 2, 2, 3]), 2);
        assert_eq!(sc_todo_total(vec![0, 1, 2, 2, 3]), 4);
        assert!(sc_todo_active(vec![2, 3, 1]));
        assert!(!sc_todo_active(vec![2, 3]));
        assert!(sc_todo_parse_null(true, 0));
        assert!(!sc_todo_parse_null(true, 1));
        assert!(sc_parent_kept(true, false));
        assert!(!sc_parent_kept(true, true));
        assert!(sc_goal_empty(true, true, true, true, true));
        assert!(!sc_goal_empty(true, true, false, true, true));
        assert_eq!(sc_goal_phase(true, true, true, true), 3);
        assert_eq!(sc_goal_phase(false, true, true, true), 2);
        assert_eq!(sc_goal_phase(false, false, true, true), 1);
        assert_eq!(sc_goal_phase(false, false, false, true), 4);
        assert_eq!(sc_goal_phase(false, false, false, false), 0);
        assert!(sc_gate_present(true, true));
        assert_eq!(sc_wait_barrier_code(0, true, false, false), 0);
        assert_eq!(sc_wait_barrier_code(1, false, false, false), -1);
        assert_eq!(sc_wait_barrier_code(2, false, false, true), 2);
        assert!(sc_control_present(false, true, false));
        assert!(sc_subagent_live(0));
        assert!(!sc_subagent_live(2));
        assert_eq!(sc_subagent_event_code(0, true), 2);
        assert_eq!(sc_subagent_event_code(3, true), 3);
        assert_eq!(sc_subagent_event_code(3, false), 0);
        assert_eq!(sc_subagent_event_code(4, false), 1);
        assert!(sc_spawn_keeps_running(true, true));
        assert!(sc_activity_overflow(25));
        assert_eq!(sc_thinking_action(0), 0);
        assert_eq!(sc_thinking_action(2), 1);
        assert_eq!(sc_thinking_action(3), 2);
    }
}
