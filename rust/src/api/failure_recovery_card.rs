//! Pure decisions from `core/widgets/failure_recovery_card.dart`.
//! Only flags/codes/counts cross; message/diagnostics/labels/l10n stay Dart.
//! Action index contract (RecoveryAction order, do not reorder):
//! retry=0 retryAtReset=1 compress=2 chooseModel=3 switchToModel=4
//! switchProvider=5 startNewSession=6 editMessage=7 continueReply=8
//! openModelSettings=17, others default, null=-1.

#[flutter_rust_bridge::frb(sync)]
pub fn frc_switch_only_code(
    switch_retries: bool,
    has_switch_to: bool,
    has_suggestion: bool,
    primary_idx: i64,
    secondary_idx: i64,
) -> i64 {
    if !switch_retries
        && has_switch_to
        && has_suggestion
        && (primary_idx == 4 || secondary_idx == 4)
    {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_dismiss_code(has_dismiss: bool) -> i64 {
    if has_dismiss {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_omitted_code(omitted_external: bool, has_primary: bool) -> i64 {
    if !omitted_external {
        0
    } else if has_primary {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_actions_code(has_fires_at: bool) -> i64 {
    if has_fires_at {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_diagnostics_code(show_diagnostics: bool, details: bool) -> i64 {
    if !show_diagnostics {
        0
    } else if details {
        2
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_details_toggle_code(details: bool) -> i64 {
    if details {
        0
    } else {
        1
    }
}
#[allow(clippy::too_many_arguments)]
#[flutter_rust_bridge::frb(sync)]
pub fn frc_handler_code(
    action_idx: i64,
    has_retry: bool,
    has_compress: bool,
    has_choose: bool,
    has_switch_to: bool,
    has_suggestion: bool,
    has_new_session: bool,
    has_edit: bool,
) -> i64 {
    match action_idx {
        0 => {
            if has_retry {
                1
            } else {
                0
            }
        }
        1 => {
            if has_retry {
                2
            } else {
                0
            }
        }
        2 => {
            if has_compress {
                3
            } else {
                0
            }
        }
        3 | 5 | 17 => {
            if has_choose {
                4
            } else {
                0
            }
        }
        4 => {
            if !has_switch_to || !has_suggestion {
                if has_choose {
                    4
                } else {
                    0
                }
            } else {
                5
            }
        }
        6 => {
            if has_new_session {
                6
            } else {
                0
            }
        }
        7 | 8 => {
            if has_edit {
                7
            } else {
                0
            }
        }
        _ => 0,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_button_code(handler_code: i64, label_present: bool, primary: bool) -> i64 {
    if handler_code == 0 || !label_present {
        0
    } else if primary {
        1
    } else {
        2
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_label_code(action_idx: i64, has_resets_at: bool, has_suggestion: bool) -> i64 {
    match action_idx {
        0 => 1,
        1 => {
            if has_resets_at {
                2
            } else {
                1
            }
        }
        2 => 3,
        3 | 5 | 17 => 4,
        4 => {
            if has_suggestion {
                5
            } else {
                4
            }
        }
        6 => 6,
        7 | 8 => 7,
        _ => 0,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_schedule_code(has_delay: bool) -> i64 {
    if has_delay {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_timer_fire_code(mounted: bool) -> i64 {
    if mounted {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_confirm_code(result_code: i64) -> i64 {
    if result_code == 1 {
        0
    } else {
        1
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_switch_guard_code(has_suggestion: bool, has_switch_to: bool) -> i64 {
    if has_suggestion && has_switch_to {
        1
    } else {
        0
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn frc_switch_note_code(switch_retries: bool) -> i64 {
    if switch_retries {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn failure_recovery_card_decisions() {
        assert_eq!(frc_switch_only_code(false, true, true, 4, -1), 0);
        assert_eq!(frc_switch_only_code(false, true, true, -1, 4), 0);
        assert_eq!(frc_switch_only_code(true, true, true, 4, 4), 1);
        assert_eq!(frc_switch_only_code(false, false, true, 4, 4), 1);
        assert_eq!(frc_switch_only_code(false, true, false, 4, 4), 1);
        assert_eq!(frc_switch_only_code(false, true, true, 0, 1), 1);
        assert_eq!(frc_dismiss_code(true), 0);
        assert_eq!(frc_dismiss_code(false), 1);
        assert_eq!(frc_omitted_code(false, false), 0);
        assert_eq!(frc_omitted_code(false, true), 0);
        assert_eq!(frc_omitted_code(true, false), 1);
        assert_eq!(frc_omitted_code(true, true), 2);
        assert_eq!(frc_actions_code(true), 0);
        assert_eq!(frc_actions_code(false), 1);
        assert_eq!(frc_diagnostics_code(false, true), 0);
        assert_eq!(frc_diagnostics_code(false, false), 0);
        assert_eq!(frc_diagnostics_code(true, false), 1);
        assert_eq!(frc_diagnostics_code(true, true), 2);
        assert_eq!(frc_details_toggle_code(false), 1);
        assert_eq!(frc_details_toggle_code(true), 0);
        // handler: all callbacks present
        assert_eq!(
            frc_handler_code(0, true, true, true, true, true, true, true),
            1
        );
        assert_eq!(
            frc_handler_code(1, true, true, true, true, true, true, true),
            2
        );
        assert_eq!(
            frc_handler_code(2, true, true, true, true, true, true, true),
            3
        );
        assert_eq!(
            frc_handler_code(3, true, true, true, true, true, true, true),
            4
        );
        assert_eq!(
            frc_handler_code(5, true, true, true, true, true, true, true),
            4
        );
        assert_eq!(
            frc_handler_code(17, true, true, true, true, true, true, true),
            4
        );
        assert_eq!(
            frc_handler_code(4, true, true, true, true, true, true, true),
            5
        );
        assert_eq!(
            frc_handler_code(6, true, true, true, true, true, true, true),
            6
        );
        assert_eq!(
            frc_handler_code(7, true, true, true, true, true, true, true),
            7
        );
        assert_eq!(
            frc_handler_code(8, true, true, true, true, true, true, true),
            7
        );
        for idx in [-1, 9, 10, 11, 12, 13, 14, 15, 16, 18] {
            assert_eq!(
                frc_handler_code(idx, true, true, true, true, true, true, true),
                0
            );
        }
        // handler: null callbacks hide; switchTo falls back to choose
        assert_eq!(
            frc_handler_code(0, false, true, true, true, true, true, true),
            0
        );
        assert_eq!(
            frc_handler_code(1, false, true, true, true, true, true, true),
            0
        );
        assert_eq!(
            frc_handler_code(2, true, false, true, true, true, true, true),
            0
        );
        assert_eq!(
            frc_handler_code(3, true, true, false, true, true, true, true),
            0
        );
        assert_eq!(
            frc_handler_code(4, true, true, true, false, true, true, true),
            4
        );
        assert_eq!(
            frc_handler_code(4, true, true, true, true, false, true, true),
            4
        );
        assert_eq!(
            frc_handler_code(4, true, true, false, false, true, true, true),
            0
        );
        assert_eq!(
            frc_handler_code(4, true, true, false, true, false, true, true),
            0
        );
        assert_eq!(
            frc_handler_code(6, true, true, true, true, true, false, true),
            0
        );
        assert_eq!(
            frc_handler_code(7, true, true, true, true, true, true, false),
            0
        );
        assert_eq!(frc_button_code(0, true, true), 0);
        assert_eq!(frc_button_code(1, false, true), 0);
        assert_eq!(frc_button_code(1, true, true), 1);
        assert_eq!(frc_button_code(1, true, false), 2);
        assert_eq!(frc_label_code(0, false, false), 1);
        assert_eq!(frc_label_code(1, false, false), 1);
        assert_eq!(frc_label_code(1, true, false), 2);
        assert_eq!(frc_label_code(2, false, false), 3);
        assert_eq!(frc_label_code(3, false, false), 4);
        assert_eq!(frc_label_code(5, false, false), 4);
        assert_eq!(frc_label_code(17, false, false), 4);
        assert_eq!(frc_label_code(4, false, false), 4);
        assert_eq!(frc_label_code(4, false, true), 5);
        assert_eq!(frc_label_code(6, false, false), 6);
        assert_eq!(frc_label_code(7, false, false), 7);
        assert_eq!(frc_label_code(8, false, false), 7);
        for idx in [-1, 9, 16, 18] {
            assert_eq!(frc_label_code(idx, true, true), 0);
        }
        assert_eq!(frc_schedule_code(false), 0);
        assert_eq!(frc_schedule_code(true), 1);
        assert_eq!(frc_timer_fire_code(true), 0);
        assert_eq!(frc_timer_fire_code(false), 1);
        assert_eq!(frc_confirm_code(-1), 1);
        assert_eq!(frc_confirm_code(0), 1);
        assert_eq!(frc_confirm_code(1), 0);
        assert_eq!(frc_switch_guard_code(true, true), 1);
        assert_eq!(frc_switch_guard_code(false, true), 0);
        assert_eq!(frc_switch_guard_code(true, false), 0);
        assert_eq!(frc_switch_note_code(false), 0);
        assert_eq!(frc_switch_note_code(true), 1);
    }
}
