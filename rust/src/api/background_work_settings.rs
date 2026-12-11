//! Background work settings decisions from
//! `lib/core/widgets/background_work_settings.dart`.
//!
//! Widget tree, l10n text, prefs/platform effects and callbacks stay
//! Dart; only busy/mounted/failed/opened flags cross.

/// Busy bitmask: 0 = both controls enabled, 1 = saving (switch off,
/// battery tile on), 2 = opening (switch on, tile off), 3 = both off.
/// The two flags are independent; never collapse them into one busy.
#[flutter_rust_bridge::frb(sync)]
pub fn bws_controls_code(saving: bool, opening: bool) -> i64 {
    (if saving { 1 } else { 0 }) | (if opening { 2 } else { 0 })
}

/// Save settle: 0 = unmounted, no effect; 1 = mounted success, reset
/// only; 2 = mounted failure, error first then reset (catch/finally
/// order of the original).
#[flutter_rust_bridge::frb(sync)]
pub fn bws_save_settle_code(mounted: bool, failed: bool) -> i64 {
    if !mounted {
        0
    } else if failed {
        2
    } else {
        1
    }
}

/// Battery settle: 0 = unmounted, return silently without reset;
/// 1 = mounted opened, reset only; 2 = mounted not opened, reset
/// first then error (reverse order of save, as the original).
#[flutter_rust_bridge::frb(sync)]
pub fn bws_battery_settle_code(mounted: bool, opened: bool) -> i64 {
    if !mounted {
        0
    } else if opened {
        1
    } else {
        2
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bws_codes() {
        assert_eq!(bws_controls_code(false, false), 0);
        assert_eq!(bws_controls_code(true, false), 1);
        assert_eq!(bws_controls_code(false, true), 2);
        assert_eq!(bws_controls_code(true, true), 3);
        assert_eq!(bws_save_settle_code(false, false), 0);
        assert_eq!(bws_save_settle_code(false, true), 0);
        assert_eq!(bws_save_settle_code(true, false), 1);
        assert_eq!(bws_save_settle_code(true, true), 2);
        assert_eq!(bws_battery_settle_code(false, false), 0);
        assert_eq!(bws_battery_settle_code(false, true), 0);
        assert_eq!(bws_battery_settle_code(true, true), 1);
        assert_eq!(bws_battery_settle_code(true, false), 2);
    }
}
