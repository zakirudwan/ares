//! Background work settings decisions from
//! `lib/core/widgets/background_work_settings.dart`.
//!
//! Widget tree, l10n text, prefs/platform effects and callbacks stay
//! Dart; only mounted/busy/opened flags cross.

/// Save failure: 1 = show error, 0 = stay silent (unmounted).
#[flutter_rust_bridge::frb(sync)]
pub fn bws_save_error_code(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}

/// Save finally: 1 = reset saving flag, 0 = leave state (unmounted).
#[flutter_rust_bridge::frb(sync)]
pub fn bws_save_reset_code(mounted: bool) -> i64 {
    if mounted { 1 } else { 0 }
}

/// Battery open completion: 0 = return untouched (unmounted),
/// 1 = reset opening only, 2 = reset opening and show error.
#[flutter_rust_bridge::frb(sync)]
pub fn bws_open_complete_code(mounted: bool, opened: bool) -> i64 {
    if !mounted {
        0
    } else if opened {
        1
    } else {
        2
    }
}

/// Switch onChanged: 1 = enabled handler, 0 = null while saving.
#[flutter_rust_bridge::frb(sync)]
pub fn bws_switch_code(saving: bool) -> i64 {
    if saving { 0 } else { 1 }
}

/// Battery tile onTap: 1 = enabled handler, 0 = null while opening.
#[flutter_rust_bridge::frb(sync)]
pub fn bws_battery_tap_code(opening: bool) -> i64 {
    if opening { 0 } else { 1 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bws_codes() {
        assert_eq!(bws_save_error_code(true), 1);
        assert_eq!(bws_save_error_code(false), 0);
        assert_eq!(bws_save_reset_code(true), 1);
        assert_eq!(bws_save_reset_code(false), 0);
        assert_eq!(bws_open_complete_code(false, true), 0);
        assert_eq!(bws_open_complete_code(false, false), 0);
        assert_eq!(bws_open_complete_code(true, true), 1);
        assert_eq!(bws_open_complete_code(true, false), 2);
        assert_eq!(bws_switch_code(true), 0);
        assert_eq!(bws_switch_code(false), 1);
        assert_eq!(bws_battery_tap_code(true), 0);
        assert_eq!(bws_battery_tap_code(false), 1);
    }
}
