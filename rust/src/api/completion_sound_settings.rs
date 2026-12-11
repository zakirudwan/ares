//! Completion sound settings decisions from
//! `lib/core/widgets/completion_sound_settings.dart`.
//!
//! Widget tree, l10n text, prefs/store effects and callbacks stay
//! Dart; only show/platform/value flags and a sound code cross.

/// Layout bitmask: bit 1 = share-activity row shown, bit 2 = Android
/// scope text. The two flags are independent.
#[flutter_rust_bridge::frb(sync)]
pub fn csnd_layout_mask(show_activity_share: bool, is_android: bool) -> i64 {
    (if show_activity_share { 1 } else { 0 }) | (if is_android { 2 } else { 0 })
}

/// Sound label code, pinned to the Dart enum order
/// system/mail/reminder/silent = 0/1/2/3 (reordering that enum
/// requires updating this map). Out of range declines with -1.
#[flutter_rust_bridge::frb(sync)]
pub fn csnd_sound_label_code(sound_code: i64) -> i64 {
    if (0..=3).contains(&sound_code) {
        sound_code
    } else {
        -1
    }
}

/// Pick settle: 1 = choose then pop, 0 = pop only. The sheet pops
/// either way, including a null value.
#[flutter_rust_bridge::frb(sync)]
pub fn csnd_pick_code(value_present: bool) -> i64 {
    if value_present {
        1
    } else {
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn csnd_codes() {
        assert_eq!(csnd_layout_mask(false, false), 0);
        assert_eq!(csnd_layout_mask(true, false), 1);
        assert_eq!(csnd_layout_mask(false, true), 2);
        assert_eq!(csnd_layout_mask(true, true), 3);
        for code in 0..=3 {
            assert_eq!(csnd_sound_label_code(code), code);
        }
        assert_eq!(csnd_sound_label_code(-1), -1);
        assert_eq!(csnd_sound_label_code(4), -1);
        assert_eq!(csnd_pick_code(true), 1);
        assert_eq!(csnd_pick_code(false), 0);
    }
}
