//! Pure decisions from `core/widgets/voice_composer_controls.dart`.
//! Only flags/codes/counts cross; text/l10n/keys/icons/colors/callbacks stay Dart.

#[flutter_rust_bridge::frb(sync)]
pub fn vcc_compact_code(width_below_420: bool, scale_above_1_4: bool) -> i64 {
    if width_below_420 || scale_above_1_4 { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vcc_layout_code(compact: bool) -> i64 {
    if compact { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vcc_elapsed_minutes_count(total_seconds: i64) -> i64 {
    total_seconds / 60
}
#[flutter_rust_bridge::frb(sync)]
pub fn vcc_elapsed_seconds_count(total_seconds: i64) -> i64 {
    total_seconds.rem_euclid(60)
}
#[flutter_rust_bridge::frb(sync)]
pub fn vcc_paused_continue_code(enabled: bool) -> i64 {
    if enabled { 1 } else { 0 }
}
#[flutter_rust_bridge::frb(sync)]
pub fn vcc_start_code(enabled: bool) -> i64 {
    if enabled { 1 } else { 0 }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn voice_composer_controls_match_dart() {
        // Strict bounds computed in Dart: exactly 420 / exactly 1.4 are false.
        assert_eq!(vcc_compact_code(false, false), 0);
        assert_eq!(vcc_compact_code(true, false), 1);
        assert_eq!(vcc_compact_code(false, true), 1);
        assert_eq!(vcc_compact_code(true, true), 1);
        assert_eq!(vcc_layout_code(true), 1);
        assert_eq!(vcc_layout_code(false), 0);
        // Minutes are total, never modulo: 90 and 100 minutes stay whole.
        assert_eq!(vcc_elapsed_minutes_count(0), 0);
        assert_eq!(vcc_elapsed_minutes_count(59), 0);
        assert_eq!(vcc_elapsed_minutes_count(60), 1);
        assert_eq!(vcc_elapsed_minutes_count(5400), 90);
        assert_eq!(vcc_elapsed_minutes_count(6000), 100);
        assert_eq!(vcc_elapsed_seconds_count(0), 0);
        assert_eq!(vcc_elapsed_seconds_count(59), 59);
        assert_eq!(vcc_elapsed_seconds_count(60), 0);
        assert_eq!(vcc_elapsed_seconds_count(5400), 0);
        // Dart truncates minutes toward zero but % is Euclidean: -1s is 00:59.
        assert_eq!(vcc_elapsed_minutes_count(-1), 0);
        assert_eq!(vcc_elapsed_seconds_count(-1), 59);
        assert_eq!(vcc_elapsed_minutes_count(-90), -1);
        assert_eq!(vcc_elapsed_seconds_count(-90), 30);
        assert_eq!(vcc_paused_continue_code(true), 1);
        assert_eq!(vcc_paused_continue_code(false), 0);
        assert_eq!(vcc_start_code(true), 1);
        assert_eq!(vcc_start_code(false), 0);
    }
}
