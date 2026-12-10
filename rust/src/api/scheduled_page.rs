//! Pure decisions from `scheduled_page.dart`. Only flags, codes and counts
//! cross; job ids, names, prompts, schedules, statuses and errors stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn sch_time_kind(is_null: bool, is_num: bool) -> i64 {
    if is_null {
        0
    } else if is_num {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_epoch_is_ms(over_threshold: bool) -> bool {
    over_threshold
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_when_code(is_null: bool, same_day: bool, diff_days_abs: i64) -> i64 {
    if is_null {
        0
    } else if same_day {
        1
    } else if diff_days_abs < 7 {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_list_code(has_error: bool, loaded: bool, empty: bool) -> i64 {
    if has_error {
        1
    } else if !loaded {
        2
    } else if empty {
        3
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_enabled(enabled_not_false: bool, state_paused: bool) -> bool {
    enabled_not_false && !state_paused
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_last_code(has_last_run: bool, has_last_status: bool) -> i64 {
    if !has_last_run {
        0
    } else if has_last_status {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_last_danger(is_error: bool, is_failed: bool) -> bool {
    is_error || is_failed
}
#[flutter_rust_bridge::frb(sync)]
#[allow(clippy::too_many_arguments)]
pub fn sch_status_code(
    completed: bool,
    failed: bool,
    running: bool,
    paused: bool,
    idle: bool,
    skipped: bool,
    interrupted: bool,
    cancelled: bool,
) -> i64 {
    if completed {
        1
    } else if failed {
        2
    } else if running {
        3
    } else if paused {
        4
    } else if idle {
        5
    } else if skipped {
        6
    } else if interrupted {
        7
    } else if cancelled {
        8
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_job_name_code(name_empty: bool, prompt_empty: bool) -> i64 {
    if !name_empty {
        1
    } else if prompt_empty {
        2
    } else {
        3
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_runs_code(loaded: bool, empty: bool) -> i64 {
    if !loaded {
        1
    } else if empty {
        2
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_save_valid(schedule_empty: bool, prompt_empty: bool) -> bool {
    !schedule_empty && !prompt_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_created_reload(created_true: bool) -> bool {
    created_true
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_delete_gate(ok: bool, mounted: bool) -> bool {
    ok && mounted
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_busy_code(busy: bool) -> i64 {
    if busy {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_deliver_shown(non_empty: bool) -> bool {
    non_empty
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_job_unwrap(is_map: bool) -> bool {
    is_map
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_pause_label_code(enabled: bool) -> i64 {
    if enabled {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn sch_mounted_code(mounted: bool) -> i64 {
    if mounted {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn precedence() {
        assert_eq!(sch_time_kind(true, true), 0);
        assert_eq!(sch_time_kind(false, true), 1);
        assert_eq!(sch_when_code(false, true, 99), 1);
        assert_eq!(sch_when_code(false, false, 6), 2);
        assert_eq!(sch_when_code(false, false, 7), 3);
        assert_eq!(sch_list_code(true, false, true), 1);
        assert_eq!(sch_list_code(false, false, true), 2);
        assert_eq!(sch_list_code(false, true, true), 3);
        assert!(!sch_enabled(true, true));
        assert!(sch_enabled(true, false));
        assert_eq!(sch_last_code(true, true), 2);
        assert_eq!(
            sch_status_code(false, true, true, false, false, false, false, false),
            2
        );
        assert_eq!(
            sch_status_code(false, false, false, false, false, false, false, false),
            0
        );
        assert_eq!(sch_job_name_code(true, true), 2);
        assert!(!sch_save_valid(true, false));
        assert!(!sch_delete_gate(true, false));
    }
}
