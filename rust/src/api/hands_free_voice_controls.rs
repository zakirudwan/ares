//! Pure decisions from `core/widgets/hands_free_voice_controls.dart`.
//! Only flags/codes/counts cross; controller, text, l10n, keys, callbacks,
//! Navigator and the setup modal stay Dart. Dart enum index is the contract:
//! idle=0, listening=1, recording=2, waiting=3, speaking=4, followup=5,
//! error=6 (verified against the Dart enum declaration order).

#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_status_code(state_index: i64, ready: bool, setup_complete: bool) -> i64 {
    // 0 setup-complete, 1 title, 2 listening, 3 preparing, 4 recording,
    // 5 waiting, 6 speaking, 7 followup, 8 error. Unknown index falls to
    // error code only as unreachable guard; Dart enum is exhaustive.
    match state_index {
        0 => {
            if setup_complete {
                0
            } else {
                1
            }
        }
        1 => {
            if ready {
                2
            } else {
                3
            }
        }
        2 => {
            if ready {
                4
            } else {
                3
            }
        }
        3 => 5,
        4 => 6,
        5 => {
            if ready {
                7
            } else {
                3
            }
        }
        _ => 8,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_active_code(active: bool, state_index: i64) -> i64 {
    // Error state counts as active (stop button, no disclosure).
    if active || state_index == 6 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_start_enabled_code(starting: bool) -> i64 {
    if starting { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_preview_code(preview_is_not_empty: bool) -> i64 {
    if preview_is_not_empty { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_disclosure_code(active_code: i64) -> i64 {
    if active_code == 1 { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_error_action_code(state_index: i64) -> i64 {
    if state_index == 6 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_settings_selected_code(selected_is_null: bool) -> i64 {
    if selected_is_null { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_followup_label_code(seconds: i64) -> i64 {
    // Exactly 0 is off; negative seconds keep the followup label.
    if seconds == 0 { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_confirm_label_code(confirm_start: bool) -> i64 {
    // 0 start label + cancel action, 1 save label, no cancel.
    if confirm_start { 0 } else { 1 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_slider_code(kind: i64) -> i64 {
    // 0 min, 1 max, 2 divisions.
    match kind {
        0 => 0,
        1 => 30,
        _ => 30,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_layout_code(kind: i64) -> i64 {
    // 0 padding, 1 gap, 2 preview max lines.
    match kind {
        0 => 4,
        1 => 12,
        _ => 2,
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn hfvc_seconds_code(rounded_value: i64) -> i64 {
    // Identity: Dart rounds the slider double; no clamp in the original.
    rounded_value
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn hands_free_voice_controls_match_dart() {
        assert_eq!(hfvc_status_code(0, false, true), 0);
        assert_eq!(hfvc_status_code(0, true, false), 1);
        assert_eq!(hfvc_status_code(1, true, false), 2);
        assert_eq!(hfvc_status_code(1, false, false), 3);
        assert_eq!(hfvc_status_code(2, true, false), 4);
        assert_eq!(hfvc_status_code(2, false, false), 3);
        assert_eq!(hfvc_status_code(3, false, false), 5);
        assert_eq!(hfvc_status_code(4, false, false), 6);
        assert_eq!(hfvc_status_code(5, true, false), 7);
        assert_eq!(hfvc_status_code(5, false, false), 3);
        assert_eq!(hfvc_status_code(6, true, true), 8);
        assert_eq!(hfvc_active_code(false, 6), 1);
        assert_eq!(hfvc_active_code(true, 0), 1);
        assert_eq!(hfvc_active_code(false, 0), 0);
        assert_eq!(hfvc_start_enabled_code(true), 0);
        assert_eq!(hfvc_start_enabled_code(false), 1);
        assert_eq!(hfvc_preview_code(true), 1);
        assert_eq!(hfvc_preview_code(false), 0);
        assert_eq!(hfvc_disclosure_code(1), 0);
        assert_eq!(hfvc_disclosure_code(0), 1);
        assert_eq!(hfvc_error_action_code(6), 1);
        assert_eq!(hfvc_error_action_code(5), 0);
        assert_eq!(hfvc_settings_selected_code(true), 0);
        assert_eq!(hfvc_settings_selected_code(false), 1);
        assert_eq!(hfvc_followup_label_code(0), 0);
        assert_eq!(hfvc_followup_label_code(-1), 1);
        assert_eq!(hfvc_followup_label_code(30), 1);
        assert_eq!(hfvc_confirm_label_code(true), 0);
        assert_eq!(hfvc_confirm_label_code(false), 1);
        assert_eq!(hfvc_slider_code(0), 0);
        assert_eq!(hfvc_slider_code(1), 30);
        assert_eq!(hfvc_slider_code(2), 30);
        assert_eq!(hfvc_layout_code(0), 4);
        assert_eq!(hfvc_layout_code(1), 12);
        assert_eq!(hfvc_layout_code(2), 2);
        assert_eq!(hfvc_seconds_code(-3), -3);
        assert_eq!(hfvc_seconds_code(17), 17);
    }
}
